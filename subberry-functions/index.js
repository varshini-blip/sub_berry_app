/**
 * Import function triggers from their respective submodules:
 *
 * const {onCall} = require("firebase-functions/v2/https");
 * const {onDocumentWritten} = require("firebase-functions/v2/firestore");
 *
 * See a full list of supported triggers at https://firebase.google.com/docs/functions
 */

const {setGlobalOptions} = require("firebase-functions");
const {onRequest} = require("firebase-functions/https");
const logger = require("firebase-functions/logger");

// For cost control, you can set the maximum number of containers that can be
// running at the same time. This helps mitigate the impact of unexpected
// traffic spikes by instead downgrading performance. This limit is a
// per-function limit. You can override the limit for each function using the
// `maxInstances` option in the function's options, e.g.
// `onRequest({ maxInstances: 5 }, (req, res) => { ... })`.
// NOTE: setGlobalOptions does not apply to functions using the v1 API. V1
// functions should each use functions.runWith({ maxInstances: 10 }) instead.
// In the v1 API, each function can only serve one request per container, so
// this will be the maximum concurrent request count.
setGlobalOptions({ maxInstances: 10 });

Object.assign(exports, require("./basic_subscriptions"));
Object.assign(exports, require("./recurring_subscriptions"));
exports.syncBusinessMembershipLevel =
  require("./business_membership_levels").syncBusinessMembershipLevel;
const businessOnboarding = require("./business_onboarding");
exports.businessDetails = businessOnboarding.businessDetails;
exports.saveBusinessDetailsDraft = businessOnboarding.saveBusinessDetailsDraft;
exports.resolveBusinessWorkspace =
  businessOnboarding.resolveBusinessWorkspace;
exports.viewBusinessKycDocument = businessOnboarding.viewBusinessKycDocument;
exports.registerBusinessApplication =
  businessOnboarding.registerBusinessApplication;
exports.reviewBusinessApplication =
  businessOnboarding.reviewBusinessApplication;
exports.listBusinessApplications = businessOnboarding.listBusinessApplications;
exports.syncBusinessRegistrationProfile =
  require("./business_registration_profile").syncBusinessRegistrationProfile;
const customerNotifications = require("./customer_notifications");
exports.sendExpiryNotifications = customerNotifications.sendExpiryNotifications;
exports.updateMembershipStatus = customerNotifications.updateMembershipStatus;
exports.updateSubscriptionStatus = customerNotifications.updateSubscriptionStatus;

// Create and deploy your first functions
// https://firebase.google.com/docs/functions/get-started

// exports.helloWorld = onRequest((request, response) => {
//   logger.info("Hello logs!", {structuredData: true});
//   response.send("Hello from Firebase!");
// });
