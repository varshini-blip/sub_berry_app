function createBasicSubscriptionWebhookHandler({
  verifySignature,
  handleQrCodeEvent,
  handlePaymentEvent,
  logger,
}) {
  return async (request, response) => {
    if (!verifySignature(request)) {
      response.status(400).send("Invalid webhook signature.");
      return;
    }

    const event = request.body?.event;
    const payload = request.body?.payload;
    try {
      if (["qr_code.credited", "qr_code.closed"].includes(event)) {
        const qrCodeId = payload?.qr_code?.entity?.id;
        const paymentId = payload?.payment?.entity?.id;
        if (
          typeof qrCodeId !== "string" ||
          !qrCodeId ||
          (event === "qr_code.credited" &&
            (typeof paymentId !== "string" || !paymentId))
        ) {
          response.status(400).send("QR payment reference is missing.");
          return;
        }
        await handleQrCodeEvent({event, qrCodeId, paymentId});
      } else if (
        ["payment.authorized", "payment.captured", "payment.failed"].includes(
          event,
        )
      ) {
        const payment = payload?.payment?.entity;
        if (!payment || typeof payment.id !== "string" || !payment.id) {
          response.status(400).send("Payment reference is missing.");
          return;
        }
        const orderId =
          typeof payment.order_id === "string" && payment.order_id
            ? payment.order_id
            : null;
        if (event === "payment.authorized" && !orderId) {
          response.status(200).send("ok");
          return;
        }
        await handlePaymentEvent({event, payment, orderId});
      } else {
        response.status(200).send("ok");
        return;
      }
    } catch (error) {
      logger.error("Razorpay Basic Membership webhook processing failed.", {
        event,
        error: error.message,
      });
      response.status(500).send("Payment could not be processed.");
      return;
    }
    response.status(200).send("ok");
  };
}

async function assertQrPaymentAssociation(
  qrCodeId,
  paymentId,
  findQrCodeIdForPayment,
) {
  const resolvedQrCodeId = await findQrCodeIdForPayment(paymentId);
  if (!resolvedQrCodeId || resolvedQrCodeId !== qrCodeId) {
    throw new Error("Razorpay payment does not belong to the supplied QR code.");
  }
}

module.exports = {
  assertQrPaymentAssociation,
  createBasicSubscriptionWebhookHandler,
};
