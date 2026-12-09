const assert = require("node:assert/strict");
const test = require("node:test");

const {
  businessApplicationData,
  businessReviewStatus,
  hasBusinessReviewAdminClaims,
  parseBusinessRegistration,
  parseBusinessLogo,
  parseKycDetails,
  publicBusinessData,
  registrationDetailsWithFallback,
  savedOwnerKycDetails,
  savedOwnerKycDocuments,
  workspaceResponse,
} = require("./business_onboarding");
const {validateKycDocuments} = require("./business_kyc");

const validRegistration = {
  businessName: "Hyderabad Pet Care",
  category: "Pet Care",
  description: "Local pet care services.",
  businessEmail: "hello@example.com",
  businessPhone: "+91 9876543210",
  ownerName: "Aarav Owner",
  registeredAddress: "Registered address, Hyderabad",
  operatingAddress: "Operating address, Hyderabad",
  gstin: "",
};

test("structured KYC validates details and preserves account-number zeros", () => {
  const details = {
    username: "Owner", email: "owner@example.test", mobile: "+91 9876543210",
    line1: "Market Street", city: "Hyderabad", state: "Telangana", pincode: "500001",
    bankName: "Fixture Bank", accountNumber: "00123456789", ifsc: "abcd0123456",
    merchantId: "merchant-123", businessId: "untrusted-id",
  };
  const parsed = parseKycDetails(details);
  assert.equal(parsed.bankDetails.accountNumber, "00123456789");
  assert.equal(parsed.bankDetails.ifsc, "ABCD0123456");
  assert.equal(parsed.bankDetails.upiId, "");
  assert.equal(parsed.address.line2, "");
  assert.equal(parsed.businessId, undefined);
  assert.throws(() => parseKycDetails({...details, pincode: "123"}), /PIN code/);
  assert.throws(() => parseKycDetails({...details, ifsc: "ABCD1123456"}), /IFSC/);
  assert.equal(parseKycDetails(undefined), null);
});

test("registration accepts an external business ID and PAN without a description", () => {
  const {description, ...details} = validRegistration;
  const input = {...details, businessRegistrationId: "REG-12345", pan: "abcde1234f"};
  const parsed = parseBusinessRegistration(input);
  assert.equal(parsed.about, "");
  assert.equal(parsed.businessRegistrationId, "REG-12345");
  assert.equal(parsed.pan, "ABCDE1234F");
  assert.throws(() => parseBusinessRegistration({...input, pan: "invalid"}), /valid PAN/);
  assert.throws(() => parseBusinessRegistration({...input, businessRegistrationId: ""}), /businessRegistrationId/);
});

test("KYC validates mandatory documents, conditional GST and file contents", () => {
  const pdf = Buffer.from("%PDF-example").toString("base64");
  const required = {pan: pdf, registration: pdf, ownerIdentity: pdf};
  assert.equal(validateKycDocuments(required, false).length, 3);
  assert.throws(() => validateKycDocuments(required, true), /GST registration/);
  assert.equal(validateKycDocuments({...required, gst: pdf}, true).length, 4);
  assert.throws(() => validateKycDocuments({...required, pan: "dGVzdA=="}, false), /valid PDF/);
  const oversized = Buffer.concat([Buffer.from("%PDF-"), Buffer.alloc(4 * 1024 * 1024)]);
  assert.throws(() => validateKycDocuments({...required, pan: oversized.toString("base64")}, false), /4 MB/);
  assert.throws(() => validateKycDocuments({...required, extra: pdf}, false), /Unknown/);
});

test("business registration accepts the current required fields and optional GSTIN", () => {
  const parsed = parseBusinessRegistration(validRegistration);

  assert.equal(parsed.name, "Hyderabad Pet Care");
  assert.equal(parsed.category, "Pet Care");
  assert.equal(parsed.address, "Operating address, Hyderabad");
  assert.equal(parsed.gstin, "");
  assert.equal("ownerUid" in parsed, false);
});

test("business registration validates required contact and GSTIN values", () => {
  assert.throws(
    () => parseBusinessRegistration({...validRegistration, businessEmail: "bad"}),
    /valid business email/,
  );
  assert.throws(
    () => parseBusinessRegistration({...validRegistration, gstin: "invalid"}),
    /valid GSTIN/,
  );
  assert.throws(
    () => parseBusinessRegistration({...validRegistration, businessPhone: "12"}),
    /valid business phone/,
  );
});

test("business logo accepts only small PNG or JPG image data", () => {
  const png = Buffer.concat([
    Buffer.from("89504e470d0a1a0a", "hex"),
    Buffer.from("logo"),
  ]).toString("base64");
  const logo = parseBusinessLogo({name: "my-logo.png", bytes: png});
  assert.equal(logo.contentType, "image/png");
  assert.equal(logo.extension, "png");
  assert.equal(parseBusinessLogo(undefined), null);
  assert.throws(
    () => parseBusinessLogo({name: "logo.txt", bytes: Buffer.from("text").toString("base64")}),
    /valid JPG or PNG/,
  );
});

test("published legacy businesses remain operational while pending and rejected are gated", () => {
  assert.equal(businessReviewStatus({published: true}), "approved");
  assert.equal(
    businessReviewStatus({
      published: false,
      status: "pending",
      verificationStatus: "pending",
    }),
    "pending",
  );
  assert.equal(
    businessReviewStatus({
      published: false,
      status: "rejected",
      approvalStatus: "rejected",
    }),
    "rejected",
  );
  assert.equal(
    businessReviewStatus({
      published: false,
      status: "suspended",
      verificationStatus: "approved",
    }),
    "suspended",
  );
});

test("public business data does not expose stored legal or owner fields", () => {
  const publicData = publicBusinessData({
    name: "Hyderabad Pet Care",
    ownerName: "Legacy owner",
    ownerEmail: "owner@example.com",
    registeredAddress: "Private registered address",
    gstin: "123456789012345",
    pan: "ABCDE1234F",
  });

  assert.equal(publicData.name, "Hyderabad Pet Care");
  assert.equal(publicData.imageUrl, "");
  assert.equal(publicData.ownerName, "");
  assert.equal(publicData.registeredAddress, "");
  assert.equal(publicData.gstin, "");
  assert.equal("ownerEmail" in publicData, false);
  assert.equal("pan" in publicData, false);

  const ownerData = publicBusinessData(
    {name: "Hyderabad Pet Care"},
    {
      ownerName: "Aarav Owner",
      registeredAddress: "Registered address, Hyderabad",
      gstin: "123456789012345",
      pan: "ABCDE1234F",
    },
  );
  assert.equal(ownerData.ownerName, "Aarav Owner");
  assert.equal(ownerData.registeredAddress, "Registered address, Hyderabad");
  assert.equal("pan" in ownerData, false);
});

test("saved PAN is returned only to the approved owner of the same application", () => {
  const businessId = "business-1";
  const business = {ownerUid: "owner-uid"};
  const application = {businessId, ownerUid: "owner-uid", pan: " abcde1234f "};
  const owner = {uid: "owner-uid", role: "owner"};
  const resolve = (status, actor, record = application) =>
    workspaceResponse(status, businessId, business, undefined, record, actor);

  assert.equal(resolve("approved", owner).registrationPan, "ABCDE1234F");
  assert.equal(resolve("approved", {uid: owner.uid, role: "staff"}).registrationPan, undefined);
  assert.equal(resolve("approved", {uid: "other-uid", role: "owner"}).registrationPan, undefined);
  assert.equal(resolve("pending", owner).registrationPan, undefined);
  assert.equal(resolve("approved", owner, {...application, businessId: "other"}).registrationPan, undefined);
  assert.equal(resolve("approved", owner, {...application, ownerUid: "previous-owner"}).registrationPan, undefined);
  assert.equal(resolve("approved", owner, {...application, pan: ""}).registrationPan, undefined);
  assert.equal(
    resolve("approved", owner, {pan: "ABCDE1234F"}).registrationPan,
    "ABCDE1234F",
  );
});

test("saved KYC values are flattened only for the confirmed business owner", () => {
  const businessId = "business-1";
  const business = {ownerUid: "owner-uid"};
  const application = {businessId, ownerUid: "owner-uid", pan: "ABCDE1234F"};
  const owner = {uid: "owner-uid", role: "owner"};
  const details = savedOwnerKycDetails(
    {
      kycDetails: {
        username: "Aarav",
        email: "owner@example.com",
        address: {line1: "Market Street", city: "Hyderabad"},
      },
    },
    {bankName: "Fixture Bank", accountNumber: "00123456789", ifsc: "ABCD0123456"},
  );

  const response = workspaceResponse(
    "approved", businessId, business, undefined, application, owner, details,
  );
  assert.deepEqual(response.kycDetails, {
    username: "Aarav",
    email: "owner@example.com",
    line1: "Market Street",
    city: "Hyderabad",
    bankName: "Fixture Bank",
    accountNumber: "00123456789",
    ifsc: "ABCD0123456",
  });
  assert.equal(
    workspaceResponse(
      "approved", businessId, business, undefined, application,
      {uid: owner.uid, role: "staff"}, details,
    ).kycDetails,
    undefined,
  );
});

test("legacy business details backfill only missing legal registration fields", () => {
  const registration = registrationDetailsWithFallback(
    {ownerName: "Current Owner", businessId: "business-1"},
    {
      ownerName: "Old Owner",
      registeredAddress: "Old registered address",
      gstin: "36ABCDE1234F1Z5",
      pan: "ABCDE1234F",
    },
  );
  assert.equal(registration.ownerName, "Current Owner");
  assert.equal(registration.registeredAddress, "Old registered address");
  assert.equal(registration.gstin, "36ABCDE1234F1Z5");
  assert.equal(registration.pan, "ABCDE1234F");
  assert.equal(
    registrationDetailsWithFallback({gstin: ""}, {gstin: "36ABCDE1234F1Z5"}).gstin,
    "",
  );
});

test("saved KYC document metadata excludes private storage paths", () => {
  const documents = savedOwnerKycDocuments({
    kycDocuments: [
      {
        kind: "pan",
        contentType: "application/pdf",
        size: 26881,
        path: "business-kyc/private-owner-id/file",
      },
    ],
  });
  assert.deepEqual(documents, [
    {kind: "pan", contentType: "application/pdf", size: 26881},
  ]);
});

test("business review admin access requires an active supported admin role", () => {
  assert.equal(
    hasBusinessReviewAdminClaims({isActive: true, role: "Super Admin"}),
    true,
  );
  assert.equal(
    hasBusinessReviewAdminClaims({
      isActive: true,
      role: "Business Verification Admin",
    }),
    true,
  );
  assert.equal(
    hasBusinessReviewAdminClaims({isActive: false, role: "Super Admin"}),
    false,
  );
  assert.equal(
    hasBusinessReviewAdminClaims({isActive: true, role: "Finance Admin"}),
    false,
  );
});

test("admin application response includes private review details without owner UID", () => {
  const application = businessApplicationData(
    "business-1",
    {
      name: "Cream Stone",
      category: "Food & Dining",
      registrationRevision: "profile-update-revision",
      createdAt: {toDate: () => new Date("2026-11-27T06:18:43.000Z")},
      ownerUid: "private-uid",
    },
    {
      ownerName: "Business Owner",
      ownerEmail: "owner@example.com",
      registeredAddress: "Registered address",
      gstin: "GSTIN",
    },
  );

  assert.equal(application.businessId, "business-1");
  assert.equal(application.registrationRevision, "profile-update-revision");
  assert.equal(application.contactEmail, "owner@example.com");
  assert.equal(application.ownerName, "Business Owner");
  assert.equal(application.createdAt, "2026-11-27T06:18:43.000Z");
  assert.equal("ownerUid" in application, false);
});
