const assert = require("node:assert/strict");
const test = require("node:test");
const {HttpsError} = require("firebase-functions/v2/https");

const {requireCustomer} = require("./basic_subscription_access");

test("personal membership accepts authenticated customer and business UIDs", () => {
  for (const [uid, data] of [
    ["customer-uid", {loginMode: "customer"}],
    ["owner-uid", {loginMode: "business"}],
    ["manager-uid", {businessRole: "manager"}],
    ["staff-uid", {businessRole: "staff"}],
  ]) {
    assert.equal(requireCustomer({auth: {uid}, data}), uid);
  }
});

test("personal membership rejects unauthenticated and malformed identities", () => {
  for (const request of [{}, {auth: {}}, {auth: {uid: " "}}]) {
    assert.throws(
      () => requireCustomer(request),
      (error) =>
        error instanceof HttpsError && error.code === "unauthenticated",
    );
  }
});
