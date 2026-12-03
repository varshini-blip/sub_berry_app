import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sub_berry_app/data/cart_test_membership_plans.dart';
import 'package:sub_berry_app/data/mock_data.dart';
import 'package:sub_berry_app/screens/customer_utility_screens.dart';
import 'package:sub_berry_app/screens/home_screen.dart';
import 'package:sub_berry_app/screens/membership_checkout_screen.dart';
import 'package:sub_berry_app/services/customer_cart_service.dart';

void main() {
  const customerStorageKey = 'subberry.customerCart.v1.customer-a';
  const demoStorageKey = 'subberry.demoCustomerCart.v1.customer-a';

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('saved Cart restores multiple businesses and billing periods', () async {
    final cart = CustomerCartService();
    await cart.activateCustomer('customer-a');

    expect(
      cart.add(_item('business-monthly', 'Monthly Plan')),
      CustomerCartAddResult.added,
    );
    expect(
      cart.add(
        _item(
          'business-yearly',
          'Yearly Plan',
          billingPeriod: 'Yearly',
          price: 2690,
          validity: '12 months',
        ),
      ),
      CustomerCartAddResult.added,
    );
    await cart.waitForPendingWrites();

    final restored = CustomerCartService();
    await restored.activateCustomer('customer-a');
    expect(restored.items, hasLength(2));
    expect(restored.items.map((item) => item.businessId), [
      'business-monthly',
      'business-yearly',
    ]);
    expect(restored.items.first.business?.category, 'Cafe');
    expect(restored.items.first.billingPeriodLabel, 'Monthly');
    expect(restored.items.last.billingPeriodLabel, 'Yearly');
    expect(restored.items.last.priceInr, 2690);
    expect(restored.items.last.validity, '12 months');
    expect(restored.items.map((item) => item.businessId).toSet(), hasLength(2));
  });

  test(
    'plan replacement, removal, and clear update saved Cart state',
    () async {
      final cart = CustomerCartService();
      await cart.activateCustomer('customer-a');
      final monthly = _item('business-a', 'Monthly Plan');
      expect(cart.add(monthly), CustomerCartAddResult.added);
      await cart.waitForPendingWrites();

      final yearly = _item(
        'business-a',
        'Yearly Plan',
        planId: 'yearly-plan',
        billingPeriod: 'Yearly',
        price: 2690,
        validity: '12 months',
      );
      expect(cart.replacePlan(yearly), CustomerCartAddResult.replaced);
      await cart.waitForPendingWrites();
      expect(CustomerCartService().items, isEmpty);

      final afterReplacement = CustomerCartService();
      await afterReplacement.activateCustomer('customer-a');
      expect(afterReplacement.items.single.planName, 'Yearly Plan');
      afterReplacement.remove(afterReplacement.items.single);
      await afterReplacement.waitForPendingWrites();

      final afterRemoval = CustomerCartService();
      await afterRemoval.activateCustomer('customer-a');
      expect(afterRemoval.items, isEmpty);
      final preferences = await SharedPreferences.getInstance();
      final savedEmptyCart = jsonDecode(
        preferences.getString(customerStorageKey)!,
      ) as Map<String, dynamic>;
      expect(savedEmptyCart['items'], isEmpty);

      afterRemoval.add(monthly);
      afterRemoval.clear();
      await afterRemoval.waitForPendingWrites();
      final afterClear = CustomerCartService();
      await afterClear.activateCustomer('customer-a');
      expect(afterClear.items, isEmpty);
    },
  );

  test(
    'rapid add, replace, and remove writes restore the final selection',
    () async {
      final cart = CustomerCartService();
      await cart.activateCustomer('customer-a');
      final monthly = _item('business-a', 'Monthly Plan');
      final anotherBusiness = _item('business-b', 'Another Plan');
      final yearly = _item(
        'business-a',
        'Yearly Plan',
        planId: 'yearly-plan',
        billingPeriod: 'Yearly',
        price: 2690,
        validity: '12 months',
      );

      expect(cart.add(monthly), CustomerCartAddResult.added);
      expect(cart.add(anotherBusiness), CustomerCartAddResult.added);
      expect(cart.replacePlan(yearly), CustomerCartAddResult.replaced);
      cart.remove(anotherBusiness);
      await cart.waitForPendingWrites();

      final restored = CustomerCartService();
      await restored.activateCustomer('customer-a');
      expect(restored.items, hasLength(1));
      expect(restored.items.single.planName, 'Yearly Plan');
      expect(restored.items.single.billingPeriodLabel, 'Yearly');
    },
  );

  test('customer logout and account switching isolate saved Carts', () async {
    final cart = CustomerCartService();
    await cart.activateCustomer('customer-a');
    cart.add(_item('business-a', 'Customer A Plan'));
    await cart.waitForPendingWrites();

    await cart.activateCustomer(null);
    expect(cart.items, isEmpty);
    await cart.activateCustomer('customer-b');
    expect(cart.items, isEmpty);
    cart.add(_item('business-b', 'Customer B Plan'));
    await cart.waitForPendingWrites();

    await cart.activateCustomer('customer-a');
    expect(cart.items.single.businessName, 'Business business-a');
    await cart.activateCustomer(null);
    await cart.activateCustomer('customer-b');
    expect(cart.items.single.businessName, 'Business business-b');
  });

  test(
    'stale restoration cannot replace the most recently active customer',
    () async {
      SharedPreferences.setMockInitialValues({
        'subberry.customerCart.v1.customer-a': _encode([
          _item('business-a', 'Customer A Plan'),
        ]),
        'subberry.customerCart.v1.customer-b': _encode([
          _item('business-b', 'Customer B Plan'),
        ]),
      });
      final preferences = await SharedPreferences.getInstance();
      final cart = CustomerCartService(
        preferencesLoader: () async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return preferences;
        },
      );

      final loadingA = cart.activateCustomer('customer-a');
      expect(
        cart.add(_item('business-pending', 'Pending Plan')),
        CustomerCartAddResult.storageNotReady,
      );
      final loadingB = cart.activateCustomer('customer-b');
      await Future.wait([loadingA, loadingB]);
      expect(cart.activeCustomerUid, 'customer-b');
      expect(cart.items.single.businessName, 'Business business-b');
    },
  );

  test('corrupt saved data is reported and left untouched', () async {
    SharedPreferences.setMockInitialValues({customerStorageKey: '{corrupted'});
    final cart = CustomerCartService();
    await cart.activateCustomer('customer-a');
    expect(cart.items, isEmpty);
    expect(cart.storageError, isA<FormatException>());

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(customerStorageKey), '{corrupted');
  });

  test('duplicate saved selections are rejected during restoration', () async {
    final item = _item('business-a', 'Monthly Plan');
    SharedPreferences.setMockInitialValues({
      customerStorageKey: _encode([item, item]),
    });
    final cart = CustomerCartService();
    await cart.activateCustomer('customer-a');
    expect(cart.items, isEmpty);
    expect(cart.storageError, isA<FormatException>());
  });

  test(
    'storage read failures are surfaced without overwriting saved data',
    () async {
      final cart = CustomerCartService(
        preferencesLoader: () async => throw StateError('Storage unavailable'),
      );
      await cart.activateCustomer('customer-a');
      expect(cart.storageError, isA<StateError>());
      expect(
        cart.add(_item('business-a', 'Monthly Plan')),
        CustomerCartAddResult.added,
      );
      await cart.waitForPendingWrites();
      expect(cart.storageError, isA<StateError>());
      expect(cart.items, hasLength(1));
    },
  );

  test('storage write failures are surfaced', () async {
    final preferences = await SharedPreferences.getInstance();
    var loads = 0;
    final cart = CustomerCartService(
      preferencesLoader: () async {
        loads++;
        if (loads == 1) return preferences;
        throw StateError('Storage write unavailable');
      },
    );
    await cart.activateCustomer('customer-a');
    expect(
      cart.add(_item('business-a', 'Monthly Plan')),
      CustomerCartAddResult.added,
    );
    await cart.waitForPendingWrites();
    expect(cart.storageError, isA<StateError>());
    expect(cart.items, hasLength(1));
  });

  test(
    'debug demo Cart persists separately and is excluded outside debug mode',
    skip: !isCartTestModeEnabled,
    () async {
      final cart = CustomerCartService();
      await cart.activateCustomer('customer-a');
      final realItem = _item(
        'NOJ9ZUxtuq3Y7E6ORL9Z',
        'cream stone',
        planId: 'live-plan',
      );
      final demoItem = _item(
        'NOJ9ZUxtuq3Y7E6ORL9Z',
        'Monthly Membership',
        planId: 'cart-test-cream-stone-monthly',
        isTestPlan: true,
      );
      expect(cart.add(realItem), CustomerCartAddResult.added);
      expect(cart.add(demoItem), CustomerCartAddResult.added);
      await cart.waitForPendingWrites();
      expect(cart.customerItems, hasLength(1));
      expect(cart.testItems, hasLength(1));

      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString(customerStorageKey), isNotNull);
      expect(preferences.getString(demoStorageKey), isNotNull);

      final debugRestore = CustomerCartService();
      await debugRestore.activateCustomer('customer-a');
      expect(debugRestore.customerItems, hasLength(1));
      expect(debugRestore.testItems, hasLength(1));

      final releaseRestore = CustomerCartService(debugMode: false);
      await releaseRestore.activateCustomer('customer-a');
      expect(releaseRestore.customerItems, hasLength(1));
      expect(releaseRestore.testItems, isEmpty);

      await debugRestore.clearPersistedDemoCarts();
      expect(debugRestore.testItems, isEmpty);
      expect(preferences.getString(demoStorageKey), isNull);
      expect(preferences.getString(customerStorageKey), isNotNull);
    },
  );

  testWidgets('restored Cart count, total, and checkout use saved items', (
    tester,
  ) async {
    const savedItems = [
      CustomerCartItem(
        businessId: 'business-monthly',
        businessName: 'Monthly Cafe',
        imageUrl: '',
        planId: 'monthly-plan',
        planName: 'Monthly Plan',
        billingPeriod: 'Monthly',
        priceInr: 299,
        validity: '1 month',
      ),
      CustomerCartItem(
        businessId: 'business-yearly',
        businessName: 'Yearly Cafe',
        imageUrl: '',
        planId: 'yearly-plan',
        planName: 'Yearly Plan',
        billingPeriod: 'Yearly',
        priceInr: 2690,
        validity: '12 months',
      ),
    ];
    SharedPreferences.setMockInitialValues({
      'subberry.customerCart.v1.ui-customer': _encode(savedItems),
    });
    final cart = CustomerCartService.instance;
    await cart.activateCustomer('ui-customer');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            onBusinessTap: (_) {},
            businessesStream: Stream.value(const <Business>[]),
            trendingBusinessesStream: Stream.value(const <Business>[]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cart, 2 items'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: CartScreen()));
    await tester.pumpAndSettle();
    expect(find.text('2 items'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Order Summary'), 160);
    expect(find.text('₹2989'), findsOneWidget);

    await tester.tap(find.text('Proceed to Checkout'));
    await tester.pumpAndSettle();
    expect(find.byType(MembershipCheckoutScreen), findsOneWidget);
    expect(find.text('2 memberships selected'), findsOneWidget);
    expect(find.text('₹2989'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await cart.activateCustomer(null);
  });
}

CustomerCartItem _item(
  String businessId,
  String planName, {
  String planId = 'monthly-plan',
  String? billingPeriod = 'Monthly',
  int price = 299,
  String validity = '1 month',
  bool isTestPlan = false,
}) {
  final business = Business(
    id: businessId,
    name: 'Business $businessId',
    category: 'Cafe',
    rating: '',
    offer: '',
    imageUrl: 'https://example.com/$businessId.png',
    tint: const Color(0xFFB38D71),
    icon: Icons.coffee_rounded,
  );
  return CustomerCartItem(
    businessId: businessId,
    businessName: business.name,
    imageUrl: business.imageUrl,
    business: business,
    planId: planId,
    planName: planName,
    billingPeriod: billingPeriod,
    priceInr: price,
    validity: validity,
    benefits: const ['A complimentary coffee'],
    isTestPlan: isTestPlan,
  );
}

String _encode(List<CustomerCartItem> items) => jsonEncode({
  'version': 1,
  'items': items.map((item) => item.toStorageMap()).toList(),
});
