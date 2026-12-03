const {applicationDefault, initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore} = require("firebase-admin/firestore");
const {
  hasVerifiedBusinessRole,
  isApprovedBusiness,
} = require("../business_access_helpers");

const VALID_ROLES = new Set(["owner", "admin", "manager", "staff"]);

function parseArguments(argv) {
  const options = {project: "subberry-app", apply: false};
  for (let index = 0; index < argv.length; index += 1) {
    const argument = argv[index];
    if (argument === "--apply") {
      options.apply = true;
      continue;
    }
    if (argument === "--help") {
      options.help = true;
      continue;
    }
    if (!["--uid", "--business-id", "--role", "--project"].includes(argument)) {
      throw new Error(`Unknown argument: ${argument}`);
    }
    const value = argv[index + 1];
    if (!value || value.startsWith("--")) {
      throw new Error(`Missing value for ${argument}.`);
    }
    index += 1;
    options[argument.slice(2).replaceAll("-", "_")] = value;
  }
  if (options.help) return options;
  if (!options.uid || !options.business_id || !options.role) {
    throw new Error(
      "Provide --uid, --business-id, and --role. Use --help for an example.",
    );
  }
  if (options.business_id.includes("/")) {
    throw new Error("--business-id must be a single Firestore document ID.");
  }
  if (!VALID_ROLES.has(options.role)) {
    throw new Error(`--role must be one of: ${[...VALID_ROLES].join(", ")}.`);
  }
  return options;
}

async function provision(options) {
  const app = initializeApp({
    credential: applicationDefault(),
    projectId: options.project,
  });
  try {
    const auth = getAuth(app);
    const firestore = getFirestore(app);

    const [user, business, mapping] = await Promise.all([
      auth.getUser(options.uid),
      firestore.collection("businesses").doc(options.business_id).get(),
      firestore.collection("businessUsers").doc(options.uid).get(),
    ]);
    if (!business.exists) {
      throw new Error(
        `Business businesses/${options.business_id} does not exist in ${options.project}.`,
      );
    }

    const businessData = business.data();
    if (!isApprovedBusiness(businessData)) {
      throw new Error(
        "Business access can only be provisioned for a published, approved business.",
      );
    }

    const mappingData = mapping.exists ? mapping.data() : null;
    if (
      !hasVerifiedBusinessRole({
        uid: options.uid,
        businessId: options.business_id,
        role: options.role,
        business: businessData,
        mapping: mappingData,
      })
    ) {
      throw new Error(
        "The user's ownership or assigned business role could not be verified from trusted Firestore records.",
      );
    }

    const existingClaims = user.customClaims ?? {};
    const requestedClaims = {
      businessId: options.business_id,
      businessRole: options.role,
    };
    const alreadyMatches =
      existingClaims.businessId === requestedClaims.businessId &&
      existingClaims.businessRole === requestedClaims.businessRole;
    if (alreadyMatches) {
      console.log("The requested business claims are already assigned.");
      return;
    }

    const hasConflictingBusinessClaims =
      existingClaims.businessId != null || existingClaims.businessRole != null;
    if (hasConflictingBusinessClaims) {
      throw new Error(
        "The account already has different business claims. Review them before changing access.",
      );
    }

    console.log(
      `Verified Firebase user, existing business document, and requested role (${options.role}).`,
    );
    if (!options.apply) {
      console.log("Read-only check passed. Re-run with --apply to assign claims.");
      return;
    }

    await auth.setCustomUserClaims(options.uid, {
      ...existingClaims,
      ...requestedClaims,
    });
    console.log(
      `Assigned ${options.role} access to businesses/${options.business_id}. Sign out and back in to refresh the ID token.`,
    );
  } finally {
    await app.delete();
  }
}

async function main() {
  try {
    const options = parseArguments(process.argv.slice(2));
    if (options.help) {
      console.log(
        "Usage: node scripts/provision_business_access.js --uid <firebase-uid> --business-id <business-document-id> --role <owner|admin|manager|staff> [--project subberry-app] [--apply]",
      );
      console.log("Without --apply, the script only verifies the target user and business.");
      return;
    }
    await provision(options);
  } catch (error) {
    console.error(`Business access provisioning failed: ${error.message}`);
    process.exitCode = 1;
  }
}

if (require.main === module) {
  main();
}

module.exports = {
  hasVerifiedBusinessRole,
  isApprovedBusiness,
  parseArguments,
};
