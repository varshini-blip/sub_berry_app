const {getApps, initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore} = require("firebase-admin/firestore");
const {onDocumentWritten} = require("firebase-functions/v2/firestore");

if (!getApps().length) initializeApp();

exports.syncBusinessRegistrationProfile = onDocumentWritten(
  {document: "business register/{userId}", region: "asia-south1", retry: true},
  async ({data, params}) => {
    const after = data?.after;
    if (!after?.exists) return;
    const {userId} = params;
    const saved = after.data();
    if (saved.businessId && !saved.userId) return;
    if (saved.userId === userId && saved.email && saved.username) return;

    let user;
    try {
      user = await getAuth().getUser(userId);
    } catch (error) {
      if (error.code === "auth/user-not-found") return;
      throw error;
    }

    await getFirestore().runTransaction(async (transaction) => {
      const current = (await transaction.get(after.ref)).data();
      if (!current || (current.businessId && !current.userId)) return;
      const fields = {};
      if (current.userId !== userId) fields.userId = userId;
      if (!current.email && user.email) fields.email = user.email;
      const username = user.displayName?.trim();
      if (!current.username && username) fields.username = username;
      if (Object.keys(fields).length) transaction.update(after.ref, fields);
    });
  },
);
