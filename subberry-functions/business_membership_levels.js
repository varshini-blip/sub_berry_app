const {getApps, initializeApp} = require("firebase-admin/app");
const {FieldValue, getFirestore} = require("firebase-admin/firestore");
const {onDocumentWritten} = require("firebase-functions/v2/firestore");

if (!getApps().length) initializeApp();
const db = getFirestore();
const paidStatuses = new Set(["captured", "completed", "paid", "success", "successful", "succeeded"]);
const refundStatuses = new Set(["complete", "completed", "refunded", "success", "successful", "succeeded"]);

function verifiedPurchase(data) {
  if (!data || data.paymentVerificationStatus !== "verified" ||
      !paidStatuses.has(data.status) ||
      ![data.customerId, data.businessId].every((id) =>
        typeof id === "string" && id.length > 0 && !id.includes("/"))) return false;
  const amount = data.finalAmountPaise ?? data.amountPaise ??
    data.finalAmountInr ?? data.amountInr ?? data.amount;
  return Number.isFinite(amount) && amount > 0 &&
    !(data.amountRefundedPaise > 0 || data.refundedAmountPaise > 0 ||
      data.amount_refunded > 0) &&
    !(Array.isArray(data.refunds) && data.refunds.some((refund) =>
      refundStatuses.has(String(refund?.status).toLowerCase())));
}

function membershipForPurchases(purchases, levels) {
  return levels.find((level) => purchases >= level.minimumPurchases &&
    (level.maximumPurchases == null || purchases <= level.maximumPurchases)) ?? null;
}

async function syncCustomerLevel(businessId, customerId) {
  const member = db.collection("businesses").doc(businessId)
    .collection("loyaltyMembers").doc(customerId);
  const config = db.collection("membershipLevels").doc("standard");
  const purchases = db.collection("transactions")
    .where("businessId", "==", businessId).where("customerId", "==", customerId);
  await db.runTransaction(async (transaction) => {
    const [definitions, records, existing, profile] = await Promise.all([
      transaction.get(config), transaction.get(purchases), transaction.get(member),
      transaction.get(db.collection("customers").doc(customerId)),
    ]);
    const levels = definitions.get("levels");
    if (!Array.isArray(levels) || levels.length === 0) {
      throw new Error("Standard membership levels are not configured.");
    }
    const payments = new Set();
    for (const record of records.docs) {
      const data = record.data();
      if (verifiedPurchase(data)) {
        payments.add(data.razorpayPaymentId || data.paymentId || record.id);
      }
    }
    const count = payments.size;
    if (count === 0 && !existing.exists) return;
    const tier = membershipForPurchases(count, levels);
    const currentTier = tier?.name ?? null;
    const discountPercent = tier?.discountPercent ?? 0;
    const previousHighest = existing.get("highestTier");
    const previousLevel = levels.find((level) => level.name === previousHighest);
    const highestTier = tier && (!previousLevel ||
      previousLevel.minimumPurchases < tier.minimumPurchases)
      ? tier.name : previousHighest;
    const displayName = profile.get("displayName");
    if (existing.get("verifiedPurchaseCount") === count &&
        existing.get("currentTier") === currentTier &&
        existing.get("tier") === currentTier &&
        previousHighest === highestTier &&
        existing.get("discountPercent") === discountPercent &&
        (!displayName || existing.get("displayName") === displayName)) return;
    transaction.set(member, {
      businessId, customerId, currentTier, tier: currentTier,
      discountPercent, verifiedPurchaseCount: count,
      ...(highestTier ? {highestTier} : {}),
      ...(typeof displayName === "string" && displayName.trim() ? {displayName} : {}),
      updatedAt: FieldValue.serverTimestamp(),
    }, {merge: true});
  });
}

exports.syncBusinessMembershipLevel = onDocumentWritten(
  {document: "transactions/{transactionId}", region: "asia-south1", retry: true},
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    const affected = new Map();
    for (const data of [before, after]) {
      if (verifiedPurchase(data)) affected.set(JSON.stringify([data.businessId, data.customerId]), data);
    }
    await Promise.all([...affected.values()].map((data) =>
      syncCustomerLevel(data.businessId, data.customerId)));
  },
);

exports.verifiedPurchase = verifiedPurchase;
exports.membershipForPurchases = membershipForPurchases;
exports.syncCustomerLevel = syncCustomerLevel;
