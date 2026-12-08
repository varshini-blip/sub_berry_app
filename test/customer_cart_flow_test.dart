import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sub_berry_app/data/cart_test_membership_plans.dart';
import 'package:sub_berry_app/data/mock_data.dart';
import 'package:sub_berry_app/screens/business_details_screen.dart';
import 'package:sub_berry_app/screens/customer_utility_screens.dart';
import 'package:sub_berry_app/screens/membership_checkout_screen.dart';
import 'package:sub_berry_app/screens/membership_plans_screen.dart';
import 'package:sub_berry_app/screens/payment_method_selection_screen.dart';
import 'package:sub_berry_app/screens/plan_selection_screen.dart';
import 'package:sub_berry_app/services/customer_cart_service.dart';
import 'package:sub_berry_app/services/firestore_repository.dart';

void main() {
  final cart = CustomerCartService.instance;

  setUp(() {
    for (final item in cart.items) {
      cart.remove(item);
    }
  });

  testWidgets('plan picker is hidden after a verified Basic subscription', (
    tester,
  ) async {
    final memberships = StreamController<List<FirestoreDocument>>();
    var checkoutOpened = false;
    addTearDown(memberships.close);
    const business = Business(
      id: 'business-42',
      name: 'Oro Coffee House',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BusinessDetailsScreen(
          business: business,
          showBusinessBasicSubscription: true,
          onProceedToCheckout: () => checkoutOpened = true,
          customerId: 'customer-1',
          customerSubscriptionsStreamBuilder: (_) => memberships.stream,
          planRecordsStreamBuilder: (_) => Stream.value([
            businessBasicPlanRecord,
            ..._availablePlans(['monthly', 'yearly']),
            const FirestoreDocument(
              id: 'quarterly-plan',
              data: {
                'name': 'Quarterly Member Plan',
                'enabled': true,
                'billingPeriod': 'quarterly',
                'currency': 'INR',
                'pricePaise': 79900,
                'benefits': ['Priority bookings'],
                'branches': ['Hyderabad'],
              },
            ),
          ]),
        ),
      ),
    );
    memberships.add([]);
    await tester.pumpAndSettle();
    expect(find.text('Basic Subscription'), findsOneWidget);
    expect(find.text('Monthly Local Plan'), findsNothing);
    expect(find.text('Quarterly Member Plan'), findsNothing);
    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();
    expect(checkoutOpened, isTrue);
    expect(cart.items.single.priceInr, 100);

    memberships.add([
      FirestoreDocument(
        id: 'verified',
        data: {
          'businessId': business.id,
          'planId': businessBasicPlanRecord.id,
          'billingPeriod': 'monthly',
          'subscriptionStatus': 'active',
          'paymentVerificationStatus': 'verified',
          'razorpaySubscriptionId': 'sub_1',
          'razorpayPaymentId': 'pay_1',
          'expiresAt': DateTime.now().add(const Duration(days: 10)),
        },
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Membership Plans'), findsNothing);
    expect(find.text('Choose your plan'), findsNothing);
    for (final name in ['Starter', 'Silver', 'Gold', 'Platinum', 'Diamond']) {
      expect(find.text(name), findsNothing);
    }
    expect(find.textContaining('in-app'), findsNothing);
    expect(find.text('Subscribe'), findsNothing);
    expect(find.text('Monthly Local Plan'), findsNothing);
    expect(find.text('Quarterly Member Plan'), findsNothing);
    expect(find.text('Annual Local Plan'), findsNothing);
    await tester.pump(const Duration(seconds: 16));
    expect(find.text('Membership Plans'), findsNothing);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('selected plan is added to cart without opening checkout', (
    tester,
  ) async {
    const business = Business(
      id: 'business-42',
      name: 'Oro Coffee House',
      category: 'Cafe',
      rating: '4.9',
      offer: '2× points this week',
      imageUrl: 'https://example.com/oro-logo.png',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
      monthlyPrice: 299,
      yearlyPrice: 2690,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: BusinessDetailsScreen(
          business: business,
          planRecordsStreamBuilder: (_) =>
              Stream.value(_availablePlans(['monthly', 'yearly'])),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Monthly Local Plan'), findsOneWidget);
    await tester.tap(find.text('Monthly Local Plan'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -260),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-plan-Monthly Local Plan')));
    await tester.pumpAndSettle();
    expect(find.byType(PlanSelectionScreen), findsNothing);
    expect(find.text('Cart updated'), findsOneWidget);
    expect(find.text('View Cart'), findsOneWidget);
    expect(cart.items, hasLength(1));
    expect(cart.items.single.businessId, 'business-42');
    expect(cart.items.single.businessName, 'Oro Coffee House');
    expect(cart.items.single.imageUrl, 'https://example.com/oro-logo.png');
    expect(cart.items.single.planId, 'monthly');
    expect(cart.items.single.planName, 'Monthly Local Plan');
    expect(cart.items.single.priceInr, 299);
    expect(cart.items.single.validity, '1 month');
    expect(cart.items.single.billingPeriod, 'Monthly');
    expect(cart.items.single.benefits, ['A complimentary coffee']);

    await tester.tap(find.text('View Cart'));
    await tester.pumpAndSettle();
    expect(find.byType(CartScreen), findsOneWidget);
    expect(find.text('Monthly Local Plan'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('cart-business-logo-business-42')),
      findsOneWidget,
    );
    expect(find.text('1 month · ₹299'), findsOneWidget);
    expect(find.text('A complimentary coffee'), findsOneWidget);
  });

  testWidgets(
    'duplicate Cart SnackBar automatically dismisses after 3 seconds',
    (tester) async {
      const business = Business(
        id: 'snackbar-duration-business',
        name: 'SnackBar Cafe',
        category: 'Cafe',
        rating: '',
        offer: '',
        imageUrl: '',
        tint: Color(0xFFB38D71),
        icon: Icons.coffee_rounded,
      );
      final item = CustomerCartItem(
        businessId: business.id,
        businessName: business.name,
        imageUrl: business.imageUrl,
        business: business,
        planId: 'monthly',
        planName: 'Monthly Local Plan',
        billingPeriod: 'Monthly',
        priceInr: 299,
        validity: '1 month',
        benefits: const ['A complimentary coffee'],
      );
      expect(cart.add(item), CustomerCartAddResult.added);

      await tester.pumpWidget(
        MaterialApp(
          home: MembershipPlansScreen(
            business: business,
            planRecordsStream: Stream.value(_availablePlans(['monthly'])),
            initialPlanId: 'monthly',
            onOpenCart: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to Cart'));
      await tester.pumpAndSettle();

      expect(
        find.text('Monthly Local Plan is already in your cart.'),
        findsOneWidget,
      );
      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snackBar.duration, const Duration(seconds: 3));

      await tester.pump(const Duration(seconds: 2));
      expect(
        find.text('Monthly Local Plan is already in your cart.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(
        find.text('Monthly Local Plan is already in your cart.'),
        findsNothing,
      );
      expect(cart.items, [item]);
    },
  );

  testWidgets('changing a business plan requires confirmation', (tester) async {
    const business = Business(
      id: 'business-replace',
      name: 'Plan Change Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: 'https://example.com/oro-logo.png',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
    );

    Future<void> openPlans() async {
      await tester.pumpWidget(
        MaterialApp(
          home: BusinessDetailsScreen(
            business: business,
            planRecordsStreamBuilder: (_) =>
                Stream.value(_availablePlans(['monthly', 'yearly'])),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await openPlans();
    await tester.tap(find.text('Monthly Local Plan'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -260),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-plan-Monthly Local Plan')));
    await tester.pumpAndSettle();
    expect(find.text('Cart updated'), findsOneWidget);
    await tester.tap(find.text('Continue Shopping'));
    await tester.pumpAndSettle();
    expect(cart.items.single.planId, 'monthly');

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annual Local Plan'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -220),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-plan-Annual Local Plan')));
    await tester.pumpAndSettle();
    expect(find.text('Replace your cart selection?'), findsOneWidget);
    expect(cart.items.single.planId, 'monthly');

    await tester.tap(find.text('Keep current plan'));
    await tester.pumpAndSettle();
    expect(cart.items.single.planId, 'monthly');

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -220),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-plan-Annual Local Plan')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace plan'));
    await tester.pumpAndSettle();
    expect(find.text('Cart updated'), findsOneWidget);
    await tester.tap(find.text('Continue Shopping'));
    await tester.pumpAndSettle();
    expect(cart.items, hasLength(1));
    expect(cart.items.single.planId, 'yearly');

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -220),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-plan-Annual Local Plan')));
    await tester.pumpAndSettle();
    expect(cart.items, hasLength(1));
    expect(
      find.text('Annual Local Plan is already in your cart.'),
      findsOneWidget,
    );
    expect(find.text('Replace your cart selection?'), findsNothing);
  });

  testWidgets('Proceed to Payment adds once and opens checkout callback', (
    tester,
  ) async {
    const business = Business(
      id: 'business-proceed',
      name: 'Checkout Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
    );
    var checkoutOpened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: BusinessDetailsScreen(
          business: business,
          planRecordsStreamBuilder: (_) =>
              Stream.value(_availablePlans(['monthly'])),
          onProceedToCheckout: () => checkoutOpened++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proceed to Payment'));
    await tester.pumpAndSettle();
    expect(cart.items, hasLength(1));
    expect(checkoutOpened, 1);

    await tester.tap(find.text('Proceed to Payment'));
    await tester.pumpAndSettle();
    expect(cart.items, hasLength(1));
    expect(checkoutOpened, 2);
  });

  testWidgets('existing cart service items remain visible and removable', (
    tester,
  ) async {
    final item = CustomerCartItem(
      businessId: 'business-42',
      businessName: 'Oro Coffee House',
      planId: 'monthly',
      planName: 'The Regular',
      imageUrl: '',
      priceInr: 299,
      validity: '1 month',
      billingPeriod: 'Monthly',
    );
    expect(cart.add(item), CustomerCartAddResult.added);

    await tester.pumpWidget(
      MaterialApp(
        home: CartScreen(
          planRecordsStreamBuilder: (_) =>
              Stream.value(_availablePlans(['monthly'])),
          customerId: 'customer-42',
          customerSubscriptionsStreamBuilder: (_) => Stream.value([]),
          watchLoyaltyMember: ({required businessId, required customerId}) =>
              Stream.value(
                FirestoreDocument(
                  id: customerId,
                  data: const {'currentTier': 'Gold', 'spendPaise': 580000},
                ),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('The Regular'), findsOneWidget);
    expect(find.text('Oro Coffee House'), findsOneWidget);
    expect(find.text('Your Purchase Journey'), findsOneWidget);
    expect(find.text('Gold Tier'), findsOneWidget);
    expect(find.text('\u20b95800'), findsOneWidget);
    expect(find.text('1 month · ₹299'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Order Summary'), 160);
    expect(find.text('Total to Unlock'), findsOneWidget);
    expect(find.text('₹299'), findsNWidgets(2));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Proceed to Checkout'),
          )
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.text('Proceed to Checkout'));
    await tester.pumpAndSettle();
    expect(find.byType(MembershipCheckoutScreen), findsOneWidget);
    expect(find.text('1 membership selected'), findsOneWidget);
    expect(find.text('₹299 / month'), findsOneWidget);
    await tester.tap(find.text('Pay ₹299'));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentMethodSelectionScreen), findsOneWidget);
    expect(find.text('Bill total'), findsOneWidget);
    expect(find.text('₹299'), findsWidgets);
    await tester.tap(find.byTooltip('Back to Checkout'));
    await tester.pumpAndSettle();
    expect(find.byType(MembershipCheckoutScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Back to Cart'));
    await tester.pumpAndSettle();
    expect(find.byType(CartScreen), findsOneWidget);

    await tester.scrollUntilVisible(find.text('The Regular'), 160);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('The Regular'));
    await tester.tap(find.text('The Regular'));
    await tester.pumpAndSettle();
    expect(find.text('SUBSCRIPTION'), findsOneWidget);
    expect(find.text('Oro Coffee House'), findsOneWidget);

    await tester.tap(find.byTooltip('Back to business'));
    await tester.pumpAndSettle();
    final cartScroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    cartScroll.jumpTo(cartScroll.minScrollExtent);
    await tester.pumpAndSettle();
    final remove = find.byTooltip('Remove cart item The Regular');
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('Your Cart is empty'), findsOneWidget);
    expect(
      find.text('Explore businesses and add your favourite membership plans.'),
      findsOneWidget,
    );
    expect(find.text('Proceed to Checkout'), findsNothing);
    expect(cart.items, isEmpty);
  });

  testWidgets('Cart totals include demo prices but not demo payable amount', (
    tester,
  ) async {
    if (!isCartTestModeEnabled) return;

    final realItem = CustomerCartItem(
      businessId: 'real-cafe',
      businessName: 'Real Cafe',
      imageUrl: '',
      planId: 'real-monthly',
      planName: 'Monthly Membership',
      billingPeriod: 'Monthly',
      priceInr: 499,
      validity: '1 month',
    );
    final creamStoneDemoItem = CustomerCartItem(
      businessId: 'NOJ9ZUxtuq3Y7E6ORL9Z',
      businessName: 'cream stone',
      imageUrl: '',
      planId: 'cart-test-cream-stone-monthly',
      planName: 'Monthly Membership',
      billingPeriod: 'Monthly',
      priceInr: 299,
      validity: '1 month',
      isTestPlan: true,
    );
    final exceloeDemoItem = CustomerCartItem(
      businessId: '7spiHppT5TAF9aCe27t0',
      businessName: 'exceloe',
      imageUrl: '',
      planId: 'cart-test-exceloe-monthly',
      planName: 'Monthly Membership',
      billingPeriod: 'Monthly',
      priceInr: 499,
      validity: '1 month',
      isTestPlan: true,
    );
    expect(cart.add(creamStoneDemoItem), CustomerCartAddResult.added);
    expect(cart.add(exceloeDemoItem), CustomerCartAddResult.added);

    await tester.pumpWidget(const MaterialApp(home: CartScreen()));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Order Summary'), 160);
    expect(find.text('2 passes'), findsOneWidget);
    expect(find.text('Demo subtotal'), findsOneWidget);
    expect(find.text('Demo Mode'), findsOneWidget);
    expect(find.text('Total to Unlock'), findsOneWidget);
    expect(find.text('Payable Now'), findsOneWidget);
    expect(
      find.text(
        'Each membership is billed separately according to its selected billing period.',
      ),
      findsOneWidget,
    );
    expect(find.text('₹798'), findsNWidgets(2));
    expect(find.text('₹0'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Proceed to Checkout'),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('cart-summary-amount-Payable Now')),
          )
          .data,
      '₹0',
    );

    await tester.tap(find.text('Proceed to Checkout'));
    await tester.pumpAndSettle();
    expect(find.byType(MembershipCheckoutScreen), findsOneWidget);
    expect(find.text('2 memberships selected'), findsOneWidget);
    expect(find.text('₹299 / month'), findsOneWidget);
    expect(find.text('₹499 / month'), findsOneWidget);
    expect(find.text('₹798'), findsOneWidget);
    final checkoutBillingNote = find.text(
      'Each membership is billed separately according to its selected billing period.',
    );
    await tester.scrollUntilVisible(checkoutBillingNote, 160);
    expect(checkoutBillingNote, findsOneWidget);
    await tester.scrollUntilVisible(find.text('Pay ₹299'), 160);
    await tester.tap(find.text('Pay ₹299'));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentMethodSelectionScreen), findsOneWidget);
    await tester.tap(find.text('Paytm UPI'));
    await tester.pumpAndSettle();
    expect(find.text('Demo Payment Preview'), findsOneWidget);
    expect(find.text('cream stone'), findsNWidgets(2));
    expect(find.text('Payment amount: ₹299'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Billing period: Monthly'),
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'This is a demo payment preview. No payment will be processed.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Actual Razorpay Test Mode payments require valid backend membership plans.',
      ),
      findsOneWidget,
    );
    expect(find.byType(PlanSelectionScreen), findsNothing);
    expect(cart.testItems, hasLength(2));
    await tester.tap(find.text('Back to Checkout'));
    await tester.pumpAndSettle();
    expect(find.byType(MembershipCheckoutScreen), findsOneWidget);
    expect(cart.testItems, hasLength(2));
    await tester.tap(find.byTooltip('Back to Cart'));
    await tester.pumpAndSettle();
    expect(find.byType(CartScreen), findsOneWidget);

    expect(cart.add(realItem), CustomerCartAddResult.added);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Order Summary'), 160);
    expect(find.text('3 passes'), findsOneWidget);
    expect(find.text('Membership subtotal'), findsOneWidget);
    expect(find.text('₹1297'), findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.byKey(
              const ValueKey('cart-summary-amount-Membership subtotal'),
            ),
          )
          .data,
      '₹499',
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('cart-summary-amount-Payable Now')),
          )
          .data,
      '₹499',
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Proceed to Checkout'),
          )
          .onPressed,
      isNotNull,
    );

    cart.remove(realItem);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Order Summary'), 160);
    expect(find.text('2 passes'), findsOneWidget);
    expect(find.text('₹798'), findsNWidgets(2));
    expect(find.text('₹0'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Proceed to Checkout'),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      find.text(
        'Demo checkout is available, but demo payments are not processed.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('discover More Perks returns home and keeps Cart items', (
    tester,
  ) async {
    final item = CustomerCartItem(
      businessId: 'shopping-return',
      businessName: 'Shopping Return Cafe',
      imageUrl: '',
      planId: 'monthly',
      planName: 'Monthly Membership',
      billingPeriod: 'Monthly',
      priceInr: 399,
      validity: '1 month',
    );
    cart.add(item);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const CartScreen()),
                ),
                child: const Text('Home experience'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Home experience'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('discover More Perks'));
    await tester.pumpAndSettle();

    expect(find.text('Home experience'), findsOneWidget);
    expect(find.byType(CartScreen), findsNothing);
    expect(cart.items, [item]);
  });

  testWidgets('small Cart layout wraps long content without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final longBusiness = CustomerCartItem(
      businessId: 'long-business-one',
      businessName: 'The exceptionally long neighborhood business name that must wrap cleanly',
      imageUrl: '',
      planId: 'yearly',
      planName:
          'The thoughtfully named annual membership plan with extra details',
      billingPeriod: 'Yearly',
      priceInr: 2999,
      validity: '12 months',
      benefits: const [
        'A long membership benefit with enough descriptive text to wrap across several lines without being truncated or clipped on a small Android display.',
      ],
      business: const Business(
        id: 'long-business-one',
        name: 'The exceptionally long neighborhood business name that must wrap cleanly',
        category: 'Specialty dining and neighborhood experiences',
        rating: '',
        offer: '',
        imageUrl: '',
        tint: Color(0xFFB38D71),
        icon: Icons.storefront_rounded,
      ),
    );
    final secondBusiness = CustomerCartItem(
      businessId: 'long-business-two',
      businessName: 'Another very long business name for the second card',
      imageUrl: '',
      planId: 'monthly',
      planName: 'Monthly membership',
      billingPeriod: 'Monthly',
      priceInr: 499,
      validity: '1 month',
    );
    cart.add(longBusiness);
    cart.add(secondBusiness);

    await tester.pumpWidget(const MaterialApp(home: CartScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Proceed to Checkout'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(
        'Each membership is billed separately according to its selected billing period.',
      ),
      160,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Membership Checkout wraps long content on a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final business = const Business(
      id: 'checkout-long-business',
      name: 'The exceptionally long neighborhood business name that must wrap cleanly',
      category: 'Specialty dining and neighborhood experiences',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.storefront_rounded,
    );
    cart.add(
      CustomerCartItem(
        businessId: business.id,
        businessName: business.name,
        imageUrl: '',
        business: business,
        planId: 'yearly',
        planName:
            'The thoughtfully named annual membership plan with extra details',
        billingPeriod: 'Yearly',
        priceInr: 2999,
        validity: '12 months',
        benefits: const [
          'A long membership benefit with enough descriptive text to wrap across several lines without being truncated or clipped on a small Android display.',
        ],
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: CartScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proceed to Checkout'));
    await tester.pumpAndSettle();

    expect(find.byType(MembershipCheckoutScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Pay ₹2999'), 140);
    expect(tester.takeException(), isNull);
    expect(find.text('Proceed to Checkout'), findsNothing);
  });

  testWidgets('Change Plan replaces a real cart item without checkout', (
    tester,
  ) async {
    const business = Business(
      id: 'real-change-plan-business',
      name: 'Change Plan Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
    );
    cart.add(
      CustomerCartItem(
        businessId: business.id,
        businessName: business.name,
        imageUrl: business.imageUrl,
        business: business,
        planId: 'monthly',
        planName: 'Monthly Local Plan',
        billingPeriod: 'Monthly',
        priceInr: 299,
        validity: '1 month',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: CartScreen(
          planRecordsStreamBuilder: (_) =>
              Stream.value(_availablePlans(['monthly', 'yearly'])),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Change Plan'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Annual Local Plan'), 180);
    await tester.drag(find.byType(ListView).last, const Offset(0, -140));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annual Local Plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to Cart'));
    await tester.pumpAndSettle();
    expect(find.text('Replace your cart selection?'), findsOneWidget);

    await tester.tap(find.text('Replace plan'));
    await tester.pumpAndSettle();
    expect(find.text('Cart updated'), findsOneWidget);
    await tester.tap(find.text('View Cart'));
    await tester.pumpAndSettle();

    expect(cart.items, hasLength(1));
    expect(cart.items.single.planId, 'yearly');
    expect(cart.items.single.isTestPlan, isFalse);
    expect(find.byType(PlanSelectionScreen), findsNothing);
  });

  testWidgets('cart holds one selected plan per business', (tester) async {
    const business = Business(
      id: 'business-43',
      name: 'Oro Coffee House',
      category: 'Cafe',
      rating: '4.9',
      offer: '2× points this week',
      imageUrl: 'https://example.com/oro-logo.png',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
      address: '12 Market Street',
      monthlyPrice: 299,
      yearlyPrice: 2690,
      memberBenefits: ['A complimentary coffee'],
    );
    final monthlyPlan = CustomerCartItem(
      businessId: business.id,
      businessName: business.name,
      imageUrl: business.imageUrl,
      business: business,
      planId: 'monthly',
      planName: 'Monthly Local Plan',
      billingPeriod: 'Monthly',
      priceInr: 299,
      validity: '1 month',
      benefits: const ['A complimentary coffee'],
    );
    expect(cart.add(monthlyPlan), CustomerCartAddResult.added);
    expect(cart.add(monthlyPlan), CustomerCartAddResult.duplicate);
    final annualPlan = CustomerCartItem(
      businessId: business.id,
      businessName: business.name,
      imageUrl: business.imageUrl,
      business: business,
      planId: 'yearly',
      planName: 'Annual Local Plan',
      billingPeriod: 'Yearly',
      priceInr: 2690,
      validity: '12 months',
      benefits: const ['A complimentary coffee'],
    );
    expect(cart.add(annualPlan), CustomerCartAddResult.replacementRequired);
    expect(cart.items, hasLength(1));
    expect(cart.items.single.planId, 'monthly');

    const anotherBusiness = Business(
      id: 'business-44',
      name: 'Another Local Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: anotherBusiness,
          planRecordsStream: Stream.value(
            _availablePlans(['monthly', 'yearly']),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Annual Local Plan'), 180);
    await tester.drag(find.byType(ListView).last, const Offset(0, -140));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annual Local Plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to Cart'));
    await tester.pumpAndSettle();
    expect(cart.items, hasLength(2));
    expect(cart.items.last.businessId, 'business-44');
    expect(cart.items.last.planId, 'yearly');
    expect(cart.items.last.billingPeriod, 'Yearly');

    Business? discountsBusiness;
    await tester.pumpWidget(
      MaterialApp(
        home: CartScreen(
          business: business,
          onOpenBusinessDiscounts: (business) => discountsBusiness = business,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Oro Coffee House Berry Bag'), findsOneWidget);
    expect(find.text('1 pass'), findsOneWidget);
    expect(find.text('Another Local Cafe'), findsNothing);
    await tester.tap(find.text('My Discounts'));
    expect(discountsBusiness?.id, business.id);
    expect(cart.items, hasLength(2));

    await tester.pumpWidget(
      MaterialApp(
        home: CartScreen(
          planRecordsStreamBuilder: (_) =>
              Stream.value(_availablePlans(['monthly', 'yearly'])),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('My Berry bag'), findsOneWidget);
    expect(find.text('2 passes'), findsOneWidget);
    expect(find.text('Annual Local Plan'), findsOneWidget);
    expect(find.text('Monthly Local Plan'), findsOneWidget);
    expect(find.text('Oro Coffee House'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('Yearly'), findsOneWidget);
    expect(find.text('Another Local Cafe'), findsOneWidget);
    expect(find.text('12 months · ₹2690'), findsOneWidget);
    expect(find.text('1 month · ₹299'), findsOneWidget);
    expect(cart.items.first.imageUrl, 'https://example.com/oro-logo.png');
    expect(find.text('A complimentary coffee'), findsNWidgets(2));
    await tester.scrollUntilVisible(find.text('Order Summary'), 160);
    expect(find.text('Total to Unlock'), findsOneWidget);
    expect(find.text('₹2989'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Proceed to Checkout'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Proceed to Checkout'));
    await tester.pumpAndSettle();
    expect(find.byType(MembershipCheckoutScreen), findsOneWidget);
    expect(find.text('2 memberships selected'), findsOneWidget);
    expect(find.text('₹299 / month'), findsOneWidget);
    expect(find.text('Monthly recurring membership'), findsOneWidget);
    expect(find.text('Pay ₹299'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('₹2690 / year'), 160);
    expect(find.text('Annual Local Plan'), findsOneWidget);
    expect(find.text('Yearly recurring membership'), findsOneWidget);
    expect(find.text('Pay ₹2690'), findsOneWidget);
    expect(find.text('Total Membership Value'), findsOneWidget);
    expect(find.text('₹2989'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to Cart'));
    await tester.pumpAndSettle();
    expect(find.byType(CartScreen), findsOneWidget);
    expect(cart.items, hasLength(2));
    await tester.scrollUntilVisible(find.text('Annual Local Plan'), 160);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Annual Local Plan'));
    expect(
      cart.add(
        CustomerCartItem(
          businessId: '',
          businessName: 'Invalid business',
          imageUrl: '',
          planId: null,
        ),
      ),
      CustomerCartAddResult.invalidItem,
    );
    expect(
      cart.add(CustomerCartItem.forBusiness(anotherBusiness)),
      CustomerCartAddResult.invalidItem,
    );

    await tester.tap(find.text('Annual Local Plan'));
    await tester.pumpAndSettle();
    expect(find.byType(MembershipPlansScreen), findsOneWidget);
    expect(find.text('SUBSCRIPTION'), findsOneWidget);
    expect(find.text('Monthly Local Plan'), findsOneWidget);
    expect(find.text('Subscribe'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Subscribe'))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();
    expect(find.byType(PlanSelectionScreen), findsOneWidget);
    expect(find.text('SECURE CHECKOUT'), findsOneWidget);
    final checkout = tester.widget<PlanSelectionScreen>(
      find.byType(PlanSelectionScreen),
    );
    expect(checkout.business.id, 'business-44');
    expect(checkout.plan?.id, 'yearly');
    expect(checkout.razorpayMethod, isNull);
    expect(checkout.launchImmediately, isFalse);
  });

  testWidgets('cart subscription distinguishes plan loading errors', (
    tester,
  ) async {
    const business = Business(
      id: 'business-with-plan-error',
      name: 'Plan Loading Error Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
      monthlyPrice: 299,
      yearlyPrice: 2690,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: business,
          isCartItemFlow: true,
          planRecordsStream: Stream.error(
            FirebaseException(
              plugin: 'cloud_firestore',
              code: 'permission-denied',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SUBSCRIPTION'), findsOneWidget);
    expect(find.text('Plan Loading Error Cafe'), findsOneWidget);
    expect(find.textContaining('access was denied'), findsOneWidget);
    expect(find.textContaining('No active subscription plans'), findsNothing);
    expect(find.text('Continue to Checkout'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Subscribe'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('network plan loading errors are distinct from empty plans', (
    tester,
  ) async {
    const business = Business(
      id: 'business-with-network-error',
      name: 'Network Error Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: business,
          isCartItemFlow: true,
          planRecordsStream: Stream.error(
            FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('network problem'), findsOneWidget);
    expect(find.textContaining('No active subscription plans'), findsNothing);
  });

  testWidgets(
    'cart subscription shows loading before Firestore returns plans',
    (tester) async {
      const business = Business(
        id: 'business-loading-plans',
        name: 'Plans Loading Cafe',
        category: 'Cafe',
        rating: '',
        offer: '',
        imageUrl: '',
        tint: Color(0xFFB38D71),
        icon: Icons.coffee_rounded,
      );
      final planRecords = StreamController<List<FirestoreDocument>>();
      addTearDown(planRecords.close);

      await tester.pumpWidget(
        MaterialApp(
          home: MembershipPlansScreen(
            business: business,
            isCartItemFlow: true,
            planRecordsStream: planRecords.stream,
          ),
        ),
      );

      expect(find.text('Loading subscription plans...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      planRecords.add(const []);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No active subscription plans are configured'),
        findsOneWidget,
      );
      expect(find.text('Loading subscription plans...'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Subscribe'),
            )
            .onPressed,
        isNull,
      );
      expect(find.byType(PlanSelectionScreen), findsNothing);
      expect(find.text('₹0'), findsNothing);
    },
  );

  testWidgets('cart subscription Subscribe opens Firestore payment options', (
    tester,
  ) async {
    const business = Business(
      id: 'cream-stone',
      name: 'Cream Stone',
      category: 'Food & Dining',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB36C56),
      icon: Icons.restaurant_rounded,
      address: 'Hyderabad, Telangana, India',
    );
    cart.add(
      CustomerCartItem(
        businessId: business.id,
        businessName: business.name,
        imageUrl: business.imageUrl,
        business: business,
        planId: 'monthly',
        planName: 'Monthly Local Plan',
        priceInr: 299,
        validity: '1 month',
        benefits: const ['A complimentary coffee'],
      ),
    );

    String? requestedBusinessId;
    await tester.pumpWidget(
      MaterialApp(
        home: CartScreen(
          planRecordsStreamBuilder: (businessId) {
            requestedBusinessId = businessId;
            return Stream.value(_availablePlans(['monthly']));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Subscribe'), findsNothing);
    await tester.tap(find.text('Cream Stone'));
    await tester.pumpAndSettle();

    expect(requestedBusinessId, 'cream-stone');
    expect(find.text('SUBSCRIPTION'), findsOneWidget);
    expect(find.text('Cream Stone'), findsOneWidget);
    expect(find.text('Food & Dining'), findsOneWidget);
    expect(find.text('Hyderabad, Telangana, India'), findsOneWidget);
    expect(find.text('Subscribe'), findsOneWidget);
    expect(find.text('Monthly Local Plan'), findsOneWidget);
    expect(find.text('₹299'), findsOneWidget);
    expect(find.text('1 month'), findsOneWidget);
    expect(find.text('Freshly prepared drink each month'), findsOneWidget);

    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();
    expect(find.byType(PlanSelectionScreen), findsOneWidget);
    expect(find.text('SECURE CHECKOUT'), findsOneWidget);
    expect(find.text('₹299'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Google Pay'), 180);
    expect(find.text('Google Pay'), findsOneWidget);
    expect(find.text('PhonePe'), findsOneWidget);
    expect(find.text('Paytm UPI'), findsOneWidget);
    expect(find.text('BHIM UPI'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Credit and debit cards'), 180);
    expect(find.text('Credit and debit cards'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Bank payment methods'), 180);
    expect(find.text('Bank payment methods'), findsOneWidget);
    expect(find.textContaining('wallet'), findsNothing);
    expect(
      find.widgetWithText(FilledButton, 'Continue securely · ₹299'),
      findsOneWidget,
    );
    final checkout = tester.widget<PlanSelectionScreen>(
      find.byType(PlanSelectionScreen),
    );
    expect(checkout.business.hasNestedPlans, isTrue);
    expect(checkout.business.id, 'cream-stone');
    expect(checkout.plan?.id, 'monthly');
    expect(checkout.plan?.price, 299);
  });

  testWidgets('a changed saved plan price requires confirmation', (
    tester,
  ) async {
    const business = Business(
      id: 'price-change-business',
      name: 'Price Change Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
    );
    cart.add(
      CustomerCartItem(
        businessId: business.id,
        businessName: business.name,
        imageUrl: business.imageUrl,
        business: business,
        planId: 'monthly',
        planName: 'Monthly Local Plan',
        billingPeriod: 'Monthly',
        priceInr: 199,
        validity: '1 month',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: CartScreen(
          planRecordsStreamBuilder: (_) =>
              Stream.value(_availablePlans(['monthly'])),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Price Change Cafe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();

    expect(find.text('Membership details changed'), findsOneWidget);
    expect(find.textContaining('₹199 / Monthly'), findsOneWidget);
    expect(find.textContaining('₹299 / Monthly'), findsOneWidget);
    await tester.tap(find.text('Continue with updated price'));
    await tester.pumpAndSettle();
    final checkout = tester.widget<PlanSelectionScreen>(
      find.byType(PlanSelectionScreen),
    );
    expect(checkout.plan?.price, 299);
    expect(cart.items.single.priceInr, 199);
  });

  testWidgets('disabled nested plans are shown as unavailable', (tester) async {
    const business = Business(
      id: 'business-without-plans',
      name: 'No Plans Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
      monthlyPrice: 100,
      yearlyPrice: 1000,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: business,
          isCartItemFlow: true,
          planRecordsStream: Stream.value([
            FirestoreDocument(
              id: 'disabled-plan',
              data: {
                'name': 'Disabled plan',
                'pricePaise': 9900,
                'currency': 'INR',
                'billingPeriod': 'monthly',
                'enabled': false,
              },
            ),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('No active subscription plans are configured'),
      findsOneWidget,
    );
    expect(find.text('No Plans Cafe'), findsOneWidget);
    expect(find.text('Continue to Checkout'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Subscribe'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('enabled but invalid plans show configuration guidance', (
    tester,
  ) async {
    const business = Business(
      id: 'business-invalid-plan',
      name: 'Invalid Plan Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: business,
          isCartItemFlow: true,
          planRecordsStream: Stream.value([
            FirestoreDocument(
              id: 'invalid-plan',
              data: {
                'name': 'Invalid plan',
                'pricePaise': 9900,
                'currency': 'USD',
                'billingPeriod': 'monthly',
                'enabled': true,
              },
            ),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Some enabled plans'), findsOneWidget);
    expect(
      find.textContaining('Plans need a valid name, INR price'),
      findsOneWidget,
    );
    expect(find.text('Continue to Checkout'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Subscribe'))
          .onPressed,
      isNull,
    );
  });
}

List<FirestoreDocument> _availablePlans(List<String> ids) => ids
    .map(
      (planId) => FirestoreDocument(
        id: planId,
        data: {
          'name': planId == 'monthly'
              ? 'Monthly Local Plan'
              : 'Annual Local Plan',
          'pricePaise': planId == 'monthly' ? 29900 : 269000,
          'currency': 'INR',
          'billingPeriod': planId == 'monthly' ? 'monthly' : 'yearly',
          'duration': planId == 'monthly' ? '1 month' : '12 months',
          'description': 'Freshly prepared drink each month',
          'benefits': ['A complimentary coffee'],
          'enabled': true,
        },
      ),
    )
    .toList();
