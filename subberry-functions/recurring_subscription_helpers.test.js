const assert = require("node:assert/strict");
const test = require("node:test");

const {
  BILLING_CYCLES,
  configuredMembershipPlan,
  isActiveMerchantSubscription,
  merchantSubscriptionCreationDisposition,
  merchantSubscriptionDocumentId,
  priceInPaise,
} = require("./recurring_subscription_helpers");

test("merchant recurring plans use finite Razorpay cycle counts", () => {
  assert.deepEqual(BILLING_CYCLES, {monthly: 120, yearly: 10});
});

test("a completed manual membership allows renewal only after paid access ends", () => {
  const membership = {
    businessId: "business-1",
    manualRenewal: true,
    subscriptionStatus: "active",
    razorpaySubscriptionStatus: "completed",
    paymentStatus: "captured",
    paymentVerificationStatus: "verified",
    razorpaySubscriptionId: "sub_1",
    razorpayPaymentId: "pay_1",
    expiresAt: new Date("2026-07-01T00:00:00Z"),
  };
  const beforeExpiry = new Date(membership.expiresAt.getTime() - 1);
  const options = {businessId: membership.businessId, now: beforeExpiry};
  assert.equal(isActiveMerchantSubscription(membership, options.businessId, beforeExpiry), true);
  assert.equal(merchantSubscriptionCreationDisposition(membership, options).type, "active");
  assert.equal(isActiveMerchantSubscription(membership, options.businessId, membership.expiresAt), false);
  assert.equal(merchantSubscriptionCreationDisposition(membership, {
    ...options,
    now: membership.expiresAt,
  }).type, "create");
});

test("merchant subscription document IDs are stable and path-safe", () => {
  const first = merchantSubscriptionDocumentId("business/1", "customer|1");
  assert.equal(first, merchantSubscriptionDocumentId("business/1", "customer|1"));
  assert.match(first, /^merchant_[a-f0-9]{64}$/);
});

test("business prices are accepted only as positive whole rupee amounts", () => {
  assert.equal(priceInPaise(399), 39900);
  assert.equal(priceInPaise(0), null);
  assert.equal(priceInPaise(-1), null);
  assert.equal(priceInPaise(399.5), null);
  assert.equal(priceInPaise(Number.MAX_SAFE_INTEGER), null);
});

test("configured merchant plans require an enabled INR monthly or yearly plan", () => {
  const plan = {
    name: "Monthly Plus",
    enabled: true,
    currency: "INR",
    billingPeriod: "monthly",
    pricePaise: 29900,
  };
  assert.deepEqual(configuredMembershipPlan(plan), {
    name: "Monthly Plus",
    billingPeriod: "monthly",
    amountPaise: 29900,
    priceInr: 299,
  });
  assert.deepEqual(
    configuredMembershipPlan({...plan, billingPeriod: " Monthly "}),
    {
      name: "Monthly Plus",
      billingPeriod: "monthly",
      amountPaise: 29900,
      priceInr: 299,
    },
  );
  assert.equal(configuredMembershipPlan({...plan, enabled: false}), null);
  assert.equal(configuredMembershipPlan({...plan, currency: "USD"}), null);
  assert.equal(configuredMembershipPlan({...plan, billingPeriod: "weekly"}), null);
  assert.equal(configuredMembershipPlan({...plan, pricePaise: 29950}), null);
});

test("merchant membership requires verified payment and unexpired business-scoped access", () => {
  const subscription = {
    businessId: "business-1",
    subscriptionStatus: "active",
    paymentVerificationStatus: "verified",
    razorpaySubscriptionId: "sub_1",
    razorpayPaymentId: "pay_1",
    expiresAt: new Date("2026-07-01T00:00:00Z"),
  };
  const now = new Date("2026-06-01T00:00:00Z");
  assert.equal(isActiveMerchantSubscription(subscription, "business-1", now), true);
  assert.equal(isActiveMerchantSubscription(subscription, "business-2", now), false);
  assert.equal(
    isActiveMerchantSubscription(
      {...subscription, subscriptionStatus: "past_due"},
      "business-1",
      now,
    ),
    true,
  );
  assert.equal(
    isActiveMerchantSubscription(
      {
        ...subscription,
        subscriptionStatus: "cancelled",
        cancelAtCycleEnd: true,
      },
      "business-1",
      now,
    ),
    true,
  );
  assert.equal(
    isActiveMerchantSubscription(
      {...subscription, subscriptionStatus: "cancelled"},
      "business-1",
      now,
    ),
    false,
  );
  assert.equal(
    isActiveMerchantSubscription(
      {...subscription, expiresAt: new Date("2026-05-31T23:59:59Z")},
      "business-1",
      now,
    ),
    false,
  );
  assert.equal(
    isActiveMerchantSubscription(
      {...subscription, paymentVerificationStatus: "pending"},
      "business-1",
      now,
    ),
    false,
  );
});

test("first-time merchant membership purchase can create a subscription", () => {
  assert.deepEqual(
    merchantSubscriptionCreationDisposition(null, {
      businessId: "business-1",
      planId: "monthly",
      billingPeriod: "monthly",
      amountPaise: 29900,
    }),
    {type: "create"},
  );
});

for (const billingPeriod of ["monthly", "yearly"]) {
  test(`active ${billingPeriod} membership blocks another purchase`, () => {
    const subscription = {
      businessId: "business-1",
      planId: billingPeriod,
      billingPeriod,
      amountPaise: billingPeriod === "monthly" ? 29900 : 299000,
      subscriptionStatus: "active",
      paymentStatus: "captured",
      paymentVerificationStatus: "verified",
      razorpaySubscriptionStatus: "active",
      razorpaySubscriptionId: "sub_active",
      razorpayPaymentId: "pay_active",
      expiresAt: new Date("2026-07-01T00:00:00Z"),
    };

    assert.equal(
      merchantSubscriptionCreationDisposition(subscription, {
        businessId: "business-1",
        planId: "different-plan",
        billingPeriod,
        amountPaise: subscription.amountPaise,
        now: new Date("2026-06-01T00:00:00Z"),
      }).type,
      "active",
    );
  });
}

test("same-plan pending Razorpay subscription can be reused", () => {
  const subscription = {
    businessId: "business-1",
    planId: "monthly",
    billingPeriod: "monthly",
    amountPaise: 29900,
    subscriptionStatus: "payment_pending",
    paymentStatus: "pending",
    paymentVerificationStatus: "pending",
    razorpaySubscriptionStatus: "created",
    razorpaySubscriptionId: "sub_pending",
  };
  assert.deepEqual(
    merchantSubscriptionCreationDisposition(subscription, {
      businessId: "business-1",
      planId: "monthly",
      billingPeriod: "monthly",
      amountPaise: 29900,
    }),
    {type: "reuse", subscriptionId: "sub_pending", amountPaise: 29900},
  );
});

test("different-plan pending subscription is not archived or replaced", () => {
  const subscription = {
    businessId: "business-1",
    planId: "monthly",
    billingPeriod: "monthly",
    amountPaise: 29900,
    subscriptionStatus: "payment_pending",
    paymentStatus: "pending",
    paymentVerificationStatus: "pending",
    razorpaySubscriptionStatus: "created",
    razorpaySubscriptionId: "sub_pending",
  };
  assert.deepEqual(
    merchantSubscriptionCreationDisposition(subscription, {
      businessId: "business-1",
      planId: "yearly",
      billingPeriod: "yearly",
      amountPaise: 299000,
    }),
    {type: "blocked", reason: "unresolved"},
  );
});

test("expired terminal membership with no pending renewal allows a new purchase", () => {
  const subscription = {
    businessId: "business-1",
    subscriptionStatus: "expired",
    paymentStatus: "captured",
    paymentVerificationStatus: "verified",
    razorpaySubscriptionStatus: "completed",
    razorpaySubscriptionId: "sub_old",
    expiresAt: new Date("2026-05-01T00:00:00Z"),
    nextRenewalAt: new Date("2026-05-01T00:00:00Z"),
  };
  assert.equal(
    merchantSubscriptionCreationDisposition(subscription, {
      businessId: "business-1",
      planId: "monthly",
      billingPeriod: "monthly",
      amountPaise: 29900,
      now: new Date("2026-06-01T00:00:00Z"),
    }).type,
    "create",
  );
});

test("cancelled membership with paid validity remaining remains active", () => {
  const subscription = {
    businessId: "business-1",
    subscriptionStatus: "cancelled",
    paymentStatus: "captured",
    paymentVerificationStatus: "verified",
    razorpaySubscriptionStatus: "cancelled",
    razorpaySubscriptionId: "sub_cancelled",
    razorpayPaymentId: "pay_captured",
    expiresAt: new Date("2026-07-01T00:00:00Z"),
  };
  assert.equal(
    merchantSubscriptionCreationDisposition(subscription, {
      businessId: "business-1",
      planId: "monthly",
      billingPeriod: "monthly",
      amountPaise: 29900,
      now: new Date("2026-06-01T00:00:00Z"),
    }).type,
    "active",
  );
});

test("pending payment for a different plan blocks a new purchase", () => {
  assert.equal(
    merchantSubscriptionCreationDisposition(
      {
        businessId: "business-1",
        planId: "monthly",
        subscriptionStatus: "payment_pending",
        paymentStatus: "pending",
      },
      {
        businessId: "business-1",
        planId: "yearly",
        billingPeriod: "yearly",
        amountPaise: 299000,
      },
    ).type,
    "blocked",
  );
});

test("active membership for another business does not block this business", () => {
  assert.deepEqual(
    merchantSubscriptionCreationDisposition(
      null,
      {
        businessId: "business-2",
        planId: "monthly",
        billingPeriod: "monthly",
        amountPaise: 29900,
        now: new Date("2026-06-01T00:00:00Z"),
      },
    ),
    {type: "create"},
  );
});

test("unknown subscription state fails safely", () => {
  assert.deepEqual(
    merchantSubscriptionCreationDisposition(
      {businessId: "business-1", subscriptionStatus: "migrating"},
      {
        businessId: "business-1",
        planId: "monthly",
        billingPeriod: "monthly",
        amountPaise: 29900,
      },
    ),
    {type: "blocked", reason: "unknown"},
  );
});

test("an unresolved renewal blocks purchase even when the paid period ended", () => {
  assert.equal(
    merchantSubscriptionCreationDisposition(
      {
        businessId: "business-1",
        subscriptionStatus: "expired",
        paymentVerificationStatus: "verified",
        razorpaySubscriptionStatus: "completed",
        razorpaySubscriptionId: "sub_old",
        expiresAt: new Date("2026-05-01T00:00:00Z"),
        nextRenewalAt: new Date("2026-06-15T00:00:00Z"),
      },
      {
        businessId: "business-1",
        planId: "monthly",
        billingPeriod: "monthly",
        amountPaise: 29900,
        now: new Date("2026-06-01T00:00:00Z"),
      },
    ).type,
    "blocked",
  );
});

test("a failed subscription creation can be retried after a definitive rejection", () => {
  assert.equal(
    merchantSubscriptionCreationDisposition(
      {
        businessId: "business-1",
        subscriptionStatus: "payment_failed",
        paymentStatus: "failed",
        paymentVerificationStatus: "failed",
        razorpaySubscriptionStatus: "failed",
      },
      {
        businessId: "business-1",
        planId: "monthly",
        billingPeriod: "monthly",
        amountPaise: 29900,
      },
    ).type,
    "create",
  );
});

test("an unresolved creation lock never expires into a duplicate attempt", () => {
  assert.deepEqual(
    merchantSubscriptionCreationDisposition(
      {
        businessId: "business-1",
        creationId: "creation-1",
        subscriptionStatus: "payment_pending",
        razorpaySubscriptionStatus: "creating",
        createdAt: {toDate: () => new Date("2026-05-01T00:00:00Z")},
      },
      {
        businessId: "business-1",
        planId: "monthly",
        billingPeriod: "monthly",
        amountPaise: 29900,
        now: new Date("2026-06-01T00:00:00Z"),
      },
    ),
    {type: "blocked", reason: "unresolved"},
  );
});

test("an existing record cannot be reused across customer or business identity", () => {
  const subscriptionId = merchantSubscriptionDocumentId(
    "business-1",
    "customer-1",
  );
  assert.notEqual(
    subscriptionId,
    merchantSubscriptionDocumentId("business-1", "customer-2"),
  );
  assert.notEqual(
    subscriptionId,
    merchantSubscriptionDocumentId("business-2", "customer-1"),
  );
});
