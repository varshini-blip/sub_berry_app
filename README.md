# Subberry

Subberry is a Flutter membership-discovery app for finding and supporting independent neighbourhood businesses.

## Brand system

- **Aubergine** `#28142F` and **berry** `#642A70` anchor the identity.
- **Lavender**, **soft off-white**, **berry pink**, and **mint** are used as quiet supporting accents.
- The custom berry-cluster mark, tier card, category illustrations, and rounded surfaces are shared across the welcome and customer experiences.
- Typography uses Flutter's native sans-serif family with restrained tracking, clear scale, and editorial-weight headings.

## App structure

- `lib/design/subberry_theme.dart` — colour palette and Material theme.
- `lib/data/mock_data.dart` — replaceable business and category fixtures.
- `lib/widgets/brand_components.dart` — reusable logo, membership card, business cards, search field, and navigation.
- `lib/screens/business_dashboard_screen.dart` — Phase 1 merchant dashboard and business navigation shell.
- `lib/screens/login_selection_screen.dart` — Customer or Business Login entry screen.
- `lib/screens/business_login_screen.dart` — business-specific sign-in experience using the shared auth flow.
- `lib/models/business_access.dart` — Firebase custom-claim business access model.
- `lib/screens/` — splash, onboarding, authentication, discovery, search, memberships, profile, business details, membership plans, plan confirmation, and demo success experiences.

Business cards in discovery and search open a business profile. The profile leads to its configured monthly or yearly membership plans and Razorpay recurring checkout.

Home discovery reads published `businesses` records for NEW, ordered by `createdAt`. TOP PICKS orders those same live records by their configured rating. TREND ranks published businesses by confirmed redemption counters on their discounts; those counters are incremented by the trusted redemption flow and protected from merchant-client edits, while the `trending` flag alone is not treated as popularity. Business view, search, and engagement aggregates are not currently stored in the shared Firestore schema. MOST USED is personalized to the signed-in customer and uses their verified active subscriptions, captured transactions, and redeemed offers. The home financial overview reads the customer's verified subscriptions and captured transaction records, including completed refunds. Basic Membership offers stay hidden until Firestore confirms an active, verified membership. Customer-facing discovery and cart surfaces use text and category icons rather than business photos. New business applications use the existing `businesses` collection and remain unpublished with pending approval fields until an authorized reviewer approves them. Customer discovery and business workspace access require publication and operational approval status.

Email/password, Google, and Apple authentication use Firebase Authentication. Customer discovery and authenticated customer profiles use the default Firestore database. The Basic customer membership and offer-redemption flow uses Firestore and Cloud Functions; business transaction-entry and loyalty-tier management still require backend implementation. The business dashboard may load its configured business imagery; customer discovery does not show store photos.

Customers can purchase only business-created monthly and yearly memberships through Razorpay Subscriptions. When a customer selects a Firestore `businesses/{businessId}/plans/{planId}` plan, the checkout callable re-reads that plan and checks that it is enabled, INR-priced, and matches its monthly/yearly period before creating payment. All entitlement changes depend on server-side payment verification.

The app's default location is fixed to Hyderabad, Telangana, India. It does not request device location permissions, detect the user's location, or switch cities automatically.

## Firebase Authentication setup

The login and registration form uses Firebase email/password authentication, Google Sign-In, and Firebase's Apple OAuth provider. Firebase is initialized in `lib/main.dart` from `lib/firebase_options.dart`; the auth service reuses the initialized default app. The Android Firebase configuration for `com.subberry.app` is already present at `android/app/google-services.json` and is reused by this app. An iOS Firebase plist is not currently present, so iOS sign-in requires completing the platform setup below. Guest exploration remains available.

### Firebase project

1. Continue using the existing Firebase project and Android app registration. Do not replace `android/app/google-services.json` with configuration from a different project.
2. Confirm the Android SHA-1 fingerprint from `cd android; .\gradlew signingReport` is registered in the existing Firebase app for Google Sign-In.
3. To enable iOS, register the iOS bundle ID in the existing project, download `GoogleService-Info.plist`, and add it to the Runner target in Xcode.
4. In Firebase Authentication, enable **Email/Password** and **Google**. Configure the OAuth client IDs for the registered platform apps. Add the reversed iOS client ID as a URL type in the Runner target.

### Apple Sign-In

Apple sign-in uses Firebase Auth's native `apple.com` provider flow on Android and iOS. To enable it:

1. Join the Apple Developer Program, create or select the App ID, and enable **Sign in with Apple**. Add the Sign in with Apple capability to the iOS Runner target in Xcode.
2. Create an Apple Services ID and Sign in with Apple private key. Associate the Services ID with the app and add `https://<firebase-project-id>.firebaseapp.com/__/auth/handler` as its return URL.
3. Enable **Apple** under Firebase Authentication providers and enter the Services ID, Apple Team ID, key ID, and private key in Firebase Console.
4. For Android, add the app's SHA-1 fingerprint to Firebase as above. Firebase's Apple provider flow opens the required browser-based authorization flow.

Apple Developer credentials and Firebase project files are intentionally not included in source control. Configure them in the respective consoles and local platform targets; do not put Apple private keys or OAuth client secrets in Dart source.

The Google button uses Google's official G mark asset in `assets/brand/google_g.png`.

## Business Mode (Phase 1)

The customer experience remains the default. Choosing Customer Login enters Customer Mode without treating business claims as proof of business identity, so stale claims cannot hide the ₹100 Basic Membership card. Business Login resolves workspace access through the trusted `resolveBusinessWorkspace` callable and checks claims only after that verification. Customer billing callables independently verify business ownership/mapping before allowing payment, so selecting Customer Login does not bypass business-account billing restrictions. There is no debug business-data preview or demo business access.

Custom claims must only be assigned by a trusted server using the Firebase Admin SDK. The client-side role check is a navigation gate, not a substitute for backend authorization or Firestore security rules. The Overview listens to `businesses/{businessId}`, `subscriptions` filtered by `businessId`, `transactions` filtered by `businessId`, and `businesses/{businessId}/customers`. It derives revenue, membership, customer, and discount metrics only from those records. Each source reports its own Firestore error while successfully loaded empty sources show zero counts. Revenue excludes pending/failed transactions, subtracts recorded completed refunds, and excludes fully refunded transactions; a partially refunded transaction without refund details contributes zero because its net amount cannot be verified. The Basic customer subscription document is keyed by customer UID and has no businessId, so it is intentionally excluded from business membership totals.

The Overview also displays the live identity and approval fields from that same authorized business document. Selecting its business card opens the existing Business Profile section. Its Sign out action asks for confirmation, signs out Firebase Authentication and Google where applicable, clears the active app session, and returns to Business Login. Dashboard access remains scoped to the signed-in user's `businessId`; the admin review list is not a general all-business dashboard.

Business Login supports registration through the `registerBusinessApplication` callable. Registration requires a JPG or PNG business logo of up to 2 MB. The callable validates it, writes it under `business-logos/` in Firebase Storage, and stores its public URL in `businesses/{businessId}.imageUrl`. Public business details are written to `businesses` with `ownerUid`, pending approval fields, and `published: false`; owner/legal details are stored separately at `businesses/{businessId}/private/application`, which Firestore rules deny to clients. No business claims are granted while pending or rejected. `resolveBusinessWorkspace` verifies the user's trusted `businessUsers/{uid}` mapping or `ownerUid` before it repairs claims for an approved business. Active `Super Admin` and `Business Verification Admin` users who sign in through Business Login are routed to an admin-only review screen, where each pending application includes its logo. Its pending-application list and approval/rejection actions use server callables; `reviewBusinessApplication` verifies the same admin claims, checks the owner mapping, updates publication and approval fields atomically, and records an audit event. Existing records without a verified owner mapping need an administrator-verified ownership migration; matching email addresses alone are not sufficient.

For an existing approved owner or assigned team member, `subberry-functions/scripts/provision_business_access.js` verifies the Firebase Auth UID, published/approved business state, and trusted `ownerUid` or `businessUsers/{uid}` role mapping before assigning `businessId` and `businessRole` custom claims. It is read-only unless `--apply` is passed, preserves unrelated claims, and refuses to overwrite different business claims. Run it from `subberry-functions` with a trusted Firebase project administrator's Application Default Credentials; never put service-account keys in the app or source control. After provisioning, the user must sign out and back in so Firebase refreshes the ID token. This utility does not deploy Functions or change Firestore rules.

The existing customer, plan, subscription, transaction, analytics, profile, and loyalty/discount screens use their existing Firestore paths. The current schema does not provide a business transaction/refund writer, dedicated branch collection, configurable loyalty-tier thresholds, staff management, campaign management, or a camera QR scanner. These features require backend/schema and UI work before they can be considered live; the dashboard must not invent or client-author financial records. The existing claim-code redemption flow is available under More → Loyalty & Discounts → Discounts and is validated by trusted callable functions.

## Shared Firestore contract

The Flutter app and Admin Portal should use the default Firestore database in project `subberry-app`, with these paths and document IDs:

| Path | Document ID | Main fields | Client access |
| --- | --- | --- | --- |
| `businesses/{businessId}` | Stable business ID; same as the `businessId` custom claim | `name`, `category`, `rating`, `offer`, `imageUrl`, `address`, `about`, `galleryImageUrls`, `openingHours`, `memberBenefits`, `monthlyPriceInr`, `yearlyPriceInr`, `published`, `status`, `approvalStatus`, `verificationStatus`, `ownerUid`, `createdAt`, `updatedAt` | Public reads for published listings; matching operational business team manages |
| `businesses/{businessId}/private/application` | `application` | `ownerUid`, `ownerEmail`, `ownerName`, `registeredAddress`, `gstin`, `createdAt`, `updatedAt` | Admin SDK only; legal and owner details are not part of the public business document |
| `businessUsers/{uid}` | Firebase Authentication UID | `userId`, `businessId`, `businessRole`, `verificationStatus`, `createdAt`, `updatedAt` | Admin SDK only; used as a trusted business-role mapping |
| `businesses/{businessId}/plans/{planId}` | Stable plan ID such as `monthly` | `name`, `pricePaise`, `currency` (`INR`), `billingPeriod`, `duration`, `enabled`, `updatedAt` | Published plans readable; business managers manage |
| `businesses/{businessId}/discounts/{discountId}` | Stable discount ID | `name`, `description`, `isPercentage`, `value`, `tiers`, `products`, `branches`, `startsAt`, `endsAt`, `usageLimit`, `minimumPurchaseInr`, `status`, `updatedAt` | Published discounts readable; business managers manage |
| `customers/{uid}` | Firebase Authentication UID | Existing profile fields plus server-managed `basicMembershipStatus` and `activeBasicMembershipId` | Customer reads/writes only profile fields; server manages membership fields |
| `businesses/{businessId}/customers/{uid}` | Firebase Authentication UID | Business-scoped customer summary such as `customerId`, `displayName`, `joinedAt` | Business team reads; trusted backend writes |
| `businesses/{businessId}/loyaltyMembers/{uid}` | Firebase Authentication UID | `points`, `currentTier`, `highestTier`, `spendPaise`, `updatedAt` | Customer and matching business team read; trusted backend writes |
| `subscriptions/{subscriptionId}` | Basic membership uses the customer's UID; merchant plans use a deterministic business/customer ID | `customerId`, optional `businessId`, `planId`, `billingPeriod`, `subscriptionStatus`, amount in INR/paise, Razorpay order/payment/subscription IDs, verification status, `startedAt`, `activatedAt`, `expiresAt`, `nextRenewalAt`, `renewalCount` | Customer reads their record; authorized admins read; trusted backend writes |
| `subscriptions/{uid}/paymentAttempts/{attemptId}` | Server-generated attempt ID | Order ID, payment ID, payment and verification statuses, timestamps | Customer and authorized admins read; trusted backend writes |
| `customers/{uid}/redemptions/{sha256(businessId|discountId)}` | Stable hash of business and offer IDs | Claim state/code, offer info, redemption result | Customer reads their own; trusted backend writes |
| `businesses/{businessId}/discounts/{discountId}/redemptions/{uid}` | Customer UID (one redemption per offer/customer) | Eligible amount, products, branch, savings, staff UID, status, timestamps | Customer and matching business team read; trusted backend writes |
| `transactions/{transactionId}` | Server-generated transaction ID | `customerId`, `businessId`, `subscriptionId`, `amountPaise`, `discountPaise`, `currency`, `paymentMethod`, `status`, `createdAt` | Customer and matching business team read; trusted backend writes |

Store currency values in paise for payment-related records (`100 paise = ₹1`). The discovery price fields ending in `Inr` are whole rupees for display only. Do not treat a client-created subscription or transaction as paid: payment verification and all entitlement, ledger, refund, and loyalty writes must come from trusted backend code. Firestore rules are in `firestore.rules`; deploy them before using the live client flows. Web code should use the same paths, field names, document IDs, and custom-claim rules.

## Membership billing and loyalty offer redemption

- **Basic Customer Membership:** The My Discounts button requests a ₹100 Razorpay TEST order from `createBasicSubscriptionOrder` (or `renewMembership` for renewal), opens Razorpay Checkout with the returned test key/order/amount, then asks `verifyBasicSubscriptionPayment` to validate the signature and captured payment. Only the server activates access for 30 days after successful verification. Cancelled or failed payments do not activate membership; payment attempts and transaction history are persisted by the backend.
- **Monthly and yearly business memberships:** These are business-created plans, not the ₹100 Subberry Basic Membership. The recurring checkout prices come only from the business record's `monthlyPriceInr` or `yearlyPriceInr` field; missing or invalid values reject checkout. Customers authorize a Razorpay subscription; authorization alone does not grant benefits. Access starts or extends only after the backend confirms a captured payment for the configured amount and billing period. Razorpay cycle counts are capped at 1,200 monthly or 100 yearly periods.
- Cancelling a recurring plan schedules cancellation at the end of the paid period. Benefits remain available until `expiresAt`, then the scheduled expiry job marks the membership expired. A failed renewal does not invalidate an already-paid period.
- Basic access requires an unexpired active membership and verified payment. Merchant access is additionally scoped to the matching `businessId`. The Basic Membership exemption requires both a trusted `businessUsers/{uid}` mapping or matching `businesses.ownerUid` and an approved, published business record. Pending, rejected, suspended, or unpublished applications do not block customer Basic Membership. Only trusted backend operations can change entitlement fields.

The customer/business account validation update changes the Basic Membership callable authorization. An authorized administrator should deploy the affected callables from the repository root:

```powershell
npx --yes firebase-tools deploy --only functions:subberry-functions:createBasicSubscriptionOrder,functions:subberry-functions:createMembershipOrder,functions:subberry-functions:renewMembership,functions:subberry-functions:createBasicMembershipQr,functions:subberry-functions:getBasicMembershipQrStatus,functions:subberry-functions:verifyBasicSubscriptionPayment,functions:subberry-functions:verifyMembershipPayment,functions:subberry-functions:markBasicSubscriptionPaymentInactive,functions:subberry-functions:requestDiscountRedemption --project subberry-app
```
- Expiry reminders are scheduled for 7, 3, and 1 day before expiry and on the expiry date; the expiry job also sends a one-time expired notice. Notification documents are stored under `customers/{uid}/notifications`. Flutter registers devices for FCM; configure APNs in Firebase for iOS push delivery. Web push is not configured.
- Customers can browse published business offers. An active verified membership is required to request a short-lived claim code. The backend checks membership, business/offer scope, tier, dates, products, branch, minimum spend, and usage rules before recording redemption atomically.
- Customer checkout can open the selected Firestore business plan and does not remove a cart item until checkout verification confirms an active membership. Failed, cancelled, or pending payments leave the cart unchanged.

The recurring checkout now validates selected Firestore plan documents in `createSubscription`. An authorized Firebase administrator must deploy the updated callables from the repository root before using Firestore-configured plans:

```powershell
npx --yes firebase-tools deploy --only functions:subberry-functions:createSubscription,functions:subberry-functions:verifySubscription --project subberry-app
```

### Configure Razorpay TEST credentials and webhooks

```powershell
firebase functions:secrets:set RAZORPAY_KEY_ID --project subberry-app
firebase functions:secrets:set RAZORPAY_KEY_SECRET --project subberry-app
firebase functions:secrets:set RAZORPAY_WEBHOOK_SECRET --project subberry-app
```

Configure TEST-mode values only. Register the Basic payment webhook at `https://us-central1-subberry-app.cloudfunctions.net/razorpayBasicSubscriptionWebhook` for `payment.authorized`, `payment.captured`, and `payment.failed`. Register the business recurring webhook at `https://us-central1-subberry-app.cloudfunctions.net/handleRazorpayWebhook` for its subscription and payment events. Never put the Razorpay Key Secret or webhook secret in Flutter or source control.

### Business verification deployment

The original workspace resolution, registration, and review callables have been deployed to `subberry-app` by its administrator. The admin review screen adds `listBusinessApplications` and a composite Firestore index. The logo upload flow changes `registerBusinessApplication`, so redeploy that callable with the app release. From the repository root, an authorized administrator must deploy these specific functions and the index before using the new screen:

```powershell
npx --yes firebase-tools deploy --only functions:subberry-functions:resolveBusinessWorkspace,functions:subberry-functions:registerBusinessApplication,functions:subberry-functions:reviewBusinessApplication,functions:subberry-functions:listBusinessApplications,firestore:indexes --project subberry-app
```

The admin account must have Firebase Auth custom claims `isActive: true` and `role` set to `Super Admin` or `Business Verification Admin`. The UI check is only for navigation; the server callables enforce authorization. Do not deploy the entire `subberry-functions` codebase when only these functions are needed, since it also contains billing and notification functions.

### Android TEST validation flow

1. Configure TEST credentials and the Basic payment webhook, deploy the reviewed Functions code after approval, install app dependencies, and run the app.
2. As a customer, tap **Subscribe for 30 days · ₹100** and complete a successful Razorpay TEST payment. Confirm activation occurs only after callable verification and records the payment/order IDs and 30-day expiry.
3. Cancel checkout and try a failed TEST payment; neither may activate membership. Retry an order, deliver duplicate callbacks/webhooks, and verify idempotency.
4. Confirm an already-active customer is not asked to subscribe again, renewal uses `renewMembership`, and business accounts are denied customer Basic Membership.
5. Separately test business recurring plans with their configured Firestore prices and the recurring webhook.

The local unit tests cover billing periods, signature/eligibility helpers, idempotency, and subscription status. Live Razorpay/Firebase testing requires TEST credentials, webhook registration, and approved deployment.

### Seed demo businesses and plans

The demo seeder creates clearly named, published Hyderabad businesses and enabled monthly/yearly plans, including Pet Care. Since published records in `subberry-app` are visible to customers, apply these only when that is intended. The default run is a dry run and refuses to overwrite documents not marked as its own demo data.

```powershell
cd subberry-functions
gcloud auth application-default login
node scripts/seed_demo_businesses.js
node scripts/seed_demo_businesses.js --apply
```

The apply command uses Firebase Admin Application Default Credentials and writes only demo business and plan documents. It does not create memberships, subscriptions, transactions, redemptions, ratings, or popularity counts. Successful test subscriptions also require deployed recurring-subscription functions configured with Razorpay TEST credentials and webhooks. TREND appears only after confirmed discount redemptions; MOST USED reflects the signed-in customer’s actual verified activity.

## Run

```sh
flutter pub get
flutter run
```

Run the focused widget coverage with:

```sh
flutter test
```
