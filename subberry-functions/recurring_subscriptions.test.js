const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const Module = require("node:module");
const path = require("node:path");
const test = require("node:test");

const DELETE_FIELD = Symbol("delete");
const SERVER_TIMESTAMP = Symbol("serverTimestamp");

class FakeTimestamp {
  constructor(milliseconds) {
    this.milliseconds = milliseconds;
  }

  toMillis() {
    return this.milliseconds;
  }

  toDate() {
    return new Date(this.milliseconds);
  }

  static now() {
    return new FakeTimestamp(Date.now());
  }

  static fromDate(date) {
    return new FakeTimestamp(date.getTime());
  }
}

class Snapshot {
  constructor(ref) {
    this.ref = ref;
    this.value = ref.db.documents.get(ref.path);
    this.exists = this.value !== undefined;
  }

  data() {
    return this.value;
  }
}

class DocumentReference {
  constructor(db, documentPath) {
    this.db = db;
    this.path = documentPath;
    this.id = documentPath.split("/").pop();
  }

  collection(name) {
    return new CollectionReference(this.db, `${this.path}/${name}`);
  }

  async get() {
    return new Snapshot(this);
  }

  async set(data, options = {}) {
    this.db.applyWrite(this, data, options);
  }
}

class CollectionReference {
  constructor(db, collectionPath) {
    this.db = db;
    this.path = collectionPath;
  }

  doc(id) {
    return new DocumentReference(this.db, `${this.path}/${id}`);
  }

  where(field, operator, value) {
    assert.equal(operator, "==");
    return {
      limit: (count) => ({
        get: async () => {
          const docs = [...this.db.documents]
            .filter(([path, record]) =>
              path.startsWith(`${this.path}/`) &&
              !path.slice(this.path.length + 1).includes("/") &&
              record[field] === value)
            .slice(0, count)
            .map(([path]) => new Snapshot(new DocumentReference(this.db, path)));
          return {docs, empty: docs.length === 0};
        },
      }),
    };
  }
}

class MemoryFirestore {
  constructor() {
    this.documents = new Map();
    this.transactionQueue = Promise.resolve();
    this.failedTrackedWrites = 0;
  }

  collection(name) {
    return new CollectionReference(this, name);
  }

  async runTransaction(callback) {
    let release;
    const previous = this.transactionQueue;
    this.transactionQueue = new Promise((resolve) => {
      release = resolve;
    });
    await previous;
    const writes = [];
    const transaction = {
      get: async (ref) => new Snapshot(ref),
      set: (ref, data, options = {}) => writes.push({ref, data, options}),
    };
    try {
      const result = await callback(transaction);
      for (const write of writes) {
        this._maybeFailTrackedWrite(write.data);
      }
      for (const write of writes) {
        this._applyWrite(write.ref, write.data, write.options);
      }
      return result;
    } finally {
      release();
    }
  }

  applyWrite(ref, data, options) {
    this._maybeFailTrackedWrite(data);
    this._applyWrite(ref, data, options);
  }

  _maybeFailTrackedWrite(data) {
    if (data.razorpaySubscriptionId && this.failedTrackedWrites > 0) {
      this.failedTrackedWrites--;
      throw new Error("Injected subscription persistence failure.");
    }
  }

  _applyWrite(ref, data, options) {
    const previous = options.merge ? this.documents.get(ref.path) ?? {} : {};
    const next = {...previous};
    for (const [key, value] of Object.entries(data)) {
      if (value === DELETE_FIELD) {
        delete next[key];
      } else {
        next[key] = value === SERVER_TIMESTAMP ? FakeTimestamp.now() : value;
      }
    }
    this.documents.set(ref.path, next);
  }
}

class FakeHttpsError extends Error {
  constructor(code, message) {
    super(message);
    this.code = code;
  }
}

const firestore = new MemoryFirestore();
const api = {
  calls: [],
  subscriptionHandler: null,
};
const recurringModulePath = path.resolve(__dirname, "recurring_subscriptions.js");
const originalLoad = Module._load;
Module._load = function(request, parent, isMain) {
  if (parent?.filename === recurringModulePath) {
    if (request === "firebase-admin/app") {
      return {getApps: () => [{}], initializeApp() {}};
    }
    if (request === "firebase-admin/firestore") {
      return {
        FieldValue: {
          delete: () => DELETE_FIELD,
          serverTimestamp: () => SERVER_TIMESTAMP,
        },
        getFirestore: () => firestore,
        Timestamp: FakeTimestamp,
      };
    }
    if (request === "firebase-functions/v2/https") {
      return {
        HttpsError: FakeHttpsError,
        onCall: (_options, handler) => handler,
        onRequest: (_options, handler) => handler,
      };
    }
    if (request === "firebase-functions/logger") {
      return {error() {}, warn() {}};
    }
    if (request === "./razorpay_client") {
      return {
        RAZORPAY_KEY_ID: {value: () => api.keyId},
        RAZORPAY_KEY_SECRET: {value: () => "test-secret"},
        RAZORPAY_WEBHOOK_SECRET: {value: () => "test-webhook-secret"},
        isRazorpayKeyId: originalLoad.call(this, request, parent, isMain).isRazorpayKeyId,
        razorpayRequest: async (endpoint, method, data) => {
          api.calls.push({endpoint, method, data});
          if (endpoint === "/orders" && method === "POST") {
            return {id: "order_test", status: "created", amount: data.amount, currency: data.currency};
          }
          if (endpoint === "/plans") {
            return {id: "plan_razorpay", item: {amount: data.item.amount}};
          }
          if (endpoint === "/subscriptions") {
            if (api.subscriptionHandler) {
              return api.subscriptionHandler(data);
            }
            return {id: `sub_${api.calls.length}`, status: "created"};
          }
          if (api.statusHandler) return api.statusHandler(endpoint);
          if (endpoint.startsWith("/invoices?")) return {items: []};
          if (endpoint.startsWith("/subscriptions/")) {
            const id = endpoint.split("/")[2];
            const record = [...firestore.documents.values()]
              .find((data) => data.razorpaySubscriptionId === id);
            return {id, plan_id: record?.razorpayPlanId, status: "created", paid_count: 0};
          }
          throw new Error(`Unexpected mocked Razorpay endpoint: ${endpoint}`);
        },
      };
    }
    if (request === "./basic_subscription_helpers") {
      return {
        verifySubscriptionSignature: () => true,
        verifyCheckoutSignature: () => true,
        verifyWebhookSignature: originalLoad.call(this, request, parent, isMain).verifyWebhookSignature,
      };
    }
    if (request === "./customer_notifications") {
      return {sendCustomerNotification: async () => {}};
    }
  }
  return originalLoad.call(this, request, parent, isMain);
};
const recurringSubscriptions = require("./recurring_subscriptions");
Module._load = originalLoad;

const BUSINESS_ID = "business-1";
const CUSTOMER_ID = "customer-1";
const PLAN_ID = "monthly-plan";
const AMOUNT_PAISE = 29900;
const NOW = new Date("2026-06-01T00:00:00Z");

function request({
  businessId = BUSINESS_ID,
  uid = CUSTOMER_ID,
  billingPeriod = "monthly",
  planId = billingPeriod === "yearly" ? "yearly-plan" : PLAN_ID,
} = {}) {
  return {
    auth: {uid},
    data: {businessId, billingPeriod, planId},
  };
}

function subscriptionRef(businessId = BUSINESS_ID, uid = CUSTOMER_ID) {
  const documentId = require("./recurring_subscription_helpers")
    .merchantSubscriptionDocumentId(businessId, uid);
  return firestore.collection("subscriptions").doc(documentId);
}

function planDocumentId(businessId = BUSINESS_ID, period = "monthly", amount = AMOUNT_PAISE) {
  return crypto
    .createHash("sha256")
    .update(`${businessId}|${period}|${amount}`)
    .digest("hex");
}

async function seedBusiness(businessId = BUSINESS_ID) {
  await firestore.collection("businesses").doc(businessId).set({
    name: `Business ${businessId}`,
    published: true,
    monthlyPriceInr: 299,
    yearlyPriceInr: 2990,
  });
  await firestore
    .collection("businesses")
    .doc(businessId)
    .collection("plans")
    .doc(PLAN_ID)
    .set({
      name: "Monthly Plus",
      enabled: true,
      currency: "INR",
      billingPeriod: "monthly",
      pricePaise: AMOUNT_PAISE,
    });
  await firestore
    .collection("businesses")
    .doc(businessId)
    .collection("plans")
    .doc("yearly-plan")
    .set({
      name: "Yearly Plus",
      enabled: true,
      currency: "INR",
      billingPeriod: "yearly",
      pricePaise: 299000,
    });
}

async function seedReadyPlan() {
  await firestore
    .collection("razorpayPlans")
    .doc(planDocumentId())
    .set({razorpayPlanId: "plan_razorpay", status: "ready"});
}

async function prepare() {
  api.keyId = "rzp_test_key";
  firestore.documents.clear();
  firestore.failedTrackedWrites = 0;
  api.calls = [];
  api.subscriptionHandler = null;
  api.statusHandler = null;
  await seedBusiness();
}

async function createSubscription(options) {
  return recurringSubscriptions.createSubscription(request(options));
}

function countSubscriptionCreates() {
  return api.calls.filter(
    (call) => call.endpoint === "/subscriptions" && call.method === "POST",
  ).length;
}

test.beforeEach(prepare);

test("a paid subscription invoice can link a payment without a subscription_id", async () => {
  const {subscriptionId} = await createSubscription();
  const now = Math.floor(Date.now() / 1000);
  api.statusHandler = async (endpoint) => {
    if (endpoint.startsWith("/invoices?")) {
      return {items: [{id: "inv_test", payment_id: "pay_test", status: "paid"}]};
    }
    if (endpoint === "/payments/pay_test") {
      return {
        id: "pay_test", invoice_id: "inv_test", status: "captured",
        amount: 29900, currency: "INR", method: "upi",
      };
    }
    return {
      id: subscriptionId, plan_id: "plan_razorpay", status: "completed",
      current_start: now - 60, current_end: now + 86400,
    };
  };
  const result = await recurringSubscriptions.refreshSubscriptionStatus({
    auth: {uid: CUSTOMER_ID},
    data: {businessId: BUSINESS_ID, subscriptionId},
  });
  assert.equal(result.active, true);
  assert.equal(result.paymentId, "pay_test");
  const transaction = await firestore.collection("transactions").doc("pay_test").get();
  assert.equal(transaction.data().paymentMethod, "upi");
  assert.equal((await subscriptionRef().get()).data().paymentVerificationStatus, "verified");
});

test("late authorization cannot overwrite a verified subscription", async () => {
  const created = await createSubscription();
  const subscriptionId = created.subscriptionId;
  api.statusHandler = async (endpoint) => {
    if (endpoint === `/subscriptions/${subscriptionId}`) {
      return {id: subscriptionId, status: "authenticated"};
    }
    await subscriptionRef().set({
      subscriptionStatus: "active",
      paymentStatus: "captured",
      paymentVerificationStatus: "verified",
      razorpayPaymentId: "pay_test",
      expiresAt: new Date(Date.now() + 86400000),
    }, {merge: true});
    return {id: "pay_test", subscription_id: subscriptionId, status: "authorized"};
  };
  const result = await recurringSubscriptions.verifySubscription({
    auth: {uid: CUSTOMER_ID},
    data: {businessId: BUSINESS_ID, subscriptionId, paymentId: "pay_test", signature: "test"},
  });
  assert.equal(result.active, true);
  assert.equal((await subscriptionRef().get()).data().paymentVerificationStatus, "verified");
});

test("the business Basic plan uses a ₹100 order and activates only after capture", async () => {
  const result = await createSubscription({planId: "subberry-business-basic"});
  assert.equal(result.amount, 10000);
  assert.equal(result.subscriptionId, "order_test");
  assert.equal(countSubscriptionCreates(), 0);
  assert.equal((await subscriptionRef().get()).data().planId, "subberry-business-basic");
  const now = Math.floor(Date.now() / 1000);
  api.statusHandler = async (endpoint) => {
    assert.equal(endpoint, "/payments/pay_test");
    return {id: "pay_test", order_id: "order_test", status: "captured",
      amount: 10000, currency: "INR", created_at: now};
  };
  const verified = await recurringSubscriptions.verifySubscription({
    auth: {uid: CUSTOMER_ID},
    data: {businessId: BUSINESS_ID, subscriptionId: "order_test", paymentId: "pay_test", signature: "test"},
  });
  assert.equal(verified.active, true);
  assert.equal(Date.parse(verified.expiresAt), (now + 30 * 86400) * 1000);
});

test("an unpaid order offers a retry only when its payment attempts have failed", async () => {
  const {subscriptionId} = await createSubscription({planId: "subberry-business-basic"});
  const refresh = () => recurringSubscriptions.refreshSubscriptionStatus({
    auth: {uid: CUSTOMER_ID},
    data: {businessId: BUSINESS_ID, subscriptionId},
  });
  let items = [];
  api.statusHandler = async () => ({items});
  assert.deepEqual(await refresh(), {active: false, retryable: false, status: "created"});
  items = [{order_id: subscriptionId, status: "failed"}];
  assert.deepEqual(await refresh(), {active: false, retryable: true, status: "failed"});
  const retry = await createSubscription({planId: "subberry-business-basic"});
  assert.equal(retry.subscriptionId, subscriptionId);
  assert.equal(api.calls.filter(({endpoint, method}) =>
    endpoint === "/orders" && method === "POST").length, 1);
  items.push({order_id: subscriptionId, status: "pending"});
  assert.deepEqual(await refresh(), {active: false, retryable: false, status: "pending"});
  await assert.rejects(createSubscription.bind(null, {planId: "subberry-business-basic"}), {
    code: "failed-precondition",
  });
});

test("Live Mode checkout with a delayed and repeated webhook activates exactly once", async () => {
  api.keyId = "rzp_live_key";
  const {keyId, subscriptionId} = await createSubscription();
  assert.equal(keyId, api.keyId);
  const now = Math.floor(Date.now() / 1000);
  const subscription = {
    id: subscriptionId, plan_id: "plan_razorpay", status: "active", paid_count: 1,
    current_start: now - 60, current_end: now + 86400,
  };
  const payment = {
    id: "pay_capture", subscription_id: subscriptionId,
    status: "authorized", amount: AMOUNT_PAISE, currency: "INR",
  };
  api.statusHandler = async (endpoint) =>
    endpoint.startsWith("/payments/") ? payment : subscription;
  const verify = () => recurringSubscriptions.verifySubscription({
    auth: {uid: CUSTOMER_ID},
    data: {businessId: BUSINESS_ID, subscriptionId, paymentId: payment.id, signature: "test"},
  });
  async function webhook(event, entity) {
    const body = {event, payload: {
      subscription: {entity: subscription}, payment: {entity},
    }};
    const rawBody = Buffer.from(JSON.stringify(body));
    const signature = crypto.createHmac("sha256", "test-webhook-secret").update(rawBody).digest("hex");
    let code;
    await recurringSubscriptions.handleRazorpayWebhook(
      {body, rawBody, get: () => signature},
      {status: (value) => {code = value; return {send() {}};}},
    );
    assert.equal(code, 200);
  }
  assert.deepEqual(await verify(), {active: false, status: "payment_pending"});
  assert.equal((await subscriptionRef().get()).data().paymentVerificationStatus, "authorization_verified");
  const authenticatedStatusHandler = api.statusHandler;
  api.statusHandler = async (endpoint) => endpoint.startsWith("/invoices?") ?
    {items: []} : {...subscription, status: "created", paid_count: 0};
  await assert.rejects(createSubscription, {code: "failed-precondition"});
  assert.equal(countSubscriptionCreates(), 1);
  assert.equal((await subscriptionRef().get()).data().paymentVerificationStatus, "authorization_verified");
  api.statusHandler = authenticatedStatusHandler;
  payment.status = "captured";
  await webhook("subscription.charged", payment);
  await webhook("subscription.charged", payment);
  assert.equal((await verify()).active, true);
  assert.equal((await verify()).active, true);
  await webhook("payment.failed", {...payment, id: "pay_other", status: "failed"});
  const current = (await subscriptionRef().get()).data();
  assert.equal(current.razorpayPaymentId, payment.id);
  assert.equal(current.paymentStatus, "captured");
  assert.equal(current.renewalCount, 0);
  assert.equal((await firestore.collection("paymentReceipts").doc(payment.id).get()).data().status, "verified");
});

test("a refunded payment cannot activate a recurring membership", async () => {
  const {subscriptionId} = await createSubscription();
  api.statusHandler = async (endpoint) => endpoint.startsWith("/payments/") ?
    {id: "pay_refunded", subscription_id: subscriptionId, status: "refunded",
      amount: AMOUNT_PAISE, amount_refunded: AMOUNT_PAISE, currency: "INR"} :
    {id: subscriptionId};
  const result = await recurringSubscriptions.verifySubscription({
    auth: {uid: CUSTOMER_ID},
    data: {businessId: BUSINESS_ID, subscriptionId, paymentId: "pay_refunded", signature: "test"},
  });
  assert.deepEqual(result, {active: false, retryable: false, status: "refunded"});
  assert.equal((await firestore.collection("paymentReceipts").doc("pay_refunded").get()).exists, false);
});

test("an unpaid legacy Basic attempt is cancelled before opening the order", async () => {
  await subscriptionRef().set({
    businessId: BUSINESS_ID,
    planId: "subberry-business-basic",
    billingPeriod: "monthly",
    amountPaise: 10000,
    razorpaySubscriptionId: "sub_legacy",
    razorpaySubscriptionStatus: "created",
    subscriptionStatus: "payment_pending",
    paymentStatus: "pending",
    paymentVerificationStatus: "pending",
  });
  api.statusHandler = async (endpoint) => {
    assert.match(endpoint, /^\/subscriptions\/sub_legacy(?:\/cancel)?$/);
    return {
      id: "sub_legacy", paid_count: 0,
      status: endpoint.endsWith("/cancel") ? "cancelled" : "created",
    };
  };
  const result = await createSubscription({planId: "subberry-business-basic"});
  assert.equal(result.subscriptionId, "order_test");
  const paths = api.calls.map((call) => call.endpoint);
  assert.ok(paths.indexOf("/subscriptions/sub_legacy/cancel") < paths.indexOf("/orders"));
});

test("a ₹299 monthly purchase creates a single billing cycle", async () => {
  const result = await createSubscription();
  assert.equal(result.subscriptionId, "sub_2");
  assert.equal(countSubscriptionCreates(), 1);
  const createCall = api.calls.find((call) => call.endpoint === "/subscriptions");
  assert.equal(createCall.data.total_count, 1);
  assert.equal((await subscriptionRef().get()).data().manualRenewal, true);
});

test("yearly subscriptions use a Razorpay-supported ten-year cycle count", async () => {
  await createSubscription({billingPeriod: "yearly"});
  const createCall = api.calls.find((call) => call.endpoint === "/subscriptions");
  assert.equal(createCall.data.total_count, 10);
});

for (const billingPeriod of ["monthly", "yearly"]) {
  test(`active ${billingPeriod} membership is rejected before Razorpay`, async () => {
    await subscriptionRef().set({
      businessId: BUSINESS_ID,
      planId: PLAN_ID,
      billingPeriod,
      amountPaise: billingPeriod === "monthly" ? AMOUNT_PAISE : 299000,
      subscriptionStatus: "active",
      paymentStatus: "captured",
      paymentVerificationStatus: "verified",
      razorpaySubscriptionStatus: "active",
      razorpaySubscriptionId: "sub_active",
      razorpayPaymentId: "pay_active",
      expiresAt: new Date("2027-01-01T00:00:00Z"),
    });

    const result = await createSubscription({billingPeriod});
    assert.equal(result.active, true);
    assert.equal(countSubscriptionCreates(), 0);
    assert.equal(api.calls.some((call) => call.endpoint === "/plans"), false);
  });
}

test("same-plan pending subscription is checked and reused without creating another", async () => {
  await subscriptionRef().set({
    customerId: CUSTOMER_ID,
    businessId: BUSINESS_ID,
    planId: PLAN_ID,
    billingPeriod: "monthly",
    amountPaise: AMOUNT_PAISE,
    subscriptionStatus: "payment_pending",
    paymentStatus: "pending",
    paymentVerificationStatus: "pending",
    razorpaySubscriptionStatus: "created",
    razorpaySubscriptionId: "sub_existing",
  });

  const result = await createSubscription();
  assert.equal(result.subscriptionId, "sub_existing");
  assert.equal(countSubscriptionCreates(), 0);
});

test("different-plan pending subscription is rejected without creating another", async () => {
  await subscriptionRef().set({
    businessId: BUSINESS_ID,
    planId: "yearly-plan",
    billingPeriod: "yearly",
    amountPaise: 299000,
    subscriptionStatus: "payment_pending",
    paymentStatus: "pending",
    paymentVerificationStatus: "pending",
    razorpaySubscriptionStatus: "created",
    razorpaySubscriptionId: "sub_existing",
  });

  await assert.rejects(createSubscription(), {
    code: "failed-precondition",
  });
  assert.equal(countSubscriptionCreates(), 0);
  assert.equal(api.calls.some((call) => call.endpoint === "/plans"), false);
});

test("expired terminal membership allows a new subscription", async () => {
  await subscriptionRef().set({
    businessId: BUSINESS_ID,
    subscriptionStatus: "expired",
    paymentStatus: "captured",
    paymentVerificationStatus: "verified",
    razorpaySubscriptionStatus: "completed",
    razorpaySubscriptionId: "sub_old",
    expiresAt: new Date("2026-05-01T00:00:00Z"),
    nextRenewalAt: new Date("2026-05-01T00:00:00Z"),
  });

  const result = await createSubscription();
  assert.equal(result.subscriptionId, "sub_2");
  assert.equal(countSubscriptionCreates(), 1);
});

test("cancelled membership inside paid validity is rejected", async () => {
  await subscriptionRef().set({
    businessId: BUSINESS_ID,
    subscriptionStatus: "cancelled",
    paymentStatus: "captured",
    paymentVerificationStatus: "verified",
    razorpaySubscriptionStatus: "cancelled",
    razorpaySubscriptionId: "sub_cancelled",
    razorpayPaymentId: "pay_captured",
    expiresAt: new Date("2027-01-01T00:00:00Z"),
  });

  assert.equal((await createSubscription()).active, true);
  assert.equal(countSubscriptionCreates(), 0);
});

test("unresolved payment blocks another plan", async () => {
  await subscriptionRef().set({
    businessId: BUSINESS_ID,
    planId: "yearly-plan",
    subscriptionStatus: "payment_pending",
    paymentStatus: "pending",
    paymentVerificationStatus: "pending",
  });

  await assert.rejects(createSubscription(), {
    code: "failed-precondition",
  });
  assert.equal(countSubscriptionCreates(), 0);
});

test("unresolved renewal blocks purchase after recorded validity", async () => {
  await subscriptionRef().set({
    businessId: BUSINESS_ID,
    subscriptionStatus: "expired",
    paymentVerificationStatus: "verified",
    razorpaySubscriptionStatus: "completed",
    razorpaySubscriptionId: "sub_old",
    expiresAt: new Date("2026-05-01T00:00:00Z"),
    nextRenewalAt: new Date("2027-06-15T00:00:00Z"),
  });

  await assert.rejects(createSubscription(), {
    code: "failed-precondition",
  });
  assert.equal(countSubscriptionCreates(), 0);
});

test("membership status that cannot be verified fails closed", async () => {
  await subscriptionRef().set({
    businessId: BUSINESS_ID,
    subscriptionStatus: "migrating",
  });

  await assert.rejects(createSubscription(), {
    code: "failed-precondition",
  });
  assert.equal(countSubscriptionCreates(), 0);
});

test("membership in another business does not block this purchase", async () => {
  await seedBusiness("business-2");
  await subscriptionRef().set({
    businessId: BUSINESS_ID,
    subscriptionStatus: "active",
    paymentVerificationStatus: "verified",
    razorpaySubscriptionId: "sub_active",
    razorpayPaymentId: "pay_active",
    expiresAt: new Date("2027-01-01T00:00:00Z"),
  });

  const result = await createSubscription({businessId: "business-2"});
  assert.equal(result.businessId, "business-2");
  assert.equal(countSubscriptionCreates(), 1);
});

test("subscription state is isolated by customer UID", async () => {
  await subscriptionRef(BUSINESS_ID, "customer-1").set({
    businessId: BUSINESS_ID,
    subscriptionStatus: "active",
    paymentVerificationStatus: "verified",
    razorpaySubscriptionId: "sub_active",
    razorpayPaymentId: "pay_active",
    expiresAt: new Date("2027-01-01T00:00:00Z"),
  });

  const result = await createSubscription({uid: "customer-2"});
  assert.equal(result.subscriptionId, "sub_2");
  assert.equal(countSubscriptionCreates(), 1);
});

test("concurrent requests cannot create conflicting subscriptions", async () => {
  await seedReadyPlan();
  let releaseCreate;
  let creationStarted;
  const started = new Promise((resolve) => {
    creationStarted = resolve;
  });
  const response = new Promise((resolve) => {
    releaseCreate = resolve;
  });
  api.subscriptionHandler = async () => {
    creationStarted();
    return response;
  };

  const first = createSubscription();
  await started;
  await assert.rejects(createSubscription(), {code: "failed-precondition"});
  releaseCreate({id: "sub_concurrent", status: "created"});
  assert.equal((await first).subscriptionId, "sub_concurrent");
  assert.equal(countSubscriptionCreates(), 1);
});

test("repeated identical requests reuse the first subscription", async () => {
  const first = await createSubscription();
  const second = await createSubscription();
  assert.equal(second.subscriptionId, first.subscriptionId);
  assert.equal(countSubscriptionCreates(), 1);
});

test("a database write failure after Razorpay success is recovered without duplication", async () => {
  firestore.failedTrackedWrites = 1;
  const first = await createSubscription();
  const second = await createSubscription();

  assert.equal(second.subscriptionId, first.subscriptionId);
  assert.equal(countSubscriptionCreates(), 1);
  assert.equal(
    (await subscriptionRef().get()).data().razorpaySubscriptionId,
    first.subscriptionId,
  );
});

test("unrecoverable persistence failure leaves the creation lock in place", async () => {
  firestore.failedTrackedWrites = 2;
  await assert.rejects(createSubscription(), {code: "unavailable"});
  await assert.rejects(createSubscription(), {code: "failed-precondition"});
  assert.equal(countSubscriptionCreates(), 1);
  assert.equal(
    (await subscriptionRef().get()).data().razorpaySubscriptionStatus,
    "creating",
  );
});

test("definitive Razorpay rejection permits a legitimate retry", async () => {
  let rejected = false;
  api.subscriptionHandler = async () => {
    if (!rejected) {
      rejected = true;
      const error = new Error("Plan is invalid.");
      error.razorpayStatusCode = 400;
      throw error;
    }
    return {id: "sub_retry", status: "created"};
  };

  await assert.rejects(createSubscription(), {code: "unavailable"});
  const result = await createSubscription();
  assert.equal(result.subscriptionId, "sub_retry");
  assert.equal(countSubscriptionCreates(), 2);
});

test("ambiguous Razorpay failure stays locked instead of risking a duplicate", async () => {
  api.subscriptionHandler = async () => {
    throw new Error("Connection reset after request send.");
  };

  await assert.rejects(createSubscription(), {code: "unavailable"});
  await assert.rejects(createSubscription(), {code: "failed-precondition"});
  assert.equal(countSubscriptionCreates(), 1);
  assert.equal(
    (await subscriptionRef().get()).data().razorpaySubscriptionStatus,
    "creating",
  );
});

test("an unknown customer UID does not reuse another customer's pending subscription", async () => {
  await subscriptionRef(BUSINESS_ID, "customer-1").set({
    businessId: BUSINESS_ID,
    planId: PLAN_ID,
    billingPeriod: "monthly",
    amountPaise: AMOUNT_PAISE,
    subscriptionStatus: "payment_pending",
    paymentStatus: "pending",
    paymentVerificationStatus: "pending",
    razorpaySubscriptionStatus: "created",
    razorpaySubscriptionId: "sub_customer_1",
  });

  const result = await createSubscription({uid: "customer-2"});
  assert.equal(result.subscriptionId, "sub_2");
  assert.equal(countSubscriptionCreates(), 1);
});
