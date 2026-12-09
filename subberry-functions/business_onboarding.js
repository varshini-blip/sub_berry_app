const {randomUUID} = require("node:crypto");
const {getApps, initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {FieldValue, getFirestore} = require("firebase-admin/firestore");
const {getStorage} = require("firebase-admin/storage");
const {HttpsError, onCall} = require("firebase-functions/v2/https");
const {validateKycDocuments, saveKycDocuments} = require("./business_kyc");

if (getApps().length === 0) initializeApp();

const db = getFirestore();
const auth = getAuth();
const BUSINESS_ROLES = new Set(["owner", "admin", "manager", "staff"]);
const APPROVED_STATUSES = new Set(["approved", "verified"]);
const PAN_PATTERN = /^[A-Z]{5}[0-9]{4}[A-Z]$/;
const ADMIN_REVIEW_ROLES = new Set([
  "Super Admin",
  "Business Verification Admin",
]);
const maxLogoBytes = 2 * 1024 * 1024;
const logoFormats = [
  {contentType: "image/jpeg", extension: "jpg", signature: Buffer.from([0xff, 0xd8, 0xff])},
  {contentType: "image/png", extension: "png", signature: Buffer.from("89504e470d0a1a0a", "hex")},
];

function requireUid(request) {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in to continue.");
  return uid;
}

function hasBusinessReviewAdminClaims(claims) {
  return claims?.isActive === true && ADMIN_REVIEW_ROLES.has(claims.role);
}

function requireBusinessReviewAdmin(request) {
  const uid = requireUid(request);
  if (!hasBusinessReviewAdminClaims(request.auth.token)) {
    throw new HttpsError(
      "permission-denied",
      "Business verification administrator access is required.",
    );
  }
  return uid;
}

function registrationField(data, field, maxLength, required = true) {
  const value = data[field];
  if (typeof value !== "string") {
    if (!required && value == null) return "";
    throw new HttpsError("invalid-argument", `Enter ${field}.`);
  }
  const normalized = value.trim();
  if (required && !normalized) {
    throw new HttpsError("invalid-argument", `Enter ${field}.`);
  }
  if (normalized.length > maxLength) {
    throw new HttpsError(
      "invalid-argument",
      `${field} must be ${maxLength} characters or fewer.`,
    );
  }
  return normalized;
}

function parseBusinessLogo(input) {
  if (input == null) return null;
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    throw new HttpsError("invalid-argument", "Choose a valid business logo image.");
  }
  const name = registrationField(input, "name", 120);
  const encoded = input.bytes;
  if (typeof encoded !== "string" || !encoded ||
      encoded.length > Math.ceil(maxLogoBytes / 3) * 4) {
    throw new HttpsError("invalid-argument", "Upload a JPG or PNG logo up to 2 MB.");
  }
  const bytes = Buffer.from(encoded, "base64");
  const format = logoFormats.find(({signature}) =>
    bytes.length > signature.length && bytes.subarray(0, signature.length).equals(signature),
  );
  if (!format || bytes.length > maxLogoBytes || bytes.toString("base64") !== encoded) {
    throw new HttpsError("invalid-argument", "Upload a valid JPG or PNG logo up to 2 MB.");
  }
  return {name, bytes, ...format};
}

async function saveBusinessLogo(uid, logo) {
  if (!logo) return null;
  const bucket = getStorage().bucket();
  const token = randomUUID();
  const path = `business-logos/${encodeURIComponent(uid)}/${randomUUID()}.${logo.extension}`;
  const file = bucket.file(path);
  try {
    await file.save(logo.bytes, {
      resumable: false,
      preconditionOpts: {ifGenerationMatch: 0},
      metadata: {
        contentType: logo.contentType,
        cacheControl: "public, max-age=31536000, immutable",
        metadata: {firebaseStorageDownloadTokens: token},
      },
    });
  } catch {
    throw new HttpsError("unavailable", "Could not store your business logo. Please try again.");
  }
  const url = `https://firebasestorage.googleapis.com/v0/b/${bucket.name}/o/${encodeURIComponent(path)}?alt=media&token=${token}`;
  return {
    path,
    url,
    remove: () => file.delete({ignoreNotFound: true}),
  };
}

function parseBusinessRegistration(data) {
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    throw new HttpsError("invalid-argument", "Business details are required.");
  }
  const businessName = registrationField(data, "businessName", 120);
  const category = registrationField(data, "category", 80);
  const hasRegistrationIdentifiers = Object.hasOwn(data, "businessRegistrationId") ||
    Object.hasOwn(data, "pan");
  const description = registrationField(data, "description", 1200, !hasRegistrationIdentifiers);
  const businessRegistrationId = registrationField(data, "businessRegistrationId", 120, hasRegistrationIdentifiers);
  const pan = registrationField(data, "pan", 10, hasRegistrationIdentifiers).toUpperCase();
  const businessEmail = registrationField(data, "businessEmail", 254);
  const businessPhone = registrationField(data, "businessPhone", 24);
  const ownerName = registrationField(data, "ownerName", 120);
  const registeredAddress = registrationField(data, "registeredAddress", 500);
  const operatingAddress = registrationField(data, "operatingAddress", 500);
  const gstin = registrationField(data, "gstin", 15, false).toUpperCase();

  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(businessEmail)) {
    throw new HttpsError("invalid-argument", "Enter a valid business email.");
  }
  if (!/^[+0-9() -]{7,24}$/.test(businessPhone)) {
    throw new HttpsError("invalid-argument", "Enter a valid business phone number.");
  }
  if (hasRegistrationIdentifiers && !PAN_PATTERN.test(pan)) {
    throw new HttpsError("invalid-argument", "Enter a valid PAN.");
  }
  if (
    gstin &&
    !/^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$/.test(gstin)
  ) {
    throw new HttpsError("invalid-argument", "Enter a valid GSTIN or leave it blank.");
  }
  return {
    name: businessName,
    category,
    about: description,
    contactEmail: businessEmail,
    phone: businessPhone,
    ownerName,
    registeredAddress,
    address: operatingAddress,
    gstin,
    ...(hasRegistrationIdentifiers ? {businessRegistrationId, pan} : {}),
  };
}

function businessDetailsData(businessId, registration) {
  return {
    businessId,
    businessName: registration.name,
    category: registration.category,
    pan: registration.pan ?? "",
    businessEmail: registration.contactEmail,
    businessPhone: registration.phone,
    ownerName: registration.ownerName,
    registeredAddress: registration.registeredAddress,
    operatingAddress: registration.address,
    gstin: registration.gstin,
  };
}

const businessDetailsCollection = "Business details";

async function saveBusinessDetailsDraft(request) {
  const uid = requireUid(request);
  const registration = parseBusinessRegistration(request.data);
  const businessId = registration.businessRegistrationId;
  if (!businessId || businessId.includes("/")) {
    throw new HttpsError("invalid-argument", "A valid Business ID is required.");
  }

  const businessRef = db.collection("businesses").doc(businessId);
  await db.runTransaction(async (transaction) => {
    const [reservation, mapping, business] = await Promise.all([
      transaction.get(db.collection("businessRegistrationIds").doc(uid)),
      transaction.get(db.collection("businessUsers").doc(uid)),
      transaction.get(businessRef),
    ]);
    const ownsDraft = mapping.exists
      ? mapping.get("businessId") === businessId && mapping.get("businessRole") === "owner"
      : reservation.get("businessId") === businessId;
    if (!ownsDraft || (business.exists && business.get("ownerUid") !== uid)) {
      throw new HttpsError("permission-denied", "This Business ID is not assigned to your account.");
    }
    if (business.exists && businessReviewStatus(business.data()) !== "rejected") {
      throw new HttpsError("failed-precondition", "This business application is already submitted.");
    }
    transaction.set(db.collection(businessDetailsCollection).doc(businessId), {
      ...businessDetailsData(businessId, registration),
      submissionStatus: "draft",
    });
  });
  return {businessId};
}

function parseKycDetails(data) {
  // Older app builds do not include the structured KYC form.
  if (data === undefined) return null;
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    throw new HttpsError("invalid-argument", "Enter the KYC details.");
  }
  const field = (key, required = true) => registrationField(data, key, 254, required);
  const validate = (value, pattern, label) => {
    if (!pattern.test(value)) {
      throw new HttpsError("invalid-argument", `Enter a valid ${label}.`);
    }
    return value;
  };
  const upiId = field("upiId", false);
  if (upiId) validate(upiId, /^[a-z0-9._-]+@[a-z0-9.-]+$/i, "UPI ID");
  return {
    username: field("username"),
    email: validate(field("email"), /^[^@\s]+@[^@\s]+\.[^@\s]+$/, "email address"),
    mobile: validate(field("mobile").replace(/[\s()-]/g, ""), /^(?:\+?91)?[6-9][0-9]{9}$/, "mobile number"),
    address: {
      line1: field("line1"),
      line2: field("line2", false),
      city: field("city"),
      state: field("state"),
      pincode: validate(field("pincode"), /^[1-9][0-9]{5}$/, "PIN code"),
    },
    bankDetails: {
      bankName: field("bankName"),
      accountNumber: validate(field("accountNumber"), /^[0-9]{1,34}$/, "bank account number"),
      ifsc: validate(field("ifsc").toUpperCase(), /^[A-Z]{4}0[A-Z0-9]{6}$/, "IFSC"),
      merchantId: field("merchantId"),
      upiId,
    },
  };
}

function businessReviewStatus(data) {
  const status = String(data.status ?? "").toLowerCase();
  const verificationStatus = String(data.verificationStatus ?? "").toLowerCase();
  const approvalStatus = String(data.approvalStatus ?? "").toLowerCase();
  if (
    status === "suspended" ||
    status === "inactive" ||
    verificationStatus === "suspended" ||
    approvalStatus === "suspended"
  ) {
    return "suspended";
  }
  if (status === "rejected" || verificationStatus === "rejected" || approvalStatus === "rejected") {
    return "rejected";
  }
  if (
    status === "pending" ||
    verificationStatus === "pending" ||
    approvalStatus === "pending"
  ) {
    return "pending";
  }
  const hasReviewState = Boolean(verificationStatus || approvalStatus);
  const approvedReview =
    (!verificationStatus || APPROVED_STATUSES.has(verificationStatus)) &&
    (!approvalStatus || APPROVED_STATUSES.has(approvalStatus));
  if (
    data.published === true &&
    (!status || status === "active" || status === "approved") &&
    (!hasReviewState || approvedReview)
  ) {
    return "approved";
  }
  return "pending";
}

function publicBusinessData(data, application = {}) {
  return {
    name: data.name ?? "",
    category: data.category ?? "",
    about: data.about ?? "",
    contactEmail: data.contactEmail ?? "",
    phone: data.phone ?? "",
    address: data.address ?? "",
    imageUrl: data.imageUrl ?? "",
    ownerName: application.ownerName ?? "",
    registeredAddress: application.registeredAddress ?? "",
    gstin: application.gstin ?? "",
    verificationStatus: data.verificationStatus ?? data.approvalStatus ?? "pending",
    rejectionReason: data.rejectionReason ?? "",
  };
}

function savedOwnerKycDetails(kyc = {}, bankDetails = {}) {
  const details = kyc?.kycDetails;
  const address = details?.address;
  const values = {
    username: details?.username,
    email: details?.email,
    mobile: details?.mobile,
    line1: address?.line1,
    line2: address?.line2,
    city: address?.city,
    state: address?.state,
    pincode: address?.pincode,
    bankName: bankDetails?.bankName,
    accountNumber: bankDetails?.accountNumber,
    ifsc: bankDetails?.ifsc,
    merchantId: bankDetails?.merchantId,
    upiId: bankDetails?.upiId,
  };
  return Object.fromEntries(
    Object.entries(values).filter(([, value]) => typeof value === "string"),
  );
}

function savedOwnerKycDocuments(kyc = {}) {
  const supportedKinds = new Set(["pan", "gst", "registration", "ownerIdentity"]);
  if (!Array.isArray(kyc?.kycDocuments)) return [];
  return kyc.kycDocuments.flatMap((document) => {
    if (!document || typeof document !== "object" ||
        !supportedKinds.has(document.kind) ||
        typeof document.contentType !== "string" ||
        !Number.isSafeInteger(document.size) || document.size < 0) {
      return [];
    }
    return [{
      kind: document.kind,
      contentType: document.contentType,
      size: document.size,
    }];
  });
}

function registrationDetailsWithFallback(application = {}, savedDetails = {}) {
  const values = {...application};
  for (const field of ["ownerName", "registeredAddress", "gstin", "pan"]) {
    // A deliberately blank value is still a saved value. Only use the legacy
    // record when the newer private application never stored this field.
    if (!Object.hasOwn(values, field) && typeof savedDetails?.[field] === "string") {
      values[field] = savedDetails[field];
    }
  }
  return values;
}

function workspaceResponse(
  status,
  businessId,
  business,
  message,
  application,
  owner,
  kycDetails,
  kycDocuments,
) {
  const canReadPan = status === "approved" && owner?.role === "owner" &&
    owner.uid && business?.ownerUid === owner.uid &&
    (application?.ownerUid == null || application.ownerUid === owner.uid) &&
    (application?.businessId == null || application.businessId === businessId);
  const savedPan = canReadPan ? application.pan : null;
  const registrationPan = typeof savedPan === "string" ? savedPan.trim().toUpperCase() : "";
  return {
    status,
    ...(businessId ? {businessId} : {}),
    ...(business
      ? {business: publicBusinessData(business, application)}
      : {}),
    ...(message ? {message} : {}),
    ...(PAN_PATTERN.test(registrationPan) ? {registrationPan} : {}),
    ...(canReadPan && Object.keys(kycDetails ?? {}).length > 0
      ? {kycDetails}
      : {}),
    ...(canReadPan && kycDocuments?.length > 0 ? {kycDocuments} : {}),
  };
}

function businessApplicationData(businessId, business, application = {}) {
  const createdAt = business.createdAt?.toDate?.();
  return {
    businessId,
    ...(business.registrationRevision ? {registrationRevision: business.registrationRevision} : {}),
    name: business.name ?? "",
    category: business.category ?? "",
    about: business.about ?? "",
    contactEmail: application.ownerEmail ?? business.contactEmail ?? "",
    phone: business.phone ?? "",
    address: business.address ?? "",
    imageUrl: business.imageUrl ?? "",
    ownerName: application.ownerName ?? "",
    registeredAddress: application.registeredAddress ?? "",
    gstin: application.gstin ?? "",
    createdAt: createdAt instanceof Date ? createdAt.toISOString() : null,
  };
}

async function findOwnerBusiness(uid, userRecord) {
  const mappingRef = db.collection("businessUsers").doc(uid);
  const mappingSnapshot = await mappingRef.get();
  if (mappingSnapshot.exists) {
    const mapping = mappingSnapshot.data();
    const businessId = mapping.businessId;
    if (
      typeof businessId !== "string" ||
      !businessId.trim() ||
      (mapping.userId != null && mapping.userId !== uid) ||
      !BUSINESS_ROLES.has(mapping.businessRole)
    ) {
      return {status: "authorization_repair_required"};
    }
    return {
      status: "mapped",
      businessId,
      role: mapping.businessRole,
      mappingRef,
    };
  }

  const ownership = await db
    .collection("businesses")
    .where("ownerUid", "==", uid)
    .limit(2)
    .get();
  if (ownership.size > 1) {
    return {
      status: "authorization_repair_required",
      message: "More than one business is linked to this owner account. Contact support.",
    };
  }
  if (ownership.size === 1) {
    const business = ownership.docs[0];
    await db.runTransaction(async (transaction) => {
      const currentMapping = await transaction.get(mappingRef);
      const currentBusiness = await transaction.get(business.ref);
      if (!currentBusiness.exists || currentBusiness.data().ownerUid !== uid) {
        throw new HttpsError(
          "failed-precondition",
          "The business owner record changed. Retry business access verification.",
        );
      }
      if (currentMapping.exists) {
        const mapping = currentMapping.data();
        if (
          mapping.businessId !== business.id ||
          mapping.businessRole !== "owner" ||
          (mapping.userId != null && mapping.userId !== uid)
        ) {
          throw new HttpsError(
            "failed-precondition",
            "The owner account is linked to a different business. Contact support.",
          );
        }
        return;
      }
      transaction.create(mappingRef, {
        userId: uid,
        businessId: business.id,
        businessRole: "owner",
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
    return {
      status: "mapped",
      businessId: business.id,
      role: "owner",
      mappingRef,
    };
  }

  const claimedBusinessId = userRecord.customClaims?.businessId;
  if (typeof claimedBusinessId === "string" && claimedBusinessId.trim()) {
    const claimedBusiness = await db
      .collection("businesses")
      .doc(claimedBusinessId)
      .get();
    if (claimedBusiness.exists && claimedBusiness.data().ownerUid === uid) {
      return {
        status: "mapped",
        businessId: claimedBusiness.id,
        role: "owner",
        mappingRef,
      };
    }
    if (!claimedBusiness.exists && userRecord.customClaims.businessRole == null) {
      const reservation = await db.collection("businessRegistrationIds").doc(uid).get();
      if (reservation.get("businessId") === claimedBusinessId) {
        return {status: "registration_required"};
      }
    }
    return {
      status: "authorization_repair_required",
      businessId: claimedBusinessId,
      message:
        "The existing workspace claim has no matching trusted owner record. An administrator must link the account to its business.",
    };
  }
  return {status: "registration_required"};
}

async function reserveBusinessId(uid) {
  const reservationRef = db.collection("businessRegistrationIds").doc(uid);
  const mappingRef = db.collection("businessUsers").doc(uid);
  const proposedId = db.collection("businesses").doc().id;
  return db.runTransaction(async (transaction) => {
    const [reservation, mapping] = await Promise.all([
      transaction.get(reservationRef), transaction.get(mappingRef),
    ]);
    if (mapping.exists) {
      throw new HttpsError("aborted", "Business access changed. Please sign in again.");
    }
    if (reservation.exists) return reservation.get("businessId");
    transaction.create(reservationRef, {businessId: proposedId});
    return proposedId;
  });
}

async function setRegistrationBusinessClaim(uid, businessId) {
  const {customClaims: claims = {}} = await auth.getUser(uid);
  if (claims.businessId === businessId) return;
  if (claims.businessId != null || claims.businessRole != null) {
    throw new HttpsError("failed-precondition", "This account has conflicting business access. Contact support.");
  }
  await auth.setCustomUserClaims(uid, {...claims, businessId});
}

async function resolveBusinessWorkspace(request) {
  const uid = requireUid(request);
  const userRecord = await auth.getUser(uid);
  const owner = await findOwnerBusiness(uid, userRecord);
  if (owner.status === "registration_required") {
    const businessId = await reserveBusinessId(uid);
    await setRegistrationBusinessClaim(uid, businessId);
    return workspaceResponse("registration_required", businessId);
  }
  if (owner.status === "authorization_repair_required") {
    return workspaceResponse(
      "authorization_repair_required",
      owner.businessId,
      null,
      owner.message ??
        "A trusted business ownership mapping is missing. Contact an authorized administrator.",
    );
  }

  const businessSnapshot = await db
    .collection("businesses")
    .doc(owner.businessId)
    .get();
  if (!businessSnapshot.exists) {
    return workspaceResponse(
      "authorization_repair_required",
      owner.businessId,
      null,
      "The linked business record no longer exists. Contact an authorized administrator.",
    );
  }
  const business = businessSnapshot.data();
  if (
    owner.role === "owner" &&
    business.ownerUid != null &&
    business.ownerUid !== uid
  ) {
    return workspaceResponse(
      "authorization_repair_required",
      owner.businessId,
      business,
      "The stored business owner does not match this account. Contact an authorized administrator.",
    );
  }
  const applicationSnapshot = owner.role === "owner" ?
    await businessSnapshot.ref.collection("private").doc("application").get() :
    null;
  const application = applicationSnapshot?.exists ?
    applicationSnapshot.data() :
    {};

  const reviewStatus = businessReviewStatus(business);
  if (reviewStatus !== "approved") {
    if (owner.role === "owner" && userRecord.customClaims?.businessId == null &&
        userRecord.customClaims?.businessRole == null) {
      await setRegistrationBusinessClaim(uid, owner.businessId);
    }
    const responseStatus =
      reviewStatus === "rejected" || reviewStatus === "suspended"
        ? reviewStatus
        : "pending";
    return workspaceResponse(
      responseStatus,
      owner.businessId,
      business,
      responseStatus === "rejected" && owner.role === "owner" ?
        business.rejectionReason :
        undefined,
      application,
    );
  }

  const currentClaims = userRecord.customClaims ?? {};
  if (
    currentClaims.businessId != null &&
    currentClaims.businessId !== owner.businessId
  ) {
    return workspaceResponse(
      "authorization_repair_required",
      owner.businessId,
      business,
      "This account has a conflicting business workspace claim. An administrator must review it.",
    );
  }
  if (
    currentClaims.businessId !== owner.businessId ||
    currentClaims.businessRole !== owner.role
  ) {
    await auth.setCustomUserClaims(uid, {
      ...currentClaims,
      businessId: owner.businessId,
      businessRole: owner.role,
    });
  }
  let kycDetails;
  let kycDocuments;
  let ownerRegistration = application;
  const isConfirmedOwner = owner.role === "owner" &&
    business.ownerUid === uid;
  if (isConfirmedOwner) {
    const [kycSnapshot, bankSnapshot, detailsSnapshot] = await Promise.all([
      db.collection("business kyc").doc(owner.businessId).get(),
      db.collection("bankdetails").doc(owner.businessId).get(),
      db.collection(businessDetailsCollection).doc(owner.businessId).get(),
    ]);
    ownerRegistration = registrationDetailsWithFallback(
      application,
      detailsSnapshot.exists ? detailsSnapshot.data() : {},
    );
    kycDetails = savedOwnerKycDetails(
      kycSnapshot.exists ? kycSnapshot.data() : {},
      bankSnapshot.exists ? bankSnapshot.data() : {},
    );
    kycDocuments = savedOwnerKycDocuments(
      kycSnapshot.exists ? kycSnapshot.data() : {},
    );
  }
  return workspaceResponse(
    "approved",
    owner.businessId,
    business,
    undefined,
    ownerRegistration,
    {uid, role: owner.role},
    kycDetails,
    kycDocuments,
  );
}

async function viewBusinessKycDocument(request) {
  const uid = requireUid(request);
  const businessId = request.data?.businessId;
  const kind = request.data?.kind;
  const supportedKinds = new Set(["pan", "gst", "registration", "ownerIdentity"]);
  if (typeof businessId !== "string" || !businessId.trim() ||
      typeof kind !== "string" || !supportedKinds.has(kind)) {
    throw new HttpsError("invalid-argument", "Choose a valid business document.");
  }

  const userRecord = await auth.getUser(uid);
  const owner = await findOwnerBusiness(uid, userRecord);
  if (owner.status !== "mapped" || owner.role !== "owner" ||
      owner.businessId !== businessId) {
    throw new HttpsError("permission-denied", "Only the verified business owner can view this document.");
  }
  const businessSnapshot = await db.collection("businesses").doc(businessId).get();
  if (!businessSnapshot.exists || businessSnapshot.get("ownerUid") !== uid) {
    throw new HttpsError("permission-denied", "This business document is unavailable.");
  }
  const kycSnapshot = await db.collection("business kyc").doc(businessId).get();
  const record = kycSnapshot.get("kycDocuments")?.find((document) =>
    document?.kind === kind && typeof document.path === "string",
  );
  if (!record) {
    throw new HttpsError("not-found", "The submitted document was not found.");
  }
  const expectedPrefix = `business-kyc/${encodeURIComponent(uid)}/`;
  if (!record.path.startsWith(expectedPrefix)) {
    throw new HttpsError("permission-denied", "This document cannot be opened.");
  }
  const extension = {
    "application/pdf": "pdf",
    "image/jpeg": "jpg",
    "image/png": "png",
  }[record.contentType] ?? "file";
  const [url] = await getStorage().bucket().file(record.path).getSignedUrl({
    version: "v4",
    action: "read",
    expires: Date.now() + 5 * 60 * 1000,
    responseType: record.contentType,
    responseDisposition: `inline; filename="${kind}.${extension}"`,
  });
  return {url};
}

async function registerBusinessApplication(request) {
  const uid = requireUid(request);
  const registration = parseBusinessRegistration(request.data);
  const logo = parseBusinessLogo(request.data.logo);
  const {bankDetails, ...kycDetails} = parseKycDetails(request.data.kycDetails) ?? {};
  const profileUpdate = request.data.profileUpdate === true;
  const revision = randomUUID();
  if (profileUpdate && (!registration.businessRegistrationId || !bankDetails)) {
    throw new HttpsError("invalid-argument", "Business ID and full KYC details are required.");
  }
  const documents = validateKycDocuments(request.data.kycDocuments, Boolean(registration.gstin));
  const userRecord = await auth.getUser(uid);
  const mappingRef = db.collection("businessUsers").doc(uid);
  if (profileUpdate) {
    const mapping = (await mappingRef.get()).data();
    if (mapping?.businessRole !== "owner" ||
        mapping.businessId !== registration.businessRegistrationId) {
      throw new HttpsError("permission-denied", "Only the registered business owner can edit these details.");
    }
  }
  const legacyOwnership = await db
    .collection("businesses")
    .where("ownerUid", "==", uid)
    .limit(2)
    .get();
  if (legacyOwnership.size > 1) {
    throw new HttpsError(
      "failed-precondition",
      "More than one business is linked to this owner account. Contact support.",
    );
  }
  const proposedBusinessRef =
    legacyOwnership.size === 1
      ? legacyOwnership.docs[0].ref
      : db.collection("businesses").doc();

  const kyc = await saveKycDocuments(uid, documents);
  let savedLogo;
  try {
    savedLogo = await saveBusinessLogo(uid, logo);
  } catch (error) {
    await kyc.remove();
    throw error;
  }
  const result = await db.runTransaction(async (transaction) => {
    const [mappingSnapshot, reservation] = await Promise.all([
      transaction.get(mappingRef),
      transaction.get(db.collection("businessRegistrationIds").doc(uid)),
    ]);
    let businessRef = proposedBusinessRef;
    if (legacyOwnership.empty && reservation.exists) {
      businessRef = db.collection("businesses").doc(reservation.get("businessId"));
    }
    let existingMapping = mappingSnapshot.exists
      ? mappingSnapshot.data()
      : null;
    if (existingMapping) {
      if (
        (existingMapping.userId != null && existingMapping.userId !== uid) ||
        existingMapping.businessRole !== "owner" ||
        typeof existingMapping.businessId !== "string"
      ) {
        throw new HttpsError(
          "permission-denied",
          "This account is already linked to a business workspace.",
        );
      }
      businessRef = db.collection("businesses").doc(existingMapping.businessId);
    }
    const applicationRef = businessRef.collection("private").doc("application");
    const kycRef = db.collection("business kyc").doc(businessRef.id);
    const registrations = db.collection("business register");
    const registrationRef = registrations.doc(businessRef.id);
    const [businessSnapshot, applicationSnapshot, registrationSnapshot, legacyRegistration] = await Promise.all([
      transaction.get(businessRef),
      transaction.get(applicationRef),
      transaction.get(registrationRef),
      transaction.get(registrations.doc(uid)),
    ]);
    if (
      businessSnapshot.exists &&
      businessSnapshot.data().ownerUid != null &&
      businessSnapshot.data().ownerUid !== uid
    ) {
      throw new HttpsError(
        "permission-denied",
        "The existing business record is not owned by this account.",
      );
    }
    if (profileUpdate && (
      !existingMapping ||
      businessRef.id !== registration.businessRegistrationId ||
      businessSnapshot.get("ownerUid") !== uid ||
      businessReviewStatus(businessSnapshot.data() ?? {}) !== "approved"
    )) {
      throw new HttpsError("failed-precondition", "This approved business is no longer available for editing.");
    }
    const needsReverification = profileUpdate || Boolean(businessSnapshot.get("registrationRevision"));
    if (needsReverification && !bankDetails) {
      throw new HttpsError("invalid-argument", "Full KYC and bank details are required to resubmit this update.");
    }
    if (businessSnapshot.exists) {
      const existingBusiness = businessSnapshot.data();
      const reviewStatus = businessReviewStatus(existingBusiness);
      if (reviewStatus === "approved" && !profileUpdate) {
        throw new HttpsError(
          "already-exists",
          "This account already owns an approved business. Refresh business access instead.",
        );
      }
      if (reviewStatus === "suspended") {
        throw new HttpsError(
          "failed-precondition",
          "This business workspace is suspended. Contact Subberry support.",
        );
      }
    }
    if (!savedLogo && !businessSnapshot.get("imageUrl")) {
      throw new HttpsError(
        "invalid-argument",
        "Upload a business logo before submitting your registration.",
      );
    }

    transaction.set(
      businessRef,
      {
        name: registration.name,
        category: registration.category,
        ...(registration.about ? {about: registration.about} : {}),
        contactEmail: registration.contactEmail,
        phone: registration.phone,
        address: registration.address,
        ...(savedLogo ? {imageUrl: savedLogo.url, logoPath: savedLogo.path} : {}),
        ownerName: FieldValue.delete(),
        ownerEmail: FieldValue.delete(),
        registeredAddress: FieldValue.delete(),
        gstin: FieldValue.delete(),
        ownerUid: uid,
        published: false,
        status: "pending",
        approvalStatus: "pending",
        verificationStatus: "pending",
        isBusinessApplication: true,
        ...(needsReverification ? {registrationRevision: revision} : {}),
        rejectionReason: FieldValue.delete(),
        // The review queue orders by createdAt and excludes records without it.
        ...(businessSnapshot.get("createdAt") == null ? {
          createdAt: FieldValue.serverTimestamp(),
        } : {}),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(
      applicationRef,
      {
        businessId: businessRef.id,
        ownerUid: uid,
        ownerEmail: userRecord.email ?? "",
        ownerName: registration.ownerName,
        registeredAddress: registration.registeredAddress,
        gstin: registration.gstin,
        ...(registration.businessRegistrationId ? {
          businessRegistrationId: reservation.exists ? businessRef.id : registration.businessRegistrationId,
          pan: registration.pan,
        } : {}),
        kycDocuments: FieldValue.delete(),
        kycDetails: FieldValue.delete(),
        createdAt:
          applicationSnapshot.get("createdAt") ?? FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    const previousKycDetails = applicationSnapshot.get("kycDetails");
    const {bankDetails: previousBankDetails, ...previousKycProfile} =
      previousKycDetails ?? {};
    const kycRecord = {
      businessId: businessRef.id,
      kycDocuments: kyc.records,
      ...(needsReverification ? {pendingBankDetails: bankDetails} : {}),
      ...(bankDetails || previousKycDetails ? {
        kycDetails: {
          ...(bankDetails ? kycDetails : previousKycProfile),
          businessId: businessRef.id,
        },
      } : {}),
    };
    transaction.set(kycRef, kycRecord, {mergeFields: Object.keys(kycRecord)});
    transaction.set(
      db.collection(businessDetailsCollection).doc(businessRef.id),
      businessDetailsData(businessRef.id, registration),
    );
    if (!needsReverification && (bankDetails || previousBankDetails)) {
      transaction.set(db.collection("bankdetails").doc(businessRef.id), bankDetails ?? previousBankDetails);
    }
    transaction.set(
      mappingRef,
      {
        userId: uid,
        businessId: businessRef.id,
        businessRole: "owner",
        verificationStatus: "pending",
        createdAt: existingMapping?.createdAt ?? FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(registrationRef, {
      ...(!registrationSnapshot.exists ? {
        mobile: legacyRegistration.get("mobile") ?? registration.phone,
        email: userRecord.email ?? legacyRegistration.get("email") ?? "",
        username: userRecord.displayName?.trim() || legacyRegistration.get("username") || "",
      } : {}),
      businessName: registration.name,
      businessId: businessRef.id,
      userId: FieldValue.delete(),
      ...(registration.pan ? {pan: registration.pan} : {}),
    }, {merge: true});
    return {businessId: businessRef.id};
  }).catch(async (error) => {
    // A domain rejection aborts the transaction. Keep files on ambiguous
    // infrastructure errors in case Firestore already committed the links.
    if (error instanceof HttpsError) {
      await kyc.remove();
      await savedLogo?.remove();
    }
    throw error;
  });
  return workspaceResponse(
    "pending",
    result.businessId,
    {
      ...registration,
      verificationStatus: "pending",
      approvalStatus: "pending",
    },
    undefined,
    registration,
  );
}

async function reviewBusinessApplication(request) {
  const uid = requireBusinessReviewAdmin(request);
  const businessId = request.data?.businessId;
  const decision = request.data?.decision;
  const reason =
    typeof request.data?.reason === "string"
      ? request.data.reason.trim().slice(0, 1000)
      : "";
  const registrationRevision = request.data?.registrationRevision;
  if (
    typeof businessId !== "string" ||
    !businessId.trim() ||
    !["approved", "rejected", "suspended"].includes(decision)
  ) {
    throw new HttpsError("invalid-argument", "Choose a valid business review decision.");
  }
  if (decision === "rejected" && !reason) {
    throw new HttpsError(
      "invalid-argument",
      "Provide a reason when rejecting a business registration.",
    );
  }

  const businessRef = db.collection("businesses").doc(businessId);
  const businessSnapshot = await businessRef.get();
  if (!businessSnapshot.exists) {
    throw new HttpsError("not-found", "The business registration was not found.");
  }
  const business = businessSnapshot.data();
  const ownerUid = business.ownerUid;
  if (typeof ownerUid !== "string" || !ownerUid) {
    throw new HttpsError(
      "failed-precondition",
      "The business registration has no verified owner UID.",
    );
  }
  const ownerMappingRef = db.collection("businessUsers").doc(ownerUid);
  const approved = decision === "approved";
  await db.runTransaction(async (transaction) => {
    const [currentBusiness, ownerMapping] = await Promise.all([
      transaction.get(businessRef),
      transaction.get(ownerMappingRef),
    ]);
    if (
      !currentBusiness.exists ||
      currentBusiness.data().ownerUid !== ownerUid ||
      !ownerMapping.exists ||
      ownerMapping.data().businessId !== businessId ||
      ownerMapping.data().businessRole !== "owner" ||
      (ownerMapping.data().userId != null &&
        ownerMapping.data().userId !== ownerUid)
    ) {
      throw new HttpsError(
        "failed-precondition",
        "The business owner mapping could not be verified.",
      );
    }
    const currentRevision = currentBusiness.get("registrationRevision");
    if (decision !== "suspended" && currentRevision && (
      currentRevision !== registrationRevision ||
      businessReviewStatus(currentBusiness.data()) !== "pending"
    )) {
      throw new HttpsError("failed-precondition", "Reload the latest application before reviewing it.");
    }
    if (approved && currentRevision) {
      const kycRef = db.collection("business kyc").doc(businessId);
      const pendingBankDetails = (await transaction.get(kycRef)).get("pendingBankDetails");
      if (!pendingBankDetails) {
        throw new HttpsError("failed-precondition", "Updated bank details are required before approval.");
      }
      transaction.set(db.collection("bankdetails").doc(businessId), pendingBankDetails);
      transaction.update(kycRef, {pendingBankDetails: FieldValue.delete()});
    }
    transaction.update(businessRef, {
      status: approved ? "active" : decision,
      approvalStatus: decision,
      verificationStatus: decision,
      published: approved,
      rejectionReason: decision === "rejected" ? reason : FieldValue.delete(),
      reviewedByUid: uid,
      reviewedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.update(ownerMappingRef, {
      verificationStatus: decision,
      updatedAt: FieldValue.serverTimestamp(),
    });
    const auditRef = db.collection("adminAuditLogs").doc();
    transaction.create(auditRef, {
      action: `business_registration_${decision}`,
      businessId,
      ownerUid,
      actorUid: uid,
      reason,
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return {status: decision, businessId};
}

async function listBusinessApplications(request) {
  requireBusinessReviewAdmin(request);
  const applicationsSnapshot = await db
    .collection("businesses")
    .where("isBusinessApplication", "==", true)
    .where("status", "==", "pending")
    .orderBy("createdAt", "desc")
    .limit(50)
    .get();
  const applications = await Promise.all(
    applicationsSnapshot.docs.map(async (businessSnapshot) => {
      const applicationSnapshot = await businessSnapshot.ref
        .collection("private")
        .doc("application")
        .get();
      return businessApplicationData(
        businessSnapshot.id,
        businessSnapshot.data(),
        applicationSnapshot.exists ? applicationSnapshot.data() : {},
      );
    }),
  );
  return {applications};
}

module.exports = {
  businessDetails: onCall({region: "us-central1"}, saveBusinessDetailsDraft),
  saveBusinessDetailsDraft: onCall({region: "us-central1"}, saveBusinessDetailsDraft),
  resolveBusinessWorkspace: onCall(
    {region: "us-central1"},
    resolveBusinessWorkspace,
  ),
  viewBusinessKycDocument: onCall(
    {region: "us-central1"},
    viewBusinessKycDocument,
  ),
  registerBusinessApplication: onCall(
    {region: "us-central1", memory: "512MiB", concurrency: 2},
    registerBusinessApplication,
  ),
  reviewBusinessApplication: onCall(
    {region: "us-central1"},
    reviewBusinessApplication,
  ),
  listBusinessApplications: onCall(
    {region: "us-central1"},
    listBusinessApplications,
  ),
  hasBusinessReviewAdminClaims,
  businessApplicationData,
  businessReviewStatus,
  parseBusinessRegistration,
  parseBusinessLogo,
  parseKycDetails,
  savedOwnerKycDetails,
  savedOwnerKycDocuments,
  registrationDetailsWithFallback,
  publicBusinessData,
  workspaceResponse,
};
