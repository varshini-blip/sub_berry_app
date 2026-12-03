const {HttpsError} = require("firebase-functions/v2/https");
const {getAuthenticatedCustomerUid} = require("./basic_subscription_helpers");

function requireCustomer(request) {
  const uid = getAuthenticatedCustomerUid(request);
  if (!uid) throw new HttpsError("unauthenticated", "Sign in to continue.");
  return uid;
}

module.exports = {requireCustomer};
