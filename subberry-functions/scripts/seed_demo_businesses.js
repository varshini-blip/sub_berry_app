const {applicationDefault, initializeApp} = require("firebase-admin/app");
const {FieldValue, getFirestore} = require("firebase-admin/firestore");

const DEMO_SEED = "subberry-demo-v1";
const DEMO_BUSINESSES = [
  {
    id: "subberry-demo-pet-care",
    name: "Subberry Demo Pet Care",
    category: "Pet Care",
  },
  {
    id: "subberry-demo-food-dining",
    name: "Subberry Demo Food & Dining",
    category: "Food & Dining",
  },
  {
    id: "subberry-demo-fitness",
    name: "Subberry Demo Fitness",
    category: "Fitness",
  },
  {
    id: "subberry-demo-salon-grooming",
    name: "Subberry Demo Salon & Grooming",
    category: "Salon & Grooming",
  },
  {
    id: "subberry-demo-health-wellness",
    name: "Subberry Demo Health & Wellness",
    category: "Health & Wellness",
  },
];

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
    if (argument !== "--project") {
      throw new Error(`Unknown argument: ${argument}`);
    }
    const value = argv[index + 1];
    if (!value || value.startsWith("--")) {
      throw new Error("Missing value for --project.");
    }
    options.project = value;
    index += 1;
  }
  return options;
}

function businessDocument(business, existingData = {}) {
  return {
    name: business.name,
    category: business.category,
    about:
      "Demo listing for testing Subberry memberships and subscriptions. This is not a real business.",
    address: "Hyderabad, Telangana, India",
    memberBenefits: ["Demo membership benefits for checkout testing."],
    monthlyPriceInr: 299,
    yearlyPriceInr: 2990,
    published: true,
    trending: false,
    mostUsed: false,
    isDemo: true,
    demoSeed: DEMO_SEED,
    createdAt: existingData.createdAt ?? FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  };
}

function planDocuments() {
  return [
    {
      id: "monthly",
      data: {
        name: "Demo Monthly Membership",
        pricePaise: 29900,
        currency: "INR",
        billingPeriod: "monthly",
        duration: "1 month",
        description: "Demo plan for Razorpay TEST checkout.",
        benefits: ["Demo membership benefits for checkout testing."],
        branches: ["Hyderabad"],
        enabled: true,
        demoSeed: DEMO_SEED,
      },
    },
    {
      id: "yearly",
      data: {
        name: "Demo Yearly Membership",
        pricePaise: 299000,
        currency: "INR",
        billingPeriod: "yearly",
        duration: "12 months",
        description: "Demo plan for Razorpay TEST checkout.",
        benefits: ["Demo membership benefits for checkout testing."],
        branches: ["Hyderabad"],
        enabled: true,
        demoSeed: DEMO_SEED,
      },
    },
  ];
}

async function seedDemoBusinesses(options) {
  console.log(`Project: ${options.project}`);
  console.log(`Mode: ${options.apply ? "APPLY" : "DRY RUN"}`);
  for (const business of DEMO_BUSINESSES) {
    console.log(
      `businesses/${business.id} — ${business.name} (${business.category})`,
    );
    for (const plan of planDocuments()) {
      console.log(
        `  plans/${plan.id} — ₹${plan.data.pricePaise / 100} ${plan.data.currency}`,
      );
    }
  }
  if (!options.apply) {
    console.log("No Firestore writes made. Add --apply to seed these demo records.");
    return;
  }

  const app = initializeApp({
    credential: applicationDefault(),
    projectId: options.project,
  });
  try {
    const firestore = getFirestore(app);
    const records = await Promise.all(
      DEMO_BUSINESSES.map(async (business) => {
        const businessRef = firestore.collection("businesses").doc(business.id);
        const [businessSnapshot, planSnapshots] = await Promise.all([
          businessRef.get(),
          Promise.all(
            planDocuments().map((plan) =>
              businessRef.collection("plans").doc(plan.id).get(),
            ),
          ),
        ]);
        const existingRecords = [
          ...(businessSnapshot.exists ? [businessSnapshot] : []),
          ...planSnapshots.filter((snapshot) => snapshot.exists),
        ];
        const conflict = existingRecords.find(
          (snapshot) => snapshot.data().demoSeed !== DEMO_SEED,
        );
        if (conflict) {
          throw new Error(
            `Refusing to overwrite an existing non-demo document: ${conflict.ref.path}`,
          );
        }
        return {business, businessRef, businessSnapshot};
      }),
    );

    const batch = firestore.batch();
    for (const {business, businessRef, businessSnapshot} of records) {
      batch.set(
        businessRef,
        businessDocument(business, businessSnapshot.data() ?? {}),
        {merge: true},
      );
      for (const plan of planDocuments()) {
        batch.set(
          businessRef.collection("plans").doc(plan.id),
          {...plan.data, updatedAt: FieldValue.serverTimestamp()},
          {merge: true},
        );
      }
    }
    await batch.commit();
    console.log(`Seeded ${records.length} demo businesses with monthly/yearly plans.`);
    console.log(
      "No subscriptions, transactions, redemptions, ratings, or popularity counts were created.",
    );
    console.log(
      "Test checkout also requires deployed Cloud Functions configured with Razorpay TEST credentials and webhooks.",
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
        "Usage: node scripts/seed_demo_businesses.js [--project subberry-app] [--apply]",
      );
      console.log("Without --apply, only the planned Firestore writes are displayed.");
      return;
    }
    await seedDemoBusinesses(options);
  } catch (error) {
    console.error(`Demo business seeding failed: ${error.message}`);
    process.exitCode = 1;
  }
}

if (require.main === module) {
  main();
}

module.exports = {
  DEMO_BUSINESSES,
  DEMO_SEED,
  businessDocument,
  parseArguments,
  planDocuments,
  seedDemoBusinesses,
};
