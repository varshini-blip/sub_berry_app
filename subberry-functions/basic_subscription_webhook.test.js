const assert = require("node:assert/strict");
const test = require("node:test");

const {
  assertQrPaymentAssociation,
  createBasicSubscriptionWebhookHandler,
} = require("./basic_subscription_webhook");

function createResponse() {
  return {
    statusCode: null,
    body: null,
    status(statusCode) {
      this.statusCode = statusCode;
      return this;
    },
    send(body) {
      this.body = body;
      return this;
    },
  };
}

function createWebhook({handleQrCodeEvent, handlePaymentEvent}) {
  return createBasicSubscriptionWebhookHandler({
    verifySignature: () => true,
    handleQrCodeEvent,
    handlePaymentEvent,
    logger: {error() {}},
  });
}

async function deliver(handler, body) {
  const response = createResponse();
  await handler({body}, response);
  return response;
}

test("Checkout payment events keep the Razorpay order ID, not the payment ID", async () => {
  const paymentEvents = [];
  const handler = createWebhook({
    handleQrCodeEvent: async () => assert.fail("Unexpected QR event"),
    handlePaymentEvent: async (event) => paymentEvents.push(event),
  });

  const response = await deliver(handler, {
    event: "payment.captured",
    payload: {
      payment: {
        entity: {id: "pay_checkout", order_id: "order_checkout"},
      },
    },
  });

  assert.equal(response.statusCode, 200);
  assert.deepEqual(paymentEvents, [{
    event: "payment.captured",
    payment: {id: "pay_checkout", order_id: "order_checkout"},
    orderId: "order_checkout",
  }]);
});

test("order-linked Checkout failures retain their order ID", async () => {
  const paymentEvents = [];
  const handler = createWebhook({
    handleQrCodeEvent: async () => assert.fail("Unexpected QR event"),
    handlePaymentEvent: async (event) => paymentEvents.push(event),
  });

  const response = await deliver(handler, {
    event: "payment.failed",
    payload: {
      payment: {
        entity: {id: "pay_checkout_failed", order_id: "order_checkout_failed"},
      },
    },
  });

  assert.equal(response.statusCode, 200);
  assert.deepEqual(paymentEvents, [{
    event: "payment.failed",
    payment: {id: "pay_checkout_failed", order_id: "order_checkout_failed"},
    orderId: "order_checkout_failed",
  }]);
});

test("QR credited events route the exact QR and payment IDs and process duplicates once", async () => {
  const received = [];
  const processedPayments = new Set();
  let activationCount = 0;
  const handler = createWebhook({
    handleQrCodeEvent: async ({event, qrCodeId, paymentId}) => {
      await assertQrPaymentAssociation(
        qrCodeId,
        paymentId,
        async () => "qr_membership",
      );
      received.push({event, qrCodeId, paymentId});
      if (processedPayments.has(paymentId)) return;
      processedPayments.add(paymentId);
      activationCount += 1;
    },
    handlePaymentEvent: async () => assert.fail("Unexpected payment event"),
  });
  const body = {
    event: "qr_code.credited",
    payload: {
      qr_code: {entity: {id: "qr_membership"}},
      payment: {entity: {id: "pay_membership"}},
    },
  };

  assert.equal((await deliver(handler, body)).statusCode, 200);
  assert.equal((await deliver(handler, body)).statusCode, 200);
  assert.equal(received.length, 2);
  assert.equal(activationCount, 1);
});

test("orderless captured events are routed for QR lookup instead of using payment ID as order ID", async () => {
  const paymentEvents = [];
  const handler = createWebhook({
    handleQrCodeEvent: async () => assert.fail("Unexpected QR event"),
    handlePaymentEvent: async (event) => paymentEvents.push(event),
  });

  const response = await deliver(handler, {
    event: "payment.captured",
    payload: {payment: {entity: {id: "pay_qr", order_id: null}}},
  });

  assert.equal(response.statusCode, 200);
  assert.deepEqual(paymentEvents, [{
    event: "payment.captured",
    payment: {id: "pay_qr", order_id: null},
    orderId: null,
  }]);
});

test("orderless failed QR payments are routed without activating membership", async () => {
  let verifiedFailure = false;
  let activationCount = 0;
  const handler = createWebhook({
    handleQrCodeEvent: async () => assert.fail("Unexpected QR event"),
    handlePaymentEvent: async ({event, payment, orderId}) => {
      assert.equal(event, "payment.failed");
      assert.equal(payment.id, "pay_failed");
      assert.equal(orderId, null);
      verifiedFailure = true;
    },
  });

  const response = await deliver(handler, {
    event: "payment.failed",
    payload: {payment: {entity: {id: "pay_failed", order_id: null}}},
  });

  assert.equal(response.statusCode, 200);
  assert.equal(verifiedFailure, true);
  assert.equal(activationCount, 0);
});

test("QR credited events with a mismatched payment-to-QR association fail closed", async () => {
  let activationCount = 0;
  const handler = createWebhook({
    handleQrCodeEvent: async ({qrCodeId, paymentId}) => {
      await assertQrPaymentAssociation(
        qrCodeId,
        paymentId,
        async () => "qr_other",
      );
      activationCount += 1;
    },
    handlePaymentEvent: async () => assert.fail("Unexpected payment event"),
  });

  const response = await deliver(handler, {
    event: "qr_code.credited",
    payload: {
      qr_code: {entity: {id: "qr_membership"}},
      payment: {entity: {id: "pay_other"}},
    },
  });

  assert.equal(response.statusCode, 500);
  assert.equal(activationCount, 0);
});

test("closed QR events route without a payment ID", async () => {
  let received;
  const handler = createWebhook({
    handleQrCodeEvent: async (event) => {
      received = event;
    },
    handlePaymentEvent: async () => assert.fail("Unexpected payment event"),
  });

  const response = await deliver(handler, {
    event: "qr_code.closed",
    payload: {qr_code: {entity: {id: "qr_membership"}}},
  });

  assert.equal(response.statusCode, 200);
  assert.deepEqual(received, {
    event: "qr_code.closed",
    qrCodeId: "qr_membership",
    paymentId: undefined,
  });
});
