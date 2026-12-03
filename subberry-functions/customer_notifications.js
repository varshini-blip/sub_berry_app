const crypto = require("node:crypto");
const {getApps, initializeApp} = require("firebase-admin/app");
const {getMessaging} = require("firebase-admin/messaging");
const {FieldValue, getFirestore, Timestamp} = require("firebase-admin/firestore");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const logger = require("firebase-functions/logger");

if (getApps().length === 0) initializeApp();

const db = getFirestore();
const DAY_MS = 24 * 60 * 60 * 1000;

async function sendCustomerNotification({
  uid,
  notificationId,
  title,
  body,
  type,
  data = {},
}) {
  const notificationRef = db
    .collection("customers")
    .doc(uid)
    .collection("notifications")
    .doc(notificationId);
  const created = await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(notificationRef);
    if (snapshot.exists) return false;
    transaction.create(notificationRef, {
      title,
      body,
      type,
      data,
      read: false,
      createdAt: FieldValue.serverTimestamp(),
      pushStatus: "pending",
    });
    return true;
  });
  if (!created) return {created: false};

  const devices = await db
    .collection("customers")
    .doc(uid)
    .collection("devices")
    .get();
  const tokens = devices.docs
    .map((device) => device.data().registrationId)
    .filter((token) => typeof token === "string" && token.length > 0);
  if (tokens.length === 0) {
    await notificationRef.update({
      pushStatus: "no_registered_devices",
      pushAttemptedAt: FieldValue.serverTimestamp(),
    });
    return {created: true, sent: 0};
  }

  try {
    const result = await getMessaging().sendEachForMulticast({
      tokens,
      notification: {title, body},
      data: Object.fromEntries(
        Object.entries(data).map(([key, value]) => [key, String(value)]),
      ),
    });
    const invalidTokens = [];
    result.responses.forEach((response, index) => {
      const code = response.error?.code;
      if (
        code === "messaging/invalid-registration-token" ||
        code === "messaging/registration-token-not-registered"
      ) {
        invalidTokens.push(devices.docs.find(
          (device) => device.data().registrationId === tokens[index],
        )?.ref);
      }
    });
    const batch = db.batch();
    invalidTokens.filter(Boolean).forEach((ref) => batch.delete(ref));
    if (invalidTokens.some(Boolean)) await batch.commit();
    await notificationRef.update({
      pushStatus: result.failureCount === 0 ? "sent" : "partially_sent",
      pushSentCount: result.successCount,
      pushFailureCount: result.failureCount,
      pushAttemptedAt: FieldValue.serverTimestamp(),
    });
    return {created: true, sent: result.successCount};
  } catch (error) {
    logger.error("Could not send customer notification.", {
      uid,
      notificationId,
      error: error.message,
    });
    await notificationRef.update({
      pushStatus: "failed",
      pushError: error.message,
      pushAttemptedAt: FieldValue.serverTimestamp(),
    });
    return {created: true, sent: 0};
  }
}

function subscriptionExpiryDate(data) {
  const value = data.expiresAt;
  if (value && typeof value.toDate === "function") return value.toDate();
  return value instanceof Date ? value : null;
}

function expiryNotificationId(subscriptionId, expiresAt, days) {
  return crypto
    .createHash("sha256")
    .update(`${subscriptionId}|${expiresAt.getTime()}|${days}`)
    .digest("hex");
}

function expiryNotice(days, name) {
  if (days === 0) {
    return {
      title: `${name} expires today`,
      body: `Your ${name} expires today. Renew to continue enjoying your benefits.`,
    };
  }
  return {
    title: `${name} expires in ${days} days`,
    body: `Your ${name} expires in ${days} days. Renew now to continue enjoying your benefits.`,
  };
}

async function sendExpiryNotices() {
  const now = new Date();
  for (const days of [7, 3, 1, 0]) {
    const lower = new Date(now.getTime() + (days - 0.5) * DAY_MS);
    const upper = new Date(now.getTime() + (days + 0.5) * DAY_MS);
    const snapshot = await db
      .collection("subscriptions")
      .where("expiresAt", ">=", Timestamp.fromDate(lower))
      .where("expiresAt", "<", Timestamp.fromDate(upper))
      .get();
    for (const document of snapshot.docs) {
      const data = document.data();
      const expiry = subscriptionExpiryDate(data);
      const activePeriod =
        ["active", "past_due"].includes(data.subscriptionStatus) ||
        (data.subscriptionStatus === "cancelled" &&
          data.cancelAtCycleEnd === true);
      if (
        !expiry ||
        !activePeriod ||
        typeof data.customerId !== "string"
      ) {
        continue;
      }
      const businessPlan = typeof data.businessId === "string";
      const planName = businessPlan
        ? data.planName || `${data.billingPeriod || "Business"} Membership`
        : "Basic Membership";
      const message = expiryNotice(days, planName);
      await sendCustomerNotification({
        uid: data.customerId,
        notificationId: expiryNotificationId(document.id, expiry, days),
        title: message.title,
        body: message.body,
        type: days === 0 ? "membership_expiry_today" : "membership_expiry_reminder",
        data: {subscriptionId: document.id, businessId: data.businessId ?? ""},
      });
    }
  }
}

async function expireSubscriptions({businessOnly}) {
  const expired = await db
    .collection("subscriptions")
    .where("subscriptionStatus", "in", ["active", "past_due", "cancelled"])
    .where("expiresAt", "<=", Timestamp.now())
    .get();
  let writeCount = 0;
  for (const document of expired.docs) {
    const data = document.data();
    const isBusiness = typeof data.businessId === "string";
    const activePeriod =
      ["active", "past_due"].includes(data.subscriptionStatus) ||
      (data.subscriptionStatus === "cancelled" &&
        data.cancelAtCycleEnd === true);
    if (
      isBusiness !== businessOnly ||
      !activePeriod ||
      typeof data.customerId !== "string"
    ) {
      continue;
    }
    const changed = await db.runTransaction(async (transaction) => {
      const currentSnapshot = await transaction.get(document.ref);
      if (!currentSnapshot.exists) return false;
      const current = currentSnapshot.data();
      const expiry = subscriptionExpiryDate(current);
      const currentActivePeriod =
        ["active", "past_due"].includes(current.subscriptionStatus) ||
        (current.subscriptionStatus === "cancelled" &&
          current.cancelAtCycleEnd === true);
      if (
        !currentActivePeriod ||
        !expiry ||
        expiry.getTime() > Date.now()
      ) {
        return false;
      }
      transaction.update(document.ref, {
        subscriptionStatus: "expired",
        membershipStatus: "Expired",
        expiredAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      if (isBusiness && typeof current.businessId === "string") {
        transaction.set(
          db.collection("businesses")
            .doc(current.businessId)
            .collection("subscriptions")
            .doc(current.customerId),
          {
            subscriptionStatus: "expired",
            membershipStatus: "Expired",
            expiredAt: FieldValue.serverTimestamp(),
            updatedAt: FieldValue.serverTimestamp(),
          },
          {merge: true},
        );
        transaction.set(
          db.collection("customers")
            .doc(current.customerId)
            .collection("businessMemberships")
            .doc(current.businessId),
          {
            subscriptionStatus: "expired",
            updatedAt: FieldValue.serverTimestamp(),
          },
          {merge: true},
        );
      } else {
        transaction.set(
          db.collection("customers").doc(current.customerId),
          {
            basicMembershipStatus: "expired",
            membershipStatus: "Expired",
            activeBasicMembershipId: null,
            updatedAt: FieldValue.serverTimestamp(),
          },
          {merge: true},
        );
      }
      return true;
    });
    if (!changed) continue;
    writeCount++;
    await sendCustomerNotification({
      uid: data.customerId,
      notificationId: `expired_${document.id}_${subscriptionExpiryDate(data).getTime()}`,
      title: "Your membership has expired",
      body: `Your ${isBusiness ? data.planName || "business membership" : "Subberry Basic Membership"} has expired. Renew to continue enjoying your benefits.`,
      type: "membership_expired",
      data: {
        subscriptionId: document.id,
        businessId: data.businessId ?? "",
      },
    });
  }
  return writeCount;
}

exports.sendExpiryNotifications = onSchedule(
  {
    schedule: "0 9 * * *",
    timeZone: "Asia/Kolkata",
    region: "us-central1",
    retryCount: 3,
  },
  sendExpiryNotices,
);

exports.updateMembershipStatus = onSchedule(
  {
    schedule: "*/15 * * * *",
    timeZone: "Asia/Kolkata",
    region: "us-central1",
    retryCount: 3,
  },
  () => expireSubscriptions({businessOnly: false}),
);

exports.updateSubscriptionStatus = onSchedule(
  {
    schedule: "*/15 * * * *",
    timeZone: "Asia/Kolkata",
    region: "us-central1",
    retryCount: 3,
  },
  () => expireSubscriptions({businessOnly: true}),
);

exports.sendCustomerNotification = sendCustomerNotification;
