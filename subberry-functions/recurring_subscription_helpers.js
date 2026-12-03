const crypto = require("node:crypto");

const BILLING_CYCLES = Object.freeze({monthly: 120, yearly: 10});

function merchantSubscriptionDocumentId(businessId, customerId) {
  return `merchant_${crypto
    .createHash("sha256")
    .update(`${businessId}|${customerId}`)
    .digest("hex")}`;
}

function timestampMilliseconds(value) {
  if (value instanceof Date) return value.getTime();
  if (value && typeof value.toDate === "function") {
    const date = value.toDate();
    return date instanceof Date ? date.getTime() : null;
  }
  if (typeof value === "number") return value;
  if (typeof value === "string") {
    const date = Date.parse(value);
    return Number.isFinite(date) ? date : null;
  }
  return null;
}

function merchantSubscriptionCreationDisposition(
  subscription,
  {
    businessId,
    planId,
    billingPeriod,
    amountPaise,
    now = Date.now(),
  },
) {
  if (!subscription) return {type: "create"};
  if (subscription.businessId !== businessId) {
    return {type: "blocked", reason: "unknown"};
  }

  const expiry = timestampMilliseconds(subscription.expiresAt);
  const currentTime = timestampMilliseconds(now) ?? Date.now();
  const hasSubscriptionId =
    typeof subscription.razorpaySubscriptionId === "string" &&
    subscription.razorpaySubscriptionId.length > 0;
  const hasVerifiedPaidValidity =
    hasSubscriptionId &&
    subscription.paymentVerificationStatus === "verified" &&
    typeof subscription.razorpayPaymentId === "string" &&
    subscription.razorpayPaymentId.length > 0 &&
    expiry !== null &&
    expiry > currentTime;
  if (hasVerifiedPaidValidity) {
    return {type: "active", expiresAt: subscription.expiresAt};
  }

  const paymentUnresolved =
    subscription.paymentStatus === "pending" ||
    ["pending", "authorization_verified"].includes(
      subscription.paymentVerificationStatus,
    );
  const subscriptionUnresolved =
    subscription.razorpaySubscriptionStatus === "creating" ||
    ["created", "authenticated", "pending", "active", "halted", "paused"]
      .includes(subscription.razorpaySubscriptionStatus);
  if (
    subscription.creationId ||
    subscription.subscriptionStatus === "payment_pending" ||
    paymentUnresolved ||
    subscriptionUnresolved
  ) {
    const reusable =
      hasSubscriptionId &&
      ["created", "authenticated", "pending"].includes(
        subscription.razorpaySubscriptionStatus,
      ) &&
      subscription.subscriptionStatus === "payment_pending" &&
      ["pending", "authorization_verified"].includes(
        subscription.paymentVerificationStatus,
      ) &&
      subscription.planId === planId &&
      subscription.billingPeriod === billingPeriod &&
      subscription.amountPaise === amountPaise;
    return reusable
      ? {
          type: "reuse",
          subscriptionId: subscription.razorpaySubscriptionId,
          amountPaise: subscription.amountPaise,
        }
      : {type: "blocked", reason: "unresolved"};
  }

  const knownTerminalRazorpayStatus = [
    "failed",
    "cancelled",
    "completed",
  ].includes(subscription.razorpaySubscriptionStatus);
  const knownTerminalMembershipStatus = [
    "payment_failed",
    "expired",
    "cancelled",
  ].includes(subscription.subscriptionStatus) ||
    (subscription.manualRenewal === true &&
      subscription.razorpaySubscriptionStatus === "completed" &&
      expiry !== null && expiry <= currentTime);
  const nextRenewal = timestampMilliseconds(subscription.nextRenewalAt);
  const renewalPending = nextRenewal !== null && nextRenewal > currentTime;
  if (
    knownTerminalMembershipStatus &&
    !renewalPending &&
    (!hasSubscriptionId || knownTerminalRazorpayStatus) &&
    !paymentUnresolved
  ) {
    return {type: "create"};
  }

  return {type: "blocked", reason: "unknown"};
}

function isActiveMerchantSubscription(subscription, businessId, now = Date.now()) {
  const expiry = timestampMilliseconds(subscription?.expiresAt);
  const currentTime = timestampMilliseconds(now) ?? Date.now();
  const activePeriod =
    ["active", "past_due"].includes(subscription?.subscriptionStatus) ||
    (subscription?.subscriptionStatus === "cancelled" &&
      subscription?.cancelAtCycleEnd === true);
  return subscription?.businessId === businessId &&
    activePeriod &&
    subscription?.paymentVerificationStatus === "verified" &&
    typeof subscription?.razorpaySubscriptionId === "string" &&
    subscription.razorpaySubscriptionId.length > 0 &&
    typeof subscription?.razorpayPaymentId === "string" &&
    subscription.razorpayPaymentId.length > 0 &&
    expiry !== null &&
    expiry > currentTime;
}

function priceInPaise(value) {
  if (!Number.isSafeInteger(value) || value <= 0) return null;
  const paise = value * 100;
  return Number.isSafeInteger(paise) ? paise : null;
}

function configuredMembershipPlan(plan) {
  const billingPeriod =
    typeof plan?.billingPeriod === "string"
      ? plan.billingPeriod.trim().toLowerCase()
      : "";
  if (
    !plan ||
    plan.enabled !== true ||
    plan.currency !== "INR" ||
    !["monthly", "yearly"].includes(billingPeriod) ||
    !Number.isSafeInteger(plan.pricePaise) ||
    plan.pricePaise <= 0 ||
    plan.pricePaise % 100 !== 0 ||
    typeof plan.name !== "string" ||
    !plan.name.trim()
  ) {
    return null;
  }
  return {
    name: plan.name.trim(),
    billingPeriod,
    amountPaise: plan.pricePaise,
    priceInr: plan.pricePaise / 100,
  };
}

module.exports = {
  BILLING_CYCLES,
  configuredMembershipPlan,
  isActiveMerchantSubscription,
  merchantSubscriptionCreationDisposition,
  merchantSubscriptionDocumentId,
  priceInPaise,
};
