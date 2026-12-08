const {randomUUID} = require("node:crypto");
const {getStorage} = require("firebase-admin/storage");
const {HttpsError} = require("firebase-functions/v2/https");

const maxDocumentBytes = 4 * 1024 * 1024;
const documents = {
  pan: "PAN",
  gst: "GST registration certificate",
  registration: "business registration proof",
  ownerIdentity: "owner identity proof",
};
const formats = [
  {contentType: "application/pdf", signature: Buffer.from("%PDF-")},
  {contentType: "image/jpeg", signature: Buffer.from([0xff, 0xd8, 0xff])},
  {contentType: "image/png", signature: Buffer.from("89504e470d0a1a0a", "hex")},
];

function validateKycDocuments(input, gstRequired) {
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    throw new HttpsError("invalid-argument", "Upload the required KYC documents.");
  }
  if (Object.keys(input).some((key) => !Object.hasOwn(documents, key))) {
    throw new HttpsError("invalid-argument", "Unknown KYC document type.");
  }

  const validated = [];
  for (const [kind, label] of Object.entries(documents)) {
    if (!Object.hasOwn(input, kind)) {
      if (kind === "gst" && !gstRequired) continue;
      throw new HttpsError("invalid-argument", `Upload your ${label}.`);
    }
    const encoded = input[kind];
    if (typeof encoded !== "string" || encoded.length === 0 ||
        encoded.length > Math.ceil(maxDocumentBytes / 3) * 4) {
      throw new HttpsError("invalid-argument", `Upload a ${label} file up to 4 MB.`);
    }
    const bytes = Buffer.from(encoded, "base64");
    const format = formats.find(({signature}) =>
      bytes.length > signature.length && bytes.subarray(0, signature.length).equals(signature),
    );
    if (!format || bytes.length > maxDocumentBytes || bytes.toString("base64") !== encoded) {
      throw new HttpsError("invalid-argument", `Upload a valid PDF, JPG or PNG for ${label}, up to 4 MB.`);
    }
    validated.push({kind, bytes, contentType: format.contentType});
  }
  return validated;
}

async function saveKycDocuments(uid, validated) {
  const bucket = getStorage().bucket();
  const folder = `business-kyc/${encodeURIComponent(uid)}/${randomUUID()}`;
  const files = validated.map(({kind, bytes, contentType}) => ({
    kind, bytes, contentType, file: bucket.file(`${folder}/${kind}`),
  }));
  const remove = () => Promise.allSettled(files.map(({file}) => file.delete({ignoreNotFound: true})));
  try {
    for (const {file, bytes, contentType} of files) {
      await file.save(bytes, {
        resumable: false,
        preconditionOpts: {ifGenerationMatch: 0},
        metadata: {
          contentType,
          cacheControl: "private, no-store",
          contentDisposition: "attachment",
        },
      });
    }
  } catch {
    await remove();
    throw new HttpsError("unavailable", "Could not store your KYC documents. Please try again.");
  }
  const records = files.map(({kind, bytes, contentType, file}) => ({
    kind, path: file.name, contentType, size: bytes.length,
  }));
  return {records, remove};
}

module.exports = {validateKycDocuments, saveKycDocuments};
