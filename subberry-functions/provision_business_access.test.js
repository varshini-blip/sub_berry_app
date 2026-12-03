const assert = require("node:assert/strict");
const test = require("node:test");

const {
  hasVerifiedBusinessRole,
  isApprovedBusiness,
  parseArguments,
} = require("./scripts/provision_business_access");

test("business access provisioning defaults to a read-only check", () => {
  const options = parseArguments([
    "--uid",
    "firebase-user",
    "--business-id",
    "test-business",
    "--role",
    "staff",
  ]);

  assert.equal(options.project, "subberry-app");
  assert.equal(options.apply, false);
});

test("business access provisioning requires a supported role", () => {
  assert.throws(
    () =>
      parseArguments([
        "--uid",
        "firebase-user",
        "--business-id",
        "test-business",
        "--role",
        "owner-ish",
      ]),
    /--role must be one of/,
  );
});

test("business access provisioning rejects Firestore paths as IDs", () => {
  assert.throws(
    () =>
      parseArguments([
        "--uid",
        "firebase-user",
        "--business-id",
        "business/nested",
        "--role",
        "staff",
      ]),
    /single Firestore document ID/,
  );
});

test("business access requires an approved published business", () => {
  assert.equal(isApprovedBusiness({published: true}), true);
  assert.equal(
    isApprovedBusiness({
      published: true,
      status: "active",
      approvalStatus: "approved",
      verificationStatus: "rejected",
    }),
    false,
  );
  assert.equal(
    isApprovedBusiness({published: false, verificationStatus: "approved"}),
    false,
  );
});

test("business role provisioning requires a trusted owner or membership mapping", () => {
  assert.equal(
    hasVerifiedBusinessRole({
      uid: "owner-uid",
      businessId: "business-1",
      role: "owner",
      business: {ownerUid: "owner-uid"},
    }),
    true,
  );
  assert.equal(
    hasVerifiedBusinessRole({
      uid: "staff-uid",
      businessId: "business-1",
      role: "staff",
      business: {ownerUid: "owner-uid"},
      mapping: {
        userId: "staff-uid",
        businessId: "business-1",
        businessRole: "staff",
      },
    }),
    true,
  );
  assert.equal(
    hasVerifiedBusinessRole({
      uid: "manager-uid",
      businessId: "business-1",
      role: "manager",
      business: {ownerUid: "owner-uid"},
      mapping: {
        userId: "manager-uid",
        businessId: "business-1",
        businessRole: "manager",
      },
    }),
    true,
  );
  assert.equal(
    hasVerifiedBusinessRole({
      uid: "unrelated-uid",
      businessId: "business-1",
      role: "owner",
      business: {ownerUid: "owner-uid"},
    }),
    false,
  );
  assert.equal(
    hasVerifiedBusinessRole({
      uid: "staff-uid",
      businessId: "business-1",
      role: "staff",
      business: {ownerUid: "owner-uid"},
      mapping: {
        userId: "another-uid",
        businessId: "business-1",
        businessRole: "staff",
      },
    }),
    false,
  );
});
