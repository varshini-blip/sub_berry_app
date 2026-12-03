const APPROVED_REVIEW_STATUSES = new Set(["approved", "verified"]);

function isApprovedBusiness(data) {
  if (!data || data.published !== true) return false;
  const status = String(data.status ?? "").toLowerCase();
  if (status && !["active", "approved"].includes(status)) return false;
  for (const field of ["verificationStatus", "approvalStatus"]) {
    const value = data[field];
    if (
      value != null &&
      !APPROVED_REVIEW_STATUSES.has(String(value).toLowerCase())
    ) {
      return false;
    }
  }
  return true;
}

function hasVerifiedBusinessRole({
  uid,
  businessId,
  role,
  business,
  mapping,
}) {
  const verifiedOwner = role === "owner" && business.ownerUid === uid;
  const verifiedMembership =
    mapping?.businessId === businessId &&
    mapping?.businessRole === role &&
    (mapping.userId == null || mapping.userId === uid);
  return verifiedOwner || verifiedMembership;
}

module.exports = {
  hasVerifiedBusinessRole,
  isApprovedBusiness,
};
