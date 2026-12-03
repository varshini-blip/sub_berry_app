import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sub_berry_app/data/cart_test_membership_plans.dart';
import 'package:sub_berry_app/data/mock_data.dart';
import 'package:sub_berry_app/screens/customer_utility_screens.dart';
import 'package:sub_berry_app/screens/membership_checkout_screen.dart';
import 'package:sub_berry_app/screens/membership_plans_screen.dart';
import 'package:sub_berry_app/screens/payment_method_selection_screen.dart';
import 'package:sub_berry_app/services/customer_cart_service.dart';
import 'package:sub_berry_app/services/firestore_repository.dart';
import 'package:sub_berry_app/services/membership_eligibility.dart';

const _customerId = 'customer-1';
const _businessId = 'business-1';

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

FirestoreDocument _activeMembership(String businessId) => FirestoreDocument(
  id: 'subscription-$businessId',
  data: {
    'businessId': businessId,
    'customerId': _customerId,
    'businessName': 'Sample Business',
    'planName': 'Monthly Local Plan',
    'billingPeriod': 'monthly',
    'amountInr': 299,
    'subscriptionStatus': 'active',
    'paymentStatus': 'captured',
    'paymentVerificationStatus': 'verified',
    'razorpaySubscriptionStatus': 'active',
    'razorpayPaymentId': 'payment-$businessId',
    'expiresAt': DateTime.now().add(const Duration(days: 30)),
  },
);

CustomerCartItem _cartItem(String businessId, String name, int price) =>
    CustomerCartItem(
      businessId: businessId,
      businessName: name,
      imageUrl: '',
      planId: 'monthly',
      planName: 'Monthly Local Plan',
      billingPeriod: 'Monthly',
      priceInr: price,
      validity: '1 month',
      benefits: const ['A complimentary coffee'],
    );

List<FirestoreDocument> _availablePlans() => [
  const FirestoreDocument(
    id: 'monthly',
    data: {
      'name': 'Monthly Local Plan',
      'pricePaise': 29900,
      'currency': 'INR',
      'billingPeriod': 'monthly',
      'duration': '1 month',
      'benefits': ['A complimentary coffee'],
      'enabled': true,
    },
  ),
  const FirestoreDocument(
    id: 'yearly',
    data: {
      'name': 'Annual Local Plan',
      'pricePaise': 269000,
      'currency': 'INR',
      'billingPeriod': 'yearly',
      'duration': '12 months',
      'benefits': ['A complimentary coffee'],
      'enabled': true,
    },
  ),
];

void main() {
  final cart = CustomerCartService.instance;

  setUp(() {
    for (final item in cart.items) {
      cart.remove(item);
    }
  });

  testWidgets(
    'active membership disables Add to Cart and links to My Membership',
    (tester) async {
      _useTallViewport(tester);
      var openedMemberships = false;
      const business = Business(
        id: _businessId,
        name: 'Sample Business',
        category: 'Cafe',
        rating: '4.9',
        offer: '',
        imageUrl: '',
        tint: Color(0xFFB38D71),
        icon: Icons.coffee_rounded,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MembershipPlansScreen(
            business: business,
            planRecordsStream: Stream.value(_availablePlans()),
            customerId: _customerId,
            customerSubscriptionsStreamBuilder: (_) =>
                Stream.value([_activeMembership(_businessId)]),
            onViewMyMembership: () => openedMemberships = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('You are already a member'), findsOneWidget);
      expect(
        find.text(
          'You already have an active membership with this business. You can select a new plan after your current membership expires.',
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('View My Membership'));
      await tester.tap(find.text('View My Membership'));
      expect(openedMemberships, isTrue);
      final addButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Add to Cart'),
      );
      expect(addButton.onPressed, isNull);
      expect(cart.items, isEmpty);
    },
  );

  testWidgets('matching unpaid created subscription enables Add to Cart', (
    tester,
  ) async {
    _useTallViewport(tester);
    const business = Business(
      id: 'business-resume',
      name: 'Resume Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
      hasNestedPlans: true,
    );
    const plan = FirestoreDocument(
      id: 'monthly-plan',
      data: {
        'name': 'Monthly Local Plan',
        'pricePaise': 29900,
        'currency': 'INR',
        'billingPeriod': 'monthly',
        'duration': '1 month',
        'benefits': ['A complimentary coffee'],
        'enabled': true,
      },
    );
    const pendingCreated = FirestoreDocument(
      id: 'subscription-resume',
      data: {
        'businessId': 'business-resume',
        'customerId': _customerId,
        'businessName': 'Resume Cafe',
        'planId': 'monthly-plan',
        'planName': 'Monthly Local Plan',
        'billingPeriod': 'monthly',
        'amountInr': 299,
        'amountPaise': 29900,
        'subscriptionStatus': 'payment_pending',
        'paymentStatus': 'pending',
        'paymentVerificationStatus': 'pending',
        'razorpaySubscriptionId': 'sub-created',
        'razorpaySubscriptionStatus': 'created',
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MembershipPlansScreen(
            business: business,
            embedded: true,
            planRecordsStream: Stream.value([plan]),
            customerId: _customerId,
            customerSubscriptionsStreamBuilder: (_) =>
                Stream.value([pendingCreated]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final addButton = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('add-plan-Monthly Local Plan')),
    );
    expect(addButton.onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('add-plan-Monthly Local Plan')));
    await tester.pumpAndSettle();
    expect(cart.items.single.businessId, business.id);
    expect(cart.items.single.planId, plan.id);
  });

  testWidgets('matching unpaid created subscription enables Cart checkout', (
    tester,
  ) async {
    _useTallViewport(tester);
    final item = _cartItem('business-resume', 'Resume Cafe', 299);
    expect(cart.add(item), CustomerCartAddResult.added);
    const pendingCreated = FirestoreDocument(
      id: 'subscription-resume',
      data: {
        'businessId': 'business-resume',
        'customerId': _customerId,
        'businessName': 'Resume Cafe',
        'planId': 'monthly',
        'planName': 'Monthly Local Plan',
        'billingPeriod': 'monthly',
        'amountInr': 299,
        'amountPaise': 29900,
        'subscriptionStatus': 'payment_pending',
        'paymentStatus': 'pending',
        'paymentVerificationStatus': 'pending',
        'razorpaySubscriptionId': 'sub-created',
        'razorpaySubscriptionStatus': 'created',
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MembershipCheckoutScreen(
          items: [item],
          customerId: _customerId,
          planRecordsStreamBuilder: (_) => Stream.value(_availablePlans()),
          customerSubscriptionsStreamBuilder: (_) =>
              Stream.value([pendingCreated]),
          onPayRealItem: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final pay = tester.widget<FilledButton>(
      find.byKey(const ValueKey('checkout-pay-business-resume')),
    );
    expect(pay.onPressed, isNotNull);
  });

  testWidgets('checkout blocks an ineligible business but permits another', (
    tester,
  ) async {
    _useTallViewport(tester);
    final blockedItem = _cartItem('business-blocked', 'Blocked Cafe', 299);
    final eligibleItem = _cartItem('business-eligible', 'Eligible Cafe', 299);
    expect(cart.add(blockedItem), CustomerCartAddResult.added);
    expect(cart.add(eligibleItem), CustomerCartAddResult.added);
    var eligiblePayCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: MembershipCheckoutScreen(
          items: [blockedItem, eligibleItem],
          customerId: _customerId,
          planRecordsStreamBuilder: (_) => Stream.value(_availablePlans()),
          customerSubscriptionsStreamBuilder: (_) =>
              Stream.value([_activeMembership('business-blocked')]),
          onPayRealItem: (item, selection) => eligiblePayCalled =
              item == eligibleItem &&
              selection.method == MembershipPaymentMethod.googlePayUpi,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final blockedPay = tester.widget<FilledButton>(
      find.byKey(const ValueKey('checkout-pay-business-blocked')),
    );
    final eligiblePay = tester.widget<FilledButton>(
      find.byKey(const ValueKey('checkout-pay-business-eligible')),
    );
    expect(blockedPay.onPressed, isNull);
    expect(eligiblePay.onPressed, isNotNull);
    expect(
      find.text(
        'You already have an active membership with this business. You can select a new plan after your current membership expires.',
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('checkout-pay-business-eligible')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PaymentMethodSelectionScreen), findsOneWidget);
    await tester.tap(find.text('Google Pay UPI'));
    await tester.pumpAndSettle();
    expect(eligiblePayCalled, isTrue);
    expect(cart.items, hasLength(2));
  });

  testWidgets('confirmed unpaid cancellation enables checkout', (tester) async {
    _useTallViewport(tester);
    final item = _cartItem('business-cancelled', 'Cancelled Cafe', 299);
    expect(cart.add(item), CustomerCartAddResult.added);
    const cancelledUnpaid = FirestoreDocument(
      id: 'cancelled-unpaid',
      data: {
        'businessId': 'business-cancelled',
        'customerId': _customerId,
        'businessName': 'Cancelled Cafe',
        'planName': 'Monthly Local Plan',
        'billingPeriod': 'monthly',
        'amountInr': 299,
        'subscriptionStatus': 'cancelled',
        'paymentStatus': 'failed',
        'paymentVerificationStatus': 'failed',
        'razorpaySubscriptionId': 'sub_cancelled',
        'razorpaySubscriptionStatus': 'cancelled',
      },
    );
    var paymentOptionsOpened = false;

    await tester.pumpWidget(
      MaterialApp(
        home: MembershipCheckoutScreen(
          items: [item],
          customerId: _customerId,
          planRecordsStreamBuilder: (_) => Stream.value(_availablePlans()),
          customerSubscriptionsStreamBuilder: (_) =>
              Stream.value([cancelledUnpaid]),
          onPayRealItem: (_, selection) =>
              paymentOptionsOpened =
                  selection.method == MembershipPaymentMethod.googlePayUpi,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final pay = tester.widget<FilledButton>(
      find.byKey(const ValueKey('checkout-pay-business-cancelled')),
    );
    expect(pay.onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('checkout-pay-business-cancelled')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Google Pay UPI'));
    await tester.pumpAndSettle();
    expect(paymentOptionsOpened, isTrue);
  });

  testWidgets('Cart identifies and preserves an ineligible saved item', (
    tester,
  ) async {
    _useTallViewport(tester);
    final blockedItem = _cartItem('business-blocked', 'Blocked Cafe', 299);
    final eligibleItem = _cartItem('business-eligible', 'Eligible Cafe', 499);
    expect(cart.add(blockedItem), CustomerCartAddResult.added);
    expect(cart.add(eligibleItem), CustomerCartAddResult.added);

    await tester.pumpWidget(
      MaterialApp(
        home: CartScreen(
          customerId: _customerId,
          customerSubscriptionsStreamBuilder: (_) =>
              Stream.value([_activeMembership('business-blocked')]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Blocked Cafe'), findsWidgets);
    expect(find.text('Eligible Cafe'), findsOneWidget);
    expect(find.text('You are already a member'), findsOneWidget);

    final blockedTile = find.byKey(
      const ValueKey('cart-item-business-blocked-monthly'),
    );
    await tester.tap(
      find.descendant(of: blockedTile, matching: find.byType(IconButton)).first,
    );
    await tester.pumpAndSettle();

    expect(cart.items, [eligibleItem]);
    expect(find.text('Blocked Cafe'), findsNothing);
    expect(find.text('Eligible Cafe'), findsOneWidget);
  });

  testWidgets('checkout fails closed when membership status cannot load', (
    tester,
  ) async {
    _useTallViewport(tester);
    final item = _cartItem('business-offline', 'Offline Cafe', 299);
    expect(cart.add(item), CustomerCartAddResult.added);

    await tester.pumpWidget(
      MaterialApp(
        home: MembershipCheckoutScreen(
          items: [item],
          customerId: _customerId,
          customerSubscriptionsStreamBuilder: (_) =>
              Stream.error(StateError('offline')),
          onPayRealItem: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('checkout-pay-business-offline')),
          )
          .onPressed,
      isNull,
    );
    expect(
      find.text('Membership status could not be verified'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('debug demo fixture control simulates an active plan locally', (
    tester,
  ) async {
    if (!isCartTestModeEnabled) return;
    _useTallViewport(tester);
    const demoBusinessId = '7spiHppT5TAF9aCe27t0';
    const business = Business(
      id: demoBusinessId,
      name: 'exceloe',
      category: 'Cafe',
      rating: '4.9',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
    );
    DemoMembershipEligibilityFixtures.instance.clearFixture(demoBusinessId);

    await tester.pumpWidget(
      MaterialApp(home: MembershipPlansScreen(business: business)),
    );
    await tester.pumpAndSettle();

    final fixtureControl = find.text(
      'DEBUG ONLY · MEMBERSHIP ELIGIBILITY TEST',
    );
    await tester.ensureVisible(fixtureControl);
    expect(fixtureControl, findsOneWidget);
    await tester.tap(
      find.byType(DropdownButtonFormField<DemoMembershipEligibilityFixture>),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Active yearly membership').last);
    await tester.pumpAndSettle();

    expect(find.text('You are already a member'), findsOneWidget);
    expect(find.text('Yearly Membership · Active'), findsOneWidget);
    expect(cart.items, isEmpty);
    DemoMembershipEligibilityFixtures.instance.clearFixture(demoBusinessId);
  });
}
