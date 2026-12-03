import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sub_berry_app/data/cart_test_membership_plans.dart';
import 'package:sub_berry_app/services/firestore_repository.dart';
import 'package:sub_berry_app/services/membership_eligibility.dart';

const _customerId = 'customer-1';
const _businessId = 'business-1';
final _now = DateTime.utc(2026, 6, 1);

FirestoreDocument _subscription({
  String businessId = _businessId,
  String customerId = _customerId,
  String status = 'active',
  String billingPeriod = 'monthly',
  DateTime? expiresAt,
  String paymentStatus = 'captured',
  String verificationStatus = 'verified',
  String? razorpayStatus = 'active',
  String? razorpayPaymentId = 'pay-1',
}) => FirestoreDocument(
  id: 'subscription-1',
  data: {
    'businessId': businessId,
    'customerId': customerId,
    'businessName': 'Sample Business',
    'planName': 'Sample Plan',
    'billingPeriod': billingPeriod,
    'amountInr': 299,
    'subscriptionStatus': status,
    'paymentStatus': paymentStatus,
    'paymentVerificationStatus': verificationStatus,
    'razorpaySubscriptionId': 'sub-existing',
    'razorpaySubscriptionStatus': razorpayStatus,
    'razorpayPaymentId': razorpayPaymentId,
    'planId': 'monthly',
    'amountPaise': 29900,
    'expiresAt': expiresAt ?? _now.add(const Duration(days: 30)),
  },
);

MembershipEligibilityResult _check(
  List<FirestoreDocument> documents, {
  String customerId = _customerId,
  String businessId = _businessId,
  String? selectedPlanId,
  String? selectedBillingPeriod,
  int? selectedAmountPaise,
}) => evaluateMembershipEligibility(
  documents: documents,
  customerId: customerId,
  businessId: businessId,
  selectedPlanId: selectedPlanId,
  selectedBillingPeriod: selectedBillingPeriod,
  selectedAmountPaise: selectedAmountPaise,
  now: _now,
);

void main() {
  test('active monthly and yearly memberships block only their business', () {
    for (final period in ['monthly', 'yearly']) {
      final result = _check([_subscription(billingPeriod: period)]);
      expect(result.status, MembershipEligibilityStatus.activeMembership);
      expect(result.membership?.planName, 'Sample Plan');
      expect(result.membership?.priceInr, 299);
      expect(
        _check([_subscription(businessId: 'another-business')]).canPurchase,
        isTrue,
      );
    }
  });

  test('expired memberships allow purchase when no renewal is unresolved', () {
    final expiredData = _subscription(
      status: 'expired',
      expiresAt: _now.subtract(const Duration(days: 1)),
      razorpayStatus: 'cancelled',
    ).data;
    expiredData['expiresAt'] = Timestamp.fromDate(
      _now.subtract(const Duration(days: 1)),
    );
    final result = _check([
      FirestoreDocument(id: 'subscription-expired', data: expiredData),
    ]);

    expect(result.canPurchase, isTrue);
  });

  test('a cancelled paid period blocks purchase until its expiry', () {
    final result = _check([
      _subscription(
        status: 'cancelled',
        expiresAt: _now.add(const Duration(days: 5)),
        razorpayStatus: 'cancelled',
      ),
    ]);

    expect(result.status, MembershipEligibilityStatus.activeMembership);
    expect(result.membership?.statusLabel, 'Cancelled · validity remains');
  });

  test('confirmed unpaid cancellation without expiry allows a new purchase', () {
    final data = _subscription(
      status: 'cancelled',
      paymentStatus: 'failed',
      verificationStatus: 'failed',
      razorpayStatus: 'cancelled',
      razorpayPaymentId: null,
    ).data..remove('expiresAt');

    expect(
      _check([FirestoreDocument(id: 'cancelled-unpaid', data: data)]).canPurchase,
      isTrue,
    );
  });

  test('cancelled record without confirmed terminal payment state stays blocked', () {
    final data = _subscription(
      status: 'cancelled',
      paymentStatus: 'pending',
      verificationStatus: 'pending',
      razorpayStatus: 'cancelled',
      razorpayPaymentId: null,
    ).data..remove('expiresAt');

    expect(
      _check([FirestoreDocument(id: 'cancelled-pending', data: data)]).status,
      MembershipEligibilityStatus.paymentPending,
    );
  });

  test(
    'pending payments, unverified active records and unknown states block',
    () {
      final pendingPayment = _subscription(
        status: 'payment_pending',
        paymentStatus: 'pending',
        verificationStatus: 'pending',
        razorpayStatus: 'created',
        razorpayPaymentId: null,
      );
      final unverifiedActive = _subscription(
        verificationStatus: 'pending',
        razorpayPaymentId: null,
      );
      final unknown = _subscription(status: 'unexpected-status');

      for (final document in [pendingPayment, unverifiedActive, unknown]) {
        expect(
          _check([document]).status,
          MembershipEligibilityStatus.paymentPending,
        );
      }
    },
  );

  test('matching unpaid created subscription can resume safely', () {
    final result = _check(
      [
        _subscription(
          status: 'payment_pending',
          paymentStatus: 'pending',
          verificationStatus: 'pending',
          razorpayStatus: 'created',
          razorpayPaymentId: null,
        ),
      ],
      selectedPlanId: 'monthly',
      selectedBillingPeriod: 'monthly',
      selectedAmountPaise: 29900,
    );

    expect(result.canPurchase, isTrue);
  });

  test('created subscription cannot resume for a different plan or auth', () {
    final matching = _subscription(
      status: 'payment_pending',
      paymentStatus: 'pending',
      verificationStatus: 'pending',
      razorpayStatus: 'created',
      razorpayPaymentId: null,
    );
    final withAuthorization = FirestoreDocument(
      id: matching.id,
      data: {...matching.data, 'authorizationPaymentId': 'pay-auth'},
    );

    expect(
      _check(
        [matching],
        selectedPlanId: 'yearly',
        selectedBillingPeriod: 'yearly',
        selectedAmountPaise: 299000,
      ).status,
      MembershipEligibilityStatus.paymentPending,
    );
    expect(
      _check(
        [withAuthorization],
        selectedPlanId: 'monthly',
        selectedBillingPeriod: 'monthly',
        selectedAmountPaise: 29900,
      ).status,
      MembershipEligibilityStatus.paymentPending,
    );
  });

  test('membership records for another UID fail closed', () {
    final result = _check([_subscription(customerId: 'customer-2')]);

    expect(result.status, MembershipEligibilityStatus.unavailable);
  });

  test('subscription read failures fail closed', () async {
    final controller = MembershipEligibilityController(
      customerId: _customerId,
      streamBuilder: (_) => Stream.error(StateError('offline')),
      demoFixtures: DemoMembershipEligibilityFixtures(
        debugBuild: false,
        testModeEnabled: true,
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(
      controller.resultFor(_businessId).status,
      MembershipEligibilityStatus.unavailable,
    );
    controller.dispose();
  });

  test('debug fixtures affect only their demo business and only in debug', () {
    const demoBusinessId = '7spiHppT5TAF9aCe27t0';
    const otherBusinessId = 'NOJ9ZUxtuq3Y7E6ORL9Z';
    final fixtures = DemoMembershipEligibilityFixtures(
      debugBuild: true,
      testModeEnabled: true,
    );
    fixtures.setFixture(
      demoBusinessId,
      DemoMembershipEligibilityFixture.activeYearlyMembership,
    );

    final simulated = fixtures.resultFor(demoBusinessId, now: _now);
    expect(simulated.status, MembershipEligibilityStatus.activeMembership);
    expect(simulated.membership?.billingPeriod, 'yearly');
    expect(fixtures.resultFor(otherBusinessId, now: _now).canPurchase, isTrue);
    expect(isCartTestBusiness(demoBusinessId), isTrue);

    final profileFixtures = DemoMembershipEligibilityFixtures(
      debugBuild: false,
      testModeEnabled: true,
    );
    profileFixtures.setFixture(
      demoBusinessId,
      DemoMembershipEligibilityFixture.activeMonthlyMembership,
    );
    expect(profileFixtures.enabled, isFalse);
    expect(profileFixtures.resultFor(demoBusinessId).canPurchase, isTrue);
  });

  test('a demo fixture cannot override an actual backend membership', () async {
    const demoBusinessId = '7spiHppT5TAF9aCe27t0';
    final fixtures =
        DemoMembershipEligibilityFixtures(
          debugBuild: true,
          testModeEnabled: true,
        )..setFixture(
          demoBusinessId,
          DemoMembershipEligibilityFixture.noExistingMembership,
        );
    final controller = MembershipEligibilityController(
      customerId: _customerId,
      streamBuilder: (_) =>
          Stream.value([_subscription(businessId: demoBusinessId)]),
      demoFixtures: fixtures,
    );
    await Future<void>.delayed(Duration.zero);

    expect(
      controller
          .resultFor(demoBusinessId, isDemoBusiness: true, now: _now)
          .status,
      MembershipEligibilityStatus.activeMembership,
    );
    controller.dispose();
  });
}
