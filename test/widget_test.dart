import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:file_selector/file_selector.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sub_berry_app/data/mock_data.dart';
import 'package:sub_berry_app/design/subberry_theme.dart';
import 'package:sub_berry_app/main.dart';
import 'package:sub_berry_app/models/business_application.dart';
import 'package:sub_berry_app/models/business_access.dart';
import 'package:sub_berry_app/models/business_kyc.dart';
import 'package:sub_berry_app/models/business_management.dart';
import 'package:sub_berry_app/screens/account_screens.dart';
import 'package:sub_berry_app/screens/business_dashboard_screen.dart';
import 'package:sub_berry_app/screens/business_kyc_screen.dart';
import 'package:sub_berry_app/screens/business_onboarding_screen.dart';
import 'package:sub_berry_app/screens/business_profile_screen.dart';
import 'package:sub_berry_app/screens/business_subscriptions_screen.dart';
import 'package:sub_berry_app/screens/home_screen.dart';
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

List<MethodCall> recordAppExits(WidgetTester tester) {
  final calls = <MethodCall>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemNavigator.pop') calls.add(call);
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return calls;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CustomerCartService.instance.activateCustomer(null);
  });

  testWidgets('system Back unwinds customer pages and exits from Home', (
    tester,
  ) async {
    final exits = recordAppExits(tester);
    await openWelcome(tester);
    await tester.tap(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Subberry'), findsOneWidget);
    expect(exits, isEmpty);

    await tester.tap(find.text('Explore as a guest'));
    await tester.pumpAndSettle();
    expect(find.text('SUBBERRY'), findsOneWidget);
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    expect(find.text('SUBBERRY'), findsNothing);
    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Edit profile'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
    await tester.ensureVisible(find.text('My subscriptions'));
    await tester.tap(find.text('My subscriptions'));
    await tester.pumpAndSettle();
    expect(find.text('Memberships'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('My subscriptions'), findsOneWidget);
    expect(find.text('SUBBERRY'), findsNothing);
    expect(exits, isEmpty);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('SUBBERRY'), findsOneWidget);
    expect(exits, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exits, hasLength(1));
  });

  testWidgets('Business Profile returns to Overview and uses its own title', (
    tester,
  ) async {
    final exits = recordAppExits(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: BusinessDashboardScreen(
          access: BusinessAccess.fromClaims({
            'businessId': 'business-1',
            'businessRole': 'owner',
          }),
          onSwitchToCustomer: () {},
          onSignOut: () async {},
          repository: _BusinessDashboardRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('SUBBERRY'), findsOneWidget);

    final identity = find.text('Fixture Business');
    await tester.ensureVisible(identity);
    await tester.tap(identity);
    await tester.pumpAndSettle();
    expect(find.text('Business profile'), findsOneWidget);
    expect(find.text('SUBBERRY'), findsNothing);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('SUBBERRY'), findsOneWidget);
    expect(find.text('Business profile'), findsNothing);
    expect(exits, isEmpty);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(exits, hasLength(1));
  });

  testWidgets('business profile icon opens account details and sign out', (
    tester,
  ) async {
    var signedOut = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: BusinessDashboardScreen(
          access: BusinessAccess.fromClaims({
            'businessId': 'business-1',
            'businessRole': 'owner',
          }),
          userName: 'Alex Owner',
          userEmail: 'alex@example.com',
          userPhoneNumber: '+91 9876543210',
          onSwitchToCustomer: () {},
          onSignOut: () async {
            signedOut = true;
          },
          repository: _BusinessDashboardRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Basic details'), findsOneWidget);
    expect(find.text('Alex Owner'), findsNWidgets(2));
    expect(find.text('alex@example.com'), findsOneWidget);
    expect(find.text('+91 9876543210'), findsOneWidget);
    expect(find.text('business-1'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Sign out'),
      ),
    );
    await tester.pumpAndSettle();
    expect(signedOut, isTrue);
  });

  testWidgets(
    'Edit Details uses saved PAN and waits for approval on the same ID',
    (tester) async {
      final refresh = Completer<BusinessWorkspaceResolution>();
      final auth = _FakeBusinessWorkspaceAuthGateway(
        approved: true,
        businessAccess: BusinessAccess.fromClaims({
          'businessId': 'REG-12345',
          'businessRole': 'owner',
        }),
        authEvents: Stream.value(true),
        workspaceRefresh: refresh.future,
      );
      await openWelcome(
        tester,
        authService: auth,
        customerRepository: _BusinessDashboardRepository(),
      );
      final business = find.text('Fixture Business');
      await tester.ensureVisible(business);
      await tester.tap(business);
      await tester.pumpAndSettle();

      final edit = find.widgetWithText(OutlinedButton, 'Edit Details');
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();

      expect(find.widgetWithText(AppBar, 'Business Profile'), findsOneWidget);
      expect(find.text('Fixture Business'), findsOneWidget);
      expect(find.text('Cached Business'), findsNothing);
      expect(find.text('Fixture Owner'), findsOneWidget);
      expect(find.text('ABCDE1234F'), findsOneWidget);
      expect(auth._workspaceChecks, 1);

      final continueButton = find.text('Continue to KYC');
      await tester.ensureVisible(continueButton);
      await tester.tap(continueButton);
      await tester.pumpAndSettle();

      final kycFinder = find.byType(BusinessKycScreen);
      final kyc = tester.widget<BusinessKycScreen>(kycFinder);
      expect(find.text('KYC Verification'), findsOneWidget);
      expect(kyc.registration?['businessRegistrationId'], 'REG-12345');
      expect(kyc.registration?['pan'], 'ABCDE1234F');
      expect(kyc.initialDetails['line1'], 'Market Street');
      expect(kyc.initialDetails['city'], 'Hyderabad');
      expect(kyc.initialDetails['bankName'], 'Fixture Bank');
      expect(kyc.initialDetails['accountNumber'], '00123456789');
      expect(kyc.initialDetails['merchantId'], 'merchant-123');
      expect(auth.submittedCategory, isNull);
      final navigator = Navigator.of(tester.element(kycFinder));
      final result = await kyc.onSubmit(
        {
          for (final kind in BusinessKycKind.values)
            if (kind != BusinessKycKind.gst)
              kind: BusinessKycDocument(
                name: 'proof.pdf',
                bytes: Uint8List.fromList('%PDF-example'.codeUnits),
              ),
        },
        const {'bankName': 'Fixture Bank'},
      );
      navigator.pop(result);
      await tester.pumpAndSettle();

      expect(auth.submittedProfileUpdate, isTrue);
      expect(find.text('Pending verification'), findsOneWidget);
      expect(find.byKey(const ValueKey('business')), findsNothing);

      refresh.complete(
        const BusinessWorkspaceResolution(
          status: BusinessWorkspaceStatus.approved,
          businessId: 'REG-12345',
        ),
      );
      await tester.tap(find.text('Check verification status'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('business')), findsOneWidget);
    },
  );

  testWidgets('an edit with no saved PAN can open KYC', (tester) async {
    const resolution = BusinessWorkspaceResolution(
      status: BusinessWorkspaceStatus.approved,
      businessId: 'REG-12345',
      business: {
        'name': 'Fixture Business',
        'category': 'Pet Care',
        'ownerName': 'Fixture Owner',
        'contactEmail': 'owner@example.com',
        'phone': '+91 9876543210',
        'registeredAddress': 'Registered address, Hyderabad',
        'gstin': '36ABCDE1234F1Z5',
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BusinessOnboardingScreen(
          resolution: resolution,
          editingProfile: true,
          onSubmit: (_, _, _) async => throw StateError('Unexpected submit'),
          onRefresh: () async => resolution,
          onApproved: () async {},
          onSignOut: () {},
        ),
      ),
    );
    final continueButton = find.text('Continue to KYC');
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    final kyc = tester.widget<BusinessKycScreen>(
      find.byType(BusinessKycScreen),
    );
    expect(find.text('KYC Verification'), findsOneWidget);
    expect(kyc.registration?['pan'], isEmpty);
    expect(kyc.gstRequired, isTrue);
  });

  testWidgets('business profile is read-only with Edit Details at the bottom', (
    tester,
  ) async {
    final repository = _BusinessProfileRepository();
    addTearDown(repository.changes.close);
    var editOpened = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: BusinessProfileScreen(
            businessId: 'business-1',
            repository: repository,
            onEditDetails: (_) => editOpened = true,
          ),
        ),
      ),
    );

    await tester.pump(const Duration(minutes: 5));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Business profile unavailable'), findsNothing);

    repository.changes.add(
      const FirestoreDocument(
        id: 'business-1',
        data: {'name': 'Fixture Business', 'category': 'Pet Care'},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Fixture Business'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('Save business profile'), findsNothing);

    final edit = find.widgetWithText(OutlinedButton, 'Edit Details');
    expect(
      tester.getTopLeft(edit).dy,
      greaterThan(tester.getTopLeft(find.text('Operating branch')).dy),
    );
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    expect(editOpened, isTrue);

    await tester.pump(const Duration(minutes: 5));
    expect(find.text('Business profile unavailable'), findsNothing);
    expect(find.text('Fixture Business'), findsOneWidget);

    repository.changes.add(
      const FirestoreDocument(
        id: 'business-1',
        data: {'name': 'Updated Business', 'category': 'Pet Care'},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Updated Business'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('memberships can be created and edited from their Plans cards', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _MembershipPlansRepository();
    addTearDown(repository.changes.close);

    Widget plans(Key key) => MaterialApp(
      theme: buildSubberryTheme(),
      home: Scaffold(
        body: BusinessSubscriptionsScreen(
          key: key,
          onSwitchToCustomer: () {},
          businessId: 'business-1',
          canManage: true,
          plansOnly: true,
          repository: repository,
        ),
      ),
    );

    await tester.pumpWidget(plans(const ValueKey(1)));
    await tester.pumpAndSettle();
    expect(find.text('No memberships yet'), findsOneWidget);
    expect(find.byTooltip('Manage plans'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Create membership'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Create Membership'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Membership details'), findsOneWidget);
    expect(find.text('Level-up requirements'), findsOneWidget);
    final purchaseHeading = find.text('Minimum purchases');
    final billHeading = find.text('Minimum bill amount (₹)');
    expect(
      tester.getTopLeft(billHeading).dy,
      greaterThan(tester.getTopLeft(purchaseHeading).dy),
    );
    tester.view.physicalSize = const Size(1024, 1100);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(billHeading).dx,
      greaterThan(tester.getTopLeft(purchaseHeading).dx),
    );
    tester.view.physicalSize = const Size(393, 852);
    await tester.pumpAndSettle();
    final validity = find.byKey(const ValueKey('Validity duration'));
    final minimum = find.byKey(
      const ValueKey('Minimum Purchases for Level-up'),
    );
    expect(tester.widget<TextFormField>(validity).controller?.text, '1');
    final minimumInput = find.descendant(
      of: minimum,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(minimumInput).controller.text, isEmpty);
    expect(tester.widget<EditableText>(minimumInput).readOnly, isFalse);
    expect(find.text('Branch'), findsNothing);

    final preview = find.widgetWithText(OutlinedButton, 'Preview');
    final previewPosition = tester.getCenter(preview);
    await tester.ensureVisible(billHeading);
    await tester.pumpAndSettle();
    expect(tester.getCenter(preview), previewPosition);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('Enter a membership name.').hitTestable(), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Reset to Previous Level'), findsOneWidget);

    for (final (label, value) in [
      ('Membership Name', 'Weekend rewards'),
      ('Base Price (₹)', '299.50'),
      ('Minimum Purchases for Level-up', '3'),
      ('Level-up duration', '90'),
      ('Minimum Bill Amount (₹)', '500'),
      ('Description (optional)', 'Weekend visits'),
    ]) {
      await tester.enterText(find.byKey(ValueKey(label)), value);
    }
    expect(find.text('Discount Percentage'), findsNothing);
    expect(find.text('Membership Expiry Rule'), findsNothing);
    for (final (label, option) in [
      ('Validity unit', 'Years'),
      ('Level-up period unit', 'Days'),
    ]) {
      final field = find.byKey(ValueKey(label));
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      if (label == 'Validity unit') {
        expect(find.text('Days'), findsNothing);
      }
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }
    final availability = find.text('Membership Availability');
    await tester.ensureVisible(availability);
    await tester.tap(availability);
    await tester.pumpAndSettle();
    await tester.tap(availability);
    await tester.pumpAndSettle();

    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('Base price ₹299.50'), findsOneWidget);
    expect(find.text('Minimum bill ₹500'), findsOneWidget);
    expect(
      find.text('Level-up failure: Reset to Previous Level'),
      findsOneWidget,
    );
    expect(find.text('3 minimum purchases to level up'), findsOneWidget);
    expect(find.text('Hyderabad'), findsNothing);
    await tester.tap(find.text('Close preview'));
    await tester.pumpAndSettle();

    final create = find.widgetWithText(FilledButton, 'Create Membership');
    await tester.ensureVisible(create);
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(repository.attempts, hasLength(1));
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Saving…'))
          .onPressed,
      isNull,
    );

    repository.firstAttempt.completeError(Exception('Connection lost'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not save this membership. Please try again.'),
      findsOneWidget,
    );
    await tester.ensureVisible(create);
    await tester.tap(create);
    await tester.pumpAndSettle();

    expect(repository.attempts, hasLength(2));
    expect(repository.attempts.toSet(), hasLength(1));
    expect(repository.records.single.data, {
      'planType': purchaseMembershipPlanType,
      'name': 'Weekend rewards',
      'basePricePaise': 29950,
      'validity': {'value': 1, 'unit': 'years'},
      'minimumPurchases': 3,
      'levelUpPeriod': {'value': 90, 'unit': 'days'},
      'minimumBillPaise': 50000,
      'failureRule': 'returnToPreviousLevel',
      'description': 'Weekend visits',
      'branches': ['Hyderabad'],
      'enabled': true,
    });
    final customerBusiness = Business.fromFirestore(
      id: 'business-1',
      data: const {},
      plans: [repository.records.single.data],
    );
    expect(customerBusiness.membershipPlans, isEmpty);
    expect(customerBusiness.hasNestedPlans, isFalse);
    expect(create, findsNothing);
    expect(find.text('Weekend rewards'), findsOneWidget);
    expect(find.text('Base price ₹299.50'), findsOneWidget);
    expect(find.text('Validity 1 year'), findsOneWidget);
    expect(find.text('3 minimum purchases to level up'), findsOneWidget);
    expect(find.text('Up to 90 days to level up'), findsOneWidget);
    expect(find.text('Minimum bill ₹500'), findsOneWidget);
    expect(find.text('Available'), findsOneWidget);
    expect(find.text('Membership created.'), findsOneWidget);

    await tester.pumpWidget(plans(const ValueKey(2)));
    await tester.pumpAndSettle();
    expect(find.text('Weekend rewards'), findsOneWidget);
    final edit = find.descendant(
      of: find.widgetWithText(Card, 'Weekend rewards'),
      matching: find.widgetWithText(TextButton, 'Edit'),
    );
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Edit Membership'), findsOneWidget);
    expect(tester.widget<EditableText>(minimumInput).controller.text, '3');
    await tester.enterText(minimum, '5');
    await tester.enterText(
      find.byKey(const ValueKey('Description (optional)')),
      'Updated weekend visits',
    );
    final save = find.widgetWithText(FilledButton, 'Save Membership');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Updated weekend visits'), findsOneWidget);
    expect(repository.records.single.data['minimumPurchases'], 5);
    expect(repository.records.single.id, repository.attempts.first);
    expect(repository.attempts, hasLength(3));
    expect(repository.attempts.toSet(), hasLength(1));

    final checkLevelUp = find.text('Check level-up');
    await tester.ensureVisible(checkLevelUp);
    await tester.tap(checkLevelUp);
    await tester.pumpAndSettle();
    expect(find.text('Level-up eligibility'), findsOneWidget);
    expect(find.text('Fixture Customer'), findsOneWidget);
    expect(find.text('Not eligible'), findsOneWidget);
    expect(
      find.text('4 of 5 qualifying purchases within the time limit'),
      findsOneWidget,
    );
  });

  testWidgets('membership cards expand and collapse in Plans tracking', (
    tester,
  ) async {
    const tiers = [
      ('Basic', 1, 4, 5),
      ('Silver', 5, 9, 10),
      ('Gold', 10, 19, 15),
      ('Platinum', 20, 29, 20),
      ('Diamond', 30, null, 25),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BusinessSubscriptionsScreen(
            onSwitchToCustomer: () {},
            businessId: null,
            canManage: false,
            plansOnly: true,
            membershipLevelsStream: Stream.value({
              'levels': [
                for (final (name, min, max, discount) in tiers)
                  {
                    'name': name,
                    'minimumPurchases': min,
                    'maximumPurchases': max,
                    'discountPercent': discount,
                  },
              ],
            }),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ExpansionTile), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Plans tracking'));
    await tester.pumpAndSettle();

    for (final (name, _, _, _) in tiers) {
      final tile = find.widgetWithText(ExpansionTile, '$name Membership');
      await tester.ensureVisible(tile);
      final expand = find.descendant(
        of: tile,
        matching: find.byIcon(Icons.keyboard_arrow_down),
      );
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(find.text('Membership Details'), findsNothing);
      expect(find.text('View Customers'), findsOneWidget);
      expect(find.text('Discount'), findsOneWidget);
      expect(find.text('Purchase range'), findsOneWidget);
      expect(find.text('Total members'), findsOneWidget);
      for (final section in [
        'Automatic Upgrade Rules',
        'Customer Purchase Tracking',
      ]) {
        expect(find.text(section), findsOneWidget);
      }
      for (final section in [
        'Membership Upgrade History',
        'Membership Expiry & Renewal',
        'Discount Settings',
      ]) {
        expect(find.text(section), findsNothing);
      }
      final collapse = find.descendant(
        of: tile,
        matching: find.byIcon(Icons.keyboard_arrow_up),
      );
      await tester.ensureVisible(collapse);
      await tester.tap(collapse);
      await tester.pumpAndSettle();
      expect(find.text('View Customers'), findsNothing);
    }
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

  test('Firebase distinguishes unknown accounts from invalid credentials', () {
    expect(
      FirebaseAuthService.messageForFirebaseException(
        FirebaseAuthException(code: 'user-not-found'),
        provider: 'email',
      ),
      'Account not found. Please create an account first',
    );
    expect(
      FirebaseAuthService.messageForFirebaseException(
        FirebaseAuthException(code: 'wrong-password'),
        provider: 'email',
      ),
      'Invalid email or password. Please try again.',
    );
    expect(
      FirebaseAuthService.messageForFirebaseException(
        FirebaseAuthException(code: 'invalid-credential'),
        provider: 'email',
      ),
      'Check your email and password. If you forgot your password, reset '
      'it. If you’re new, create an account.',
    );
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

    expect(find.text('SUBBERRY'), findsNothing);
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
    expect(find.text('Register Business'), findsOneWidget);
    expect(find.text('Business Login'), findsOneWidget);
    expect(find.text('Business sign in'), findsOneWidget);
    expect(find.text('Explore as a guest'), findsNothing);
    expect(find.byType(TextFormField), findsNWidgets(2));
    await tester.tap(find.text('Register Business'));
    await tester.pumpAndSettle();
    expect(find.text('Create your business account'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(5));
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Continue with Apple'), findsNothing);
    expect(find.text('OR CONTINUE WITH'), findsNothing);
    await tester.tap(find.text('Business Login'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Continue with Apple'), findsNothing);
    expect(find.text('OR CONTINUE WITH'), findsNothing);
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
    expect(find.text('Find businesses'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Dining'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Dining').first);
    await tester.pumpAndSettle();
    expect(find.text('Sorella Trattoria'), findsOneWidget);
    expect(find.text('Oro Coffee House'), findsNothing);

    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    expect(find.text('New around you').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(find.text('Search results'), findsOneWidget);
    expect(find.text('Sorella Trattoria'), findsOneWidget);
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
    expect(find.text('My Berry bag'), findsOneWidget);
    await tester.tap(find.text('discover More Perks'));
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

      const cartMessage = 'Basic Subscription is already in your cart.';
      ScaffoldMessenger.of(tester.element(find.byType(HomeScreen)))
          .showSnackBar(
            SnackBar(
              content: const Text(cartMessage),
              persist: false,
              behavior: SnackBarBehavior.floating,
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 76),
              action: SnackBarAction(label: 'View Cart', onPressed: () {}),
            ),
          );
      await tester.pump();
      expect(find.text(cartMessage), findsOneWidget);
      expect(find.text('View Cart'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(HomeScreen)))
          .showSnackBar(const SnackBar(content: Text('Queued Cart notice')));
      await tester.pump();
      expect(find.text('Queued Cart notice'), findsNothing);

      await tester.tap(find.text('Profile').last);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -700));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sign out'));
      await tester.drag(find.byType(ListView).last, const Offset(0, -360));
      await tester.pumpAndSettle();
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Sign out'))
          .onPressed!();
      await tester.pumpAndSettle();
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign out'))
          .onPressed!();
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
    await Scrollable.ensureVisible(
      tester.element(find.text('Your neighbourhood')),
      alignment: .5,
    );
    await tester.pumpAndSettle();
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

  testWidgets('successful registration returns to sign in before login', (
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

    expect(find.text('Welcome back\nto the good stuff.'), findsOneWidget);
    expect(
      find.text('Account created. Sign in with your email and password.'),
      findsOneWidget,
    );
    final signInFields = find.byType(TextFormField);
    expect(signInFields, findsNWidgets(2));
    expect(
      tester.widget<TextFormField>(signInFields.first).controller?.text,
      'morgan@example.com',
    );
    await tester.enterText(signInFields.at(1), 'subberry-pass');
    await tester.ensureVisible(find.text('Sign in').last);
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();

    expect(find.text('Hi, Morgan Lee!'), findsOneWidget);
  });

  testWidgets('business cards stay on the customer tab when tapped', (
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
    expect(find.text('Find businesses'), findsOneWidget);
    expect(find.text('ABOUT'), findsNothing);
    expect(CustomerCartService.instance.items, isEmpty);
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
    expect(find.text('Analytics'), findsNothing);
    expect(find.byTooltip('Switch to Customer Mode'), findsNothing);

    await tester.tap(find.text('Plans'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Total Members'), findsOneWidget);
    expect(find.text('Membership Progression'), findsNothing);
    expect(find.text('Membership Levels'), findsNothing);
    expect(find.text('Plans tracking'), findsOneWidget);
    expect(find.text('Your plans'), findsNothing);
    expect(find.text('Diamond Membership'), findsNothing);
    expect(find.text('30+ purchases'), findsNothing);

    expect(find.widgetWithText(FilledButton, 'Customers'), findsNothing);
    await tester.tap(find.text('Customers'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('business-customers')), findsOneWidget);

    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();
    final navigation = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      navigation.destinations.cast<NavigationDestination>().map(
        (item) => item.label,
      ),
      ['Overview', 'Customers', 'Plans'],
    );
    expect(find.text('Business tools'), findsNothing);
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

  testWidgets(
    'approved business owner opens dashboard on sign-in and restore',
    (tester) async {
      final claims = BusinessAccess.fromClaims({
        'businessId': 'REG-12345',
        'businessRole': 'owner',
      });
      await openWelcome(
        tester,
        authService: _FakeBusinessWorkspaceAuthGateway(
          approved: true,
          businessAccess: claims,
        ),
      );
      await tester.tap(find.text('Continue as Business'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('business')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await openWelcome(
        tester,
        authService: _FakeBusinessWorkspaceAuthGateway(
          approved: true,
          businessAccess: claims,
          authEvents: Stream.value(true),
        ),
      );
      expect(find.byKey(const ValueKey('business')), findsOneWidget);
    },
  );

  testWidgets('business registration option opens business onboarding', (
    tester,
  ) async {
    final authService = _FakeBusinessWorkspaceAuthGateway();
    await openWelcome(tester, authService: authService);
    await tester.tap(find.text('Continue as Business'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Register Business'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(5));
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Business name'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Mobile number'), findsOneWidget);
    expect(find.text('Confirm password'), findsNothing);
    await tester.enterText(fields.at(0), 'Ari Business Owner');
    await tester.enterText(fields.at(1), 'Ari Studio');
    await tester.enterText(fields.at(2), 'ari@business.example');
    await tester.enterText(fields.at(3), '123');
    await tester.enterText(fields.at(4), 'subberry-pass');
    await tester.ensureVisible(find.text('Register'));
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid Indian mobile number'), findsOneWidget);
    await tester.enterText(fields.at(3), '98765 43210');
    await tester.ensureVisible(find.text('Register'));
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();

    expect(find.text('Register your business'), findsOneWidget);
    expect(find.text('Business name'), findsOneWidget);
    expect(find.text('Ari Studio'), findsOneWidget);
    expect(find.text('+919876543210'), findsOneWidget);
  });

  testWidgets('business registration stays pending until verified', (
    tester,
  ) async {
    final authService = _FakeBusinessWorkspaceAuthGateway(
      omitBusinessIdUntilRefresh: true,
    );
    await openWelcome(tester, authService: authService);
    await tester.tap(find.text('Continue as Business'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('Business registration incomplete'), findsOneWidget);
    expect(find.text('Register your business'), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(find.text('Continue registration'));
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
    expect(find.text('Business description'), findsNothing);
    expect(find.text('Business ID'), findsNothing);
    expect(find.text('PAN'), findsOneWidget);
    expect(find.text('REG-12345'), findsNothing);
    await tester.enterText(find.byType(TextFormField).at(1), 'abcde1234f');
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
    await tester.ensureVisible(find.text('Continue to KYC'));
    await tester.pumpAndSettle();
    expect(find.text('GSTIN'), findsOneWidget);
    expect(find.text('Hyderabad operating address'), findsNothing);
    await tester.tap(find.text('Continue to KYC'));
    await tester.pumpAndSettle();

    expect(find.text('KYC Verification'), findsOneWidget);
    expect(authService.submittedCategory, isNull);
    final kycFinder = find.byType(BusinessKycScreen);
    final kyc = tester.widget<BusinessKycScreen>(kycFinder);
    expect(kyc.initialDetails['email'], 'hello@petcare.example');
    expect(find.text('Business ID'), findsNothing);
    expect(find.text('REG-12345'), findsNothing);
    final navigator = Navigator.of(tester.element(kycFinder));
    final resolution = await kyc.onSubmit(
      {
        for (final kind in BusinessKycKind.values)
          if (kind != BusinessKycKind.gst)
            kind: BusinessKycDocument(
              name: 'proof.pdf',
              bytes: Uint8List.fromList('%PDF-example'.codeUnits),
            ),
      },
      const {'bankName': 'Fixture Bank'},
    );
    navigator.pop(resolution);
    await tester.pumpAndSettle();
    expect(authService.submittedCategory, 'Pet Care');
    expect(find.text('Pending verification'), findsOneWidget);
    expect(find.byKey(const ValueKey('business')), findsNothing);
  });

  testWidgets('KYC validates files and reviews details before submission', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 1050);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var filename = 'proof.pdf';
    var contents = 'invalid';
    Map<BusinessKycKind, BusinessKycDocument>? submitted;
    final registration = {
      'businessRegistrationId': 'BUS-123',
      'businessName': 'Fixture Business',
      'category': 'Pet Care',
      'businessEmail': 'owner@example.test',
      'businessPhone': '+919876543210',
      'registeredAddress': 'Market Street, Hyderabad',
      'operatingAddress': 'Hyderabad, Telangana, India',
      'ownerName': 'Fixture Owner',
      'gstin': '36ABCDE1234F1Z5',
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<BusinessWorkspaceResolution>(
                builder: (_) => BusinessKycScreen(
                  gstRequired: true,
                  registration: registration,
                  initialDetails: const {
                    'username': 'Fixture Owner',
                    'email': 'owner@example.test',
                    'mobile': '+919876543210',
                    'line1': 'Market Street',
                    'city': 'Hyderabad',
                    'state': 'Telangana',
                    'pincode': '500001',
                    'bankName': 'Fixture Bank',
                    'accountNumber': '00123456789',
                    'ifsc': 'ABCD0123456',
                    'merchantId': 'merchant-123',
                  },
                  pickFile: () async => XFile.fromData(
                    Uint8List.fromList(contents.codeUnits),
                    path: filename,
                    name: filename,
                  ),
                  onSubmit: (documents, details) async {
                    expect(details['accountNumber'], '00123456789');
                    expect(details['upiId'], isEmpty);
                    submitted = documents;
                    return const BusinessWorkspaceResolution(
                      status: BusinessWorkspaceStatus.pending,
                    );
                  },
                ),
              ),
            ),
            child: const Text('Open KYC'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open KYC'));
    await tester.pumpAndSettle();

    final chooseFiles = find.text('Choose file');
    await tester.tap(chooseFiles.first);
    await tester.pumpAndSettle();
    expect(find.text('Choose a valid PDF, JPG or PNG file.'), findsOneWidget);

    contents = '%PDF-example';
    for (final label in [
      'PAN',
      'Business registration proof',
      'Owner identity proof',
    ]) {
      filename = '$label.pdf';
      final card = find.ancestor(
        of: find.text(label),
        matching: find.byType(Card),
      );
      final choose = find.descendant(of: card, matching: chooseFiles);
      await tester.ensureVisible(choose);
      await tester.tap(choose);
      await tester.pumpAndSettle();
    }
    final review = find.text('Review your details');
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(submitted, isNull);
    expect(find.text('Choose a document to continue.'), findsOneWidget);

    filename = 'gst.pdf';
    expect(chooseFiles, findsOneWidget);
    await tester.ensureVisible(chooseFiles.first);
    await tester.tap(chooseFiles.first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.text('Review Your Details'), findsOneWidget);
    expect(submitted, isNull);

    final ownerSection = find.ancestor(
      of: find.text('Owner Information'),
      matching: find.byType(Card),
    );
    await tester.tap(
      find.descendant(of: ownerSection, matching: find.text('Edit')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Updated Owner');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Updated Owner'), findsOneWidget);
    expect(registration['ownerName'], 'Updated Owner');
    expect(registration['businessRegistrationId'], 'BUS-123');

    final submit = find.text('Submit for verification');
    await tester.scrollUntilVisible(submit.hitTestable(), 250);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Submit for verification'),
          )
          .onPressed,
      isNull,
    );

    final businessSection = find.ancestor(
      of: find.text('Business Information'),
      matching: find.byType(Card),
    );
    final editBusiness = find.descendant(
      of: businessSection,
      matching: find.text('Edit'),
    );
    await tester.scrollUntilVisible(editBusiness.hitTestable(), -250);
    await tester.pumpAndSettle();
    await tester.tap(editBusiness);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'PAN'),
      'abcde1234f',
    );
    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(registration['pan'], 'ABCDE1234F');

    await tester.scrollUntilVisible(submit.hitTestable(), 250);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(submitted?.keys, unorderedEquals(BusinessKycKind.values));
    expect(find.text('Open KYC'), findsOneWidget);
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

  testWidgets('restored admin session can approve a pending profile update', (
    tester,
  ) async {
    final authService = _FakeBusinessReviewAuthGateway(
      authEvents: Stream.value(true),
      registrationRevision: 'profile-update-revision',
    );
    await openWelcome(tester, authService: authService);

    expect(find.text('Business verification'), findsOneWidget);
    expect(find.text('Application type: Profile update'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve and restore access'));
    await tester.pumpAndSettle();

    expect(authService.reviewedBusinessId, 'cream-stone');
    expect(authService.reviewDecision, 'approved');
    expect(authService.reviewedRevision, 'profile-update-revision');
    expect(
      find.text('Profile update approved. Access restored for Cream Stone.'),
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
  _FakeBusinessWorkspaceAuthGateway({
    this.omitBusinessIdUntilRefresh = false,
    this.approved = false,
    this.workspaceRefresh,
    super.businessAccess,
    super.authEvents,
  });

  final bool omitBusinessIdUntilRefresh;
  final bool approved;
  final Future<BusinessWorkspaceResolution>? workspaceRefresh;
  int _workspaceChecks = 0;
  String? submittedCategory;
  bool? submittedProfileUpdate;

  @override
  Future<BusinessWorkspaceResolution> resolveBusinessWorkspace() async {
    _workspaceChecks++;
    if (_workspaceChecks > 1 && workspaceRefresh != null) {
      return workspaceRefresh!;
    }
    return BusinessWorkspaceResolution(
      status: approved
          ? BusinessWorkspaceStatus.approved
          : BusinessWorkspaceStatus.registrationRequired,
      businessId: _workspaceChecks == 1 && omitBusinessIdUntilRefresh
          ? null
          : 'REG-12345',
      registrationPan: approved ? 'ABCDE1234F' : null,
      business: approved
          ? const {
              'name': 'Cached Business',
              'ownerName': 'Fixture Owner',
              'contactEmail': 'owner@example.com',
              'phone': '+91 9876543210',
              'registeredAddress': 'Registered address, Hyderabad',
            }
          : const {},
      kycDetails: approved
          ? const {
              'username': 'Subberry',
              'line1': 'Market Street',
              'line2': 'Near Metro',
              'city': 'Hyderabad',
              'state': 'Telangana',
              'pincode': '500001',
              'bankName': 'Fixture Bank',
              'accountNumber': '00123456789',
              'ifsc': 'ABCD0123456',
              'merchantId': 'merchant-123',
              'upiId': 'fixture@upi',
            }
          : const {},
    );
  }

  @override
  Future<BusinessWorkspaceResolution> submitBusinessRegistration({
    required String businessName,
    required String category,
    required String businessRegistrationId,
    required String pan,
    required String businessEmail,
    required String businessPhone,
    required String ownerName,
    required String registeredAddress,
    required String operatingAddress,
    required Map<BusinessKycKind, BusinessKycDocument> documents,
    required Map<String, String> kycDetails,
    String? gstin,
    bool profileUpdate = false,
  }) async {
    expect(businessRegistrationId, 'REG-12345');
    expect(operatingAddress, subberryDefaultLocation);
    expect(pan, 'ABCDE1234F');
    expect(kycDetails['bankName'], 'Fixture Bank');
    submittedCategory = category;
    submittedProfileUpdate = profileUpdate;
    return BusinessWorkspaceResolution(
      status: BusinessWorkspaceStatus.pending,
      businessId: businessRegistrationId,
      business: {'name': businessName},
    );
  }
}

class _FakeBusinessReviewAuthGateway extends _FakeAuthGateway
    implements BusinessReviewGateway {
  _FakeBusinessReviewAuthGateway({super.authEvents, this.registrationRevision});

  final String? registrationRevision;
  String? reviewedBusinessId;
  String? reviewDecision;
  String? reviewedRevision;

  @override
  Future<bool> canReviewBusinessApplications() async => true;

  @override
  Future<List<BusinessApplication>> loadPendingBusinessApplications() async => [
    BusinessApplication(
      businessId: 'cream-stone',
      name: 'Cream Stone',
      category: 'Food & Dining',
      contactEmail: 'owner@example.com',
      registrationRevision: registrationRevision,
    ),
  ];

  @override
  Future<void> reviewBusinessApplication({
    required String businessId,
    required String decision,
    String? reason,
    String? registrationRevision,
  }) async {
    reviewedBusinessId = businessId;
    reviewDecision = decision;
    reviewedRevision = registrationRevision;
  }
}

class _BusinessDashboardRepository extends FirestoreRepository {
  @override
  Stream<FirestoreDocument?> watchBusinessRecord(String businessId) =>
      Stream.value(
        FirestoreDocument(
          id: businessId,
          data: const {'name': 'Fixture Business', 'category': 'Pet Care'},
        ),
      );

  @override
  Stream<List<FirestoreDocument>> watchBusinessSubscriptions(
    String businessId,
  ) => Stream.value(const []);

  @override
  Stream<List<FirestoreDocument>> watchBusinessTransactions(
    String businessId,
  ) => Stream.value(const []);

  @override
  Stream<List<FirestoreDocument>> watchBusinessCustomers(String businessId) =>
      Stream.value(const []);
}

class _BusinessProfileRepository extends FirestoreRepository {
  final changes = StreamController<FirestoreDocument?>();

  @override
  Stream<FirestoreDocument?> watchBusinessRecord(String businessId) {
    expect(businessId, 'business-1');
    return changes.stream;
  }
}

class _MembershipPlansRepository extends FirestoreRepository {
  final changes = StreamController<List<FirestoreDocument>>.broadcast();
  final attempts = <String>[];
  final records = <FirestoreDocument>[];
  final firstAttempt = Completer<void>();

  @override
  Stream<List<FirestoreDocument>> watchBusinessSubscriptions(
    String businessId,
  ) => Stream.value(const []);

  @override
  Stream<List<FirestoreDocument>> watchBusinessTransactions(String businessId) {
    expect(businessId, 'business-1');
    return Stream.value([
      for (var day = 1; day <= 4; day++)
        FirestoreDocument(
          id: 'purchase-$day',
          data: {
            'businessId': businessId,
            'customerId': 'customer-1',
            'customerName': 'Fixture Customer',
            'status': 'captured',
            'paymentVerificationStatus': 'verified',
            'amountPaise': 50000,
            'createdAt': DateTime.utc(2025, 1, day),
          },
        ),
    ]);
  }

  @override
  Stream<List<FirestoreDocument>> watchBusinessPlans(
    String businessId, {
    bool includePurchaseMemberships = false,
  }) async* {
    expect(businessId, 'business-1');
    expect(includePurchaseMemberships, isTrue);
    yield List.of(records);
    yield* changes.stream;
  }

  @override
  Future<void> saveBusinessPlan({
    required String businessId,
    required String planId,
    required BusinessMembershipPlan plan,
  }) async {
    expect(businessId, 'business-1');
    attempts.add(planId);
    if (attempts.length == 1) await firstAttempt.future;
    records.removeWhere((record) => record.id == planId);
    records.add(FirestoreDocument(id: planId, data: plan.toFirestore()));
    changes.add(List.of(records));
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
