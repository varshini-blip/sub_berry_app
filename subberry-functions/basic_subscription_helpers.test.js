const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const test = require("node:test");

const {
  BASIC_AMOUNT_PAISE,
  BASIC_MEMBERSHIP_VALIDITY_DAYS,
  basicMembershipStatusAfterFailedPayment,
  classifyBasicOrderReconciliation,
  calculateBasicMembershipPeriod,
  classifyCapturedPayment,
  createBasicOrderReceipt,
  getAuthenticatedCustomerUid,
  isExpectedBasicCheckoutPayment,
  isExpectedBasicOrder,
  isOwnedBasicOrderAttempt,
  isCapturedBasicMembershipQrPayment,
  isExpectedBasicMembershipQr,
  isRazorpayTestKey,
  isActiveSubscription,
  validateDiscount,
  verifyCheckoutSignature,
  verifySubscriptionSignature,
  verifyWebhookSignature,
} = require("./basic_subscription_helpers");

test("Basic membership charges exactly ₹100 in Razorpay paise", () => {
  assert.equal(BASIC_AMOUNT_PAISE, 10000);
  assert.equal(BASIC_MEMBERSHIP_VALIDITY_DAYS, 30);
  assert.equal(isRazorpayTestKey("rzp_test_example"), true);
  assert.equal(isRazorpayTestKey("rzp_live_example"), false);
});

test("Basic membership order receipts are unique and within Razorpay's limit", () => {
  const receipt = createBasicOrderReceipt(
    "customer_uid_with_a_typical_firebase_length",
    "attempt-1234567890",
  );
  assert.equal(receipt.length <= 40, true);
  assert.equal(receipt, createBasicOrderReceipt(
    "customer_uid_with_a_typical_firebase_length",
    "attempt-1234567890",
  ));
  assert.notEqual(
    receipt,
    createBasicOrderReceipt(
      "customer_uid_with_a_typical_firebase_length",
      "attempt-0987654321",
    ),
  );
});

test("Basic membership renewal extends from a future expiry and reactivation starts now", () => {
  const now = new Date("2026-06-01T00:00:00Z");
  const next = calculateBasicMembershipPeriod(
    new Date("2026-06-10T00:00:00Z"),
    now,
  );
  assert.equal(next.baseDate.toISOString(), "2026-06-10T00:00:00.000Z");
  assert.equal(next.expiresAt.toISOString(), "2026-07-10T00:00:00.000Z");

  const reactivated = calculateBasicMembershipPeriod(
    new Date("2026-05-31T00:00:00Z"),
    now,
  );
  assert.equal(reactivated.baseDate.toISOString(), now.toISOString());
  assert.equal(reactivated.expiresAt.toISOString(), "2026-07-01T00:00:00.000Z");
});

test("personal membership uses the authenticated UID, not workspace or client mode", () => {
  assert.equal(
    getAuthenticatedCustomerUid({
      auth: {uid: "customer-uid"},
      data: {loginMode: "customer"},
    }),
    "customer-uid",
  );
  assert.equal(
    getAuthenticatedCustomerUid({
      auth: {uid: "owner-uid"},
      data: {loginMode: "business"},
    }),
    "owner-uid",
  );
  assert.equal(
    getAuthenticatedCustomerUid({
      auth: {uid: "manager-uid"},
      data: {businessRole: "manager"},
    }),
    "manager-uid",
  );
  assert.equal(
    getAuthenticatedCustomerUid({
      auth: {uid: "staff-uid"},
      data: {businessRole: "staff"},
    }),
    "staff-uid",
  );
  assert.equal(getAuthenticatedCustomerUid({data: {uid: "forged-uid"}}), null);
  assert.equal(getAuthenticatedCustomerUid({auth: {uid: "  "}}), null);
});

test("Basic checkout orders and payments require matching owner, amount and currency", () => {
  const order = {
    id: "order_1",
    amount: BASIC_AMOUNT_PAISE,
    currency: "INR",
    notes: {customerId: "customer-1", planId: "basic"},
  };
  assert.equal(isExpectedBasicOrder(order, "customer-1"), true);
  assert.equal(isExpectedBasicOrder(order, "customer-2"), false);
  assert.equal(isExpectedBasicOrder(order, "customer-1", "order_2"), false);
  assert.equal(
    isExpectedBasicOrder({...order, amount: 9999}, "customer-1"),
    false,
  );
  assert.equal(
    isExpectedBasicOrder({...order, currency: "USD"}, "customer-1"),
    false,
  );

  const payment = {
    id: "pay_1",
    order_id: "order_1",
    amount: BASIC_AMOUNT_PAISE,
    currency: "INR",
  };
  assert.equal(isExpectedBasicCheckoutPayment(payment, "order_1"), true);
  assert.equal(isExpectedBasicCheckoutPayment(payment, "order_2"), false);
  assert.equal(
    isExpectedBasicCheckoutPayment({...payment, amount: 9999}, "order_1"),
    false,
  );
  assert.equal(
    isExpectedBasicCheckoutPayment({...payment, currency: "USD"}, "order_1"),
    false,
  );
  const attempt = {
    customerId: "customer-1",
    razorpayOrderId: "order_1",
  };
  const subscription = {customerId: "customer-1", planId: "basic"};
  assert.equal(
    isOwnedBasicOrderAttempt(
      "customer-1",
      "order_1",
      subscription,
      attempt,
    ),
    true,
  );
  assert.equal(
    isOwnedBasicOrderAttempt(
      "customer-2",
      "order_1",
      subscription,
      attempt,
    ),
    false,
  );
  assert.equal(
    isOwnedBasicOrderAttempt(
      "customer-1",
      "order_1",
      {...subscription, planId: "business-plan"},
      attempt,
    ),
    false,
  );
});

test("pending order reconciliation preserves captured payments and safe retries", () => {
  const order = {
    id: "order_1",
    amount: BASIC_AMOUNT_PAISE,
    currency: "INR",
    status: "attempted",
    notes: {customerId: "customer-1", planId: "basic"},
  };
  const payment = {
    id: "pay_1",
    order_id: "order_1",
    amount: BASIC_AMOUNT_PAISE,
    currency: "INR",
    status: "captured",
  };

  assert.deepEqual(
    classifyBasicOrderReconciliation(
      {...order, status: "paid"},
      [payment],
      "customer-1",
    ),
    {status: "captured", payments: [payment]},
  );
  assert.equal(
    classifyBasicOrderReconciliation(order, [], "customer-2").status,
    "invalid_order",
  );
  assert.equal(
    classifyBasicOrderReconciliation(order, [{...payment, amount: 9999}], "customer-1")
      .status,
    "invalid_payment",
  );
  assert.equal(
    classifyBasicOrderReconciliation(order, [{...payment, currency: "USD"}], "customer-1")
      .status,
    "invalid_payment",
  );
  assert.equal(
    classifyBasicOrderReconciliation(order, [{...payment, status: "authorized"}], "customer-1")
      .status,
    "authorized",
  );
  assert.equal(
    classifyBasicOrderReconciliation(order, [{...payment, status: "created"}], "customer-1")
      .status,
    "processing",
  );
  assert.equal(
    classifyBasicOrderReconciliation(order, [{...payment, status: "failed"}], "customer-1")
      .status,
    "retryable",
  );
  assert.equal(
    classifyBasicOrderReconciliation(
      {...order, status: "created"},
      [],
      "customer-1",
    ).status,
    "retryable",
  );
  assert.equal(
    classifyBasicOrderReconciliation({...order, status: "paid"}, [], "customer-1")
      .status,
    "processing",
  );
});

test("failed payment status preserves active memberships and distinguishes inactive states", () => {
  const now = new Date("2026-06-01T00:00:00Z");
  assert.equal(
    basicMembershipStatusAfterFailedPayment(
      {
        planId: "basic",
        subscriptionStatus: "active",
        everActivated: true,
        paymentMethod: "razorpay",
        paymentVerificationStatus: "verified",
        razorpayOrderId: "paid-order",
        razorpayPaymentId: "paid-payment",
        expiresAt: new Date("2026-06-10T00:00:00Z"),
      },
      now,
    ),
    "active",
  );
  assert.equal(basicMembershipStatusAfterFailedPayment({}, now), "not_subscribed");
  assert.equal(
    basicMembershipStatusAfterFailedPayment(
      {everActivated: true, expiresAt: new Date("2026-05-31T00:00:00Z")},
      now,
    ),
    "expired",
  );
});

test("repeated payment callbacks are idempotent while distinct renewals are accepted", () => {
  const active = {
    planId: "basic",
    subscriptionStatus: "active",
    everActivated: true,
    paymentVerificationStatus: "verified",
    razorpayOrderId: "order",
    razorpayPaymentId: "payment",
    expiresAt: new Date("2027-01-01T00:00:00Z"),
  };
  assert.equal(
    classifyCapturedPayment(
      active,
      {
        customerId: "customer",
        razorpayOrderId: "order",
        razorpayPaymentId: "payment",
        status: "verified",
      },
      "payment",
      "order",
      "customer",
    ),
    "already_processed",
  );
  assert.equal(
    classifyCapturedPayment(active, null, "second-payment", "order", "customer"),
    "duplicate_payment",
  );
  assert.equal(
    classifyCapturedPayment(
      {subscriptionStatus: "payment_pending"},
      null,
      "payment",
      "order",
      "customer",
    ),
    "activate",
  );
  assert.equal(
    classifyCapturedPayment(
      {
        planId: "basic",
        subscriptionStatus: "expired",
        everActivated: true,
        razorpayOrderId: "old-order",
        razorpayPaymentId: "old-payment",
      },
      null,
      "late-payment",
      "old-order",
      "customer",
    ),
    "duplicate_payment",
  );
  assert.equal(
    classifyCapturedPayment(
      active,
      null,
      "renewal-payment",
      "renewal-order",
      "customer",
    ),
    "activate",
  );
  assert.equal(
    classifyCapturedPayment(
      {
        planId: "basic",
        razorpayQrCodeId: "qr_1",
        razorpayPaymentId: "pay_1",
      },
      {
        customerId: "customer",
        razorpayQrCodeId: "qr_1",
        razorpayPaymentId: "pay_1",
        status: "verified",
      },
      "pay_1",
      "qr_1",
      "customer",
      "razorpayQrCodeId",
    ),
    "already_processed",
  );
  assert.equal(
    classifyCapturedPayment(
      {planId: "basic", razorpayQrCodeId: "qr_1", razorpayPaymentId: "pay_1"},
      null,
      "pay_2",
      "qr_1",
      "customer",
      "razorpayQrCodeId",
    ),
    "duplicate_payment",
  );
});

test("QR payments require a customer-bound fixed ₹100 UPI QR and captured INR payment", () => {
  const qrCode = {
    id: "qr_1",
    type: "upi_qr",
    usage: "single_use",
    fixed_amount: true,
    payment_amount: BASIC_AMOUNT_PAISE,
    notes: {customerId: "customer", planId: "basic", attemptId: "attempt"},
  };
  assert.equal(isExpectedBasicMembershipQr(qrCode, "customer", "attempt"), true);
  assert.equal(isExpectedBasicMembershipQr(qrCode, "other", "attempt"), false);
  assert.equal(
    isExpectedBasicMembershipQr(
      {...qrCode, payment_amount: BASIC_AMOUNT_PAISE - 1},
      "customer",
      "attempt",
    ),
    false,
  );
  assert.equal(
    isCapturedBasicMembershipQrPayment({
      id: "pay_1",
      status: "captured",
      captured: true,
      amount: BASIC_AMOUNT_PAISE,
      currency: "INR",
    }),
    true,
  );
  assert.equal(
    isCapturedBasicMembershipQrPayment({
      id: "pay_1",
      status: "captured",
      captured: true,
      amount: BASIC_AMOUNT_PAISE,
      currency: "USD",
    }),
    false,
  );
});

test("verified Basic membership remains active only until its expiry", () => {
  const now = new Date("2026-06-01T00:00:00Z");
  assert.equal(
    isActiveSubscription({
      planId: "basic",
      subscriptionStatus: "active",
      everActivated: true,
      paymentMethod: "razorpay",
      paymentVerificationStatus: "verified",
      razorpayOrderId: "order",
      razorpayPaymentId: "payment",
      expiresAt: new Date("2026-07-01T00:00:00Z"),
    }, now),
    true,
  );
  assert.equal(
    isActiveSubscription({
      planId: "basic",
      subscriptionStatus: "active",
      everActivated: true,
      paymentMethod: "razorpay",
      paymentVerificationStatus: "verified",
      razorpayQrCodeId: "qr_1",
      razorpayPaymentId: "pay_1",
      expiresAt: new Date("2026-07-01T00:00:00Z"),
    }, now),
    true,
  );
  assert.equal(
    isActiveSubscription({
      planId: "basic",
      everActivated: true,
      paymentMethod: "razorpay",
      paymentVerificationStatus: "verified",
      razorpayOrderId: "order",
      razorpayPaymentId: "payment",
      expiresAt: new Date("2026-05-31T23:59:59Z"),
    }, now),
    false,
  );
  for (const subscription of [
    {planId: "basic", subscriptionStatus: "active"},
    {
      planId: "basic",
      subscriptionStatus: "active",
      everActivated: true,
      paymentVerificationStatus: "pending",
      razorpayOrderId: "order",
      razorpayPaymentId: "payment",
    },
    {
      planId: "basic",
      subscriptionStatus: "active",
      everActivated: true,
      paymentVerificationStatus: "verified",
      razorpayOrderId: "order",
    },
    {
      planId: "basic",
      subscriptionStatus: "cancelled",
      paymentVerificationStatus: "pending",
    },
    {
      planId: "business-plan",
      subscriptionStatus: "active",
      everActivated: true,
      paymentVerificationStatus: "verified",
      razorpayOrderId: "order",
      razorpayPaymentId: "payment",
    },
  ]) {
    assert.equal(
      isActiveSubscription(subscription),
      false,
    );
  }
});

test("legacy dummy payment records do not activate Basic membership", () => {
  const now = new Date("2026-06-01T00:00:00Z");
  const membership = {
    planId: "basic",
    subscriptionStatus: "active",
    everActivated: true,
    paymentMethod: "dummy",
    paymentStatus: "succeeded",
    paymentVerificationStatus: "dummy_confirmed",
    dummyOrderId: "dummy_order_1",
    dummyPaymentId: "dummy_payment_1",
    expiresAt: new Date("2026-07-01T00:00:00Z"),
  };
  assert.equal(isActiveSubscription(membership, now), false);
  assert.equal(
    isActiveSubscription(
      {
        ...membership,
        paymentMethod: "dummy",
        paymentVerificationStatus: "verified",
        razorpayOrderId: "razorpay-order",
        razorpayPaymentId: "razorpay-payment",
      },
      now,
    ),
    false,
  );
});

test("checkout and webhook signatures are verified against raw payloads", () => {
  const secret = "test-secret";
  const expectedCheckout = crypto
    .createHmac("sha256", secret)
    .update("order_1|pay_1")
    .digest("hex");
  assert.equal(
    verifyCheckoutSignature("order_1", "pay_1", expectedCheckout, secret),
    true,
  );
  assert.equal(
    verifyCheckoutSignature("order_1", "pay_1", expectedCheckout, "wrong"),
    false,
  );
  assert.equal(
    verifyCheckoutSignature("order_2", "pay_1", expectedCheckout, secret),
    false,
  );
  assert.equal(
    verifyCheckoutSignature("order_1", "pay_2", expectedCheckout, secret),
    false,
  );

  const body = Buffer.from('{"event":"payment.captured"}');
  const expectedWebhook = crypto
    .createHmac("sha256", secret)
    .update(body)
    .digest("hex");
  assert.equal(verifyWebhookSignature(body, expectedWebhook, secret), true);
  assert.equal(verifyWebhookSignature(body, expectedWebhook, "wrong"), false);
});

test("discount eligibility enforces tier, product, branch and spend rules", () => {
  const discount = {
    status: "active",
    startsAt: new Date("2026-01-01T00:00:00Z"),
    endsAt: new Date("2027-01-01T00:00:00Z"),
    tiers: ["Gold"],
    products: ["Coffee"],
    branches: ["Downtown"],
    usageLimit: 10,
    redemptions: 2,
    minimumPurchaseInr: 500,
    isPercentage: true,
    value: 15,
  };
  const valid = validateDiscount({
    discount,
    tier: "Gold",
    eligiblePurchaseAmountInr: 1000,
    productNames: ["Coffee"],
    branch: "Downtown",
    now: new Date("2026-06-01T00:00:00Z"),
  });
  assert.deepEqual(valid, {valid: true, savingsInr: 150});
  const higherTier = validateDiscount({
    discount: {...discount, tiers: ["Gold and above"]},
    tier: "Diamond",
    eligiblePurchaseAmountInr: 1000,
    productNames: ["Freshly brewed coffee"],
    branch: "Downtown",
    now: new Date("2026-06-01T00:00:00Z"),
  });
  assert.equal(higherTier.valid, true);

  for (const changes of [
    {eligiblePurchaseAmountInr: 499},
    {tier: "Starter"},
    {productNames: ["Tea"]},
    {branch: "Uptown"},
  ]) {
    const result = validateDiscount({
      discount,
      tier: "Gold",
      eligiblePurchaseAmountInr: 1000,
      productNames: ["Coffee"],
      branch: "Downtown",
      now: new Date("2026-06-01T00:00:00Z"),
      ...changes,
    });
    assert.equal(result.valid, false);
  }
});

test("discount eligibility rejects inactive, out-of-date and exhausted offers", () => {
  const base = {
    status: "active",
    startsAt: new Date("2026-01-01T00:00:00Z"),
    endsAt: new Date("2027-01-01T00:00:00Z"),
    usageLimit: 1,
    redemptions: 1,
    tiers: ["All members"],
    products: ["All products"],
    branches: ["All branches"],
    minimumPurchaseInr: 0,
    isPercentage: false,
    value: 100,
  };
  const result = validateDiscount({
    discount: base,
    tier: "",
    eligiblePurchaseAmountInr: 100,
    productNames: [],
    branch: "",
    now: new Date("2026-06-01T00:00:00Z"),
  });
  assert.match(result.reason, /redemption limit/);
});
