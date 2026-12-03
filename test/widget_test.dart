import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sub_berry_app/data/mock_data.dart';
import 'package:sub_berry_app/main.dart';
import 'package:sub_berry_app/models/business_application.dart';
import 'package:sub_berry_app/models/business_access.dart';
import 'package:sub_berry_app/screens/account_screens.dart';
import 'package:sub_berry_app/screens/home_screen.dart';
import 'package:sub_berry_app/screens/membership_plans_screen.dart';
import 'package:sub_berry_app/services/auth_service.dart';
import 'package:sub_berry_app/services/customer_cart_service.dart';
import 'package:sub_berry_app/services/firestore_repository.dart';

Future<void> openWelcome(
  WidgetTester tester, {
  AuthGateway authService = const _FakeAuthGateway(),
  CustomerDataRepository customerRepository =
      const _FakeCustomerDataRepository(),
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    SubberryApp(
      authService: authService,
      customerRepository: customerRepository,
    ),
  );
  await tester.pump(const Duration(milliseconds: 1600));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CustomerCartService.instance.activateCustomer(null);
  });

  testWidgets(
    'customer home does not offer checkout for an old Basic payment',
    (tester) async {
      var paymentActionRequested = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeScreen(
              userName: 'Customer',
              onSearch: () {},
              onCategorySelected: (_) {},
              onCart: () {},
              onNotifications: () {},
              onBusinessTap: (_) {},
              businessesStream: Stream.value(const <Business>[]),
              trendingBusinessesStream: Stream.value(const <Business>[]),
              customerId: 'customer-1',
              basicMembershipStream: Stream.value(
                const FirestoreDocument(
                  id: 'customer-1',
                  data: {'subscriptionStatus': 'payment_pending'},
                ),
              ),
              onCustomerQuickLink: (_) => paymentActionRequested = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('BASIC MEMBERSHIP'), findsNothing);
      expect(find.text('Payment Pending'), findsNothing);
      await tester.ensureVisible(find.text('My Discounts'));
      await tester.tap(find.text('My Discounts'));
      expect(paymentActionRequested, isTrue);
    },
  );

  testWidgets('business account remains exempt from Basic Membership', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeScreen(
            userName: 'Business owner',
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            onBusinessTap: (_) {},
            businessesStream: Stream.value(const <Business>[]),
            trendingBusinessesStream: Stream.value(const <Business>[]),
            isBusinessAccount: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('My Discounts'), findsNothing);
    expect(find.text('BASIC MEMBERSHIP'), findsNothing);
  });

  testWidgets('customer profile rejects an implausible mobile number', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EditProfileScreen(
          authService: const _FakeAuthGateway(),
          isGuest: false,
          initialName: 'Customer',
          initialEmail: 'customer@example.com',
          initialMobile: '+1 555 123 4567',
          onGuestProfileSaved: (_, _) {},
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField).last, '123');
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();

    expect(find.text('Enter a valid mobile number'), findsOneWidget);
  });

  test('all business fixture locations use the fixed Hyderabad default', () {
    final businesses = [
      ...featuredBusinesses,
      ...trendingBusinesses,
      ...mostUsedBusinesses,
    ];

    expect(businesses, isNotEmpty);
    expect(
      businesses.every(
        (business) => business.address == subberryDefaultLocation,
      ),
      isTrue,
    );
  });

  test('unmapped Firebase errors retain provider diagnostics', () {
    final message = FirebaseAuthService.messageForFirebaseException(
      FirebaseAuthException(
        code: 'internal-error',
        message: 'OAuth client configuration is invalid.',
      ),
      provider: 'google',
    );

    expect(message, contains('internal-error'));
    expect(message, contains('OAuth client configuration is invalid.'));
  });

  test(
    'missing business callable explains the required backend deployment',
    () {
      final message = FirebaseAuthService.messageForBusinessFunctionException(
        FirebaseFunctionsException(code: 'not-found', message: 'NOT_FOUND'),
      );

      expect(message, contains('Firebase backend has not been deployed'));
      expect(message, contains('business workspace functions'));
    },
  );

  test(
    'business application callable data is mapped without invented fields',
    () {
      final application = BusinessApplication.fromCallableData({
        'businessId': 'business-1',
        'name': 'Cream Stone',
        'category': 'Food & Dining',
        'contactEmail': 'owner@example.com',
        'createdAt': '2026-11-27T06:18:43.000Z',
      });

      expect(application.businessId, 'business-1');
      expect(application.name, 'Cream Stone');
      expect(application.contactEmail, 'owner@example.com');
      expect(application.phone, isEmpty);
      expect(application.createdAt, DateTime.utc(2026, 11, 27, 6, 18, 43));
    },
  );

  test('Firebase Auth error 47 points to blocking function logs', () {
    final message = FirebaseAuthService.messageForFirebaseException(
      FirebaseAuthException(
        code: 'unknown',
        message: 'An internal error has occurred. [ Error code:47 ]',
      ),
      provider: 'google',
    );

    expect(message, contains('blocking function failed or timed out'));
    expect(message, contains('beforeUserCreated'));
    expect(message, contains('beforeUserSignedIn'));
  });

  testWidgets('splash opens the customer and business login selection', (
    tester,
  ) async {
    await openWelcome(tester);

    expect(find.text('subberry'), findsOneWidget);
    expect(find.text('Grow. Reward. Retain.'), findsOneWidget);
    expect(find.text('Welcome to Subberry'), findsOneWidget);
    expect(find.text('Choose how you want to continue.'), findsOneWidget);
    expect(find.text('Continue as Customer'), findsOneWidget);
    expect(find.text('Continue as Business'), findsOneWidget);
  });

  testWidgets('restores a Firebase-authenticated session after app restart', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: _FakeAuthGateway(
        authenticated: true,
        authEvents: Stream<bool>.value(true),
      ),
    );

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Continue as Customer'), findsNothing);
  });

  testWidgets('login choices open separate customer and business auth pages', (
    tester,
  ) async {
    await openWelcome(tester);
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back\nto the good stuff.'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue as Business'));
    await tester.pumpAndSettle();
    expect(find.text('Business sign in'), findsOneWidget);
    expect(find.text('Explore as a guest'), findsNothing);
  });

  testWidgets(
    'login restores saved email and offers secure password autofill',
    (tester) async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        'subberry.lastLoginEmail',
        'alex@example.com',
      );
      await preferences.setString('subberry.lastLoginName', 'Alex Rivera');

      await openWelcome(tester);
      await tester.tap(find.text('Continue as Customer'));
      await tester.pumpAndSettle();

      final fields = tester
          .widgetList<TextField>(find.byType(TextField))
          .toList();
      expect(fields[0].controller?.text, 'alex@example.com');
      expect(fields[0].autofillHints, contains(AutofillHints.email));
      expect(fields[1].autofillHints, contains(AutofillHints.password));
      expect(preferences.getString('subberry.lastLoginPassword'), isNull);
      await tester.ensureVisible(find.text('Create an account'));
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .map((field) => field.controller?.text),
        contains('Alex Rivera'),
      );
    },
  );

  testWidgets('successful email login remembers email and display name only', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: const _FakeAuthGateway(displayName: 'Alex Rivera'),
    );
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();

    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'alex@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.ensureVisible(find.text('Sign in').last);
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString('subberry.lastLoginEmail'),
      'alex@example.com',
    );
    expect(preferences.getString('subberry.lastLoginName'), 'Alex Rivera');
    expect(preferences.getString('subberry.lastLoginPassword'), isNull);
    expect(fields[1].autofillHints, contains(AutofillHints.password));
  });

  testWidgets('guest can discover businesses and filter search', (
    tester,
  ) async {
    await openWelcome(tester);

    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back\nto the good stuff.'), findsOneWidget);

    await tester.ensureVisible(find.text('Explore as a guest'));
    await tester.tap(find.text('Explore as a guest'));
    await tester.pumpAndSettle();

    expect(find.text('Hi, there!'), findsOneWidget);
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -430),
    );
    await tester.pumpAndSettle();
    expect(find.text('New around you'), findsOneWidget);
    expect(find.text('Trending Perks'), findsNothing);

    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(find.text('Find your next\nfavourite thing.'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Dining'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Dining').first);
    await tester.pumpAndSettle();
    expect(find.text('Sorella Trattoria'), findsOneWidget);
    expect(find.text('Oro Coffee House'), findsNothing);
  });

  testWidgets('customer utility actions and five bottom destinations open', (
    tester,
  ) async {
    await openWelcome(tester);
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Explore as a guest'));
    await tester.tap(find.text('Explore as a guest'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Cart, 0 items'));
    await tester.pumpAndSettle();
    expect(find.text('My Cart'), findsOneWidget);
    await tester.tap(find.text('Continue Shopping'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsOneWidget);
    await tester.tap(find.byTooltip('Go back'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Transactions').last);
    await tester.pumpAndSettle();
    expect(find.text('Transactions').first, findsOneWidget);

    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    expect(find.text('Guest account'), findsOneWidget);
  });

  testWidgets(
    'guest profile edits are session-only and sign-out is confirmed',
    (tester) async {
      var authServiceSignOutCalled = false;
      await openWelcome(
        tester,
        authService: _FakeAuthGateway(
          signOutError: const AuthServiceException(
            'Guest sign-out must not require Firebase.',
          ),
          onSignOutCallback: () => authServiceSignOutCalled = true,
        ),
      );
      await tester.tap(find.text('Continue as Customer'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Explore as a guest'));
      await tester.tap(find.text('Explore as a guest'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profile').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Edit profile'));
      await tester.pumpAndSettle();
      expect(
        find.text('Guest profile changes are kept only for this session.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField).first, 'Ari Guest');
      await tester.enterText(
        find.byType(TextFormField).last,
        'ari@example.com',
      );
      await tester.tap(find.text('Save profile'));
      await tester.pumpAndSettle();
      expect(
        find.text('Guest profile updated for this session only.'),
        findsOneWidget,
      );
      expect(find.text('Your profile'), findsOneWidget);
      expect(find.text('Ari Guest'), findsOneWidget);
      expect(find.text('ari@example.com'), findsOneWidget);

      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Leave guest session'));
      await tester.tap(find.text('Leave guest session'));
      await tester.pumpAndSettle();
      expect(find.text('Leave guest session?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Leave guest session'), findsOneWidget);

      await tester.tap(find.text('Leave guest session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave').last);
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Subberry'), findsOneWidget);
      expect(authServiceSignOutCalled, isFalse);
    },
  );

  testWidgets(
    'registered user sign-out calls auth service after confirmation',
    (tester) async {
      var authServiceSignOutCalled = false;
      await openWelcome(
        tester,
        authService: _FakeAuthGateway(
          onSignOutCallback: () => authServiceSignOutCalled = true,
        ),
      );
      await tester.tap(find.text('Continue as Customer'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'member@example.com',
      );
      await tester.enterText(find.byType(TextFormField).last, 'password123');
      await tester.tap(find.text('Sign in').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profile').last);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -700));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sign out'));
      await tester.tap(find.text('Sign out').last);
      await tester.pumpAndSettle();
      expect(find.text('Sign out?'), findsOneWidget);
      await tester.tap(find.text('Sign out').last);
      await tester.pumpAndSettle();

      expect(authServiceSignOutCalled, isTrue);
      expect(find.text('Welcome to Subberry'), findsOneWidget);
    },
  );

  testWidgets(
    'sign-out clears active and queued Cart snackbars and keeps saved Cart data',
    (tester) async {
      final authService = _FakeAuthGateway(
        authenticated: true,
        authEvents: Stream<bool>.value(true),
      );
      const cartStorageKey = 'subberry.customerCart.v1.test-user';
      final preferences = await SharedPreferences.getInstance();
      final savedCart = jsonEncode({
        'version': 1,
        'items': [
          {
            'businessId': 'oro-coffee-house',
            'businessName': 'Oro Coffee House',
            'businessCategory': 'SPECIALTY COFFEE',
            'imageUrl': '',
            'planId': businessBasicPlanRecord.id,
            'planName': 'Basic Subscription',
            'billingPeriod': 'Monthly',
            'priceInr': 100,
            'validity': '1 month',
            'benefits': <String>[],
          },
        ],
      });
      await preferences.setString(cartStorageKey, savedCart);
      await CustomerCartService.instance.activateCustomer('test-user');
      await openWelcome(tester, authService: authService);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Search').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oro Coffee House'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -480));
      await tester.pumpAndSettle();
      const cartMessage = 'Basic Subscription is already in your cart.';
      ScaffoldMessenger.of(tester.element(find.byType(MembershipPlansScreen)))
          .showSnackBar(SnackBar(
            content: const Text(cartMessage),
            persist: false,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 76),
            action: SnackBarAction(label: 'View Cart', onPressed: () {}),
          ));
      await tester.pump();
      expect(find.text(cartMessage), findsOneWidget);
      expect(find.text('View Cart'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(MembershipPlansScreen)))
          .showSnackBar(const SnackBar(content: Text('Queued Cart notice')));
      await tester.pump();
      expect(find.text('Queued Cart notice'), findsNothing);

      await tester.drag(find.byType(Scrollable).last, const Offset(0, 700));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Go back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profile').last);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -700));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sign out'));
      await tester.drag(find.byType(ListView).last, const Offset(0, -360));
      await tester.pumpAndSettle();
      tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Sign out'),
      ).onPressed!();
      await tester.pumpAndSettle();
      tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Sign out'),
      ).onPressed!();
      await tester.pumpAndSettle();

      expect(find.text('Welcome to Subberry'), findsOneWidget);
      expect(find.text(cartMessage), findsNothing);
      expect(find.text('View Cart'), findsNothing);
      expect(find.text('Queued Cart notice'), findsNothing);
      expect(CustomerCartService.instance.activeCustomerUid, isNull);
      expect(preferences.getString(cartStorageKey), savedCart);
    },
  );

  testWidgets('profile destinations open their screens and keep selection', (
    tester,
  ) async {
    await openWelcome(tester);
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Explore as a guest'));
    await tester.tap(find.text('Explore as a guest'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('My subscriptions'));
    await tester.tap(find.text('My subscriptions'));
    await tester.pumpAndSettle();
    expect(find.text('Memberships'), findsOneWidget);

    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Transaction history'));
    await tester.tap(find.text('Transaction history'));
    await tester.pumpAndSettle();
    expect(find.text('Transactions').first, findsOneWidget);

    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Help & support'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Help & support'));
    await tester.pumpAndSettle();
    expect(find.text('How can we help?'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Privacy policy'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Privacy policy'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(find.textContaining('approved privacy policy'), findsOneWidget);
  });

  testWidgets('neighbourhood screen keeps Hyderabad fixed', (tester) async {
    await openWelcome(tester);
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Explore as a guest'));
    await tester.tap(find.text('Explore as a guest'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Your neighbourhood'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Your neighbourhood'));
    await tester.pumpAndSettle();

    expect(find.text('Hyderabad, Telangana, India'), findsOneWidget);
    expect(
      find.textContaining('does not access device location'),
      findsOneWidget,
    );
    expect(find.textContaining('Bengaluru'), findsNothing);
    expect(find.textContaining('Indiranagar'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets('customer home uses the authenticated profile display name', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: const _FakeAuthGateway(displayName: 'Ada Lovelace'),
    );
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'ada@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'password123');
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();

    expect(find.text('Hi, Ada Lovelace!'), findsOneWidget);
  });

  testWidgets('My Discounts opens without starting checkout', (tester) async {
    await openWelcome(
      tester,
      authService: const _FakeAuthGateway(displayName: 'Ada Lovelace'),
    );
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'ada@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'password123');
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('My Discounts'));
    await tester.tap(find.text('My Discounts'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('My discounts'), findsOneWidget);
    expect(find.textContaining('payment QR'), findsNothing);
    expect(
      find.text('Could not start the test payment. Please try again.'),
      findsNothing,
    );
  });

  testWidgets('authentication validates email and password', (tester) async {
    await openWelcome(tester);
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();

    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
  });

  testWidgets(
    'registration validates matching passwords before account creation',
    (tester) async {
      await openWelcome(tester);
      await tester.tap(find.text('Continue as Customer'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Create an account'));
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(4));
      await tester.enterText(fields.at(0), 'Ari Guest');
      await tester.enterText(fields.at(1), 'ari@example.com');
      await tester.enterText(fields.at(2), 'subberry-pass');
      await tester.enterText(fields.at(3), 'different-pass');
      await tester.ensureVisible(find.text('Create account'));
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();

      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(find.text('A little more\nlovely starts here.'), findsOneWidget);
    },
  );

  testWidgets('successful registration navigates to customer home', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: const _FakeAuthGateway(displayName: 'Morgan Lee'),
    );
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Create an account'));
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Morgan Lee');
    await tester.enterText(fields.at(1), 'morgan@example.com');
    await tester.enterText(fields.at(2), 'subberry-pass');
    await tester.enterText(fields.at(3), 'subberry-pass');
    await tester.ensureVisible(find.text('Create account'));
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();

    expect(find.text('Hi, Morgan Lee!'), findsOneWidget);
  });

  testWidgets('business details opens plan selection for adding to cart', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: _FakeAuthGateway(
        authenticated: true,
        authEvents: Stream<bool>.value(true),
      ),
    );
    await tester.pumpAndSettle();
    await CustomerCartService.instance.activateCustomer('test-user');

    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oro Coffee House'));
    await tester.pumpAndSettle();
    expect(find.text('Hyderabad, Telangana, India'), findsOneWidget);
    expect(find.textContaining('Bengaluru'), findsNothing);

    await tester.drag(find.byType(Scrollable).last, const Offset(0, -480));
    await tester.pumpAndSettle();
    expect(find.text('ABOUT'), findsOneWidget);
    expect(
      find.textContaining(
        'Eligible exclusive discounts appear in My Discounts',
      ),
      findsOneWidget,
    );
    expect(find.text('Subscription'), findsOneWidget);
    expect(find.text('Basic Subscription'), findsOneWidget);
    expect(find.textContaining('₹100 / month'), findsOneWidget);
    expect(find.text('The Regular'), findsNothing);
    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();
    expect(CustomerCartService.instance.items, hasLength(1));
    expect(
      CustomerCartService.instance.items.single.planName,
      'Basic Subscription',
    );
    expect(CustomerCartService.instance.items.single.priceInr, 100);
    expect(find.text('Confirm membership · ₹299'), findsNothing);
  });

  testWidgets('Google sign-in asks for a contact number before continuing', (
    tester,
  ) async {
    await openWelcome(tester);
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();

    expect(find.text('OR CONTINUE WITH'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Apple'), findsOneWidget);

    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(find.text('Enter Your Mobile Number'), findsOneWidget);
    expect(find.text('+91'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).last, '123');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid mobile number'), findsOneWidget);
  });

  testWidgets('cancelled Google sign-in leaves the login form available', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: const _FakeAuthGateway(googleResult: false),
    );
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back\nto the good stuff.'), findsOneWidget);
    expect(find.text('OR CONTINUE WITH'), findsOneWidget);
  });

  testWidgets('Apple sign-in routes to the existing customer home', (
    tester,
  ) async {
    await openWelcome(tester);
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Apple'));
    await tester.pumpAndSettle();

    expect(find.text('Hi, there!'), findsOneWidget);
  });

  testWidgets('Apple cancellation keeps the login form available', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: const _FakeAuthGateway(appleResult: false),
    );
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Apple'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back\nto the good stuff.'), findsOneWidget);
    expect(find.text('OR CONTINUE WITH'), findsOneWidget);
  });

  testWidgets('provider errors are shown without leaving login', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: const _FakeAuthGateway(
        googleError: AuthServiceException('Google setup needs attention.'),
      ),
    );
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('Google setup needs attention.'), findsOneWidget);
    expect(find.text('Welcome back\nto the good stuff.'), findsOneWidget);
  });

  testWidgets('platform provider errors show their code and details', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: const _FakeAuthGateway(
        googlePlatformErrorCode: 'sign_in_failed',
        googlePlatformErrorMessage: 'No matching OAuth client ID.',
      ),
    );
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.textContaining('sign_in_failed'), findsOneWidget);
    expect(find.textContaining('No matching OAuth client ID.'), findsOneWidget);
    expect(find.text('Welcome back\nto the good stuff.'), findsOneWidget);
  });

  testWidgets('Firebase setup errors are visible in the auth screen', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: const _FakeAuthGateway(
        initializationError: AuthServiceException(
          'Firebase config is missing.',
        ),
      ),
    );
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();

    expect(find.text('Firebase config is missing.'), findsOneWidget);
  });

  testWidgets('business dashboard headers omit the customer mode switch', (
    tester,
  ) async {
    await openWelcome(
      tester,
      authService: _FakeAuthGateway(
        businessAccess: BusinessAccess.fromClaims({
          'businessId': 'business-123',
          'businessRole': 'manager',
        }),
      ),
    );
    await tester.tap(find.text('Continue as Business'));
    await tester.pumpAndSettle();
    expect(find.text('Business sign in'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField).first,
      'manager@example.com',
    );
    await tester.enterText(find.byType(TextFormField).last, 'subberry-pass');
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();

    expect(find.text('Your business,\nat a glance.'), findsOneWidget);
    expect(find.text('MANAGER'), findsOneWidget);
    expect(find.byTooltip('Switch to Customer Mode'), findsNothing);

    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('QR Scanner'));
    await tester.pumpAndSettle();
    expect(find.text('QR Scanner'), findsOneWidget);
    expect(
      find.textContaining('Management tools will be connected'),
      findsOneWidget,
    );
  });

  testWidgets('business login without claims shows an access message', (
    tester,
  ) async {
    await openWelcome(tester);
    await tester.tap(find.text('Continue as Business'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('Business sign in'), findsOneWidget);
    expect(
      find.textContaining(
        'An authorized admin must assign the businessId and businessRole claims.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Account UID: test-user.'), findsOneWidget);
    expect(find.byKey(const ValueKey('customer')), findsNothing);
  });

  testWidgets('business registration option opens business onboarding', (
    tester,
  ) async {
    final authService = _FakeBusinessWorkspaceAuthGateway();
    await openWelcome(tester, authService: authService);
    await tester.tap(find.text('Continue as Business'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Register your business'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(4));
    await tester.enterText(fields.at(0), 'Ari Business Owner');
    await tester.enterText(fields.at(1), 'ari@business.example');
    await tester.enterText(fields.at(2), 'subberry-pass');
    await tester.enterText(fields.at(3), 'subberry-pass');
    await tester.ensureVisible(find.text('Create account'));
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();

    expect(find.text('Register your business'), findsOneWidget);
    expect(find.text('Business name'), findsOneWidget);
  });

  testWidgets('business registration stays pending until verified', (
    tester,
  ) async {
    final authService = _FakeBusinessWorkspaceAuthGateway();
    await openWelcome(tester, authService: authService);
    await tester.tap(find.text('Continue as Business'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('Register your business'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'Hyderabad Pet Care',
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pet Care').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'Veterinary and grooming services.',
    );
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'hello@petcare.example',
    );
    await tester.enterText(find.byType(TextFormField).at(3), '+91 9876543210');
    await tester.enterText(find.byType(TextFormField).at(4), 'Aarav Owner');
    await tester.enterText(
      find.byType(TextFormField).at(5),
      'Registered address, Hyderabad',
    );
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit for verification'));
    await tester.pumpAndSettle();

    expect(authService.submittedCategory, 'Pet Care');
    expect(find.text('Pending verification'), findsOneWidget);
    expect(find.byKey(const ValueKey('business')), findsNothing);
  });

  testWidgets('active verification admin can review applications', (
    tester,
  ) async {
    final authService = _FakeBusinessReviewAuthGateway();
    await openWelcome(tester, authService: authService);
    await tester.tap(find.text('Continue as Business'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('Business verification'), findsOneWidget);
    expect(find.text('Cream Stone'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(find.text('Approve and publish'), findsOneWidget);
    await tester.tap(find.text('Approve and publish'));
    await tester.pumpAndSettle();

    expect(authService.reviewedBusinessId, 'cream-stone');
    expect(authService.reviewDecision, 'approved');
    expect(
      find.text('There are no business applications awaiting review.'),
      findsOneWidget,
    );
  });

  testWidgets('ordinary authenticated customers have no business entry point', (
    tester,
  ) async {
    await openWelcome(tester);
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'customer@example.com',
    );
    await tester.enterText(find.byType(TextFormField).last, 'subberry-pass');
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    expect(find.text('Business Mode'), findsNothing);
  });

  test('business access requires both a known role and business ID', () {
    expect(
      BusinessAccess.fromClaims({
        'businessId': 'business-123',
        'businessRole': 'customer',
      }).canAccessBusiness,
      isFalse,
    );
    expect(
      BusinessAccess.fromClaims({'businessRole': 'owner'}).canAccessBusiness,
      isFalse,
    );
  });
}

class _FakeAuthGateway implements AuthGateway {
  const _FakeAuthGateway({
    this.googleResult = true,
    this.appleResult = true,
    this.googleError,
    this.googlePlatformErrorCode,
    this.googlePlatformErrorMessage,
    this.initializationError,
    this.displayName,
    this.businessAccess = const BusinessAccess.none(),
    this.signOutError,
    this.onSignOutCallback,
    this.authenticated = false,
    this.authEvents,
  });

  @override
  final String? displayName;

  @override
  String? get photoUrl => null;

  final bool googleResult;
  final bool appleResult;
  final AuthServiceException? googleError;
  final String? googlePlatformErrorCode;
  final String? googlePlatformErrorMessage;
  final AuthServiceException? initializationError;
  final BusinessAccess businessAccess;
  final AuthServiceException? signOutError;
  final VoidCallback? onSignOutCallback;
  final bool authenticated;
  final Stream<bool>? authEvents;

  @override
  bool get isAuthenticated => authenticated;

  @override
  AuthenticationMethod? get authenticationMethod => null;

  @override
  Stream<bool> get authStateChanges => authEvents ?? const Stream<bool>.empty();

  @override
  String? get email => null;

  @override
  String? get phoneNumber => null;

  @override
  String? get userId => 'test-user';

  @override
  Future<BusinessAccess> loadBusinessAccess() async => businessAccess;

  @override
  Future<void> initialize() async {
    final error = initializationError;
    if (error != null) throw error;
  }

  @override
  Future<void> signInWithEmail({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> createAccount({
    required String name,
    required String email,
    required String password,
  }) async {}

  @override
  Future<bool> updateProfile({
    required String name,
    required String email,
  }) async => false;

  @override
  Future<bool> signInWithGoogle() async {
    final platformErrorCode = googlePlatformErrorCode;
    if (platformErrorCode != null) {
      throw PlatformException(
        code: platformErrorCode,
        message: googlePlatformErrorMessage,
      );
    }
    final error = googleError;
    if (error != null) throw error;
    return googleResult;
  }

  @override
  Future<bool> signInWithApple() async => appleResult;

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Future<void> signOut() async {
    onSignOutCallback?.call();
    final error = signOutError;
    if (error != null) throw error;
  }
}

class _FakeBusinessWorkspaceAuthGateway extends _FakeAuthGateway
    implements BusinessWorkspaceGateway {
  String? submittedCategory;

  @override
  Future<BusinessWorkspaceResolution> resolveBusinessWorkspace() async =>
      const BusinessWorkspaceResolution(
        status: BusinessWorkspaceStatus.registrationRequired,
      );

  @override
  Future<BusinessWorkspaceResolution> submitBusinessRegistration({
    required String businessName,
    required String category,
    required String description,
    required String businessEmail,
    required String businessPhone,
    required String ownerName,
    required String registeredAddress,
    required String operatingAddress,
    String? gstin,
  }) async {
    submittedCategory = category;
    return BusinessWorkspaceResolution(
      status: BusinessWorkspaceStatus.pending,
      businessId: 'pending-business',
      business: {'name': businessName},
    );
  }
}

class _FakeBusinessReviewAuthGateway extends _FakeAuthGateway
    implements BusinessReviewGateway {
  String? reviewedBusinessId;
  String? reviewDecision;

  @override
  Future<bool> canReviewBusinessApplications() async => true;

  @override
  Future<List<BusinessApplication>> loadPendingBusinessApplications() async =>
      const [
        BusinessApplication(
          businessId: 'cream-stone',
          name: 'Cream Stone',
          category: 'Food & Dining',
          contactEmail: 'owner@example.com',
        ),
      ];

  @override
  Future<void> reviewBusinessApplication({
    required String businessId,
    required String decision,
    String? reason,
  }) async {
    reviewedBusinessId = businessId;
    reviewDecision = decision;
  }
}

class _FakeCustomerDataRepository implements CustomerDataRepository {
  const _FakeCustomerDataRepository();

  List<Business> get _businesses => _withoutNetworkImages(featuredBusinesses);

  List<Business> get _trendingBusinesses =>
      _withoutNetworkImages(trendingBusinesses);

  @override
  Stream<List<Business>> watchPublishedBusinesses() =>
      Stream.value(_businesses);

  @override
  Stream<List<Business>> watchTrendingBusinesses() =>
      Stream.value(_trendingBusinesses);

  @override
  Future<List<Business>> loadPublishedBusinessesByIds(
    List<String> businessIds,
  ) async {
    final ids = businessIds.toSet();
    return _businesses
        .where((business) => ids.contains(business.id))
        .toList(growable: false);
  }

  @override
  Future<Map<String, CustomerBusinessUsage>> loadCustomerBusinessUsage(
    String customerId,
  ) async => const {};

  @override
  Stream<FirestoreDocument?> watchCustomerProfile(String customerId) =>
      Stream.value(null);

  @override
  Stream<FirestoreDocument?> watchCustomerBasicSubscription(
    String customerId,
  ) => Stream.value(null);

  @override
  Stream<List<FirestoreDocument>> watchCustomerSubscriptions(
    String customerId,
  ) => Stream.value(const []);

  @override
  Stream<List<FirestoreDocument>> watchCustomerNotifications(
    String customerId,
  ) => Stream.value(const []);

  @override
  Stream<List<FirestoreDocument>> watchCustomerTransactions(
    String customerId,
  ) => Stream.value(const []);

  List<Business> _withoutNetworkImages(Iterable<Business> businesses) =>
      businesses
          .map(
            (business) => Business(
              id: business.id.isNotEmpty
                  ? business.id
                  : business.name.toLowerCase().replaceAll(
                      RegExp(r'[^a-z0-9]+'),
                      '-',
                    ),
              name: business.name,
              category: business.category,
              rating: business.rating,
              offer: business.offer,
              imageUrl: '',
              tint: business.tint,
              icon: business.icon,
              address: business.address,
              about: business.about,
              galleryImageUrls: const [],
              openingHours: business.openingHours,
              memberBenefits: business.memberBenefits,
              monthlyPrice: business.monthlyPrice,
              yearlyPrice: business.yearlyPrice,
              startingPlanPricePaise: business.startingPlanPricePaise,
              planBenefits: business.planBenefits,
              hasNestedPlans: business.hasNestedPlans,
              published: business.published,
              trending: business.trending,
              mostUsed: business.mostUsed,
            ),
          )
          .toList(growable: false);
}
