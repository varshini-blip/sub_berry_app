const crypto = require("node:crypto");
const {getApps, initializeApp} = require("firebase-admin/app");
const {FieldValue, getFirestore, Timestamp} = require("firebase-admin/firestore");
const {HttpsError, onCall, onRequest} = require("firebase-functions/v2/https");
const logger = require("firebase-functions/logger");
const {
  RAZORPAY_KEY_ID,
  RAZORPAY_KEY_SECRET,
  RAZORPAY_WEBHOOK_SECRET,
  isRazorpayKeyId,
  razorpayRequest,
} = require("./razorpay_client");
const {
  assertQrPaymentAssociation,
  createBasicSubscriptionWebhookHandler,
} = require("./basic_subscription_webhook");
const {requireCustomer} = require("./basic_subscription_access");
const {reconcileCustomerBasicOrder} = require("./recurring_subscriptions");

const {
  BASIC_AMOUNT_PAISE,
  basicMembershipStatusAfterFailedPayment,
  classifyBasicOrderReconciliation,
  calculateBasicMembershipPeriod,
  classifyCapturedPayment,
  createBasicOrderReceipt,
  isExpectedBasicCheckoutPayment,
  isOwnedBasicOrderAttempt,
  isCapturedBasicMembershipQrPayment,
  isExpectedBasicOrder,
  isExpectedBasicMembershipQr,
  isActiveSubscription,
  validateDiscount,
  verifyCheckoutSignature,
  verifyWebhookSignature,
} = require("./basic_subscription_helpers");
const {
  isActiveMerchantSubscription,
  merchantSubscriptionDocumentId,
} = require("./recurring_subscription_helpers");

if (getApps().length === 0) initializeApp();

const db = getFirestore();
const BASIC_PLAN_ID = "basic";
const CLAIM_LIFETIME_MS = 15 * 60 * 1000;
const BASIC_QR_LIFETIME_SECONDS = 30 * 60;

function subscriptionRef(uid) {
  return db.collection("subscriptions").doc(uid);
}

function customerRedemptionId(businessId, discountId) {
  return crypto
    .createHash("sha256")
    .update(`${businessId}|${discountId}`)
    .digest("hex");
}

function timestampDate(value) {
  if (value && typeof value.toDate === "function") return value.toDate();
  if (value instanceof Date) return value;
  return value == null ? null : new Date(value);
}

async function ensureCapturedPayment(paymentId, orderId) {
  let payment = await razorpayRequest(
    `/payments/${encodeURIComponent(paymentId)}`,
  );
  if (!isExpectedBasicCheckoutPayment(payment, orderId)) {
    throw new HttpsError(
      "failed-precondition",
      "Razorpay payment details do not match this ₹100 order.",
    );
  }
  if (payment.status === "authorized") {
    try {
      await razorpayRequest(
        `/payments/${encodeURIComponent(paymentId)}/capture`,
        "POST",
        {amount: BASIC_AMOUNT_PAISE, currency: "INR"},
      );
    } catch (error) {
      const current = await razorpayRequest(
        `/payments/${encodeURIComponent(paymentId)}`,
      );
      if (current.status !== "captured") throw error;
      payment = current;
    }
    if (payment.status !== "captured") {
      payment = await razorpayRequest(
        `/payments/${encodeURIComponent(paymentId)}`,
      );
    }
  }
  return payment;
}

async function saveFailedOrder(uid, attemptId, message, orderId) {
  const rootRef = subscriptionRef(uid);
  const attemptRef = rootRef.collection("paymentAttempts").doc(attemptId);
  const customerRef = db.collection("customers").doc(uid);
  await db.runTransaction(async (transaction) => {
    const [rootSnapshot, attemptSnapshot] = await Promise.all([
      transaction.get(rootRef),
      transaction.get(attemptRef),
    ]);
    if (!rootSnapshot.exists || !attemptSnapshot.exists) return;
    const root = rootSnapshot.data();
    if (root.pendingAttemptId !== attemptId) return;
    const active = isActiveSubscription(root);
    const inactiveStatus = active
      ? "active"
      : root.everActivated === true
        ? "expired"
        : "not_subscribed";
    transaction.set(
      rootRef,
      {
        subscriptionStatus: inactiveStatus,
        paymentStatus: active ? "captured" : orderId ? "pending" : "failed",
        pendingPaymentStatus: orderId ? "pending" : "failed",
        pendingRazorpayOrderId: orderId ?? null,
        pendingAttemptId: orderId ? attemptId : null,
        lastPaymentError: message,
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(
      attemptRef,
      {
        paymentStatus: orderId ? "pending" : "failed",
        ...(orderId ? {razorpayOrderId: orderId} : {}),
        failureReason: message,
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    if (!active) {
      transaction.set(
        customerRef,
        {
          basicMembershipStatus: inactiveStatus,
          activeBasicMembershipId: active ? uid : null,
          updatedAt: FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
    }
  });
}

async function markOrderPendingForRetry(uid, orderId, attemptId) {
  const rootRef = subscriptionRef(uid);
  const attemptRef = rootRef.collection("paymentAttempts").doc(attemptId);
  const customerRef = db.collection("customers").doc(uid);
  await db.runTransaction(async (transaction) => {
    const [rootSnapshot, attemptSnapshot] = await Promise.all([
      transaction.get(rootRef),
      transaction.get(attemptRef),
    ]);
    if (
      !rootSnapshot.exists ||
      !attemptSnapshot.exists ||
      rootSnapshot.data().pendingAttemptId !== attemptId ||
      rootSnapshot.data().pendingRazorpayOrderId !== orderId ||
      attemptSnapshot.data().razorpayOrderId !== orderId
    ) {
      throw new HttpsError(
        "aborted",
        "The payment attempt changed while it was being checked. Try again.",
      );
    }

    const active = isActiveSubscription(rootSnapshot.data());
    transaction.set(
      rootRef,
      {
        subscriptionStatus: active ? "active" : "payment_pending",
        paymentStatus: active ? "captured" : "pending",
        pendingPaymentStatus: "pending",
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(
      attemptRef,
      {
        paymentStatus: "pending",
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(
      customerRef,
      {
        basicMembershipStatus: active ? "active" : "payment_pending",
        activeBasicMembershipId: active ? uid : null,
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
  });
}

async function createOrder(uid, {renew = false} = {}) {
  const rootRef = subscriptionRef(uid);
  const existingSnapshot = await rootRef.get();
  const existing = existingSnapshot.exists ? existingSnapshot.data() : {};
  if (existingSnapshot.exists && isActiveSubscription(existing) && !renew) {
    return {active: true};
  }
  if (!isRazorpayKeyId(RAZORPAY_KEY_ID.value())) {
    throw new HttpsError(
      "failed-precondition",
      "A valid Razorpay key ID is required.",
    );
  }
  const customerRef = db.collection("customers").doc(uid);
  const attemptId = crypto.randomUUID();
  const attemptRef = rootRef.collection("paymentAttempts").doc(attemptId);
  const start = await db.runTransaction(async (transaction) => {
    const rootSnapshot = await transaction.get(rootRef);
    const existing = rootSnapshot.exists ? rootSnapshot.data() : {};

    if (
      rootSnapshot.exists &&
      ((existing.planId && existing.planId !== BASIC_PLAN_ID) ||
        existing.businessId)
    ) {
      return {type: "conflict"};
    }

    if (isActiveSubscription(existing) && !renew) {
      return {type: "active"};
    }

    if (existing.pendingRazorpayQrCodeId) {
      return {type: "qr_pending"};
    }

    if (existing.pendingPaymentStatus === "qr_creating") {
      const createdAt = timestampDate(existing.pendingCreatedAt);
      if (createdAt && Date.now() - createdAt.getTime() < 10 * 60 * 1000) {
        return {type: "creating"};
      }
      return {type: "qr_stale", attemptId: existing.pendingAttemptId};
    }

    if (existing.pendingRazorpayOrderId && existing.pendingAttemptId) {
      return {
        type: "reuse",
        orderId: existing.pendingRazorpayOrderId,
        attemptId: existing.pendingAttemptId,
      };
    }

    if (existing.pendingPaymentStatus === "creating") {
      const createdAt = timestampDate(existing.pendingCreatedAt);
      if (createdAt && Date.now() - createdAt.getTime() < 10 * 60 * 1000) {
        return {type: "creating"};
      }
    }

    transaction.set(
      rootRef,
      {
        customerId: uid,
        planId: BASIC_PLAN_ID,
        amount: 100,
        amountPaise: BASIC_AMOUNT_PAISE,
        currency: "INR",
        ...(isActiveSubscription(existing)
          ? {
              subscriptionStatus: "active",
              paymentStatus: "captured",
              activeSubscriptionId: uid,
            }
          : {
              subscriptionStatus:
                existing.everActivated === true ? "expired" : "payment_pending",
              paymentStatus: "pending",
              activeSubscriptionId: null,
            }),
        pendingAttemptId: attemptId,
        pendingCreatedAt: FieldValue.serverTimestamp(),
        pendingRazorpayOrderId: null,
        pendingPaymentStatus: "creating",
        ...(rootSnapshot.exists
          ? {}
          : {createdAt: FieldValue.serverTimestamp()}),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(attemptRef, {
      customerId: uid,
      paymentStatus: "creating",
      paymentVerificationStatus: "pending",
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(
      customerRef,
      {
        basicMembershipStatus: isActiveSubscription(existing)
          ? "active"
          : existing.everActivated === true
            ? "expired"
            : "payment_pending",
        activeBasicMembershipId: isActiveSubscription(existing) ? uid : null,
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    return {type: "create", attemptId};
  });

  if (start.type === "active") {
    return {active: true};
  }
  if (start.type === "conflict") {
    throw new HttpsError(
      "already-exists",
      "A different subscription already uses this record.",
    );
  }
  if (start.type === "qr_pending") {
    throw new HttpsError(
      "failed-precondition",
      "A Basic Membership QR payment is already pending. Refresh or finish that payment first.",
    );
  }
  if (start.type === "qr_stale") {
    if (typeof start.attemptId === "string") {
      await saveFailedQr(uid, start.attemptId, "QR creation timed out.");
    }
    return createOrder(uid, {renew});
  }
  if (start.type === "creating") {
    throw new HttpsError(
      "unavailable",
      "A payment order is still being prepared. Try again shortly.",
    );
  }

  if (start.type === "reuse") {
    try {
      const order = await razorpayRequest(
        `/orders/${encodeURIComponent(start.orderId)}`,
      );
      const orderPayments = await razorpayRequest(
        `/orders/${encodeURIComponent(start.orderId)}/payments`,
      );
      const reconciliation = classifyBasicOrderReconciliation(
        order,
        orderPayments.items ?? [],
        uid,
        start.orderId,
      );
      if (reconciliation.status === "invalid_order") {
        throw new HttpsError(
          "permission-denied",
          "This Razorpay order could not be verified for this account.",
        );
      }
      if (reconciliation.status === "invalid_payment") {
        throw new HttpsError(
          "failed-precondition",
          "Razorpay returned payment details that do not match this order.",
        );
      }
      if (reconciliation.status === "captured") {
        let result;
        for (const payment of reconciliation.payments) {
          const capturedPayment = await ensureCapturedPayment(
            payment.id,
            start.orderId,
          );
          result = await processCapturedPayment({
            uid,
            orderId: start.orderId,
            payment: capturedPayment,
          });
        }
        return result;
      }
      if (reconciliation.status === "authorized") {
        const capturedPayment = await ensureCapturedPayment(
          reconciliation.payment.id,
          start.orderId,
        );
        return processCapturedPayment({
          uid,
          orderId: start.orderId,
          payment: capturedPayment,
        });
      }
      if (reconciliation.status !== "retryable") {
        throw new HttpsError(
          "unavailable",
          "A payment for this order is still being processed. Refresh membership status shortly.",
        );
      }
      await markOrderPendingForRetry(uid, start.orderId, start.attemptId);
    } catch (error) {
      if (error instanceof HttpsError) throw error;
      logger.error("Could not check existing Razorpay order.", {
        uid,
        error: error.message,
      });
      throw new HttpsError(
        "unavailable",
        "Could not check the existing payment order. Try again shortly.",
      );
    }
    return {
      active: false,
      amount: BASIC_AMOUNT_PAISE,
      currency: "INR",
      keyId: RAZORPAY_KEY_ID.value(),
      orderId: start.orderId,
      subscriptionId: uid,
      attemptId: start.attemptId,
    };
  }

  let createdOrderId;
  try {
    const order = await razorpayRequest("/orders", "POST", {
      amount: BASIC_AMOUNT_PAISE,
      currency: "INR",
      receipt: createBasicOrderReceipt(uid, start.attemptId),
      notes: {customerId: uid, planId: BASIC_PLAN_ID},
    });
    if (
      order.amount !== BASIC_AMOUNT_PAISE ||
      order.currency !== "INR" ||
      typeof order.id !== "string"
    ) {
      throw new Error("Razorpay returned an unexpected order.");
    }
    createdOrderId = order.id;

    await db.runTransaction(async (transaction) => {
      const [rootSnapshot, attemptSnapshot] = await Promise.all([
        transaction.get(rootRef),
        transaction.get(attemptRef),
      ]);
      if (
        !rootSnapshot.exists ||
        !attemptSnapshot.exists ||
        rootSnapshot.data().pendingAttemptId !== start.attemptId
      ) {
        throw new Error("The payment attempt is no longer current.");
      }
      transaction.set(
        rootRef,
        {
          pendingRazorpayOrderId: order.id,
          pendingPaymentStatus: "pending",
          pendingAttemptId: start.attemptId,
          updatedAt: FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
      transaction.set(
        attemptRef,
        {
          razorpayOrderId: order.id,
          paymentStatus: "pending",
          updatedAt: FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
    });
    return {
      active: false,
      amount: order.amount,
      currency: order.currency,
      keyId: RAZORPAY_KEY_ID.value(),
      orderId: order.id,
      subscriptionId: uid,
      attemptId: start.attemptId,
    };
  } catch (error) {
    await saveFailedOrder(uid, start.attemptId, error.message, createdOrderId);
    logger.error("Could not create Basic subscription order.", {
      uid,
      error: error.message,
    });
    throw new HttpsError(
      "unavailable",
      "Could not create a Razorpay test order. Please try again.",
    );
  }
}

async function markPaymentInactive({uid, orderId, paymentId, status}) {
  const rootRef = subscriptionRef(uid);
  const snapshot = await rootRef.get();
  if (
    !snapshot.exists ||
    snapshot.data().customerId !== uid ||
    snapshot.data().planId !== BASIC_PLAN_ID
  ) {
    throw new HttpsError("not-found", "Subscription order was not found.");
  }
  const attemptQuery = await rootRef
    .collection("paymentAttempts")
    .where("razorpayOrderId", "==", orderId)
    .limit(1)
    .get();
  if (attemptQuery.empty) {
    throw new HttpsError("permission-denied", "This payment order is not yours.");
  }
  const attemptRef = attemptQuery.docs[0].ref;

  let order;
  let payment;
  try {
    order = await razorpayRequest(
      `/orders/${encodeURIComponent(orderId)}`,
    );
    if (!isExpectedBasicOrder(order, uid, orderId)) {
      throw new HttpsError(
        "permission-denied",
        "This Razorpay order could not be verified for this account.",
      );
    }

    const orderPayments = await razorpayRequest(
      `/orders/${encodeURIComponent(orderId)}/payments`,
    );
    const paymentItems = orderPayments.items ?? [];
    const reconciliation = classifyBasicOrderReconciliation(
      order,
      paymentItems,
      uid,
      orderId,
    );
    if (reconciliation.status === "invalid_payment") {
      throw new HttpsError(
        "failed-precondition",
        "Razorpay returned payment details that do not match this order.",
      );
    }
    if (reconciliation.status === "captured") {
      let result;
      for (const captured of reconciliation.payments) {
        const confirmed = await ensureCapturedPayment(captured.id, orderId);
        result = await processCapturedPayment({
          uid,
          orderId,
          payment: confirmed,
        });
      }
      return {...result, paymentVerified: true};
    }
    if (reconciliation.status === "authorized") {
      const confirmed = await ensureCapturedPayment(
        reconciliation.payment.id,
        orderId,
      );
      const result = await processCapturedPayment({
        uid,
        orderId,
        payment: confirmed,
      });
      return {...result, paymentVerified: true};
    }
    if (paymentId) {
      payment = await razorpayRequest(
        `/payments/${encodeURIComponent(paymentId)}`,
      );
      if (!isExpectedBasicCheckoutPayment(payment, orderId)) {
        throw new HttpsError(
          "permission-denied",
          "This Razorpay payment does not belong to the supplied order.",
        );
      }
      if (["authorized", "captured"].includes(payment.status)) {
        const confirmed = await ensureCapturedPayment(payment.id, orderId);
        const result = await processCapturedPayment({
          uid,
          orderId,
          payment: confirmed,
        });
        return {...result, paymentVerified: true};
      }
      if (payment.status !== "failed") {
        throw new HttpsError(
          payment.status === "created" ? "unavailable" : "failed-precondition",
          "Razorpay has not confirmed this payment as failed.",
        );
      }
    }

    if (reconciliation.status !== "retryable") {
      throw new HttpsError(
        "unavailable",
        "A payment for this order is still being processed. Refresh membership status shortly.",
      );
    }
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    logger.error("Could not verify the Razorpay payment status.", {
      uid,
      orderId,
      error: error.message,
    });
    throw new HttpsError(
      "unavailable",
      "Could not confirm the payment status with Razorpay. Try again shortly.",
    );
  }

  const confirmedFailedPayment = payment?.status === "failed";
  const failureStatus = confirmedFailedPayment ? "failed" : status;
  const historyRef = confirmedFailedPayment
    ? rootRef.collection("paymentHistory").doc(payment.id)
    : null;
  const transactionRef = confirmedFailedPayment
    ? db.collection("transactions").doc(payment.id)
    : null;
  const result = await db.runTransaction(async (transaction) => {
    const [currentSnapshot, attemptSnapshot] = await Promise.all([
      transaction.get(rootRef),
      transaction.get(attemptRef),
    ]);
    if (!currentSnapshot.exists || !attemptSnapshot.exists) {
      throw new HttpsError("not-found", "Payment attempt was not found.");
    }
    const current = currentSnapshot.data();
    if (
      current.customerId !== uid ||
      current.planId !== BASIC_PLAN_ID ||
      attemptSnapshot.data().razorpayOrderId !== orderId
    ) {
      throw new HttpsError("permission-denied", "Payment ownership could not be verified.");
    }
    if (
      current.pendingRazorpayOrderId !== orderId ||
      current.pendingAttemptId !== attemptRef.id
    ) {
      return {
        active: isActiveSubscription(current),
        alreadyProcessed: true,
      };
    }

    const active = isActiveSubscription(current);
    const inactiveStatus = basicMembershipStatusAfterFailedPayment(current);
    const historySnapshot = historyRef
      ? await transaction.get(historyRef)
      : null;
    const transactionSnapshot = transactionRef
      ? await transaction.get(transactionRef)
      : null;
    transaction.set(
      rootRef,
      {
        subscriptionStatus: inactiveStatus,
        paymentStatus: active ? "captured" : "failed",
        pendingPaymentStatus: "retryable",
        lastPaymentAttemptStatus: failureStatus,
        lastPaymentAttemptAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(
      attemptRef,
      {
        paymentStatus: confirmedFailedPayment ? "failed" : "cancelled",
        paymentVerificationStatus: confirmedFailedPayment
          ? "failed"
          : "cancelled",
        lastPaymentAttemptStatus: failureStatus,
        ...(confirmedFailedPayment ? {razorpayPaymentId: payment.id} : {}),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );

    if (confirmedFailedPayment) {
      const failedPayment = {
        customerId: uid,
        planId: BASIC_PLAN_ID,
        planName: "Subberry Basic Membership",
        businessName: "Subberry",
        type: "basic_membership",
        amountPaise: BASIC_AMOUNT_PAISE,
        currency: "INR",
        paymentMethod: payment.method ?? null,
        status: "failed",
        paymentStatus: "failed",
        paymentVerificationStatus: "failed",
        razorpayOrderId: orderId,
        razorpayPaymentId: payment.id,
        ...(!historySnapshot.exists
          ? {createdAt: FieldValue.serverTimestamp()}
          : {}),
        updatedAt: FieldValue.serverTimestamp(),
      };
      transaction.set(historyRef, failedPayment, {merge: true});
      transaction.set(
        transactionRef,
        {
          ...failedPayment,
          ...(!transactionSnapshot.exists
            ? {createdAt: FieldValue.serverTimestamp()}
            : {}),
        },
        {merge: true},
      );
    }
    return {active: isActiveSubscription(current), alreadyProcessed: false};
  });
  return {
    ...result,
    status: failureStatus,
    retryable: !result.alreadyProcessed,
  };
}

async function processCapturedPayment({uid, orderId, qrCodeId, payment}) {
  const isQrPayment = typeof qrCodeId === "string";
  const referenceId = isQrPayment ? qrCodeId : orderId;
  const referenceField = isQrPayment
    ? "razorpayQrCodeId"
    : "razorpayOrderId";
  if (
    !referenceId ||
    typeof payment?.id !== "string" ||
    (!isQrPayment && payment.order_id !== orderId) ||
    payment.status !== "captured" ||
    payment.amount !== BASIC_AMOUNT_PAISE ||
    payment.currency !== "INR"
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Razorpay has not confirmed the expected ₹100 payment.",
    );
  }

  const rootRef = subscriptionRef(uid);
  const customerRef = db.collection("customers").doc(uid);
  const receiptRef = db.collection("paymentReceipts").doc(payment.id);
  const attemptQuery = await rootRef
    .collection("paymentAttempts")
    .where(referenceField, "==", referenceId)
    .limit(1)
    .get();
  if (attemptQuery.empty) {
    throw new HttpsError("not-found", "The payment attempt is not registered.");
  }
  const attemptRef = attemptQuery.docs[0].ref;

  return db.runTransaction(async (transaction) => {
    const [rootSnapshot, attemptSnapshot, receiptSnapshot] = await Promise.all([
      transaction.get(rootRef),
      transaction.get(attemptRef),
      transaction.get(receiptRef),
    ]);
    if (!rootSnapshot.exists || !attemptSnapshot.exists) {
      throw new HttpsError("not-found", "The payment attempt is not registered.");
    }
    const current = rootSnapshot.data();
    const ownsAttempt = isQrPayment
      ? current.customerId === uid &&
        current.planId === BASIC_PLAN_ID &&
        attemptSnapshot.data()[referenceField] === referenceId
      : isOwnedBasicOrderAttempt(
          uid,
          orderId,
          current,
          attemptSnapshot.data(),
        );
    if (!ownsAttempt) {
      throw new HttpsError("permission-denied", "Payment reference did not match.");
    }

    const outcome = classifyCapturedPayment(
      current,
      receiptSnapshot.exists ? receiptSnapshot.data() : null,
      payment.id,
      referenceId,
      uid,
      referenceField,
    );
    if (outcome === "already_processed") {
      return {active: isActiveSubscription(current)};
    }
    if (outcome === "duplicate_processed") {
      return {active: isActiveSubscription(current), duplicatePayment: true};
    }
    if (outcome === "receipt_conflict") {
      throw new HttpsError("already-exists", "This payment was already processed.");
    }
    if (outcome === "duplicate_payment") {
      transaction.set(receiptRef, {
        customerId: uid,
        razorpayPaymentId: payment.id,
        [referenceField]: referenceId,
        status: "duplicate_payment",
        createdAt: FieldValue.serverTimestamp(),
      });
      transaction.set(db.collection("transactions").doc(payment.id), {
        customerId: uid,
        planId: BASIC_PLAN_ID,
        planName: "Subberry Basic Membership",
        businessName: "Subberry",
        type: "basic_membership",
        amountPaise: BASIC_AMOUNT_PAISE,
        currency: "INR",
        paymentMethod: payment.method ?? null,
        status: "duplicate_payment",
        paymentVerificationStatus: "verified",
        razorpayPaymentId: payment.id,
        [referenceField]: referenceId,
        createdAt: FieldValue.serverTimestamp(),
      });
      transaction.set(
        attemptRef,
        {
          duplicatePaymentIds: FieldValue.arrayUnion(payment.id),
          updatedAt: FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
      logger.error("A second captured Basic subscription payment needs review.", {
        uid,
        [isQrPayment ? "qrCodeId" : "orderId"]: referenceId,
        paymentId: payment.id,
      });
      return {
        active: isActiveSubscription(current),
        duplicatePayment: true,
      };
    }
    const now = new Date();
    const previousExpiry = timestampDate(current.expiresAt);
    const {baseDate, expiresAt} = calculateBasicMembershipPeriod(
      current.expiresAt,
      now,
    );
    const startedAt = current.everActivated
      ? timestampDate(current.startedAt) ?? now
      : now;
    const activationType = !current.everActivated
      ? "initial"
      : previousExpiry && previousExpiry > now
        ? "renewal"
        : "reactivation";
    const paymentReference = {
      [referenceField]: referenceId,
    };
    const isCurrentAttempt =
      current.pendingAttemptId === attemptRef.id &&
      (isQrPayment
        ? current.pendingRazorpayQrCodeId === qrCodeId
        : current.pendingRazorpayOrderId === orderId);

    transaction.set(
      rootRef,
      {
        subscriptionStatus: "active",
        membershipStatus: "Subscribed",
        paymentStatus: "captured",
        paymentMethod: "razorpay",
        paymentVerificationStatus: "verified",
        ...paymentReference,
        ...(isQrPayment
          ? {
              razorpayOrderId: FieldValue.delete(),
              lastQrCodeId: qrCodeId,
              lastOrderId: FieldValue.delete(),
              lastQrPaymentAttemptId: attemptRef.id,
              lastQrPaymentStatus: "successful",
            }
          : {
              razorpayQrCodeId: FieldValue.delete(),
              lastOrderId: orderId,
              lastQrCodeId: FieldValue.delete(),
              lastQrPaymentAttemptId: FieldValue.delete(),
              lastQrPaymentStatus: FieldValue.delete(),
            }),
        razorpayPaymentId: payment.id,
        lastPaymentId: payment.id,
        startedAt: Timestamp.fromDate(startedAt),
        activatedAt: Timestamp.fromDate(now),
        expiresAt: Timestamp.fromDate(expiresAt),
        nextRenewalAt: Timestamp.fromDate(expiresAt),
        renewalCount:
          (Number.isSafeInteger(current.renewalCount) ? current.renewalCount : 0) +
          (current.everActivated ? 1 : 0),
        successfulPaymentCount:
          (Number.isSafeInteger(current.successfulPaymentCount)
            ? current.successfulPaymentCount
            : 0) + 1,
        everActivated: true,
        activeSubscriptionId: uid,
        ...(isCurrentAttempt
          ? {
              pendingAttemptId: null,
              pendingRazorpayOrderId: null,
              pendingRazorpayQrCodeId: null,
              pendingPaymentStatus: FieldValue.delete(),
            }
          : {}),
        lastPaymentError: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(
      attemptRef,
      {
        paymentStatus: "captured",
        paymentVerificationStatus: "verified",
        razorpayPaymentId: payment.id,
        verifiedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(
      customerRef,
      {
        basicMembershipStatus: "active",
        membershipStatus: "Subscribed",
        activeBasicMembershipId: uid,
        basicMembershipExpiresAt: Timestamp.fromDate(expiresAt),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(receiptRef, {
      customerId: uid,
      razorpayPaymentId: payment.id,
      ...paymentReference,
      status: "verified",
      createdAt: FieldValue.serverTimestamp(),
    });
    transaction.set(db.collection("transactions").doc(payment.id), {
      customerId: uid,
      planId: BASIC_PLAN_ID,
      planName: "Subberry Basic Membership",
      businessName: "Subberry",
      type: "basic_membership",
      amountPaise: BASIC_AMOUNT_PAISE,
      currency: "INR",
      paymentMethod: payment.method ?? null,
      status: "captured",
      paymentVerificationStatus: "verified",
      razorpayPaymentId: payment.id,
      ...paymentReference,
      createdAt: FieldValue.serverTimestamp(),
    });
    transaction.set(
      rootRef.collection("paymentHistory").doc(payment.id),
      {
        customerId: uid,
        planId: BASIC_PLAN_ID,
        amountPaise: BASIC_AMOUNT_PAISE,
        currency: "INR",
        paymentMethod: payment.method ?? null,
        paymentStatus: "captured",
        paymentVerificationStatus: "verified",
        razorpayPaymentId: payment.id,
        ...paymentReference,
        activationType,
        periodStartedAt: Timestamp.fromDate(baseDate),
        periodEndsAt: Timestamp.fromDate(expiresAt),
        createdAt: FieldValue.serverTimestamp(),
      },
    );
    return {active: true, expiresAt: expiresAt.toISOString()};
  });
}

function validQrImageUrl(value) {
  if (typeof value !== "string") return false;
  try {
    const url = new URL(value);
    return url.protocol === "https:" && url.hostname === "rzp.io";
  } catch {
    return false;
  }
}

async function closeBasicMembershipQr(qrCodeId) {
  await razorpayRequest(
    `/payments/qr_codes/${encodeURIComponent(qrCodeId)}/close`,
    "POST",
    {},
  );
  const closedQr = await razorpayRequest(
    `/payments/qr_codes/${encodeURIComponent(qrCodeId)}`,
  );
  if (closedQr.status !== "closed") {
    throw new HttpsError(
      "unavailable",
      "Razorpay did not confirm that the expired QR was closed.",
    );
  }
  return closedQr;
}

async function expireBasicQrAttempt(uid, qrCodeId, attemptId) {
  const rootRef = subscriptionRef(uid);
  const attemptRef = rootRef.collection("paymentAttempts").doc(attemptId);
  const customerRef = db.collection("customers").doc(uid);
  await db.runTransaction(async (transaction) => {
    const [rootSnapshot, attemptSnapshot] = await Promise.all([
      transaction.get(rootRef),
      transaction.get(attemptRef),
    ]);
    if (!rootSnapshot.exists || !attemptSnapshot.exists) return;
    const current = rootSnapshot.data();
    if (
      current.pendingAttemptId !== attemptId ||
      current.pendingRazorpayQrCodeId !== qrCodeId
    ) {
      return;
    }
    const active = isActiveSubscription(current);
    const nextStatus = basicMembershipStatusAfterFailedPayment(current);
    transaction.set(
      rootRef,
      {
        subscriptionStatus: nextStatus,
        paymentStatus: active ? "captured" : "failed",
        pendingAttemptId: null,
        pendingRazorpayQrCodeId: null,
        pendingPaymentStatus: FieldValue.delete(),
        lastQrCodeId: qrCodeId,
        lastQrPaymentAttemptId: attemptId,
        lastQrPaymentStatus: "expired",
        lastPaymentAttemptStatus: "expired",
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(
      attemptRef,
      {
        paymentStatus: "expired",
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    if (!active) {
      transaction.set(
        customerRef,
        {
          basicMembershipStatus: nextStatus,
          activeBasicMembershipId: null,
          updatedAt: FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
    }
  });
}

async function basicQrStatus(
  uid,
  qrCodeId,
  attemptId,
  {expectedPaymentId, processCapturedPayments = true} = {},
) {
  let qrCode;
  let payments;
  try {
    qrCode = await razorpayRequest(
      `/payments/qr_codes/${encodeURIComponent(qrCodeId)}`,
    );
    if (
      qrCode.id !== qrCodeId ||
      !isExpectedBasicMembershipQr(qrCode, uid, attemptId)
    ) {
      throw new HttpsError(
        "permission-denied",
        "This QR code is not registered to your membership payment.",
      );
    }
    payments = await razorpayRequest(
      `/payments/qr_codes/${encodeURIComponent(qrCodeId)}/payments?count=100`,
    );
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    logger.error("Could not retrieve Basic Membership QR status.", {
      uid,
      qrCodeId,
      error: error.message,
    });
    throw new HttpsError(
      "unavailable",
      "Could not check the QR payment with Razorpay. Please retry.",
    );
  }

  const paymentItems = Array.isArray(payments.items) ? payments.items : [];
  if (
    expectedPaymentId &&
    !paymentItems.some((payment) => payment.id === expectedPaymentId)
  ) {
    throw new HttpsError(
      "permission-denied",
      "The payment does not belong to this QR code.",
    );
  }
  const capturedItems = paymentItems.filter(
    isCapturedBasicMembershipQrPayment,
  ).filter((payment) => !expectedPaymentId || payment.id === expectedPaymentId);
  for (const paymentItem of capturedItems) {
    if (!processCapturedPayments) break;
    const payment = await razorpayRequest(
      `/payments/${encodeURIComponent(paymentItem.id)}`,
    );
    if (
      payment.id !== paymentItem.id ||
      !isCapturedBasicMembershipQrPayment(payment)
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Razorpay has not confirmed the captured QR payment.",
      );
    }
    await processCapturedPayment({
      uid,
      qrCodeId,
      payment,
    });
  }
  if (capturedItems.length > 0) {
    const rootSnapshot = await subscriptionRef(uid).get();
    return {
      status: "successful",
      active:
        rootSnapshot.exists &&
        rootSnapshot.data().customerId === uid &&
        isActiveSubscription(rootSnapshot.data()),
      qrCodeId,
      ...(validQrImageUrl(qrCode.image_url)
        ? {imageUrl: qrCode.image_url}
        : {}),
      closeBy: qrCode.close_by ?? null,
    };
  }

  const closeBy = Number(qrCode.close_by);
  const expired =
    qrCode.status === "closed" ||
    (Number.isFinite(closeBy) && closeBy <= Math.floor(Date.now() / 1000));
  if (expired) {
    if (qrCode.status !== "closed") {
      try {
        qrCode = await closeBasicMembershipQr(qrCodeId);
      } catch (error) {
        if (error instanceof HttpsError) throw error;
        logger.error("Could not close the expired Basic Membership QR.", {
          uid,
          qrCodeId,
          error: error.message,
        });
        throw new HttpsError(
          "unavailable",
          "Could not safely expire the QR with Razorpay. Please retry.",
        );
      }
    }
    await expireBasicQrAttempt(uid, qrCodeId, attemptId);
    return {status: "expired", active: false, qrCodeId};
  }

  const failedPayment = [...paymentItems]
    .filter((payment) => payment.status === "failed")
    .sort((left, right) => (right.created_at ?? 0) - (left.created_at ?? 0))[0];
  return {
    status: failedPayment ? "failed" : "pending",
    active: false,
    qrCodeId,
    ...(validQrImageUrl(qrCode.image_url)
      ? {imageUrl: qrCode.image_url}
      : {}),
    closeBy: qrCode.close_by ?? null,
  };
}

async function saveFailedQr(uid, attemptId, message) {
  const rootRef = subscriptionRef(uid);
  const attemptRef = rootRef.collection("paymentAttempts").doc(attemptId);
  const customerRef = db.collection("customers").doc(uid);
  await db.runTransaction(async (transaction) => {
    const [rootSnapshot, attemptSnapshot] = await Promise.all([
      transaction.get(rootRef),
      transaction.get(attemptRef),
    ]);
    if (!rootSnapshot.exists || !attemptSnapshot.exists) return;
    const current = rootSnapshot.data();
    if (current.pendingAttemptId !== attemptId) return;
    const active = isActiveSubscription(current);
    const nextStatus = active
      ? "active"
      : current.everActivated === true
        ? "expired"
        : "not_subscribed";
    transaction.set(
      rootRef,
      {
        subscriptionStatus: nextStatus,
        paymentStatus: active ? "captured" : "failed",
        pendingAttemptId: null,
        pendingRazorpayQrCodeId: null,
        pendingPaymentStatus: FieldValue.delete(),
        lastPaymentError: message,
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(
      attemptRef,
      {
        paymentStatus: "failed",
        failureReason: message,
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    if (!active) {
      transaction.set(
        customerRef,
        {
          basicMembershipStatus: nextStatus,
          activeBasicMembershipId: null,
          updatedAt: FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
    }
  });
}

async function createBasicQr(uid, {renew = false} = {}) {
  if (!isRazorpayKeyId(RAZORPAY_KEY_ID.value())) {
    throw new HttpsError(
      "failed-precondition",
      "A valid Razorpay key ID is required.",
    );
  }
  const rootRef = subscriptionRef(uid);
  const customerRef = db.collection("customers").doc(uid);
  const attemptId = crypto.randomUUID();
  const attemptRef = rootRef.collection("paymentAttempts").doc(attemptId);
  const start = await db.runTransaction(async (transaction) => {
    const rootSnapshot = await transaction.get(rootRef);
    const existing = rootSnapshot.exists ? rootSnapshot.data() : {};
    if (
      rootSnapshot.exists &&
      ((existing.planId && existing.planId !== BASIC_PLAN_ID) ||
        existing.businessId)
    ) {
      return {type: "conflict"};
    }
    if (isActiveSubscription(existing) && !renew) {
      return {type: "active"};
    }
    if (existing.pendingRazorpayOrderId) {
      return {type: "order_pending"};
    }
    if (existing.pendingRazorpayQrCodeId && existing.pendingAttemptId) {
      return {
        type: "reuse",
        qrCodeId: existing.pendingRazorpayQrCodeId,
        attemptId: existing.pendingAttemptId,
      };
    }
    let reclaimingStaleCreation = false;
    if (existing.pendingPaymentStatus === "qr_creating") {
      const createdAt = timestampDate(existing.pendingCreatedAt);
      if (createdAt && Date.now() - createdAt.getTime() < 10 * 60 * 1000) {
        return {type: "busy"};
      }
      reclaimingStaleCreation = true;
      if (typeof existing.pendingAttemptId === "string") {
        const staleAttemptRef = rootRef
          .collection("paymentAttempts")
          .doc(existing.pendingAttemptId);
        const staleAttemptSnapshot = await transaction.get(staleAttemptRef);
        if (staleAttemptSnapshot.exists) {
          transaction.set(
            staleAttemptRef,
            {
              paymentStatus: "failed",
              failureReason: "QR creation timed out.",
              updatedAt: FieldValue.serverTimestamp(),
            },
            {merge: true},
          );
        }
      }
    }
    if (
      existing.pendingPaymentStatus === "creating" ||
      (existing.pendingAttemptId && !reclaimingStaleCreation)
    ) {
      return {type: "busy"};
    }

    transaction.set(
      rootRef,
      {
        customerId: uid,
        planId: BASIC_PLAN_ID,
        amount: 100,
        amountPaise: BASIC_AMOUNT_PAISE,
        currency: "INR",
        ...(isActiveSubscription(existing)
          ? {
              subscriptionStatus: "active",
              paymentStatus: "captured",
              activeSubscriptionId: uid,
            }
          : {
              subscriptionStatus:
                existing.everActivated === true ? "expired" : "payment_pending",
              paymentStatus: "pending",
              activeSubscriptionId: null,
            }),
        pendingAttemptId: attemptId,
        pendingCreatedAt: FieldValue.serverTimestamp(),
        pendingRazorpayOrderId: null,
        pendingRazorpayQrCodeId: null,
        pendingPaymentStatus: "qr_creating",
        ...(rootSnapshot.exists
          ? {}
          : {createdAt: FieldValue.serverTimestamp()}),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(attemptRef, {
      customerId: uid,
      paymentMethod: "upi_qr",
      paymentStatus: "creating",
      paymentVerificationStatus: "pending",
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(
      customerRef,
      {
        basicMembershipStatus: isActiveSubscription(existing)
          ? "active"
          : existing.everActivated === true
            ? "expired"
            : "payment_pending",
        activeBasicMembershipId: isActiveSubscription(existing) ? uid : null,
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    return {type: "create", attemptId};
  });

  if (start.type === "active") {
    return {status: "successful", active: true};
  }
  if (start.type === "conflict") {
    throw new HttpsError(
      "already-exists",
      "A different subscription already uses this record.",
    );
  }
  if (start.type === "order_pending") {
    throw new HttpsError(
      "failed-precondition",
      "A Razorpay Checkout payment is already pending. Finish or refresh that payment before creating a QR.",
    );
  }
  if (start.type === "busy") {
    throw new HttpsError(
      "unavailable",
      "Another membership payment is being prepared. Try again shortly.",
    );
  }
  if (start.type === "reuse") {
    const status = await basicQrStatus(
      uid,
      start.qrCodeId,
      start.attemptId,
    );
    if (status.status === "expired") {
      return createBasicQr(uid, {renew});
    }
    return status;
  }

  const closeBy = Math.floor(Date.now() / 1000) +
    BASIC_QR_LIFETIME_SECONDS;
  let createdQrCode;
  try {
    createdQrCode = await razorpayRequest("/payments/qr_codes", "POST", {
      type: "upi_qr",
      name: "Subberry Basic Membership",
      usage: "single_use",
      fixed_amount: true,
      payment_amount: BASIC_AMOUNT_PAISE,
      description: "Basic Membership · 30 days",
      close_by: closeBy,
      notes: {
        customerId: uid,
        planId: BASIC_PLAN_ID,
        attemptId: start.attemptId,
      },
    });
    if (
      !isExpectedBasicMembershipQr(createdQrCode, uid, start.attemptId) ||
      createdQrCode.status !== "active" ||
      !validQrImageUrl(createdQrCode.image_url) ||
      Number(createdQrCode.close_by) !== closeBy
    ) {
      throw new Error("Razorpay returned an unexpected Basic Membership QR.");
    }

    await db.runTransaction(async (transaction) => {
      const [rootSnapshot, attemptSnapshot] = await Promise.all([
        transaction.get(rootRef),
        transaction.get(attemptRef),
      ]);
      if (
        !rootSnapshot.exists ||
        !attemptSnapshot.exists ||
        rootSnapshot.data().pendingAttemptId !== start.attemptId ||
        rootSnapshot.data().pendingPaymentStatus !== "qr_creating"
      ) {
        throw new Error("The QR payment attempt is no longer current.");
      }
      transaction.set(
        rootRef,
        {
          pendingRazorpayQrCodeId: createdQrCode.id,
          pendingPaymentStatus: "pending",
          updatedAt: FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
      transaction.set(
        attemptRef,
        {
          razorpayQrCodeId: createdQrCode.id,
          qrImageUrl: createdQrCode.image_url,
          qrCloseBy: Timestamp.fromDate(
            new Date(createdQrCode.close_by * 1000),
          ),
          paymentStatus: "pending",
          updatedAt: FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
    });
    return {
      status: "pending",
      active: false,
      qrCodeId: createdQrCode.id,
      imageUrl: createdQrCode.image_url,
      closeBy: createdQrCode.close_by,
    };
  } catch (error) {
    let keepAttemptPending = false;
    if (typeof createdQrCode?.id === "string") {
      try {
        await closeBasicMembershipQr(createdQrCode.id);
      } catch (closeError) {
        logger.error("Could not close an unregistered Basic Membership QR.", {
          uid,
          qrCodeId: createdQrCode.id,
          error: closeError.message,
        });
        try {
          await db.runTransaction(async (transaction) => {
            const [rootSnapshot, attemptSnapshot] = await Promise.all([
              transaction.get(rootRef),
              transaction.get(attemptRef),
            ]);
            if (
              !rootSnapshot.exists ||
              !attemptSnapshot.exists ||
              rootSnapshot.data().pendingAttemptId !== start.attemptId
            ) {
              return;
            }
            transaction.set(
              rootRef,
              {
                pendingRazorpayQrCodeId: createdQrCode.id,
                pendingPaymentStatus: "pending",
                updatedAt: FieldValue.serverTimestamp(),
              },
              {merge: true},
            );
            transaction.set(
              attemptRef,
              {
                razorpayQrCodeId: createdQrCode.id,
                ...(typeof createdQrCode.image_url === "string"
                  ? {qrImageUrl: createdQrCode.image_url}
                  : {}),
                ...(Number.isFinite(Number(createdQrCode.close_by))
                  ? {
                      qrCloseBy: Timestamp.fromDate(
                        new Date(Number(createdQrCode.close_by) * 1000),
                      ),
                    }
                  : {}),
                paymentStatus: "pending",
                updatedAt: FieldValue.serverTimestamp(),
              },
              {merge: true},
            );
            keepAttemptPending = true;
          });
        } catch (persistError) {
          logger.error("Could not register the unclosed Basic Membership QR.", {
            uid,
            qrCodeId: createdQrCode.id,
            error: persistError.message,
          });
        }
      }
    }
    if (!keepAttemptPending) {
      await saveFailedQr(uid, start.attemptId, error.message);
    }
    logger.error("Could not create Basic Membership QR.", {
      uid,
      error: error.message,
    });
    throw new HttpsError(
      "unavailable",
      "Could not create a Basic Membership QR. Verify QR Code API access and try again.",
    );
  }
}

async function getBasicQrStatus(uid) {
  const rootRef = subscriptionRef(uid);
  const rootSnapshot = await rootRef.get();
  if (!rootSnapshot.exists || rootSnapshot.data().customerId !== uid) {
    throw new HttpsError("not-found", "Basic Membership payment was not found.");
  }
  const current = rootSnapshot.data();
  const qrCodeId = current.pendingRazorpayQrCodeId;
  const attemptId = current.pendingAttemptId;
  if (
    typeof qrCodeId !== "string" ||
    typeof attemptId !== "string" ||
    !qrCodeId ||
    !attemptId
  ) {
    if (
      current.lastQrPaymentStatus === "expired" &&
      typeof current.lastQrCodeId === "string"
    ) {
      return {
        status: "expired",
        active: isActiveSubscription(current),
        qrCodeId: current.lastQrCodeId,
      };
    }
    if (
      current.lastQrPaymentStatus === "successful" &&
      typeof current.lastQrCodeId === "string"
    ) {
      return {
        status: "successful",
        active: isActiveSubscription(current),
        qrCodeId: current.lastQrCodeId,
      };
    }
    if (
      isActiveSubscription(current) &&
      typeof current.razorpayQrCodeId === "string"
    ) {
      return {
        status: "successful",
        active: true,
        qrCodeId: current.razorpayQrCodeId,
      };
    }
    return {status: "not_found", active: isActiveSubscription(current)};
  }
  return basicQrStatus(uid, qrCodeId, attemptId);
}

async function createBasicOrderCall(request, renew = false) {
  const uid = await requireCustomer(request);
  return createOrder(uid, {renew});
}

async function findStoredQrAttempt(qrCodeId) {
  const attempts = await db
    .collectionGroup("paymentAttempts")
    .where("razorpayQrCodeId", "==", qrCodeId)
    .limit(2)
    .get();
  if (attempts.empty) return null;
  if (attempts.size !== 1) {
    throw new HttpsError(
      "failed-precondition",
      "The QR code is associated with multiple payment attempts.",
    );
  }
  const attemptRef = attempts.docs[0].ref;
  const rootRef = attemptRef.parent.parent;
  const [rootSnapshot, attemptSnapshot] = await Promise.all([
    rootRef.get(),
    attemptRef.get(),
  ]);
  const uid = rootSnapshot.exists ? rootSnapshot.data().customerId : null;
  if (
    !rootSnapshot.exists ||
    !attemptSnapshot.exists ||
    rootSnapshot.data().planId !== BASIC_PLAN_ID ||
    typeof uid !== "string" ||
    rootRef.id !== uid ||
    attemptSnapshot.data().customerId !== uid ||
    attemptSnapshot.data().razorpayQrCodeId !== qrCodeId
  ) {
    throw new HttpsError(
      "permission-denied",
      "The QR payment attempt could not be verified.",
    );
  }
  return {
    uid,
    attemptId: attemptRef.id,
  };
}

async function findQrCodeIdForPayment(paymentId) {
  const result = await razorpayRequest(
    `/payments/qr_codes?payment_id=${encodeURIComponent(paymentId)}`,
  );
  const qrCodes = Array.isArray(result.items) ? result.items : [];
  const matchingQrCodes = qrCodes.filter(
    (qrCode) => typeof qrCode.id === "string" && qrCode.id,
  );
  if (matchingQrCodes.length > 1) {
    throw new HttpsError(
      "failed-precondition",
      "Razorpay associated this payment with multiple QR codes.",
    );
  }
  return matchingQrCodes[0]?.id ?? null;
}

async function verifyFailedQrPayment({
  uid,
  qrCodeId,
  attemptId,
  paymentId,
}) {
  const qrCode = await razorpayRequest(
    `/payments/qr_codes/${encodeURIComponent(qrCodeId)}`,
  );
  if (
    qrCode.id !== qrCodeId ||
    !isExpectedBasicMembershipQr(qrCode, uid, attemptId)
  ) {
    throw new HttpsError(
      "permission-denied",
      "This QR code is not registered to this membership payment.",
    );
  }
  const qrPayments = await razorpayRequest(
    `/payments/qr_codes/${encodeURIComponent(qrCodeId)}/payments?count=100`,
  );
  const paymentIsLinked = (qrPayments.items ?? []).some(
    (payment) => payment.id === paymentId,
  );
  if (!paymentIsLinked) {
    throw new HttpsError(
      "permission-denied",
      "The payment does not belong to this QR code.",
    );
  }
  const payment = await razorpayRequest(
    `/payments/${encodeURIComponent(paymentId)}`,
  );
  if (
    payment.id !== paymentId ||
    payment.amount !== BASIC_AMOUNT_PAISE ||
    payment.currency !== "INR" ||
    payment.status !== "failed"
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Razorpay has not confirmed this QR payment as failed.",
    );
  }
}

async function handleQrCodeWebhook({event, qrCodeId, paymentId}) {
  if (event === "qr_code.credited") {
    await assertQrPaymentAssociation(
      qrCodeId,
      paymentId,
      findQrCodeIdForPayment,
    );
  }
  const storedAttempt = await findStoredQrAttempt(qrCodeId);
  if (!storedAttempt) return;

  if (event === "qr_code.closed") {
    const status = await basicQrStatus(
      storedAttempt.uid,
      qrCodeId,
      storedAttempt.attemptId,
      {processCapturedPayments: false},
    );
    if (status.status === "pending") {
      throw new HttpsError(
        "unavailable",
        "Razorpay has not confirmed that the QR code is closed.",
      );
    }
    return;
  }

  const status = await basicQrStatus(
    storedAttempt.uid,
    qrCodeId,
    storedAttempt.attemptId,
    {expectedPaymentId: paymentId},
  );
  if (status.status !== "successful") {
    throw new HttpsError(
      "unavailable",
      "Razorpay has not confirmed the captured QR payment yet.",
    );
  }
}

async function handleOrderlessQrPayment({event, paymentId}) {
  const qrCodeId = await findQrCodeIdForPayment(paymentId);
  if (!qrCodeId) return;
  const storedAttempt = await findStoredQrAttempt(qrCodeId);
  if (!storedAttempt) return;

  if (event === "payment.failed") {
    await verifyFailedQrPayment({
      ...storedAttempt,
      qrCodeId,
      paymentId,
    });
    return;
  }

  const status = await basicQrStatus(
    storedAttempt.uid,
    qrCodeId,
    storedAttempt.attemptId,
    {expectedPaymentId: paymentId},
  );
  if (status.status !== "successful") {
    throw new HttpsError(
      "unavailable",
      "Razorpay has not confirmed the captured QR payment yet.",
    );
  }
}

async function handlePaymentWebhook({event, payment, orderId}) {
  if (!orderId) {
    if (["payment.captured", "payment.failed"].includes(event)) {
      await handleOrderlessQrPayment({event, paymentId: payment.id});
    }
    return;
  }

  const businessOrder = await db.collection("businessBasicOrders").doc(orderId).get();
  if (businessOrder.exists) {
    if (event !== "payment.failed") {
      await activateBusinessBasic(businessOrder, payment.id);
    }
    return;
  }

  if (["payment.authorized", "payment.captured"].includes(event)) {
    const attempts = await db
      .collectionGroup("paymentAttempts")
      .where("razorpayOrderId", "==", orderId)
      .limit(1)
      .get();
    if (attempts.empty) {
      if (await reconcileCustomerBasicOrder(orderId, payment.id)) return;
      throw new HttpsError(
        "not-found",
        "Payment order is not registered yet.",
      );
    }
    const rootRef = attempts.docs[0].ref.parent.parent;
    const rootSnapshot = await rootRef.get();
    if (!rootSnapshot.exists) {
      throw new HttpsError(
        "not-found",
        "Subscription record is not available.",
      );
    }
    const verifiedPayment = await ensureCapturedPayment(payment.id, orderId);
    await processCapturedPayment({
      uid: rootSnapshot.data().customerId,
      orderId,
      payment: verifiedPayment,
    });
    return;
  }

  if (event === "payment.failed") {
    const attempts = await db
      .collectionGroup("paymentAttempts")
      .where("razorpayOrderId", "==", orderId)
      .limit(1)
      .get();
    if (attempts.empty) return;
    const rootRef = attempts.docs[0].ref.parent.parent;
    const rootSnapshot = await rootRef.get();
    if (!rootSnapshot.exists) {
      throw new HttpsError(
        "not-found",
        "Subscription record is not available.",
      );
    }
    await markPaymentInactive({
      uid: rootSnapshot.data().customerId,
      orderId,
      paymentId: payment.id,
      status: "failed",
    });
  }
}

exports.createBasicSubscriptionOrder = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  (request) => createBasicOrderCall(request),
);

exports.createMembershipOrder = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  (request) => createBasicOrderCall(request, request.data?.renew === true),
);

exports.renewMembership = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  (request) => createBasicOrderCall(request, true),
);

exports.createBasicMembershipQr = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  async (request) => {
    const uid = await requireCustomer(request);
    const renew = request.data?.renew === true;
    return createBasicQr(uid, {renew});
  },
);

exports.getBasicMembershipQrStatus = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  async (request) => {
    const uid = await requireCustomer(request);
    return getBasicQrStatus(uid);
  },
);

async function assertRegisteredOrderOwner(uid, orderId) {
  const rootRef = subscriptionRef(uid);
  const rootSnapshot = await rootRef.get();
  if (
    !rootSnapshot.exists ||
    rootSnapshot.data().customerId !== uid ||
    rootSnapshot.data().planId !== BASIC_PLAN_ID
  ) {
    throw new HttpsError(
      "permission-denied",
      "This payment order is not registered to this account.",
    );
  }
  const attemptQuery = await rootRef
    .collection("paymentAttempts")
    .where("razorpayOrderId", "==", orderId)
    .limit(1)
    .get();
  if (
    attemptQuery.empty ||
    !isOwnedBasicOrderAttempt(
      uid,
      orderId,
      rootSnapshot.data(),
      attemptQuery.docs[0].data(),
    )
  ) {
    throw new HttpsError(
      "permission-denied",
      "This payment order is not registered to this account.",
    );
  }
}

async function verifyBasicPaymentCall(request) {
  const uid = await requireCustomer(request);
  const {orderId, paymentId, signature} = request.data ?? {};
  if (
    typeof orderId !== "string" ||
    typeof paymentId !== "string" ||
    !verifyCheckoutSignature(
      orderId,
      paymentId,
      signature,
      RAZORPAY_KEY_SECRET.value(),
    )
  ) {
    throw new HttpsError("permission-denied", "Razorpay payment signature is invalid.");
  }
  await assertRegisteredOrderOwner(uid, orderId);
  const payment = await ensureCapturedPayment(paymentId, orderId);
  return processCapturedPayment({uid, orderId, payment});
}

exports.verifyBasicSubscriptionPayment = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  verifyBasicPaymentCall,
);

exports.verifyMembershipPayment = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  verifyBasicPaymentCall,
);

exports.markBasicSubscriptionPaymentInactive = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  async (request) => {
    const uid = await requireCustomer(request);
    const {orderId, paymentId, status} = request.data ?? {};
    if (
      typeof orderId !== "string" ||
      !orderId.trim() ||
      orderId.length > 128 ||
      (paymentId != null &&
        (typeof paymentId !== "string" ||
          !paymentId.trim() ||
          paymentId.length > 128)) ||
      !["cancelled", "failed"].includes(status)
    ) {
      throw new HttpsError("invalid-argument", "Payment status is invalid.");
    }
    return markPaymentInactive({uid, orderId, paymentId, status});
  },
);

exports.razorpayBasicSubscriptionWebhook = onRequest(
  {
    region: "us-central1",
    secrets: [
      RAZORPAY_KEY_ID,
      RAZORPAY_KEY_SECRET,
      RAZORPAY_WEBHOOK_SECRET,
    ],
  },
  createBasicSubscriptionWebhookHandler({
    verifySignature: (request) =>
      verifyWebhookSignature(
        request.rawBody,
        request.get("x-razorpay-signature"),
        RAZORPAY_WEBHOOK_SECRET.value(),
      ),
    handleQrCodeEvent: handleQrCodeWebhook,
    handlePaymentEvent: handlePaymentWebhook,
    logger,
  }),
);

function requireBusinessStaff(request) {
  const uid = request.auth?.uid;
  const claims = request.auth?.token ?? {};
  const businessId = claims.businessId;
  const role = claims.businessRole;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in with a business account.");
  if (
    typeof businessId !== "string" ||
    !["owner", "admin", "manager", "staff"].includes(role)
  ) {
    throw new HttpsError("permission-denied", "Business access is required.");
  }
  return {uid, businessId};
}

function businessBillingRefs(request) {
  const {businessId} = requireBusinessStaff(request);
  if (!["owner", "admin"].includes(request.auth.token.businessRole)) {
    throw new HttpsError("permission-denied", "A business owner or admin must manage billing.");
  }
  const business = db.collection("businesses").doc(businessId);
  return {businessId, business, subscription: business.collection("billing").doc("basic")};
}

function businessBasicCheckout(orderId) {
  return {orderId, keyId: RAZORPAY_KEY_ID.value(), amount: BASIC_AMOUNT_PAISE, currency: "INR"};
}

async function activateBusinessBasic(order, paymentId) {
  const {businessId} = order.data();
  const payment = await ensureCapturedPayment(paymentId, order.id);
  if (payment.id !== paymentId ||
      !isExpectedBasicCheckoutPayment(payment, order.id) ||
      payment.status !== "captured") {
    throw new HttpsError("failed-precondition", "The business payment is awaiting capture.");
  }
  const subscription = db.collection("businesses").doc(businessId)
    .collection("billing").doc("basic");
  return db.runTransaction(async (transaction) => {
    const [currentOrder, current] = await Promise.all([
      transaction.get(order.ref),
      transaction.get(subscription),
    ]);
    if (currentOrder.data()?.paymentId === paymentId) {
      return {expiresAt: currentOrder.data().expiresAt.toDate().toISOString()};
    }
    if (currentOrder.data()?.paymentId || current.data()?.pendingOrderId !== order.id) {
      throw new HttpsError("failed-precondition", "This business order is no longer pending.");
    }
    const {expiresAt} = calculateBasicMembershipPeriod(null, new Date());
    const validity = Timestamp.fromDate(expiresAt);
    transaction.update(order.ref, {paymentId, expiresAt: validity});
    transaction.set(subscription, {
      pendingOrderId: null,
      expiresAt: validity,
      paymentId,
      orderId: order.id,
      updatedAt: FieldValue.serverTimestamp(),
    }, {merge: true});
    return {expiresAt: expiresAt.toISOString()};
  });
}

const businessBasicOptions = {
  region: "us-central1",
  secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
};

exports.createBusinessBasicOrder = onCall(businessBasicOptions, async (request) => {
  const {businessId, business, subscription} = businessBillingRefs(request);
  const reservation = crypto.randomUUID();
  const checkout = await db.runTransaction(async (transaction) => {
    const [account, current] = await Promise.all([
      transaction.get(business),
      transaction.get(subscription),
    ]);
    if (!account.exists) throw new HttpsError("not-found", "Business account not found.");
    const data = current.data();
    const expiry = data?.expiresAt?.toDate();
    if (expiry && expiry > new Date()) return {expiresAt: expiry.toISOString()};
    if (data?.pendingOrderId) return {orderId: data.pendingOrderId};
    if (data?.reservedUntil?.toMillis() > Date.now()) {
      throw new HttpsError("aborted", "Checkout is being prepared. Try again shortly.");
    }
    transaction.set(subscription, {
      reservation,
      reservedUntil: Timestamp.fromMillis(Date.now() + 120000),
    }, {merge: true});
    return {};
  });
  if (checkout.expiresAt) return checkout;
  if (checkout.orderId) {
    const {orderId} = checkout;
    const payments = await razorpayRequest(`/orders/${encodeURIComponent(orderId)}/payments`);
    const payment = payments.items?.find((item) =>
      ["authorized", "captured"].includes(item.status));
    if (payment) {
      const order = await db.collection("businessBasicOrders").doc(orderId).get();
      return activateBusinessBasic(order, payment.id);
    }
    return businessBasicCheckout(orderId);
  }
  try {
    const order = await razorpayRequest("/orders", "POST", {
      amount: BASIC_AMOUNT_PAISE,
      currency: "INR",
      receipt: `biz_${reservation.replace(/-/g, "")}`,
    });
    if (typeof order.id !== "string" || order.amount !== BASIC_AMOUNT_PAISE ||
        order.currency !== "INR") {
      throw new HttpsError("internal", "Razorpay returned an invalid business order.");
    }
    await db.runTransaction(async (transaction) => {
      const current = await transaction.get(subscription);
      if (current.data()?.reservation !== reservation) {
        throw new HttpsError("aborted", "Checkout expired. Please try again.");
      }
      transaction.create(db.collection("businessBasicOrders").doc(order.id), {businessId});
      transaction.update(subscription, {
        pendingOrderId: order.id,
        reservation: FieldValue.delete(),
        reservedUntil: FieldValue.delete(),
      });
    });
    return businessBasicCheckout(order.id);
  } catch (error) {
    await db.runTransaction(async (transaction) => {
      const current = await transaction.get(subscription);
      if (current.data()?.reservation === reservation) {
        transaction.update(subscription, {
          reservation: FieldValue.delete(),
          reservedUntil: FieldValue.delete(),
        });
      }
    });
    throw error;
  }
});

exports.verifyBusinessBasicPayment = onCall(businessBasicOptions, async (request) => {
  const {businessId} = businessBillingRefs(request);
  const {orderId, paymentId, signature} = request.data ?? {};
  if (typeof orderId !== "string" || !/^order_[a-zA-Z0-9]+$/.test(orderId) ||
      typeof paymentId !== "string" || !/^pay_[a-zA-Z0-9]+$/.test(paymentId) ||
      !verifyCheckoutSignature(orderId, paymentId, signature, RAZORPAY_KEY_SECRET.value())) {
    throw new HttpsError("permission-denied", "Invalid business payment signature.");
  }
  const order = await db.collection("businessBasicOrders").doc(orderId).get();
  if (order.data()?.businessId !== businessId) {
    throw new HttpsError("permission-denied", "This payment belongs to another account.");
  }
  return activateBusinessBasic(order, paymentId);
});

function claimCodeHash(code) {
  return crypto.createHash("sha256").update(code.trim().toUpperCase()).digest("hex");
}

function offerReferences(businessId, discountId) {
  const businessRef = db.collection("businesses").doc(businessId);
  const discountRef = businessRef.collection("discounts").doc(discountId);
  return {businessRef, discountRef};
}

exports.requestDiscountRedemption = onCall(
  {region: "us-central1"},
  async (request) => {
    const uid = await requireCustomer(request);
    const {businessId, discountId} = request.data ?? {};
    if (
      typeof businessId !== "string" ||
      typeof discountId !== "string" ||
      !businessId.trim() ||
      !discountId.trim()
    ) {
      throw new HttpsError("invalid-argument", "Choose a valid offer.");
    }
    const {businessRef, discountRef} = offerReferences(businessId, discountId);
    const merchantSubscriptionDocument = db
      .collection("subscriptions")
      .doc(merchantSubscriptionDocumentId(businessId, uid));
    const customerRedemptionRef = db
      .collection("customers")
      .doc(uid)
      .collection("redemptions")
      .doc(customerRedemptionId(businessId, discountId));
    const redemptionRef = discountRef.collection("redemptions").doc(uid);
    const loyaltyRef = businessRef.collection("loyaltyMembers").doc(uid);
    const newCode = crypto.randomBytes(12).toString("hex").toUpperCase();
    const newHash = claimCodeHash(newCode);
    const claimRef = businessRef.collection("redemptionClaims").doc(newHash);

    const result = await db.runTransaction(async (transaction) => {
      const [
        merchantSubscriptionSnapshot,
        businessSnapshot,
        discountSnapshot,
        loyaltySnapshot,
        customerRedemptionSnapshot,
        redemptionSnapshot,
      ] = await Promise.all([
        transaction.get(merchantSubscriptionDocument),
        transaction.get(businessRef),
        transaction.get(discountRef),
        transaction.get(loyaltyRef),
        transaction.get(customerRedemptionRef),
        transaction.get(redemptionRef),
      ]);
      const businessPlanActive =
        merchantSubscriptionSnapshot.exists &&
        isActiveMerchantSubscription(
          merchantSubscriptionSnapshot.data(),
          businessId,
        );
      if (!businessPlanActive) {
        throw new HttpsError(
          "failed-precondition",
          "An active, verified membership at this business is required to unlock this discount.",
        );
      }
      if (!businessSnapshot.exists || businessSnapshot.data().published !== true) {
        throw new HttpsError("not-found", "This business is not currently available.");
      }
      if (!discountSnapshot.exists) {
        throw new HttpsError("not-found", "This offer is no longer available.");
      }
      if (redemptionSnapshot.exists && redemptionSnapshot.data().status === "redeemed") {
        throw new HttpsError("already-exists", "You have already redeemed this offer.");
      }
      if (customerRedemptionSnapshot.exists) {
        const previous = customerRedemptionSnapshot.data();
        const expiresAt = timestampDate(previous.claimExpiresAt);
        if (
          previous.status === "pending" &&
          previous.claimCode &&
          expiresAt &&
          expiresAt.getTime() > Date.now()
        ) {
          return {
            code: previous.claimCode,
            expiresAt: expiresAt.toISOString(),
            status: "pending",
          };
        }
      }

      const offer = discountSnapshot.data();
      const now = new Date();
      const currentTier = loyaltySnapshot.exists
        ? loyaltySnapshot.data().currentTier ?? loyaltySnapshot.data().tier ?? ""
        : "";
      const validation = validateDiscount({
        discount: offer,
        tier: currentTier,
        eligiblePurchaseAmountInr: Number.MAX_SAFE_INTEGER,
        productNames: offer.products,
        branch: (offer.branches || []).find((item) =>
          ["all branches"].includes(String(item).trim().toLowerCase()),
        ) || (offer.branches || [])[0],
        now,
      });
      if (!validation.valid) {
        throw new HttpsError("failed-precondition", validation.reason);
      }

      const claimExpiresAt = new Date(Date.now() + CLAIM_LIFETIME_MS);
      if (customerRedemptionSnapshot.exists) {
        const oldHash = customerRedemptionSnapshot.data().claimCodeHash;
        if (typeof oldHash === "string" && oldHash !== newHash) {
          const oldClaimRef = businessRef.collection("redemptionClaims").doc(oldHash);
          const oldClaimSnapshot = await transaction.get(oldClaimRef);
          if (oldClaimSnapshot.exists) {
            transaction.set(
              oldClaimRef,
              {status: "expired", updatedAt: FieldValue.serverTimestamp()},
              {merge: true},
            );
          }
        }
      }
      const common = {
        businessId,
        discountId,
        customerId: uid,
        status: "pending",
        claimCodeHash: newHash,
        claimExpiresAt: Timestamp.fromDate(claimExpiresAt),
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      };
      transaction.set(claimRef, common);
      transaction.set(redemptionRef, common, {merge: true});
      transaction.set(
        customerRedemptionRef,
        {
          ...common,
          businessName: businessSnapshot.data().name ?? "",
          discountName: offer.name ?? "",
          claimCode: newCode,
        },
        {merge: true},
      );
      return {
        code: newCode,
        expiresAt: claimExpiresAt.toISOString(),
        status: "pending",
      };
    });
    return result;
  },
);

exports.confirmDiscountRedemption = onCall(
  {region: "us-central1"},
  async (request) => {
    const {uid: staffUid, businessId} = requireBusinessStaff(request);
    const {
      code,
      eligiblePurchaseAmountInr,
      productNames,
      branch,
    } = request.data ?? {};
    if (
      typeof code !== "string" ||
      !code.trim() ||
      !Number.isSafeInteger(eligiblePurchaseAmountInr) ||
      eligiblePurchaseAmountInr < 0 ||
      !Array.isArray(productNames) ||
      productNames.some((item) => typeof item !== "string") ||
      typeof branch !== "string" ||
      !branch.trim()
    ) {
      throw new HttpsError("invalid-argument", "Enter valid bill details and claim code.");
    }

    const businessRoot = db.collection("businesses").doc(businessId);
    const claimRef = businessRoot
      .collection("redemptionClaims")
      .doc(claimCodeHash(code));
    const initialClaim = await claimRef.get();
    if (!initialClaim.exists) {
      throw new HttpsError("not-found", "This claim code is invalid.");
    }
    const initial = initialClaim.data();
    const {discountId, customerId} = initial;
    if (initial.businessId !== businessId) {
      throw new HttpsError("permission-denied", "This claim belongs to another business.");
    }
    const {discountRef} = offerReferences(businessId, discountId);
    const merchantSubscriptionDocument = db
      .collection("subscriptions")
      .doc(merchantSubscriptionDocumentId(businessId, customerId));
    const loyaltyRef = businessRoot.collection("loyaltyMembers").doc(customerId);
    const customerRedemptionRef = db
      .collection("customers")
      .doc(customerId)
      .collection("redemptions")
      .doc(customerRedemptionId(businessId, discountId));
    const redemptionRef = discountRef.collection("redemptions").doc(customerId);

    return db.runTransaction(async (transaction) => {
      const [
        businessSnapshot,
        claimSnapshot,
        discountSnapshot,
        merchantSubscriptionSnapshot,
        loyaltySnapshot,
        customerRedemptionSnapshot,
        redemptionSnapshot,
      ] = await Promise.all([
        transaction.get(businessRoot),
        transaction.get(claimRef),
        transaction.get(discountRef),
        transaction.get(merchantSubscriptionDocument),
        transaction.get(loyaltyRef),
        transaction.get(customerRedemptionRef),
        transaction.get(redemptionRef),
      ]);
      if (!businessSnapshot.exists || businessSnapshot.data().published !== true) {
        throw new HttpsError("failed-precondition", "This business is not published.");
      }
      if (!claimSnapshot.exists || claimSnapshot.data().status !== "pending") {
        throw new HttpsError("already-exists", "This claim has already been used.");
      }
      if (
        claimSnapshot.data().businessId !== businessId ||
        claimSnapshot.data().customerId !== customerId
      ) {
        throw new HttpsError("permission-denied", "This claim is not valid for this business.");
      }
      const expiresAt = timestampDate(claimSnapshot.data().claimExpiresAt);
      if (!expiresAt || expiresAt.getTime() <= Date.now()) {
        throw new HttpsError("deadline-exceeded", "This claim code has expired.");
      }
      const businessPlanActive =
        merchantSubscriptionSnapshot.exists &&
        isActiveMerchantSubscription(
          merchantSubscriptionSnapshot.data(),
          businessId,
        );
      if (!businessPlanActive) {
        throw new HttpsError(
          "failed-precondition",
          "The customer does not have an active, verified membership for this offer.",
        );
      }
      if (!discountSnapshot.exists) {
        throw new HttpsError("not-found", "This offer is no longer available.");
      }
      if (
        !redemptionSnapshot.exists ||
        redemptionSnapshot.data().claimCodeHash !== claimCodeHash(code)
      ) {
        throw new HttpsError("deadline-exceeded", "This claim code has been replaced.");
      }
      if (
        (customerRedemptionSnapshot.exists &&
          customerRedemptionSnapshot.data().status === "redeemed") ||
        (redemptionSnapshot.exists &&
          redemptionSnapshot.data().status === "redeemed")
      ) {
        throw new HttpsError("already-exists", "This offer has already been redeemed.");
      }
      const offer = discountSnapshot.data();
      const tier = loyaltySnapshot.exists
        ? loyaltySnapshot.data().currentTier ?? loyaltySnapshot.data().tier ?? ""
        : "";
      const validation = validateDiscount({
        discount: offer,
        tier,
        eligiblePurchaseAmountInr,
        productNames,
        branch,
      });
      if (!validation.valid) {
        throw new HttpsError("failed-precondition", validation.reason);
      }

      const now = FieldValue.serverTimestamp();
      const redeemed = {
        businessId,
        discountId,
        customerId,
        status: "redeemed",
        eligiblePurchaseAmountInr,
        discountAmountInr: validation.savingsInr,
        productNames,
        branch: branch.trim(),
        redeemedBy: staffUid,
        redeemedAt: now,
        updatedAt: now,
      };
      transaction.set(claimRef, {...redeemed, claimCodeHash: claimCodeHash(code)});
      transaction.set(redemptionRef, redeemed, {merge: true});
      transaction.set(customerRedemptionRef, redeemed, {merge: true});
      transaction.set(
        discountRef,
        {
          redemptions: FieldValue.increment(1),
          updatedAt: now,
        },
        {merge: true},
      );
      return {status: "redeemed", discountAmountInr: validation.savingsInr};
    });
  },
);
