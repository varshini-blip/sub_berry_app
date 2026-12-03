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
const {verifyCheckoutSignature, verifySubscriptionSignature, verifyWebhookSignature} =
  require("./basic_subscription_helpers");
const {
  BILLING_CYCLES,
  configuredMembershipPlan,
  isActiveMerchantSubscription,
  merchantSubscriptionCreationDisposition,
  merchantSubscriptionDocumentId,
  priceInPaise,
} = require("./recurring_subscription_helpers");
const {sendCustomerNotification} = require("./customer_notifications");

if (getApps().length === 0) initializeApp();

const db = getFirestore();

function requireCustomer(request) {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in to continue.");
  return uid;
}

function dateValue(value) {
  if (value && typeof value.toDate === "function") return value.toDate();
  return value instanceof Date ? value : null;
}

function refsFor(businessId, uid, firestore = db) {
  const documentId = merchantSubscriptionDocumentId(businessId, uid);
  return {
    businessRef: firestore.collection("businesses").doc(businessId),
    customerRef: firestore.collection("customers").doc(uid),
    customerSubscriptionRef: firestore
      .collection("subscriptions")
      .doc(documentId),
    businessSubscriptionRef: firestore
      .collection("businesses")
      .doc(businessId)
      .collection("subscriptions")
      .doc(uid),
  };
}

function getPlanPrice(business, period) {
  const priceInr = business[`${period}PriceInr`];
  const amountPaise = priceInPaise(priceInr);
  if (amountPaise === null) {
    throw new HttpsError(
      "failed-precondition",
      `This business has not configured a valid ${period} plan price.`,
    );
  }
  return {priceInr, amountPaise};
}

async function getOrCreateRazorpayPlan({
  businessId,
  businessName,
  period,
  amountPaise,
}) {
  const key = crypto
    .createHash("sha256")
    .update(`${businessId}|${period}|${amountPaise}`)
    .digest("hex");
  const planRef = db.collection("razorpayPlans").doc(key);
  const lockId = crypto.randomUUID();
  const result = await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(planRef);
    const current = snapshot.exists ? snapshot.data() : {};
    if (typeof current.razorpayPlanId === "string") {
      return {type: "ready", planId: current.razorpayPlanId};
    }
    if (
      current.status === "creating" &&
      current.lockedAt &&
      Date.now() - current.lockedAt.toMillis() < 5 * 60 * 1000
    ) {
      return {type: "locked"};
    }
    transaction.set(
      planRef,
      {
        businessId,
        billingPeriod: period,
        amountPaise,
        status: "creating",
        lockId,
        lockedAt: Timestamp.now(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    return {type: "create"};
  });
  if (result.type === "ready") return result.planId;
  if (result.type === "locked") {
    throw new HttpsError(
      "unavailable",
      "This business plan is being prepared. Try again shortly.",
    );
  }

  try {
    const plan = await razorpayRequest("/plans", "POST", {
      period,
      interval: 1,
      item: {
        name: `${businessName} ${period} Membership`,
        amount: amountPaise,
        currency: "INR",
        description: `${period} membership for ${businessName}`,
      },
    });
    if (typeof plan.id !== "string" || plan.item?.amount !== amountPaise) {
      throw new Error("Razorpay returned an unexpected subscription plan.");
    }
    const savedPlan = await db.runTransaction(async (transaction) => {
      const currentSnapshot = await transaction.get(planRef);
      const current = currentSnapshot.exists ? currentSnapshot.data() : {};
      if (current.lockId !== lockId) {
        if (typeof current.razorpayPlanId === "string") {
          return current.razorpayPlanId;
        }
        throw new Error("The subscription plan creation lock was lost.");
      }
      transaction.set(
        planRef,
        {
          razorpayPlanId: plan.id,
          status: "ready",
          lockId: FieldValue.delete(),
          lockedAt: FieldValue.delete(),
          updatedAt: FieldValue.serverTimestamp(),
        },
        {merge: true},
      );
      return plan.id;
    });
    return savedPlan;
  } catch (error) {
    await planRef.set(
      {
        status: "failed",
        lockId: FieldValue.delete(),
        lockedAt: FieldValue.delete(),
        lastError: error.message,
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    throw error;
  }
}

async function createSubscription(request) {
  const uid = requireCustomer(request);
  const {businessId, billingPeriod, planId} = request.data ?? {};
  if (
    typeof businessId !== "string" ||
    !businessId.trim() ||
    !["monthly", "yearly"].includes(billingPeriod) ||
    (planId != null && (typeof planId !== "string" || !planId.trim()))
  ) {
    throw new HttpsError("invalid-argument", "Choose a valid business plan.");
  }
  if (!isRazorpayKeyId(RAZORPAY_KEY_ID.value())) {
    throw new HttpsError(
      "failed-precondition",
      "A valid Razorpay key ID is required.",
    );
  }

  const refs = refsFor(businessId, uid);
  const [businessSnapshot, initialSnapshot] = await Promise.all([
    refs.businessRef.get(),
    refs.customerSubscriptionRef.get(),
  ]);
  if (!businessSnapshot.exists || businessSnapshot.data().published !== true) {
    throw new HttpsError("not-found", "This business is not currently available.");
  }
  const business = businessSnapshot.data();
  let selectedPlanId = billingPeriod;
  let planName = `${billingPeriod === "monthly" ? "Monthly" : "Yearly"} Membership`;
  let priceInr;
  let amountPaise;
  if (planId === "subberry-business-basic") {
    if (billingPeriod !== "monthly") {
      throw new HttpsError("invalid-argument", "Business Basic is billed monthly.");
    }
    selectedPlanId = planId;
    planName = "Basic Subscription";
    priceInr = 100;
    amountPaise = 10000;
  } else if (planId != null) {
    const planSnapshot = await refs.businessRef
      .collection("plans")
      .doc(planId)
      .get();
    const configuredPlan = planSnapshot.exists
      ? configuredMembershipPlan(planSnapshot.data())
      : null;
    if (!configuredPlan || configuredPlan.billingPeriod !== billingPeriod) {
      throw new HttpsError(
        "failed-precondition",
        "This membership plan is unavailable or has changed. Choose an active plan and try again.",
      );
    }
    selectedPlanId = planId;
    planName = configuredPlan.name;
    priceInr = configuredPlan.priceInr;
    amountPaise = configuredPlan.amountPaise;
  } else {
    ({priceInr, amountPaise} = getPlanPrice(business, billingPeriod));
  }
  const manualRenewal = selectedPlanId === "subberry-business-basic" ||
    (billingPeriod === "monthly" && amountPaise === 29900);
  const orderCheckout = selectedPlanId === "subberry-business-basic";
  const previous = initialSnapshot.data();
  if (orderCheckout && previous?.planId === selectedPlanId &&
      previous.razorpaySubscriptionStatus === "created" &&
      previous.razorpaySubscriptionId?.startsWith("sub_") &&
      !previous.razorpayPaymentId) {
    const previousId = previous.razorpaySubscriptionId;
    const path = `/subscriptions/${encodeURIComponent(previousId)}`;
    const legacy = await razorpayRequest(path);
    if (legacy.id === previousId && Number(legacy.paid_count) === 0 &&
        ["created", "cancelled"].includes(legacy.status)) {
      const cancelled = legacy.status === "cancelled" ? legacy :
        await razorpayRequest(`${path}/cancel`, "POST", {cancel_at_cycle_end: false});
      if (cancelled.id === previousId && cancelled.status === "cancelled" &&
          Number(cancelled.paid_count) === 0) {
        await db.runTransaction(async (transaction) => {
          const current = (await transaction.get(refs.customerSubscriptionRef)).data();
          if (current?.razorpaySubscriptionId !== previousId || current.razorpayPaymentId) return;
          const values = {
            subscriptionStatus: "cancelled",
            razorpaySubscriptionStatus: "cancelled",
            paymentStatus: "failed",
            paymentVerificationStatus: "failed",
          };
          transaction.set(refs.customerSubscriptionRef, values, {merge: true});
          transaction.set(refs.businessSubscriptionRef, values, {merge: true});
        });
      }
    }
  }
  const currentSnapshot = orderCheckout ? await refs.customerSubscriptionRef.get() : initialSnapshot;
  const existing = currentSnapshot.exists ? currentSnapshot.data() : {};
  const disposition = merchantSubscriptionCreationDisposition(
    currentSnapshot.exists ? existing : null,
    {
      businessId,
      planId: selectedPlanId,
      billingPeriod,
      amountPaise,
    },
  );
  if (disposition.type === "active") {
    return {
      active: true,
      expiresAt: dateValue(disposition.expiresAt)?.toISOString() ?? null,
    };
  }
  const resumeCheckout = async (disposition) => {
    const status = await refreshSubscriptionStatus({
      auth: request.auth, data: {businessId, subscriptionId: disposition.subscriptionId},
    });
    if (status.active) return status;
    if (status.status !== "created" && !(status.status === "failed" && status.retryable)) {
      throw new HttpsError("failed-precondition", "Payment verification is still in progress.", {
        reason: "existing-subscription",
      });
    }
    return {
      active: false,
      amount: disposition.amountPaise,
      currency: "INR",
      keyId: RAZORPAY_KEY_ID.value(),
      subscriptionId: disposition.subscriptionId,
      businessId,
      billingPeriod,
    };
  };
  if (disposition.type === "reuse") return resumeCheckout(disposition);
  if (disposition.type === "blocked") {
    const message = disposition.reason === "unresolved"
      ? "An existing subscription or payment for this business is still being verified. Try again after its status is confirmed."
      : "The existing membership status for this business could not be verified. Contact support before trying again.";
    throw new HttpsError("failed-precondition", message, {reason: "existing-subscription"});
  }

  const razorpayPlanId = orderCheckout ? "basic-order" : await getOrCreateRazorpayPlan({
    businessId,
    businessName: business.name || "Business",
    period: billingPeriod,
    amountPaise,
  });
  const creationId = crypto.randomUUID();
  const start = await db.runTransaction(async (transaction) => {
    const current = await transaction.get(refs.customerSubscriptionRef);
    const currentData = current.exists ? current.data() : {};
    const currentDisposition = merchantSubscriptionCreationDisposition(
      current.exists ? currentData : null,
      {
        businessId,
        planId: selectedPlanId,
        billingPeriod,
        amountPaise,
      },
    );
    if (currentDisposition.type === "active") {
      return {type: "active", expiry: currentDisposition.expiresAt};
    }
    if (currentDisposition.type === "reuse") {
      return {
        type: "reuse",
        subscriptionId: currentDisposition.subscriptionId,
        amountPaise: currentDisposition.amountPaise,
      };
    }
    if (currentDisposition.type === "blocked") {
      return {type: "blocked", reason: currentDisposition.reason};
    }
    if (currentData.creationId) {
      return {type: "locked"};
    }
    if (
      currentData.razorpaySubscriptionId &&
      currentData.razorpaySubscriptionId !== currentData.lastArchivedSubscriptionId
    ) {
      transaction.set(
        refs.customerSubscriptionRef
          .collection("subscriptionHistory")
          .doc(currentData.razorpaySubscriptionId),
        {
          ...currentData,
          archivedAt: FieldValue.serverTimestamp(),
        },
      );
    }
    const values = {
      customerId: uid,
      businessId,
      businessName: business.name || "",
      planId: selectedPlanId,
      planName,
      billingPeriod,
      amountInr: priceInr,
      amountPaise,
      manualRenewal,
      currency: "INR",
      subscriptionStatus: "payment_pending",
      paymentStatus: "pending",
      paymentVerificationStatus: "pending",
      razorpayPlanId,
      razorpaySubscriptionStatus: "creating",
      authorizationPaymentId: FieldValue.delete(),
      lastFailedPaymentId: FieldValue.delete(),
      ...(orderCheckout ? {
        razorpayPaymentId: FieldValue.delete(),
        expiresAt: FieldValue.delete(),
        nextRenewalAt: FieldValue.delete(),
      } : {}),
      creationId,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    transaction.set(refs.customerSubscriptionRef, values, {merge: true});
    transaction.set(refs.businessSubscriptionRef, values, {merge: true});
    transaction.set(
      refs.customerRef.collection("businessMemberships").doc(businessId),
      {
        businessId,
        businessName: business.name || "",
        customerId: uid,
        planId: selectedPlanId,
        billingPeriod,
        subscriptionStatus: "payment_pending",
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    return {type: "create"};
  });
  if (start.type === "active") {
    return {
      active: true,
      expiresAt: dateValue(start.expiry)?.toISOString() ?? null,
    };
  }
  if (start.type === "reuse") return resumeCheckout(start);
  if (start.type === "locked") {
    throw new HttpsError(
      "unavailable",
      "Your subscription checkout is being prepared. Try again shortly.",
    );
  }
  if (start.type === "blocked") {
    throw new HttpsError(
      "failed-precondition",
      "An existing subscription or payment for this business is still being verified. Try again after its status is confirmed.",
    );
  }

  let razorpaySubscription;
  try {
    razorpaySubscription = orderCheckout
      ? await razorpayRequest("/orders", "POST", {
        amount: amountPaise,
        currency: "INR",
        receipt: creationId,
      })
      : await razorpayRequest("/subscriptions", "POST", {
      plan_id: razorpayPlanId,
      total_count: manualRenewal ? 1 : BILLING_CYCLES[billingPeriod],
      quantity: 1,
      customer_notify: false,
      notes: {
        customerId: uid,
        businessId,
        billingPeriod,
        planId: selectedPlanId,
        planPricePaise: String(amountPaise),
      },
    });
    if (typeof razorpaySubscription.id !== "string" ||
        (orderCheckout && (!razorpaySubscription.id.startsWith("order_") ||
          razorpaySubscription.amount !== amountPaise || razorpaySubscription.currency !== "INR"))) {
      razorpaySubscription = null;
      throw new Error("Razorpay did not return the expected checkout reference.");
    }
    await db.runTransaction(async (transaction) => {
      const current = await transaction.get(refs.customerSubscriptionRef);
      if (!current.exists || current.data().creationId !== creationId) {
        throw new Error("The subscription creation attempt is no longer current.");
      }
      const values = {
        razorpaySubscriptionId: razorpaySubscription.id,
        razorpaySubscriptionStatus: razorpaySubscription.status || "created",
        razorpayPlanId,
        subscriptionStatus: "payment_pending",
        paymentStatus: "pending",
        paymentVerificationStatus: "pending",
        creationId: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      };
      transaction.set(refs.customerSubscriptionRef, values, {merge: true});
      transaction.set(refs.businessSubscriptionRef, values, {merge: true});
    });
    return {
      active: false,
      amount: amountPaise,
      currency: "INR",
      keyId: RAZORPAY_KEY_ID.value(),
      subscriptionId: razorpaySubscription.id,
      businessId,
      billingPeriod,
    };
  } catch (error) {
    if (razorpaySubscription?.id) {
      const tracked = {
        razorpaySubscriptionId: razorpaySubscription.id,
        razorpaySubscriptionStatus: razorpaySubscription.status || "created",
        razorpayPlanId,
        subscriptionStatus: "payment_pending",
        paymentStatus: "pending",
        paymentVerificationStatus: "pending",
        creationId: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      };
      try {
        await refs.customerSubscriptionRef.set(tracked, {merge: true});
        await refs.businessSubscriptionRef.set(tracked, {merge: true});
        await refs.customerRef
          .collection("businessMemberships")
          .doc(businessId)
          .set(
            {
              businessId,
              businessName: business.name || "",
              customerId: uid,
              planId: selectedPlanId,
              billingPeriod,
              subscriptionStatus: "payment_pending",
              updatedAt: FieldValue.serverTimestamp(),
            },
            {merge: true},
          );
        logger.warn(
          "Subscription response persisted after its initial database write failed.",
          {uid, businessId, subscriptionId: razorpaySubscription.id},
        );
        return {
          active: false,
          amount: amountPaise,
          currency: "INR",
          keyId: RAZORPAY_KEY_ID.value(),
          subscriptionId: razorpaySubscription.id,
          businessId,
          billingPeriod,
        };
      } catch (trackingError) {
        logger.error("Could not persist the created Razorpay subscription.", {
          uid,
          businessId,
          subscriptionId: razorpaySubscription.id,
          error: trackingError.message,
        });
      }
    } else if (
      [400, 401, 403, 404, 422].includes(error.razorpayStatusCode)
    ) {
      const failed = {
        subscriptionStatus: "payment_failed",
        paymentStatus: "failed",
        paymentVerificationStatus: "failed",
        razorpaySubscriptionStatus: "failed",
        creationId: FieldValue.delete(),
        lastPaymentError: error.message,
        updatedAt: FieldValue.serverTimestamp(),
      };
      await refs.customerSubscriptionRef.set(failed, {merge: true});
      await refs.businessSubscriptionRef.set(failed, {merge: true});
    }
    logger.error("Could not create Razorpay merchant subscription.", {
      uid,
      businessId,
      billingPeriod,
      error: error.message,
    });
    throw new HttpsError("unavailable", "Could not start the recurring payment.");
  }
}

function subscriptionPeriod(subscription, billingPeriod) {
  const start = Number(subscription.current_start);
  const end = Number(subscription.current_end);
  if (!Number.isSafeInteger(end) || end <= 0) return null;
  const startedAt = Number.isSafeInteger(start) && start > 0
    ? new Date(start * 1000)
    : new Date();
  const expiresAt = new Date(end * 1000);
  if (expiresAt <= startedAt) return null;
  return {startedAt, expiresAt, billingPeriod};
}

async function loadSubscriptionRecord(subscriptionId) {
  const snapshot = await db
    .collection("subscriptions")
    .where("razorpaySubscriptionId", "==", subscriptionId)
    .limit(1)
    .get();
  if (snapshot.empty) return null;
  const document = snapshot.docs[0];
  return {ref: document.ref, data: document.data()};
}

async function processCapturedRecurringPayment({record, payment, subscription, linkedSubscriptionId}) {
  const {ref: customerSubscriptionRef, data: existing} = record;
  const uid = existing.customerId;
  const businessId = existing.businessId;
  const refs = refsFor(businessId, uid);
  const amountPaise = existing.amountPaise;
  if (
    payment.status !== "captured" ||
    Number(payment.amount_refunded ?? 0) !== 0 ||
    payment.amount !== amountPaise ||
    payment.currency !== "INR" ||
    (payment.subscription_id ?? linkedSubscriptionId) !== existing.razorpaySubscriptionId ||
    subscription.id !== existing.razorpaySubscriptionId ||
    subscription.plan_id !== existing.razorpayPlanId
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Razorpay has not confirmed the configured recurring plan payment.",
    );
  }
  const period = subscriptionPeriod(subscription, existing.billingPeriod);
  if (!period) {
    throw new HttpsError(
      "failed-precondition",
      "Razorpay did not return a valid billing period.",
    );
  }

  const paymentReceiptRef = db.collection("paymentReceipts").doc(payment.id);
  const paymentHistoryRef = customerSubscriptionRef
    .collection("paymentHistory")
    .doc(payment.id);
  const businessHistoryRef = refs.businessSubscriptionRef
    .collection("paymentHistory")
    .doc(payment.id);
  const transactionRef = db.collection("transactions").doc(payment.id);

  const outcome = await db.runTransaction(async (transaction) => {
    const [currentSnapshot, receiptSnapshot] = await Promise.all([
      transaction.get(customerSubscriptionRef),
      transaction.get(paymentReceiptRef),
    ]);
    if (!currentSnapshot.exists) {
      throw new HttpsError("not-found", "The subscription record was not found.");
    }
    if (receiptSnapshot.exists) {
      const receipt = receiptSnapshot.data();
      if (
        receipt.customerId !== uid ||
        receipt.businessId !== businessId ||
        receipt.razorpaySubscriptionId !== subscription.id ||
        receipt.razorpayPaymentId !== payment.id
      ) {
        throw new HttpsError("already-exists", "This payment was already processed.");
      }
    }
    if (receiptSnapshot.exists && receiptSnapshot.data().status !== "failed") {
      const current = currentSnapshot.data();
      if (current.razorpaySubscriptionId === subscription.id &&
          current.razorpayPaymentId === payment.id &&
          ["payment_pending", "active", "past_due"].includes(current.subscriptionStatus) &&
          (current.paymentVerificationStatus !== "verified" ||
            current.subscriptionStatus === "payment_pending")) {
        const restored = {
          subscriptionStatus: "active",
          paymentStatus: "captured",
          paymentVerificationStatus: "verified",
          razorpaySubscriptionStatus: subscription.status || "active",
          updatedAt: FieldValue.serverTimestamp(),
        };
        transaction.set(customerSubscriptionRef, restored, {merge: true});
        transaction.set(refs.businessSubscriptionRef, restored, {merge: true});
        return {
          processed: false,
          active: isActiveMerchantSubscription({...current, ...restored}, businessId),
          expiresAt: current.expiresAt,
        };
      }
      return {
        processed: false,
        active: isActiveMerchantSubscription(current, businessId),
        expiresAt: current.expiresAt,
      };
    }
    const current = currentSnapshot.data();
    if (current.razorpaySubscriptionId !== subscription.id) {
      throw new HttpsError("permission-denied", "This subscription is no longer current.");
    }
    const values = {
      subscriptionStatus: "active",
      paymentStatus: "captured",
      paymentVerificationStatus: "verified",
      razorpaySubscriptionStatus: subscription.status || "active",
      razorpayPaymentId: payment.id,
      lastPaymentId: payment.id,
      paidCount: Number(subscription.paid_count) || 0,
      renewalCount:
        (Number.isSafeInteger(current.renewalCount) ? current.renewalCount : 0) +
        (current.razorpayPaymentId ? 1 : 0),
      startedAt: Timestamp.fromDate(period.startedAt),
      expiresAt: Timestamp.fromDate(period.expiresAt),
      nextRenewalAt: current.manualRenewal ? null : Timestamp.fromDate(period.expiresAt),
      cancelAtCycleEnd: subscription.has_scheduled_changes === true &&
        subscription.change_scheduled_at != null,
      updatedAt: FieldValue.serverTimestamp(),
      lastPaymentError: FieldValue.delete(),
    };
    transaction.set(customerSubscriptionRef, values, {merge: true});
    transaction.set(refs.businessSubscriptionRef, values, {merge: true});
    transaction.set(
      refs.customerRef.collection("businessMemberships").doc(businessId),
      {
        businessId,
        businessName: current.businessName || "",
        customerId: uid,
        planId: current.planId,
        billingPeriod: current.billingPeriod,
        subscriptionStatus: "active",
        paymentVerificationStatus: "verified",
        expiresAt: Timestamp.fromDate(period.expiresAt),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(paymentReceiptRef, {
      customerId: uid,
      businessId,
      razorpaySubscriptionId: subscription.id,
      razorpayPaymentId: payment.id,
      amountPaise,
      currency: "INR",
      status: "verified",
      createdAt: FieldValue.serverTimestamp(),
    });
    const history = {
      customerId: uid,
      businessId,
      planId: current.planId,
      planName: current.planName,
      businessName: current.businessName,
      billingPeriod: current.billingPeriod,
      amountPaise,
      currency: "INR",
      paymentMethod: payment.method ?? null,
      paymentStatus: "captured",
      paymentVerificationStatus: "verified",
      razorpaySubscriptionId: subscription.id,
      razorpayPaymentId: payment.id,
      periodStartedAt: Timestamp.fromDate(period.startedAt),
      periodEndsAt: Timestamp.fromDate(period.expiresAt),
      createdAt: FieldValue.serverTimestamp(),
    };
    transaction.set(paymentHistoryRef, history);
    transaction.set(businessHistoryRef, history);
    transaction.set(transactionRef, {
      customerId: uid,
      businessId,
      subscriptionId: customerSubscriptionRef.id,
      planId: current.planId,
      planName: current.planName,
      businessName: current.businessName,
      type: "merchant_subscription",
      amountPaise,
      currency: "INR",
      paymentMethod: history.paymentMethod,
      status: "captured",
      paymentVerificationStatus: "verified",
      razorpayPaymentId: payment.id,
      razorpaySubscriptionId: subscription.id,
      createdAt: FieldValue.serverTimestamp(),
    });
    return {
      processed: true,
      active: true,
      expiresAt: Timestamp.fromDate(period.expiresAt),
    };
  });

  if (outcome.processed) {
    await sendCustomerNotification({
      uid,
      notificationId: `subscription_payment_${payment.id}`,
      title: "Subscription payment successful",
      body: `Your ${existing.billingPeriod} membership at ${existing.businessName || "this business"} has been renewed.`,
      type: "subscription_payment_succeeded",
      data: {businessId, subscriptionId: customerSubscriptionRef.id},
    });
  }
  return {
    active: outcome.active,
    expiresAt: outcome.expiresAt?.toDate?.().toISOString() ?? null,
    duplicate: !outcome.processed,
  };
}

async function recordFailedRecurringPayment(record, payment) {
  const {ref, data} = record;
  const uid = data.customerId;
  const businessId = data.businessId;
  const refs = refsFor(businessId, uid);
  const historyRef = ref.collection("paymentHistory").doc(payment.id);
  const businessHistoryRef = refs.businessSubscriptionRef
    .collection("paymentHistory")
    .doc(payment.id);
  const transactionRef = db.collection("transactions").doc(payment.id);
  const receiptRef = db.collection("paymentReceipts").doc(payment.id);

  const recorded = await db.runTransaction(async (transaction) => {
    const [receipt, current] = await Promise.all([
      transaction.get(receiptRef),
      transaction.get(ref),
    ]);
    if (receipt.exists || !current.exists) return;
    const currentData = current.data();
    if (currentData.razorpaySubscriptionId !== data.razorpaySubscriptionId) return;
    const values = {
      customerId: uid,
      businessId,
      planId: data.billingPeriod,
      planName: data.planName,
      businessName: data.businessName,
      billingPeriod: data.billingPeriod,
      amountPaise: data.amountPaise,
      currency: "INR",
      paymentMethod: payment.method ?? null,
      paymentStatus: "failed",
      paymentVerificationStatus: "failed",
      razorpaySubscriptionId: data.razorpaySubscriptionId,
      razorpayPaymentId: payment.id,
      failureReason: payment.error_description || payment.error_reason || "Payment failed",
      createdAt: FieldValue.serverTimestamp(),
    };
    transaction.set(historyRef, values);
    transaction.set(businessHistoryRef, values);
    transaction.set(transactionRef, {
      ...values,
      subscriptionId: ref.id,
      type: "merchant_subscription",
    });
    transaction.set(receiptRef, {
      customerId: uid,
      businessId,
      razorpaySubscriptionId: data.razorpaySubscriptionId,
      razorpayPaymentId: payment.id,
      status: "failed",
      createdAt: FieldValue.serverTimestamp(),
    });
    const hasVerifiedPayment =
      currentData.paymentVerificationStatus === "verified" && currentData.razorpayPaymentId;
    transaction.set(
      ref,
      {
        lastPaymentError: values.failureReason,
        lastFailedPaymentId: payment.id,
        ...(hasVerifiedPayment ? {} : {paymentStatus: "failed"}),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    return true;
  });
  if (!recorded) return;
  await sendCustomerNotification({
    uid,
    notificationId: `subscription_payment_failed_${payment.id}`,
    title: "Subscription payment failed",
    body: `We could not renew your membership at ${data.businessName || "this business"}. Update your payment method or contact the business.`,
    type: "subscription_payment_failed",
    data: {businessId, subscriptionId: ref.id},
  });
}

async function verifySubscriptionPayment(request) {
  const uid = requireCustomer(request);
  const {businessId, subscriptionId, paymentId, signature} = request.data ?? {};
  if (
    typeof businessId !== "string" ||
    typeof subscriptionId !== "string" ||
    typeof paymentId !== "string"
  ) {
    throw new HttpsError("invalid-argument", "Payment verification data is incomplete.");
  }
  const refs = refsFor(businessId, uid);
  const snapshot = await refs.customerSubscriptionRef.get();
  if (
    !snapshot.exists ||
    snapshot.data().customerId !== uid ||
    snapshot.data().businessId !== businessId ||
    snapshot.data().razorpaySubscriptionId !== subscriptionId
  ) {
    throw new HttpsError("permission-denied", "This subscription is not yours.");
  }
  if (subscriptionId.startsWith("order_")) {
    if (!verifyCheckoutSignature(subscriptionId, paymentId, signature, RAZORPAY_KEY_SECRET.value())) {
      throw new HttpsError("permission-denied", "Razorpay order signature is invalid.");
    }
    return verifyBasicOrderPayment({ref: refs.customerSubscriptionRef, data: snapshot.data()}, paymentId);
  }
  if (
    !verifySubscriptionSignature(
      paymentId,
      snapshot.data().razorpaySubscriptionId,
      signature,
      RAZORPAY_KEY_SECRET.value(),
    )
  ) {
    throw new HttpsError("permission-denied", "Razorpay subscription signature is invalid.");
  }
  const [payment, subscription] = await Promise.all([
    razorpayRequest(`/payments/${encodeURIComponent(paymentId)}`),
    razorpayRequest(`/subscriptions/${encodeURIComponent(subscriptionId)}`),
  ]);
  if (payment.id !== paymentId || subscription.id !== subscriptionId ||
      (payment.subscription_id != null && payment.subscription_id !== subscriptionId)) {
    throw new HttpsError("failed-precondition", "Razorpay payment does not match this subscription.");
  }
  if (payment.status === "refunded" || Number(payment.amount_refunded ?? 0) > 0) {
    return {active: false, retryable: false, status: "refunded"};
  }
  if (
    payment.status === "captured" &&
    payment.amount === snapshot.data().amountPaise &&
    payment.currency === "INR"
  ) {
    return processCapturedRecurringPayment({
      record: {ref: refs.customerSubscriptionRef, data: snapshot.data()},
      payment,
      subscription,
      linkedSubscriptionId: subscriptionId,
    });
  }

  return db.runTransaction(async (transaction) => {
    const latest = (await transaction.get(refs.customerSubscriptionRef)).data();
    if (!latest || latest.razorpaySubscriptionId !== subscriptionId) {
      throw new HttpsError("failed-precondition", "This subscription is no longer current.");
    }
    if (latest.paymentVerificationStatus === "verified" && latest.razorpayPaymentId) {
      return {
        active: isActiveMerchantSubscription(latest, businessId),
        paymentId: latest.razorpayPaymentId,
      };
    }
    const values = {
      authorizationPaymentId: paymentId,
      razorpaySubscriptionStatus: subscription.status || "authenticated",
      paymentStatus: "pending",
      paymentVerificationStatus: "authorization_verified",
      updatedAt: FieldValue.serverTimestamp(),
    };
    transaction.set(refs.customerSubscriptionRef, values, {merge: true});
    transaction.set(refs.businessSubscriptionRef, values, {merge: true});
    return {active: false, status: "payment_pending"};
  });
}

async function verifyBasicOrderPayment(record, paymentId) {
  const {razorpaySubscriptionId: orderId, amountPaise, planId} = record.data;
  if (planId !== "subberry-business-basic" || amountPaise !== 10000) {
    throw new HttpsError("failed-precondition", "This is not a Basic subscription order.");
  }
  const paymentPath = `/payments/${encodeURIComponent(paymentId)}`;
  let payment = await razorpayRequest(paymentPath);
  const matches = (value) => value.id === paymentId && value.order_id === orderId &&
    value.amount === amountPaise && value.currency === "INR";
  if (!matches(payment)) {
    throw new HttpsError("failed-precondition", "Razorpay payment does not match the order.");
  }
  if (payment.status === "authorized") {
    try {
      payment = await razorpayRequest(`${paymentPath}/capture`, "POST", {
        amount: amountPaise, currency: "INR",
      });
    } catch (error) {
      payment = await razorpayRequest(paymentPath);
      if (payment.status !== "captured") throw error;
    }
  }
  if (!matches(payment) || payment.status !== "captured" || Number(payment.amount_refunded ?? 0) !== 0) {
    return {active: false, retryable: payment.status === "failed", status: payment.status};
  }
  const start = Number(payment.created_at);
  if (!Number.isSafeInteger(start) || start <= 0) {
    throw new HttpsError("failed-precondition", "Razorpay did not return the payment date.");
  }
  const result = await processCapturedRecurringPayment({
    record,
    payment,
    linkedSubscriptionId: orderId,
    subscription: {
      id: orderId, plan_id: "basic-order", status: "completed",
      current_start: start, current_end: start + 30 * 86400, paid_count: 1,
    },
  });
  return {...result, paymentId};
}

Object.defineProperty(exports, "reconcileCustomerBasicOrder", {
  value: async (orderId, paymentId) => {
    const record = await loadSubscriptionRecord(orderId);
    if (!record || record.data.planId !== "subberry-business-basic") return false;
    await verifyBasicOrderPayment(record, paymentId);
    return true;
  },
});

async function refreshSubscriptionStatus(request) {
  const uid = requireCustomer(request);
  const {businessId, subscriptionId} = request.data ?? {};
  if (
    typeof businessId !== "string" || !businessId.trim() ||
    typeof subscriptionId !== "string" || !subscriptionId.trim()
  ) {
    throw new HttpsError("invalid-argument", "Subscription details are incomplete.");
  }

  const refs = refsFor(businessId, uid);
  const snapshot = await refs.customerSubscriptionRef.get();
  if (
    !snapshot.exists ||
    snapshot.data().customerId !== uid ||
    snapshot.data().businessId !== businessId ||
    snapshot.data().razorpaySubscriptionId !== subscriptionId
  ) {
    throw new HttpsError("permission-denied", "This subscription is not yours.");
  }
  const current = snapshot.data();
  if (subscriptionId.startsWith("order_")) {
    if (current.paymentVerificationStatus === "verified") {
      return {active: isActiveMerchantSubscription(current, businessId), paymentId: current.razorpayPaymentId};
    }
    const response = await razorpayRequest(`/orders/${encodeURIComponent(subscriptionId)}/payments`);
    if (!Array.isArray(response.items)) {
      throw new HttpsError("unavailable", "Razorpay order payments could not be checked.");
    }
    const payments = response.items.filter((item) => item.order_id === subscriptionId);
    const payment = payments.find((item) => item.status === "captured") ??
      payments.find((item) => item.status === "authorized");
    if (payment) return verifyBasicOrderPayment({ref: refs.customerSubscriptionRef, data: current}, payment.id);
    const latest = (await refs.customerSubscriptionRef.get()).data();
    if (latest?.razorpaySubscriptionId !== subscriptionId) {
      throw new HttpsError("failed-precondition", "This order is no longer current.");
    }
    if (latest.paymentVerificationStatus === "verified") {
      return {active: isActiveMerchantSubscription(latest, businessId), paymentId: latest.razorpayPaymentId};
    }
    const failed = payments.length > 0 && payments.every((item) => item.status === "failed");
    const status = failed ? "failed" : payments.length === 0 ? "created" : "pending";
    return {active: false, retryable: failed, status};
  }
  const subscription = await razorpayRequest(
    `/subscriptions/${encodeURIComponent(subscriptionId)}`,
  );
  if (
    subscription.id !== subscriptionId ||
    subscription.plan_id !== current.razorpayPlanId
  ) {
    throw new HttpsError("failed-precondition", "Razorpay returned a different subscription.");
  }

  const saveIfStillUnverified = async (values) => db.runTransaction(async (transaction) => {
    const latest = await transaction.get(refs.customerSubscriptionRef);
    if (!latest.exists) {
      throw new HttpsError("not-found", "The subscription record was not found.");
    }
    const latestData = latest.data();
    if (latestData.razorpaySubscriptionId !== subscriptionId) {
      throw new HttpsError("failed-precondition", "This subscription is no longer current.");
    }
    if (
      latestData.paymentVerificationStatus === "verified" &&
      typeof latestData.razorpayPaymentId === "string" &&
      latestData.razorpayPaymentId
    ) {
      return {active: isActiveMerchantSubscription(latestData, businessId), paymentId: latestData.razorpayPaymentId};
    }
    if (subscription.status === "created" &&
        latestData.paymentVerificationStatus === "authorization_verified") {
      return {active: false, status: "payment_pending"};
    }
    transaction.set(refs.customerSubscriptionRef, values, {merge: true});
    transaction.set(refs.businessSubscriptionRef, values, {merge: true});
    return {active: false};
  });

  // Reconcile a successful payment even if its client callback or webhook was delayed.
  const invoicesResponse = await razorpayRequest(
    `/invoices?subscription_id=${encodeURIComponent(subscriptionId)}&count=100`,
  );
  const paidInvoices = (Array.isArray(invoicesResponse.items)
    ? invoicesResponse.items
    : []).filter((invoice) =>
    invoice.status === "paid" && typeof invoice.payment_id === "string",
  );
  for (const invoice of paidInvoices) {
    const payment = await razorpayRequest(
      `/payments/${encodeURIComponent(invoice.payment_id)}`,
    );
    if (
      payment.status === "captured" &&
      Number(payment.amount_refunded ?? 0) === 0 &&
      payment.id === invoice.payment_id &&
      (payment.subscription_id === subscriptionId ||
        (payment.subscription_id == null && typeof invoice.id === "string" &&
          payment.invoice_id === invoice.id &&
          (invoice.subscription_id == null || invoice.subscription_id === subscriptionId)))
    ) {
      const result = await processCapturedRecurringPayment({
        record: {ref: refs.customerSubscriptionRef, data: current},
        payment,
        subscription,
        linkedSubscriptionId: subscriptionId,
      });
      if (result.active) return {...result, paymentId: payment.id};
    }
  }

  if (subscription.status === "created" && Number(subscription.paid_count) === 0) {
    const failed = current.paymentStatus === "failed" &&
      typeof current.lastFailedPaymentId === "string" && !current.authorizationPaymentId;
    const values = {
      subscriptionStatus: "payment_pending",
      paymentStatus: failed ? "failed" : "pending",
      paymentVerificationStatus: "pending",
      razorpaySubscriptionStatus: "created",
      updatedAt: FieldValue.serverTimestamp(),
    };
    const saved = await saveIfStillUnverified(values);
    if (saved.paymentId || saved.status) return {...saved, retryable: false};
    return {active: false, retryable: failed, status: failed ? "failed" : "created"};
  }

  if (["cancelled", "completed", "expired"].includes(subscription.status) &&
      Number(subscription.paid_count) === 0) {
    const values = {
      subscriptionStatus: "payment_failed",
      paymentStatus: "failed",
      paymentVerificationStatus: "failed",
      razorpaySubscriptionStatus: subscription.status,
      updatedAt: FieldValue.serverTimestamp(),
    };
    const saved = await saveIfStillUnverified(values);
    if (saved.paymentId) return {...saved, retryable: false};
    return {active: false, retryable: true, status: subscription.status};
  }

  const values = {
    razorpaySubscriptionStatus: subscription.status || current.razorpaySubscriptionStatus,
    updatedAt: FieldValue.serverTimestamp(),
  };
  const saved = await saveIfStillUnverified(values);
  if (saved.paymentId || saved.status) return {...saved, retryable: false};
  return {active: false, retryable: false, status: subscription.status || "unknown"};
}

async function cancelSubscription(request) {
  const uid = requireCustomer(request);
  const {businessId} = request.data ?? {};
  if (typeof businessId !== "string" || !businessId.trim()) {
    throw new HttpsError("invalid-argument", "Choose a valid business.");
  }
  const refs = refsFor(businessId, uid);
  const snapshot = await refs.customerSubscriptionRef.get();
  if (!snapshot.exists || snapshot.data().customerId !== uid) {
    throw new HttpsError("not-found", "Your business subscription was not found.");
  }
  const current = snapshot.data();
  if (!current.razorpaySubscriptionId) {
    throw new HttpsError("failed-precondition", "This subscription cannot be cancelled.");
  }
  if (!["active", "past_due", "authenticated", "pending"].includes(
    current.razorpaySubscriptionStatus,
  )) {
    return {status: current.subscriptionStatus, alreadyCancelled: true};
  }
  const result = await razorpayRequest(
    `/subscriptions/${encodeURIComponent(current.razorpaySubscriptionId)}/cancel`,
    "POST",
    {cancel_at_cycle_end: true},
  );
  const values = {
    cancelAtCycleEnd: true,
    cancelRequestedAt: FieldValue.serverTimestamp(),
    cancellationDate: current.expiresAt ?? null,
    razorpaySubscriptionStatus: result.status || current.razorpaySubscriptionStatus,
    subscriptionStatus: isActiveMerchantSubscription(current, businessId)
      ? "active"
      : "cancelled",
    updatedAt: FieldValue.serverTimestamp(),
  };
  await refs.customerSubscriptionRef.set(values, {merge: true});
  await refs.businessSubscriptionRef.set(values, {merge: true});
  await sendCustomerNotification({
    uid,
    notificationId: `subscription_cancel_${current.razorpaySubscriptionId}`,
    title: "Subscription cancellation scheduled",
    body: "Your membership remains available through the current paid period and will not renew again.",
    type: "subscription_cancelled",
    data: {businessId, subscriptionId: refs.customerSubscriptionRef.id},
  });
  return {status: values.subscriptionStatus, expiresAt: current.expiresAt?.toDate?.().toISOString() ?? null};
}

exports.createSubscription = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  createSubscription,
);

exports.verifySubscription = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  verifySubscriptionPayment,
);

exports.refreshSubscriptionStatus = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  refreshSubscriptionStatus,
);

exports.cancelSubscription = onCall(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
  },
  cancelSubscription,
);

exports.handleRazorpayWebhook = onRequest(
  {
    region: "us-central1",
    secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET, RAZORPAY_WEBHOOK_SECRET],
  },
  async (request, response) => {
    if (
      !verifyWebhookSignature(
        request.rawBody,
        request.get("x-razorpay-signature"),
        RAZORPAY_WEBHOOK_SECRET.value(),
      )
    ) {
      response.status(400).send("Invalid webhook signature.");
      return;
    }
    const event = request.body?.event;
    const subscriptionEntity =
      request.body?.payload?.subscription?.entity ??
      request.body?.payload?.subscription?.subscription;
    const paymentEntity = request.body?.payload?.payment?.entity;
    const orderId = event === "payment.captured" ? paymentEntity?.order_id : null;
    const subscriptionId =
      subscriptionEntity?.id ?? paymentEntity?.subscription_id ?? orderId;
    if (!subscriptionId) {
      response.status(200).send("ignored");
      return;
    }
    const record = await loadSubscriptionRecord(subscriptionId);
    if (!record) {
      response.status(orderId ? 200 : 500).send("Subscription is not registered.");
      return;
    }
    try {
      if (orderId === subscriptionId && paymentEntity?.id) {
        await verifyBasicOrderPayment(record, paymentEntity.id);
      } else if (event === "subscription.charged" && paymentEntity?.id) {
        const [payment, subscription] = await Promise.all([
          razorpayRequest(`/payments/${encodeURIComponent(paymentEntity.id)}`),
          razorpayRequest(`/subscriptions/${encodeURIComponent(subscriptionId)}`),
        ]);
        if (payment.id !== paymentEntity.id) {
          throw new Error("Razorpay returned a different payment.");
        }
        await processCapturedRecurringPayment({
          record, payment, subscription, linkedSubscriptionId: subscriptionId,
        });
      } else if (event === "payment.failed" && paymentEntity?.id) {
        await recordFailedRecurringPayment(record, paymentEntity);
      } else if (
        [
          "subscription.authenticated",
          "subscription.activated",
          "subscription.pending",
          "subscription.halted",
          "subscription.cancelled",
          "subscription.completed",
        ].includes(event)
      ) {
        const subscription = await razorpayRequest(
          `/subscriptions/${encodeURIComponent(subscriptionId)}`,
        );
        const status = event === "subscription.halted" ||
            event === "subscription.pending"
          ? "past_due"
          : event === "subscription.cancelled" ||
              (event === "subscription.completed" && !record.data.manualRenewal)
            ? "cancelled"
            : null;
        const values = {
          razorpaySubscriptionStatus: subscription.status || event.split(".")[1],
          ...(status == null ? {} : {subscriptionStatus: status}),
          updatedAt: FieldValue.serverTimestamp(),
        };
        await db.runTransaction(async (transaction) => {
          const latest = (await transaction.get(record.ref)).data();
          if (latest?.razorpaySubscriptionId !== subscriptionId) return;
          if (subscription.status && subscription.status !== event.split(".")[1]) {
            delete values.subscriptionStatus;
          }
          transaction.set(record.ref, values, {merge: true});
          transaction.set(
            refsFor(record.data.businessId, record.data.customerId).businessSubscriptionRef,
            values,
            {merge: true},
          );
        });
      }
    } catch (error) {
      logger.error("Razorpay subscription webhook processing failed.", {
        event,
        subscriptionId,
        error: error.message,
      });
      response.status(500).send("Subscription event could not be processed.");
      return;
    }
    response.status(200).send("ok");
  },
);
