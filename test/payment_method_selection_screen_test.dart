import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sub_berry_app/data/cart_test_membership_plans.dart';
import 'package:sub_berry_app/data/mock_data.dart';
import 'package:sub_berry_app/screens/membership_checkout_screen.dart';
import 'package:sub_berry_app/screens/payment_method_selection_screen.dart';
import 'package:sub_berry_app/screens/plan_selection_screen.dart';
import 'package:sub_berry_app/services/customer_cart_service.dart';
import 'package:sub_berry_app/services/firestore_repository.dart';

const _business = Business(
  id: 'payment-screen-business',
  name: 'Payment Screen Cafe',
  category: 'Cafe',
  rating: '',
  offer: '',
  imageUrl: '',
  tint: Color(0xFFB38D71),
  icon: Icons.coffee_rounded,
);

const _nestedBusiness = Business(
  id: 'mocked-payment-business',
  name: 'Mocked Payment Cafe',
  category: 'Cafe',
  rating: '',
  offer: '',
  imageUrl: '',
  tint: Color(0xFFB38D71),
  icon: Icons.coffee_rounded,
  hasNestedPlans: true,
);

CustomerCartItem _item({
  String businessId = 'payment-screen-business',
  int price = 299,
  bool demo = false,
}) => CustomerCartItem(
  businessId: businessId,
  businessName: 'Payment Screen Cafe',
  imageUrl: '',
  business: _business,
  planId: demo ? 'cart-test-cream-stone-monthly' : 'monthly-plan',
  planName: demo ? 'Monthly Membership' : 'Monthly Local Plan',
  billingPeriod: 'Monthly',
  priceInr: price,
  validity: '1 month',
  benefits: demo ? const [] : const ['A complimentary coffee'],
  isTestPlan: demo,
);

List<FirestoreDocument> _plans({int price = 299}) => [
  FirestoreDocument(
    id: 'monthly-plan',
    data: {
      'name': 'Monthly Local Plan',
      'pricePaise': price * 100,
      'currency': 'INR',
      'billingPeriod': 'monthly',
      'duration': '1 month',
      'benefits': ['A complimentary coffee'],
      'enabled': true,
    },
  ),
];

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'Basic checkout verifies a success callback received during status refresh',
    (tester) async {
      Future<void> Function(Map<String, dynamic>)? completeCheckout;
      Future<void> Function({required bool cancelled})? checkReturnedCheckout;
      final firstRefresh = Completer<Map<String, dynamic>>();
      var refreshCalls = 0;
      var verificationCalls = 0;
      var openedPlans = false;
      await tester.pumpWidget(
        MaterialApp(
          home: PlanSelectionScreen(
            business: _nestedBusiness,
            plan: MembershipPlan(
              id: businessBasicPlanRecord.id,
              name: 'Basic Subscription',
              period: 'Monthly',
              duration: '1 month',
              price: 100,
              note: '',
              benefits: [],
            ),
            launchImmediately: true,
            razorpayMethod: 'card',
            createSubscription:
                ({required businessId, required billingPeriod, planId}) async =>
                    {
                      'subscriptionId': 'order_test',
                      'keyId': 'rzp_test_public',
                      'amount': 10000,
                    },
            launchRazorpayCheckout:
                (options, {required onSuccess, required onFailure}) {
                  expect(options['order_id'], 'order_test');
                  expect(options['amount'], 10000);
                  expect(options.containsKey('subscription_id'), isFalse);
                  completeCheckout = onSuccess;
                  checkReturnedCheckout = onFailure;
                },
            verifySubscription: ({
              required businessId,
              required subscriptionId,
              required paymentId,
              required signature,
            }) async {
              verificationCalls++;
              expect(paymentId, 'pay_authorized');
              expect(signature, 'signature_test');
              return {'active': false};
            },
            refreshSubscriptionStatus: ({
              required businessId,
              required subscriptionId,
            }) async {
              if (refreshCalls++ == 0) return firstRefresh.future;
              return {'active': true, 'paymentId': 'pay_captured'};
            },
            onViewMySubscriptions: () => openedPlans = true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      final statusCheck = checkReturnedCheckout!(cancelled: true);
      await completeCheckout!({
        'razorpay_payment_id': 'pay_authorized',
        'razorpay_signature': 'signature_test',
      });
      expect(verificationCalls, 0);
      firstRefresh.complete({'active': false, 'retryable': true, 'status': 'failed'});
      await statusCheck;
      await completeCheckout!({
        'razorpay_payment_id': 'pay_authorized',
        'razorpay_signature': 'signature_test',
      });
      await tester.pumpAndSettle();
      expect(verificationCalls, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Subscription Successful!'), findsOneWidget);
      expect(openedPlans, isFalse);
      expect(find.text('View Membership Plans'), findsNothing);
      expect(find.text('Back to Home'), findsOneWidget);
    },
  );

  testWidgets(
    'a rejected checkout shows the backend reason and no paid amount',
    (tester) async {
      var razorpayOpened = false;
      await tester.pumpWidget(
        MaterialApp(
          home: PlanSelectionScreen(
            business: _nestedBusiness,
            plan: const MembershipPlan(
              id: 'monthly-plan',
              name: 'Monthly Local Plan',
              period: 'Monthly',
              duration: '1 month',
              price: 100,
              note: '',
              benefits: [],
            ),
            launchImmediately: true,
            razorpayMethod: 'card',
            openRazorpayCheckout: (_) => razorpayOpened = true,
            createSubscription:
                ({required businessId, required billingPeriod, planId}) async {
                  throw FirebaseFunctionsException(
                    code: 'failed-precondition',
                    message: 'This membership plan is unavailable.',
                  );
                },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('This membership plan is unavailable.'), findsOneWidget);
      expect(find.text('Subscription amount'), findsOneWidget);
      expect(find.text('Paid amount'), findsNothing);
      expect(razorpayOpened, isFalse);
    },
  );

  final cart = CustomerCartService.instance;

  setUp(() {
    for (final item in cart.items) {
      cart.remove(item);
    }
  });

  testWidgets(
    'Checkout opens the approved payment options and hands off a fresh real plan once',
    (tester) async {
      _useTallViewport(tester);
      final item = _item();
      expect(cart.add(item), CustomerCartAddResult.added);
      MembershipPaymentSelection? selected;
      CustomerCartItem? selectedItem;
      await tester.pumpWidget(
        MaterialApp(
          home: MembershipCheckoutScreen(
            items: [item],
            planRecordsStreamBuilder: (_) => Stream.value(_plans()),
            onPayRealItem: (cartItem, selection) {
              selectedItem = cartItem;
              selected = selection;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pay = tester.widget<FilledButton>(
        find.byKey(const ValueKey('checkout-pay-payment-screen-business')),
      );
      pay.onPressed!();
      pay.onPressed!();
      await tester.pumpAndSettle();

      expect(find.byType(PaymentMethodSelectionScreen), findsOneWidget);
      expect(find.text('Bill total'), findsOneWidget);
      expect(find.text('₹299'), findsWidgets);
      for (final option in [
        'Paytm UPI',
        'Google Pay UPI',
        'PhonePe UPI',
        'Add credit or debit card',
      ]) {
        expect(find.text(option), findsOneWidget);
      }
      for (final excluded in [
        'Net Banking',
        'eMandate',
        'Wallets',
        'WhatsApp UPI',
        'EMI',
        'Cash on Delivery',
      ]) {
        expect(find.textContaining(excluded), findsNothing);
      }
      expect(find.text('ADD'), findsOneWidget);

      await tester.tap(find.text('Google Pay UPI'));
      await tester.pumpAndSettle();
      expect(selectedItem, same(item));
      expect(selected?.method, MembershipPaymentMethod.googlePayUpi);
      expect(selected?.method.razorpayCategory, 'upi');
      expect(selected?.plan.price, 299);
      expect(selected?.business.id, item.businessId);
      expect(cart.items, [item]);
    },
  );

  testWidgets('changed real plan details prevent payment handoff', (
    tester,
  ) async {
    _useTallViewport(tester);
    final item = _item();
    expect(cart.add(item), CustomerCartAddResult.added);
    var paymentStarted = false;
    await tester.pumpWidget(
      MaterialApp(
        home: MembershipCheckoutScreen(
          items: [item],
          planRecordsStreamBuilder: (_) => Stream.value(_plans(price: 399)),
          onPayRealItem: (_, _) => paymentStarted = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('checkout-pay-payment-screen-business')),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Membership details have changed'),
      findsOneWidget,
    );
    await tester.tap(find.text('Paytm UPI'));
    await tester.pumpAndSettle();
    expect(paymentStarted, isFalse);
    expect(find.byType(PaymentMethodSelectionScreen), findsOneWidget);
    expect(cart.items, [item]);
  });

  testWidgets('Razorpay receives the broad UPI preference only once', (
    tester,
  ) async {
    _useTallViewport(tester);
    final createSubscription = Completer<Map<String, dynamic>>();
    var createCalls = 0;
    Map<String, dynamic>? openedOptions;
    const business = Business(
      id: 'mocked-payment-business',
      name: 'Mocked Payment Cafe',
      category: 'Cafe',
      rating: '',
      offer: '',
      imageUrl: '',
      tint: Color(0xFFB38D71),
      icon: Icons.coffee_rounded,
      hasNestedPlans: true,
    );
    const plan = MembershipPlan(
      id: 'monthly-plan',
      name: 'Monthly Local Plan',
      period: 'Monthly',
      duration: '1 month',
      price: 299,
      note: '',
      benefits: [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PlanSelectionScreen(
          business: business,
          plan: plan,
          razorpayMethod: 'upi',
          createSubscription:
              ({required businessId, required billingPeriod, planId}) {
                createCalls++;
                expect(businessId, business.id);
                expect(billingPeriod, 'monthly');
                expect(planId, plan.id);
                return createSubscription.future;
              },
          openRazorpayCheckout: (options) => openedOptions = options,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final continueButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Continue securely · ₹299'),
    );
    continueButton.onPressed!();
    continueButton.onPressed!();
    await tester.pump();
    expect(createCalls, 1);
    createSubscription.complete({
      'subscriptionId': 'subscription_test',
      'keyId': 'rzp_test_public',
      'amount': 29900,
    });
    await tester.pumpAndSettle();

    expect(openedOptions?['subscription_id'], 'subscription_test');
    expect(openedOptions?['method'], isNull);
    expect(openedOptions?['prefill'], {'method': 'upi'});
    expect(openedOptions?['amount'], isNull);
  });

  testWidgets(
    'Checkout options remain unchanged when no Razorpay method is supplied',
    (tester) async {
      _useTallViewport(tester);
      Map<String, dynamic>? openedOptions;
      const plan = MembershipPlan(
        id: 'monthly-plan',
        name: 'Monthly Local Plan',
        period: 'Monthly',
        duration: '1 month',
        price: 299,
        note: '',
        benefits: [],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PlanSelectionScreen(
            business: _nestedBusiness,
            plan: plan,
            createSubscription:
                ({required businessId, required billingPeriod, planId}) async =>
                    {
                      'subscriptionId': 'subscription_test',
                      'keyId': 'rzp_test_public',
                      'amount': 29900,
                    },
            openRazorpayCheckout: (options) => openedOptions = options,
          ),
        ),
      );
      await tester.pumpAndSettle();

      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Continue securely · ₹299'),
          )
          .onPressed!();
      await tester.pumpAndSettle();

      expect(openedOptions?['key'], 'rzp_test_public');
      expect(openedOptions?['subscription_id'], 'subscription_test');
      expect(openedOptions?['method'], isNull);
      expect(openedOptions?['prefill'], isEmpty);
      expect(openedOptions?['amount'], isNull);
    },
  );

  testWidgets('Cart diagnostics capture sanitized Razorpay failure details', (
    tester,
  ) async {
    _useTallViewport(tester);
    const razorpayChannel = MethodChannel('razorpay_flutter');
    final originalDebugPrint = debugPrint;
    final diagnosticLines = <String>[];
    debugPrint = (message, {wrapWidth}) {
      if (message?.startsWith('SUBBERRY_CART_RAZORPAY ') ?? false) {
        diagnosticLines.add(message!);
      }
    };
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      razorpayChannel,
      (call) async => {
        'type': 1,
        'data': {
          'code': 0,
          'message': 'Card 4111 1111 1111 1111 for person@example.com failed; CVV: 123 OTP 654321',
          'responseBody': {
            'error': {
              'code': 'BAD_REQUEST_ERROR',
              'description': 'Recurring authorization failed',
              'reason': 'card_mandate_card_not_supported',
              'source': 'customer',
              'step': 'authorization',
              'metadata': {'email': 'must-not-be-logged@example.com'},
            },
          },
        },
      },
    );
    addTearDown(() {
      debugPrint = originalDebugPrint;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        razorpayChannel,
        null,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: PlanSelectionScreen(
          business: _nestedBusiness,
          plan: const MembershipPlan(
            id: 'monthly-plan',
            name: 'Monthly Local Plan',
            period: 'Monthly',
            duration: '1 month',
            price: 299,
            note: '',
            benefits: [],
          ),
          razorpayMethod: 'card',
          launchImmediately: true,
          createSubscription:
              ({required businessId, required billingPeriod, planId}) async => {
                'subscriptionId': 'subscription_test',
                'keyId': 'rzp_test_public',
                'amount': 29900,
              },
          loadSubscriptionStatus: ({
            required businessId,
            subscriptionId,
          }) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final logs = diagnosticLines.join('\n');
    expect(logs, contains('razorpay_cart_checkout_failure'));
    expect(logs, contains('"method":"card"'));
    expect(logs, contains('"sdkCode":0'));
    expect(logs, contains('BAD_REQUEST_ERROR'));
    expect(logs, contains('card_mandate_card_not_supported'));
    expect(logs, contains('Recurring authorization failed'));
    expect(logs, contains('"source":"customer"'));
    expect(logs, contains('"step":"authorization"'));
    expect(logs, contains('"emailPrefilled":false'));
    expect(logs, contains('"contactPrefilled":false'));
    expect(logs, isNot(contains('person@example.com')));
    expect(logs, isNot(contains('must-not-be-logged@example.com')));
    expect(logs, isNot(contains('4111')));
    expect(logs, isNot(contains('654321')));
    expect(logs, isNot(contains('CVV: 123')));
  });

  testWidgets(
    'matching created subscription resumes without creating another',
    (tester) async {
      _useTallViewport(tester);
      var createCalls = 0;
      Map<String, dynamic>? openedOptions;
      final existing = <String, dynamic>{
        'businessId': _nestedBusiness.id,
        'planId': 'monthly-plan',
        'billingPeriod': 'monthly',
        'amountPaise': 29900,
        'subscriptionStatus': 'payment_pending',
        'paymentStatus': 'pending',
        'paymentVerificationStatus': 'pending',
        'razorpaySubscriptionId': 'sub_created_existing',
        'razorpaySubscriptionStatus': 'created',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: PlanSelectionScreen(
            business: _nestedBusiness,
            plan: const MembershipPlan(
              id: 'monthly-plan',
              name: 'Monthly Local Plan',
              period: 'Monthly',
              duration: '1 month',
              price: 299,
              note: '',
              benefits: [],
            ),
            launchImmediately: true,
            loadSubscriptionStatus: ({
              required businessId,
              subscriptionId,
            }) async => existing,
            createSubscription:
                ({required businessId, required billingPeriod, planId}) async {
                  createCalls++;
                  expect(businessId, _nestedBusiness.id);
                  expect(billingPeriod, 'monthly');
                  expect(planId, 'monthly-plan');
                  return {
                    'subscriptionId': 'sub_created_existing',
                    'keyId': 'rzp_test_public',
                    'amount': 29900,
                  };
                },
            openRazorpayCheckout: (options) => openedOptions = options,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();

      expect(createCalls, 1);
      expect(openedOptions?['subscription_id'], 'sub_created_existing');
      expect(find.text('Payment Pending'), findsNothing);
    },
  );

  testWidgets(
    'backend verification controls success and only removes the paid Cart item',
    (tester) async {
      _useTallViewport(tester);
      final item = _item();
      final otherItem = _item(businessId: 'another-payment-business');
      expect(cart.add(item), CustomerCartAddResult.added);
      expect(cart.add(otherItem), CustomerCartAddResult.added);

      Future<void> Function(Map<String, dynamic>)? paymentSuccess;
      Future<void> Function({required bool cancelled})? paymentFailure;
      Map<String, dynamic>? openedOptions;
      var verifyCalls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: PlanSelectionScreen(
            business: _nestedBusiness,
            plan: const MembershipPlan(
              id: 'monthly-plan',
              name: 'Monthly Local Plan',
              period: 'Monthly',
              duration: '1 month',
              price: 299,
              note: '',
              benefits: [],
            ),
            launchImmediately: true,
            createSubscription:
                ({required businessId, required billingPeriod, planId}) async =>
                    {
                      'subscriptionId': 'subscription_test',
                      'keyId': 'rzp_test_public',
                      'amount': 29900,
                    },
            loadSubscriptionStatus: ({
              required businessId,
              subscriptionId,
            }) async => null,
            launchRazorpayCheckout:
                (options, {required onSuccess, required onFailure}) {
                  openedOptions = options;
                  paymentSuccess = onSuccess;
                  paymentFailure = onFailure;
                },
            verifySubscription:
                ({
                  required businessId,
                  required subscriptionId,
                  required paymentId,
                  required signature,
                }) async {
                  verifyCalls++;
                  expect(businessId, _nestedBusiness.id);
                  expect(subscriptionId, 'subscription_test');
                  expect(paymentId, 'pay_test_verified');
                  expect(signature, 'signature_test');
                  return {'active': true};
                },
            onPaymentVerified: () => cart.remove(item),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(openedOptions?['subscription_id'], 'subscription_test');
      expect(openedOptions?['method'], isNull);
      await paymentSuccess!({
        'razorpay_payment_id': 'pay_test_verified',
        'razorpay_signature': 'signature_test',
      });
      await tester.pumpAndSettle();

      expect(verifyCalls, 1);
      expect(find.text('Payment Successful'), findsOneWidget);
      expect(find.text('Mocked Payment Cafe'), findsOneWidget);
      expect(find.text('Monthly Local Plan'), findsOneWidget);
      expect(find.text('₹299'), findsOneWidget);
      expect(find.text('pay_test_verified'), findsOneWidget);
      expect(find.text('View My Subscriptions'), findsOneWidget);
      expect(find.text('Continue Shopping'), findsOneWidget);
      expect(cart.items, [otherItem]);
      expect(paymentFailure, isNotNull);
    },
  );

  testWidgets(
    'pending verification blocks duplicates and later activates after backend confirmation',
    (tester) async {
      _useTallViewport(tester);
      final item = _item();
      expect(cart.add(item), CustomerCartAddResult.added);
      final firstVerification = Completer<Map<String, dynamic>>();
      Future<void> Function(Map<String, dynamic>)? paymentSuccess;
      VoidCallback? checkStatus;
      var createCalls = 0;
      var verifyCalls = 0;
      var removalCalls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: PlanSelectionScreen(
            business: _nestedBusiness,
            plan: const MembershipPlan(
              id: 'monthly-plan',
              name: 'Monthly Local Plan',
              period: 'Monthly',
              duration: '1 month',
              price: 299,
              note: '',
              benefits: [],
            ),
            launchImmediately: true,
            createSubscription:
                ({required businessId, required billingPeriod, planId}) async {
                  createCalls++;
                  return {
                    'subscriptionId': 'subscription_test',
                    'keyId': 'rzp_test_public',
                    'amount': 29900,
                  };
                },
            loadSubscriptionStatus: ({
              required businessId,
              subscriptionId,
            }) async => null,
            launchRazorpayCheckout:
                (options, {required onSuccess, required onFailure}) {
                  paymentSuccess = onSuccess;
                },
            verifySubscription:
                ({
                  required businessId,
                  required subscriptionId,
                  required paymentId,
                  required signature,
                }) {
                  verifyCalls++;
                  return verifyCalls == 1
                      ? firstVerification.future
                      : Future.value({'active': true});
                },
            onPaymentVerified: () {
              removalCalls++;
              cart.remove(item);
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final response = {
        'razorpay_payment_id': 'pay_test_pending',
        'razorpay_signature': 'signature_test',
      };
      final firstCallback = paymentSuccess!(response);
      await paymentSuccess!(response);
      expect(createCalls, 1);
      expect(verifyCalls, 1);
      expect(removalCalls, 0);

      firstVerification.complete({'active': false});
      await firstCallback;
      await tester.pumpAndSettle();
      expect(find.text('Payment Pending'), findsOneWidget);
      expect(find.text('Check Status'), findsOneWidget);
      expect(find.text('Retry Payment'), findsNothing);
      expect(cart.items, [item]);

      checkStatus = tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Check Status'),
          )
          .onPressed;
      checkStatus!();
      await tester.pumpAndSettle();
      expect(verifyCalls, 2);
      expect(removalCalls, 1);
      expect(find.text('Payment Successful'), findsOneWidget);
      expect(cart.items, isEmpty);
    },
  );

  testWidgets(
    'cancelled checkout stays pending until backend confirms a safe retry',
    (tester) async {
      _useTallViewport(tester);
      Future<void> Function({required bool cancelled})? paymentFailure;
      var statusReads = 0;
      var createCalls = 0;
      var checkoutLaunches = 0;
      final unresolved = {
        'businessId': _nestedBusiness.id,
        'subscriptionStatus': 'payment_pending',
        'paymentStatus': 'pending',
        'paymentVerificationStatus': 'authorization_verified',
        'razorpaySubscriptionId': 'subscription_test',
        'razorpaySubscriptionStatus': 'authenticated',
      };
      final safelyFailed = {
        'businessId': _nestedBusiness.id,
        'subscriptionStatus': 'payment_failed',
        'paymentStatus': 'failed',
        'paymentVerificationStatus': 'failed',
        'razorpaySubscriptionId': 'subscription_test',
        'razorpaySubscriptionStatus': 'cancelled',
      };
      await tester.pumpWidget(
        MaterialApp(
          home: PlanSelectionScreen(
            business: _nestedBusiness,
            plan: const MembershipPlan(
              id: 'monthly-plan',
              name: 'Monthly Local Plan',
              period: 'Monthly',
              duration: '1 month',
              price: 299,
              note: '',
              benefits: [],
            ),
            launchImmediately: true,
            createSubscription:
                ({required businessId, required billingPeriod, planId}) async {
                  createCalls++;
                  return {
                    'subscriptionId': 'subscription_test',
                    'keyId': 'rzp_test_public',
                    'amount': 29900,
                  };
                },
            loadSubscriptionStatus:
                ({required businessId, subscriptionId}) async {
                  statusReads++;
                  if (statusReads == 1) return null;
                  if (statusReads == 2) return unresolved;
                  return safelyFailed;
                },
            launchRazorpayCheckout:
                (options, {required onSuccess, required onFailure}) {
                  checkoutLaunches++;
                  paymentFailure = onFailure;
                },
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      await paymentFailure!(cancelled: true);
      await tester.pumpAndSettle();
      expect(find.text('Payment Pending'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Retry Payment'), findsNothing);
      expect(createCalls, 1);
      expect(checkoutLaunches, 1);

      await tester.tap(find.text('Check Status'));
      await tester.pumpAndSettle();
      expect(find.text('Payment Failed'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(createCalls, 2);
      expect(checkoutLaunches, 2);
    },
  );

  testWidgets('demo selection opens only the safe payment preview', (
    tester,
  ) async {
    if (!isCartTestModeEnabled) return;
    _useTallViewport(tester);
    const demoBusinessId = 'NOJ9ZUxtuq3Y7E6ORL9Z';
    final item = _item(businessId: demoBusinessId, price: 299, demo: true);
    expect(cart.add(item), CustomerCartAddResult.added);
    var realPaymentStarted = false;
    await tester.pumpWidget(
      MaterialApp(
        home: MembershipCheckoutScreen(
          items: [item],
          onPayRealItem: (_, _) => realPaymentStarted = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('checkout-pay-NOJ9ZUxtuq3Y7E6ORL9Z')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PaymentMethodSelectionScreen), findsOneWidget);
    await tester.tap(find.text('PhonePe UPI'));
    await tester.pumpAndSettle();

    expect(find.text('Demo Payment Preview'), findsOneWidget);
    expect(realPaymentStarted, isFalse);
    expect(cart.items, [item]);
  });
}
