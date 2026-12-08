import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sub_berry_app/data/cart_test_membership_plans.dart';
import 'package:sub_berry_app/data/mock_data.dart';
import 'package:sub_berry_app/screens/business_details_screen.dart';
import 'package:sub_berry_app/screens/customer_utility_screens.dart';
import 'package:sub_berry_app/screens/membership_plans_screen.dart';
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

  testWidgets(
    'temporary plans are gated and use the exact verified businesses',
    (tester) async {
      const businesses = [
        (
          id: 'NOJ9ZUxtuq3Y7E6ORL9Z',
          name: 'cream stone',
          monthlyPrice: 299,
          yearlyPrice: 2999,
          monthlyBenefit: '10% discount on purchases.',
          yearlyBenefit: '15% discount on purchases.',
        ),
        (
          id: '7spiHppT5TAF9aCe27t0',
          name: 'exceloe',
          monthlyPrice: 499,
          yearlyPrice: 4999,
          monthlyBenefit: 'Monthly membership benefits.',
          yearlyBenefit: 'Annual membership benefits.',
        ),
        (
          id: 'ntMEJUhbke6OKqeUhVdo',
          name: 'tatagroups',
          monthlyPrice: 599,
          yearlyPrice: 5999,
          monthlyBenefit: 'Monthly membership benefits.',
          yearlyBenefit: 'Annual membership benefits.',
        ),
      ];

      for (final entry in businesses) {
        final business = _business(entry.id, entry.name);
        await tester.pumpWidget(
          MaterialApp(
            home: MembershipPlansScreen(
              business: business,
              planRecordsStream: Stream.value(const []),
            ),
          ),
        );
        await tester.pumpAndSettle();

        if (isCartTestModeEnabled) {
          expect(find.text('DEMO PLANS'), findsOneWidget);
          expect(find.text('Monthly Membership'), findsOneWidget);
          expect(find.text('₹${entry.monthlyPrice}'), findsOneWidget);
          expect(find.text(entry.monthlyBenefit), findsOneWidget);

          await tester.tap(find.text('Monthly Membership'));
          await tester.pumpAndSettle();
          expect(find.text('Add to Cart'), findsOneWidget);
          await tester.scrollUntilVisible(find.text('Yearly Membership'), 180);
          expect(find.text('Yearly Membership'), findsOneWidget);
          expect(find.text('₹${entry.yearlyPrice}'), findsOneWidget);
          expect(find.text(entry.yearlyBenefit), findsOneWidget);
        } else {
          expect(find.text('DEMO PLANS'), findsNothing);
          expect(find.text('Monthly Membership'), findsNothing);
          expect(find.text('Yearly Membership'), findsNothing);
          expect(find.text('Add to Cart'), findsNothing);
          expect(
            find.textContaining('No active subscription plans'),
            findsOneWidget,
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets('Firestore plans remain separate from local demo plans', (
    tester,
  ) async {
    final business = _business('NOJ9ZUxtuq3Y7E6ORL9Z', 'cream stone');
    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: business,
          planRecordsStream: Stream.value([
            _planDocument(
              id: 'real-monthly-plan',
              name: 'Existing Real Plan',
              pricePaise: 12300,
              billingPeriod: 'monthly',
            ),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    if (isCartTestModeEnabled) {
      expect(find.text('DEMO PLANS'), findsOneWidget);
      expect(find.text('Monthly Membership'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Existing Real Plan'), 180);
      expect(find.text('Existing Real Plan'), findsOneWidget);
      expect(find.text('₹123'), findsOneWidget);
    } else {
      expect(find.text('DEMO PLANS'), findsNothing);
      expect(find.text('Monthly Membership'), findsNothing);
      expect(find.text('Existing Real Plan'), findsOneWidget);
      expect(find.text('₹123'), findsOneWidget);
    }
  });

  testWidgets('ineligible Firestore plans do not hide debug demos', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: _business('NOJ9ZUxtuq3Y7E6ORL9Z', 'cream stone'),
          planRecordsStream: Stream.value([
            FirestoreDocument(
              id: 'paused-plan',
              data: {
                'name': 'Paused plan',
                'pricePaise': 29900,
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

    if (isCartTestModeEnabled) {
      expect(find.text('DEMO PLANS'), findsOneWidget);
      expect(find.text('Monthly Membership'), findsOneWidget);
      expect(
        find.text('No business membership plans are currently configured.'),
        findsOneWidget,
      );
    } else {
      expect(find.text('DEMO PLANS'), findsNothing);
      expect(find.text('Monthly Membership'), findsNothing);
    }
  });

  testWidgets('Firestore errors remain visible alongside debug demos', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: _business('NOJ9ZUxtuq3Y7E6ORL9Z', 'cream stone'),
          planRecordsStream: Stream<List<FirestoreDocument>>.error(
            FirebaseException(
              plugin: 'cloud_firestore',
              code: 'permission-denied',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('access was denied'), findsOneWidget);
    if (isCartTestModeEnabled) {
      expect(find.text('DEMO PLANS'), findsOneWidget);
      expect(find.text('Monthly Membership'), findsOneWidget);
    } else {
      expect(find.text('DEMO PLANS'), findsNothing);
    }
    expect(find.textContaining('No active subscription plans'), findsNothing);
  });

  testWidgets('debug demos render while the Firestore stream is pending', (
    tester,
  ) async {
    if (!isCartTestModeEnabled) return;

    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: _business('NOJ9ZUxtuq3Y7E6ORL9Z', 'cream stone'),
          planRecordsStream: const Stream<List<FirestoreDocument>>.empty(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('DEMO PLANS'), findsOneWidget);
    expect(find.text('Monthly Membership'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Yearly Membership'), 180);
    expect(find.text('Yearly Membership'), findsOneWidget);
    expect(find.text('Add to Cart'), findsOneWidget);
    final addButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Add to Cart'),
    );
    expect(addButton.onPressed, isNull);

    await tester.tap(find.text('Monthly Membership'));
    await tester.pump();
    final selectedAddButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Add to Cart'),
    );
    expect(selectedAddButton.onPressed, isNotNull);
  });

  testWidgets('unlisted businesses never receive temporary plans', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: _business('not-a-test-business', 'Other business'),
          planRecordsStream: Stream.value(const []),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('DEMO PLANS'), findsNothing);
    expect(find.text('Monthly Membership'), findsNothing);
  });

  testWidgets(
    'temporary plans can be added, changed, removed, and not purchased',
    (tester) async {
      if (!isCartTestModeEnabled) return;

      final business = _business('NOJ9ZUxtuq3Y7E6ORL9Z', 'cream stone');
      await tester.pumpWidget(
        MaterialApp(
          home: BusinessDetailsScreen(
            business: business,
            planRecordsStreamBuilder: (_) => Stream.value(const []),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Monthly Membership'));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, -500),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('add-plan-Monthly Membership')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Continue Shopping'), findsOneWidget);
      await tester.tap(find.text('View Cart'));
      await tester.pumpAndSettle();

      expect(find.byType(CartScreen), findsOneWidget);
      expect(find.text('DEMO PLANS'), findsOneWidget);
      expect(find.text('Monthly Membership'), findsOneWidget);
      expect(find.text('cream stone'), findsOneWidget);
      expect(find.text('1 month · ₹299'), findsOneWidget);
      expect(find.text('10% discount on purchases.'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Order Summary'), 160);
      expect(
        find.text(
          'Demo checkout is available, but demo payments are not processed.',
        ),
        findsOneWidget,
      );
      expect(find.text('Total to Unlock'), findsOneWidget);
      expect(find.text('Demo subtotal'), findsOneWidget);
      expect(find.text('Demo Mode'), findsOneWidget);
      expect(find.text('Payable Now'), findsOneWidget);
      expect(find.text('₹0'), findsOneWidget);
      final cartCheckout = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Proceed to Checkout'),
      );
      expect(cartCheckout.onPressed, isNotNull);
      expect(cart.testItems, hasLength(1));
      expect(cart.customerItems, isEmpty);
      expect(cart.testItems.single.isTestPlan, isTrue);

      await tester.scrollUntilVisible(find.text('Monthly Membership'), 160);
      await tester.tap(find.text('Monthly Membership'));
      await tester.pumpAndSettle();
      expect(find.byType(MembershipPlansScreen), findsNothing);
      expect(find.byType(PlanSelectionScreen), findsNothing);

      await tester.tap(find.text('Change Plan'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Yearly Membership'), 180);
      await tester.tap(find.text('Yearly Membership'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to Cart'));
      await tester.pumpAndSettle();
      expect(find.text('Replace your cart selection?'), findsOneWidget);
      await tester.tap(find.text('Replace plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Cart'));
      await tester.pumpAndSettle();

      expect(cart.testItems, hasLength(1));
      expect(cart.testItems.single.planId, 'cart-test-cream-stone-yearly');
      expect(cart.testItems.single.priceInr, 2999);
      expect(cart.testItems.single.benefits, ['15% discount on purchases.']);

      expect(find.byType(CartScreen), findsOneWidget);
      expect(find.byType(MembershipPlansScreen), findsNothing);
      await tester.ensureVisible(
        find.byKey(
          const ValueKey(
            'cart-item-NOJ9ZUxtuq3Y7E6ORL9Z-cart-test-cream-stone-yearly',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove cart item Yearly Membership'));
      await tester.pumpAndSettle();
      expect(cart.items, isEmpty);
      expect(find.text('Your Cart is empty'), findsOneWidget);
      expect(find.text('discover More Perks'), findsOneWidget);
    },
  );

  testWidgets('test Cart flow cannot open payment options', (tester) async {
    if (!isCartTestModeEnabled) return;

    await tester.pumpWidget(
      MaterialApp(
        home: MembershipPlansScreen(
          business: _business('NOJ9ZUxtuq3Y7E6ORL9Z', 'cream stone'),
          isCartItemFlow: true,
          initialPlanId: 'cart-test-cream-stone-monthly',
          planRecordsStream: Stream.value(const []),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test plans cannot be purchased'), findsOneWidget);
    final purchaseButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Test plans cannot be purchased'),
    );
    expect(purchaseButton.onPressed, isNull);
    expect(find.byType(PlanSelectionScreen), findsNothing);
  });

  test('sample and customer cart items remain isolated', () {
    const businessId = 'NOJ9ZUxtuq3Y7E6ORL9Z';
    final customerItem = _cartItem(businessId, isTestPlan: false);
    final testItem = _cartItem(businessId, isTestPlan: true);
    final otherBusinessTestItem = CustomerCartItem(
      businessId: '7spiHppT5TAF9aCe27t0',
      businessName: 'exceloe',
      imageUrl: '',
      planId: 'cart-test-exceloe-monthly',
      planName: 'Monthly Membership',
      priceInr: 499,
      validity: '1 month',
      isTestPlan: true,
    );

    expect(cart.add(customerItem), CustomerCartAddResult.added);
    if (isCartTestModeEnabled) {
      expect(cart.add(testItem), CustomerCartAddResult.added);
      expect(cart.add(testItem), CustomerCartAddResult.duplicate);
      expect(cart.add(otherBusinessTestItem), CustomerCartAddResult.added);
      expect(cart.customerItems, [customerItem]);
      expect(cart.testItems, [testItem, otherBusinessTestItem]);
      expect(cart.items, [customerItem, testItem, otherBusinessTestItem]);
      cart.remove(testItem);
      expect(cart.customerItems, [customerItem]);
      expect(cart.testItems, [otherBusinessTestItem]);
    } else {
      expect(cart.add(testItem), CustomerCartAddResult.invalidItem);
      expect(
        cart.add(otherBusinessTestItem),
        CustomerCartAddResult.invalidItem,
      );
      expect(cart.customerItems, [customerItem]);
      expect(cart.testItems, isEmpty);
    }
  });
}

Business _business(String id, String name) => Business.fromFirestore(
  id: id,
  data: {
    'name': name,
    'category': 'Dining',
    'imageUrl': 'https://example.com/$id.png',
    'published': true,
  },
);

FirestoreDocument _planDocument({
  required String id,
  required String name,
  required int pricePaise,
  required String billingPeriod,
}) => FirestoreDocument(
  id: id,
  data: {
    'name': name,
    'pricePaise': pricePaise,
    'currency': 'INR',
    'billingPeriod': billingPeriod,
    'duration': billingPeriod == 'yearly' ? '1 year' : '1 month',
    'benefits': const ['Real membership benefit.'],
    'enabled': true,
  },
);

CustomerCartItem _cartItem(String businessId, {required bool isTestPlan}) =>
    CustomerCartItem(
      businessId: businessId,
      businessName: 'cream stone',
      imageUrl: '',
      planId: isTestPlan ? 'cart-test-sample' : 'real-plan',
      planName: 'Sample membership',
      priceInr: 299,
      validity: '1 month',
      isTestPlan: isTestPlan,
    );
