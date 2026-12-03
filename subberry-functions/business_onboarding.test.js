const assert = require("node:assert/strict");
const test = require("node:test");

const {
  businessApplicationData,
  businessReviewStatus,
  hasBusinessReviewAdminClaims,
  parseBusinessRegistration,
  publicBusinessData,
} = require("./business_onboarding");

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
  });

  assert.equal(publicData.name, "Hyderabad Pet Care");
  assert.equal(publicData.ownerName, "");
  assert.equal(publicData.registeredAddress, "");
  assert.equal(publicData.gstin, "");
  assert.equal("ownerEmail" in publicData, false);

  const ownerData = publicBusinessData(
    {name: "Hyderabad Pet Care"},
    {
      ownerName: "Aarav Owner",
      registeredAddress: "Registered address, Hyderabad",
      gstin: "123456789012345",
    },
  );
  assert.equal(ownerData.ownerName, "Aarav Owner");
  assert.equal(ownerData.registeredAddress, "Registered address, Hyderabad");
});

test("business review admin access requires an active supported admin role", () => {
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
  assert.equal(application.contactEmail, "owner@example.com");
  assert.equal(application.ownerName, "Business Owner");
  assert.equal(application.createdAt, "2026-11-27T06:18:43.000Z");
  assert.equal("ownerUid" in application, false);
});
