const {getApps, initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {FieldValue, getFirestore} = require("firebase-admin/firestore");
const {HttpsError, onCall} = require("firebase-functions/v2/https");

if (getApps().length === 0) initializeApp();

const db = getFirestore();
const auth = getAuth();
const BUSINESS_ROLES = new Set(["owner", "admin", "manager", "staff"]);
const APPROVED_STATUSES = new Set(["approved", "verified"]);
const ADMIN_REVIEW_ROLES = new Set([
  "Super Admin",
  "Business Verification Admin",
]);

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

function parseBusinessRegistration(data) {
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    throw new HttpsError("invalid-argument", "Business details are required.");
  }
  const businessName = registrationField(data, "businessName", 120);
  const category = registrationField(data, "category", 80);
  const description = registrationField(data, "description", 1200);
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
    ownerName: application.ownerName ?? "",
    registeredAddress: application.registeredAddress ?? "",
    gstin: application.gstin ?? "",
    verificationStatus: data.verificationStatus ?? data.approvalStatus ?? "pending",
    rejectionReason: data.rejectionReason ?? "",
  };
}

function workspaceResponse(
  status,
  businessId,
  business,
  message,
  application,
) {
  return {
    status,
    ...(businessId ? {businessId} : {}),
    ...(business
      ? {business: publicBusinessData(business, application)}
      : {}),
    ...(message ? {message} : {}),
  };
}

function businessApplicationData(businessId, business, application = {}) {
  const createdAt = business.createdAt?.toDate?.();
  return {
    businessId,
    name: business.name ?? "",
    category: business.category ?? "",
    about: business.about ?? "",
    contactEmail: application.ownerEmail ?? business.contactEmail ?? "",
    phone: business.phone ?? "",
    address: business.address ?? "",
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
    return {
      status: "authorization_repair_required",
      businessId: claimedBusinessId,
      message:
        "The existing workspace claim has no matching trusted owner record. An administrator must link the account to its business.",
    };
  }
  return {status: "registration_required"};
}

async function resolveBusinessWorkspace(request) {
  const uid = requireUid(request);
  const userRecord = await auth.getUser(uid);
  const owner = await findOwnerBusiness(uid, userRecord);
  if (owner.status === "registration_required") {
    return workspaceResponse("registration_required");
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
  return workspaceResponse(
    "approved",
    owner.businessId,
    business,
    undefined,
    application,
  );
}

async function registerBusinessApplication(request) {
  const uid = requireUid(request);
  const registration = parseBusinessRegistration(request.data);
  const userRecord = await auth.getUser(uid);
  const mappingRef = db.collection("businessUsers").doc(uid);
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

  const result = await db.runTransaction(async (transaction) => {
    const mappingSnapshot = await transaction.get(mappingRef);
    let businessRef = proposedBusinessRef;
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
    const [businessSnapshot, applicationSnapshot] = await Promise.all([
      transaction.get(businessRef),
      transaction.get(applicationRef),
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
    if (businessSnapshot.exists) {
      const existingBusiness = businessSnapshot.data();
      const reviewStatus = businessReviewStatus(existingBusiness);
      if (reviewStatus === "approved") {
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

    transaction.set(
      businessRef,
      {
        name: registration.name,
        category: registration.category,
        about: registration.about,
        contactEmail: registration.contactEmail,
        phone: registration.phone,
        address: registration.address,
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
        rejectionReason: FieldValue.delete(),
        ...(businessSnapshot.exists
          ? {updatedAt: FieldValue.serverTimestamp()}
          : {
              createdAt: FieldValue.serverTimestamp(),
              updatedAt: FieldValue.serverTimestamp(),
            }),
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
        createdAt:
          applicationSnapshot.get("createdAt") ?? FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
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
    return {businessId: businessRef.id};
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
  resolveBusinessWorkspace: onCall(
    {region: "us-central1"},
    resolveBusinessWorkspace,
  ),
  registerBusinessApplication: onCall(
    {region: "us-central1"},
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
  publicBusinessData,
};
