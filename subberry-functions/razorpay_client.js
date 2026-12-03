const {defineSecret} = require("firebase-functions/params");

const RAZORPAY_KEY_ID = defineSecret("RAZORPAY_KEY_ID");
const RAZORPAY_KEY_SECRET = defineSecret("RAZORPAY_KEY_SECRET");
const RAZORPAY_WEBHOOK_SECRET = defineSecret("RAZORPAY_WEBHOOK_SECRET");

function isRazorpayKeyId(keyId) {
  return typeof keyId === "string" && /^rzp_(test|live)_[A-Za-z0-9]+$/.test(keyId);
}

async function razorpayRequest(path, method = "GET", data) {
  const keyId = RAZORPAY_KEY_ID.value();
  if (!isRazorpayKeyId(keyId)) {
    throw new Error("A valid Razorpay key ID is required.");
  }
  const credentials = Buffer.from(
    `${keyId}:${RAZORPAY_KEY_SECRET.value()}`,
  ).toString("base64");
  const response = await fetch(`https://api.razorpay.com/v1${path}`, {
    method,
    headers: {
      Authorization: `Basic ${credentials}`,
      "Content-Type": "application/json",
    },
    ...(data ? {body: JSON.stringify(data)} : {}),
  });
  const result = await response.json().catch(() => ({}));
  if (!response.ok) {
    const error = new Error(
      result.error?.description || "Razorpay request failed.",
    );
    error.razorpayStatusCode = response.status;
    throw error;
  }
  return result;
}

module.exports = {
  RAZORPAY_KEY_ID,
  RAZORPAY_KEY_SECRET,
  RAZORPAY_WEBHOOK_SECRET,
  isRazorpayKeyId,
  razorpayRequest,
};
