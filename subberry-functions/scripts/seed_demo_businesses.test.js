const assert = require("node:assert/strict");
const test = require("node:test");

const {
  DEMO_BUSINESSES,
  DEMO_SEED,
  businessDocument,
  parseArguments,
  planDocuments,
} = require("./seed_demo_businesses");

test("demo seeding defaults to the existing project without applying writes", () => {
  assert.deepEqual(parseArguments([]), {
    project: "subberry-app",
    apply: false,
  });
  assert.deepEqual(parseArguments(["--project", "test-project", "--apply"]), {
    project: "test-project",
    apply: true,
  });
});

test("demo businesses cover Pet Care and are clearly marked without fake metrics", () => {
  assert.ok(DEMO_BUSINESSES.some((business) => business.category === "Pet Care"));
  for (const business of DEMO_BUSINESSES) {
    const data = businessDocument(business);
    assert.equal(data.published, true);
    assert.equal(data.isDemo, true);
    assert.equal(data.demoSeed, DEMO_SEED);
    assert.equal(data.trending, false);
    assert.equal(data.mostUsed, false);
    assert.equal("rating" in data, false);
    assert.equal("redemptions" in data, false);
  }
});

test("demo monthly and yearly plans use matching INR prices", () => {
  assert.deepEqual(
    planDocuments().map((plan) => [
      plan.id,
      plan.data.billingPeriod,
      plan.data.pricePaise,
      plan.data.currency,
      plan.data.enabled,
    ]),
    [
      ["monthly", "monthly", 29900, "INR", true],
      ["yearly", "yearly", 299000, "INR", true],
    ],
  );
});
