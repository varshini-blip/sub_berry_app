const crypto = require("node:crypto");
const BASIC_AMOUNT_PAISE = 10000;
const BASIC_MEMBERSHIP_VALIDITY_DAYS = 30;

function getAuthenticatedCustomerUid(request) {
  const uid = request?.auth?.uid;
  return typeof uid === "string" && uid.trim() ? uid : null;
}

function isRazorpayTestKey(keyId) {
  return typeof keyId === "string" && keyId.startsWith("rzp_test_");
}

function isExpectedBasicOrder(order, uid, expectedOrderId = order?.id) {
  return Boolean(
    order &&
      typeof order.id === "string" &&
      order.id === expectedOrderId &&
      order.amount === BASIC_AMOUNT_PAISE &&
      order.currency === "INR" &&
      order.notes?.customerId === uid &&
      order.notes?.planId === "basic",
  );
}

function isExpectedBasicCheckoutPayment(payment, orderId) {
  return Boolean(
    payment &&
      typeof payment.id === "string" &&
      payment.order_id === orderId &&
      payment.amount === BASIC_AMOUNT_PAISE &&
      payment.currency === "INR",
  );
}

function isOwnedBasicOrderAttempt(uid, orderId, subscription, attempt) {
  return Boolean(
    typeof uid === "string" &&
      uid.trim() &&
      typeof orderId === "string" &&
      subscription?.customerId === uid &&
      subscription?.planId === "basic" &&
      attempt?.customerId === uid &&
      attempt?.razorpayOrderId === orderId,
  );
}

function classifyBasicOrderReconciliation(
  order,
  payments,
  uid,
  expectedOrderId = order?.id,
) {
  if (!isExpectedBasicOrder(order, uid, expectedOrderId)) {
    return {status: "invalid_order"};
  }
  if (!Array.isArray(payments)) return {status: "unavailable"};
  if (payments.some((payment) => !isExpectedBasicCheckoutPayment(payment, order.id))) {
    return {status: "invalid_payment"};
  }

  const captured = payments.filter((payment) => payment.status === "captured");
  if (captured.length) return {status: "captured", payments: captured};

  const authorized = payments.find((payment) => payment.status === "authorized");
  if (authorized) return {status: "authorized", payment: authorized};

  if (payments.some((payment) => payment.status === "created")) {
    return {status: "processing"};
  }
  if (order.status === "paid") return {status: "processing"};
  if (["created", "attempted"].includes(order.status)) {
    return {status: "retryable"};
  }
  return {status: "processing"};
}

function createBasicOrderReceipt(uid, attemptId) {
  const digest = crypto
    .createHash("sha256")
    .update(`${uid}|${attemptId}`)
    .digest("hex")
    .slice(0, 32);
  return `basic_${digest}`;
}

function timestampMilliseconds(value) {
  if (value instanceof Date) return value.getTime();
  if (value && typeof value.toDate === "function") {
    const date = value.toDate();
    return date instanceof Date ? date.getTime() : null;
  }
  if (typeof value === "number") return value;
  if (typeof value === "string") {
    const milliseconds = Date.parse(value);
    return Number.isFinite(milliseconds) ? milliseconds : null;
  }
  return null;
}

function isActiveSubscription(subscription, now = Date.now()) {
  const nowMilliseconds = timestampMilliseconds(now) ?? Date.now();
  const expiryMilliseconds = timestampMilliseconds(subscription?.expiresAt);
  const verifiedRazorpayPayment =
    subscription?.paymentMethod === "razorpay" &&
    subscription?.paymentVerificationStatus === "verified" &&
    ((typeof subscription?.razorpayOrderId === "string" &&
      subscription.razorpayOrderId.length > 0) ||
      (typeof subscription?.razorpayQrCodeId === "string" &&
        subscription.razorpayQrCodeId.length > 0)) &&
    typeof subscription?.razorpayPaymentId === "string" &&
    subscription.razorpayPaymentId.length > 0;
  return subscription?.planId === "basic" &&
    subscription?.subscriptionStatus === "active" &&
    subscription?.everActivated === true &&
    verifiedRazorpayPayment &&
    expiryMilliseconds !== null &&
    expiryMilliseconds > nowMilliseconds;
}

function basicMembershipStatusAfterFailedPayment(
  subscription,
  now = Date.now(),
) {
  if (isActiveSubscription(subscription, now)) return "active";
  return subscription?.everActivated === true ? "expired" : "not_subscribed";
}

function calculateBasicMembershipPeriod(currentExpiry, now = new Date()) {
  const nowMilliseconds = timestampMilliseconds(now);
  if (nowMilliseconds === null) {
    throw new TypeError("Membership activation time must be a valid date.");
  }
  const currentExpiryMilliseconds = timestampMilliseconds(currentExpiry);
  const baseMilliseconds =
    currentExpiryMilliseconds !== null && currentExpiryMilliseconds > nowMilliseconds
      ? currentExpiryMilliseconds
      : nowMilliseconds;
  return {
    baseDate: new Date(baseMilliseconds),
    expiresAt: new Date(
      baseMilliseconds + BASIC_MEMBERSHIP_VALIDITY_DAYS * 24 * 60 * 60 * 1000,
    ),
  };
}

function verifyCheckoutSignature(orderId, paymentId, signature, secret) {
  if (
    typeof orderId !== "string" ||
    typeof paymentId !== "string" ||
    typeof signature !== "string" ||
    typeof secret !== "string" ||
    !/^[a-f\d]{64}$/i.test(signature)
  ) {
    return false;
  }
  const expected = crypto
    .createHmac("sha256", secret)
    .update(`${orderId}|${paymentId}`)
    .digest();
  const actual = Buffer.from(signature, "hex");
  return actual.length === expected.length && crypto.timingSafeEqual(actual, expected);
}

function verifySubscriptionSignature(paymentId, subscriptionId, signature, secret) {
  if (
    typeof paymentId !== "string" ||
    typeof subscriptionId !== "string" ||
    typeof signature !== "string" ||
    typeof secret !== "string" ||
    !/^[a-f\d]{64}$/i.test(signature)
  ) {
    return false;
  }
  const expected = crypto
    .createHmac("sha256", secret)
    .update(`${paymentId}|${subscriptionId}`)
    .digest();
  const actual = Buffer.from(signature, "hex");
  return actual.length === expected.length && crypto.timingSafeEqual(actual, expected);
}

function verifyWebhookSignature(rawBody, signature, secret) {
  if (
    !Buffer.isBuffer(rawBody) ||
    typeof signature !== "string" ||
    typeof secret !== "string" ||
    !/^[a-f\d]{64}$/i.test(signature)
  ) {
    return false;
  }
  const expected = crypto.createHmac("sha256", secret).update(rawBody).digest();
  const actual = Buffer.from(signature, "hex");
  return actual.length === expected.length && crypto.timingSafeEqual(actual, expected);
}

function classifyCapturedPayment(
  subscription,
  receipt,
  paymentId,
  referenceId,
  customerId,
  referenceField = "razorpayOrderId",
) {
  if (receipt) {
    if (
      receipt[referenceField] !== referenceId ||
      receipt.customerId !== customerId ||
      receipt.razorpayPaymentId !== paymentId
    ) {
      return "receipt_conflict";
    }
    return receipt.status === "verified"
      ? "already_processed"
      : "duplicate_processed";
  }
  if (
    subscription?.planId === "basic" &&
    subscription?.[referenceField] === referenceId &&
    subscription?.razorpayPaymentId !== paymentId
  ) {
    return "duplicate_payment";
  }
  return "activate";
}

function isExpectedBasicMembershipQr(qrCode, customerId, attemptId) {
  return Boolean(
    qrCode &&
      typeof qrCode.id === "string" &&
      qrCode.type === "upi_qr" &&
      qrCode.usage === "single_use" &&
      qrCode.fixed_amount === true &&
      qrCode.payment_amount === BASIC_AMOUNT_PAISE &&
      qrCode.notes?.customerId === customerId &&
      qrCode.notes?.planId === "basic" &&
      qrCode.notes?.attemptId === attemptId,
  );
}

function isCapturedBasicMembershipQrPayment(payment) {
  return Boolean(
    payment &&
      typeof payment.id === "string" &&
      payment.status === "captured" &&
      payment.captured === true &&
      payment.amount === BASIC_AMOUNT_PAISE &&
      payment.currency === "INR",
  );
}

function normalize(value) {
  return String(value ?? "")
    .trim()
    .toLowerCase()
    .replace(/\s+/g, " ");
}

function toDate(value) {
  if (value instanceof Date) return value;
  if (value && typeof value.toDate === "function") return value.toDate();
  const date = new Date(value);
  return Number.isFinite(date.getTime()) ? date : null;
}

function tierMatches(allowedTiers, currentTier) {
  const current = normalize(currentTier);
  const hierarchy = ["starter", "silver", "gold", "platinum", "diamond"];
  return allowedTiers.some((allowed) => {
    if (allowed === current) return true;
    const above = allowed.match(/^(.+?)\s+and above$/);
    if (!above) return false;
    const minimumIndex = hierarchy.indexOf(above[1]);
    const currentIndex = hierarchy.indexOf(current);
    return minimumIndex >= 0 && currentIndex >= minimumIndex;
  });
}

function validateDiscount({
  discount,
  tier,
  eligiblePurchaseAmountInr,
  productNames,
  branch,
  now = new Date(),
}) {
  if (!discount || discount.status !== "active") {
    return { valid: false, reason: "This offer is not active." };
  }
  const startsAt = toDate(discount.startsAt);
  const endsAt = toDate(discount.endsAt);
  if (!startsAt || !endsAt || now < startsAt || now > endsAt) {
    return { valid: false, reason: "This offer is outside its valid dates." };
  }

  const usageLimit = Number(discount.usageLimit);
  const redemptions = Number(discount.redemptions ?? 0);
  if (
    !Number.isFinite(usageLimit) ||
    usageLimit <= 0 ||
    redemptions >= usageLimit
  ) {
    return { valid: false, reason: "This offer has reached its redemption limit." };
  }

  const minimumPurchase = Number(discount.minimumPurchaseInr ?? 0);
  if (
    !Number.isFinite(eligiblePurchaseAmountInr) ||
    eligiblePurchaseAmountInr < minimumPurchase
  ) {
    return {
      valid: false,
      reason: `Eligible purchase must be at least ₹${minimumPurchase}.`,
    };
  }

  const tiers = Array.isArray(discount.tiers)
    ? discount.tiers.map(normalize).filter(Boolean)
    : [];
  const allTiers = tiers.some((item) =>
    ["all members", "all tiers", "all customers"].includes(item),
  );
  if (tiers.length && !allTiers && !tierMatches(tiers, tier)) {
    return { valid: false, reason: "The customer does not meet this offer's tier." };
  }

  const products = Array.isArray(discount.products)
    ? discount.products.map(normalize).filter(Boolean)
    : [];
  const allProducts = products.some((item) =>
    ["all products", "all services", "all products/services"].includes(item),
  );
  const purchasedProducts = Array.isArray(productNames)
    ? productNames.map(normalize).filter(Boolean)
    : [];
  if (
    products.length &&
    !allProducts &&
    !products.some((item) =>
      purchasedProducts.some(
        (purchased) => purchased.includes(item) || item.includes(purchased),
      ),
    )
  ) {
    return {
      valid: false,
      reason: "The bill does not include an eligible product or service.",
    };
  }

  const branches = Array.isArray(discount.branches)
    ? discount.branches.map(normalize).filter(Boolean)
    : [];
  const allBranches = branches.some((item) => item === "all branches");
  if (
    branches.length &&
    !allBranches &&
    !branches.includes(normalize(branch))
  ) {
    return { valid: false, reason: "This offer is not valid at this branch." };
  }

  const value = Number(discount.value);
  if (!Number.isFinite(value) || value <= 0) {
    return { valid: false, reason: "This offer has an invalid discount value." };
  }
  const savings = discount.isPercentage
    ? Math.floor((eligiblePurchaseAmountInr * value) / 100)
    : Math.min(Math.floor(value), eligiblePurchaseAmountInr);
  return { valid: true, savingsInr: savings };
}

module.exports = {
  BASIC_AMOUNT_PAISE,
  BASIC_MEMBERSHIP_VALIDITY_DAYS,
  getAuthenticatedCustomerUid,
  isExpectedBasicOrder,
  isExpectedBasicCheckoutPayment,
  isOwnedBasicOrderAttempt,
  classifyBasicOrderReconciliation,
  basicMembershipStatusAfterFailedPayment,
  calculateBasicMembershipPeriod,
  createBasicOrderReceipt,
  isRazorpayTestKey,
  isActiveSubscription,
  classifyCapturedPayment,
  isExpectedBasicMembershipQr,
  isCapturedBasicMembershipQrPayment,
  validateDiscount,
  verifyCheckoutSignature,
  verifySubscriptionSignature,
  verifyWebhookSignature,
};
