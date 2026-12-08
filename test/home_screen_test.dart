import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sub_berry_app/data/mock_data.dart';
import 'package:sub_berry_app/design/subberry_theme.dart';
import 'package:sub_berry_app/screens/customer_account_screens.dart';
import 'package:sub_berry_app/screens/home_screen.dart';
import 'package:sub_berry_app/screens/search_screen.dart';
import 'package:sub_berry_app/services/customer_cart_service.dart';
import 'package:sub_berry_app/services/firestore_repository.dart';
import 'package:sub_berry_app/widgets/brand_components.dart';

void main() {
  testWidgets('Home header and navigation fit large text as the viewport resizes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: HomeScreen(
            userName: 'A very long customer display name',
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
          ),
          bottomNavigationBar: SubberryNavigationBar(
            selectedIndex: 0,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Filter businesses').hitTestable(), findsOneWidget);

    for (final size in [const Size(800, 360), const Size(800, 1024)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Filter businesses').hitTestable(), findsOneWidget);
    }
  });

  testWidgets('Home feed tabs swipe both ways on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final newest = find.text('NEW');
    final mostUsed = find.text('MOST USED');
    final tabStrip = find.ancestor(
      of: newest,
      matching: find.byType(SingleChildScrollView),
    );
    await tester.ensureVisible(newest);
    await tester.pumpAndSettle();
    final stripRight = tester.getRect(tabStrip).right;
    expect(tester.getRect(mostUsed).right, greaterThan(stripRight));

    await tester.drag(tabStrip, const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(tester.getRect(mostUsed).right, lessThan(stripRight));
    await tester.tap(mostUsed);
    await tester.pumpAndSettle();
    expect(find.text('Most loved'), findsOneWidget);

    await tester.drag(tabStrip, const Offset(150, 0));
    await tester.pumpAndSettle();
    await tester.tap(newest);
    await tester.pumpAndSettle();
    expect(find.text('New around you'), findsOneWidget);
  });

  testWidgets('home tabs switch their feed and keep Trending Perks exclusive', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? selectedCategory;
    var cartOpened = false;
    var notificationsOpened = false;
    var trendingRefreshes = 0;
    final businesses = [
      Business.fromFirestore(
        id: 'maison-matcha',
        data: {
          'name': 'Maison Matcha',
          'category': 'CAFÉS',
          'rating': 4.8,
          'offer': 'A welcome treat',
          'published': true,
          'trending': true,
        },
      ),
      Business.fromFirestore(
        id: 'oro-coffee',
        data: {
          'name': 'Oro Coffee House',
          'category': 'Dining',
          'rating': 4.7,
          'offer': 'A welcome treat',
          'published': true,
          'mostUsed': true,
        },
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: 'Alex Rivera',
            onSearch: () {},
            onCategorySelected: (category) => selectedCategory = category,
            onCart: () => cartOpened = true,
            onNotifications: () => notificationsOpened = true,
            businessesStream: Stream.value(businesses),
            trendingBusinessesStream: Stream.value([businesses.first]),
            onRetryTrendingBusinesses: () => trendingRefreshes++,
            customerId: 'customer',
            customerUsageLoader: (_) async => {'oro-coffee': _customerUsage(3)},
            basicMembershipStream: Stream<FirestoreDocument?>.value(null),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'initial home render');

    expect(find.text('Hi, Alex Rivera!'), findsOneWidget);
    final wordmark = tester.getRect(find.text('SUBBERRY'));
    expect(
      tester.getRect(find.byTooltip('Profile')).right,
      lessThan(wordmark.left),
    );
    expect(
      tester.getRect(find.text('Hi, Alex Rivera!')).top,
      greaterThanOrEqualTo(wordmark.bottom),
    );
    expect(find.text('NEW'), findsOneWidget);
    expect(find.text('TOP PICKS'), findsOneWidget);
    expect(find.text('TREND'), findsOneWidget);
    expect(find.text('MOST USED'), findsOneWidget);
    for (final label in ['NEW', 'TOP PICKS', 'TREND', 'MOST USED']) {
      expect(
        tester.widget<Text>(find.text(label)).style?.fontSize,
        SubberryNavigationBar.labelFontSize,
      );
    }
    expect(find.text('Explore Categories'), findsOneWidget);
    expect(find.text('Your finances'), findsNothing);
    expect(find.text('Trending Perks'), findsNothing);

    final feedTabs = find.ancestor(
      of: find.text('NEW'),
      matching: find.byType(SingleChildScrollView),
    );
    final newTabLeft = tester.getRect(find.text('NEW')).left;
    final tabRowRight = tester.getRect(feedTabs).right;
    expect(
      tester.getRect(find.text('MOST USED')).right,
      greaterThan(tabRowRight),
    );
    await tester.drag(feedTabs, const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('MOST USED')).right, lessThan(tabRowRight));
    expect(find.text('New around you'), findsOneWidget);
    await tester.drag(feedTabs, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('NEW')).left, closeTo(newTabLeft, 0.1));
    expect(find.text('New around you'), findsOneWidget);

    await _selectHomeTab(tester, 'TREND');
    expect(tester.takeException(), isNull, reason: 'trend tab');
    expect(find.text('Trending Perks'), findsOneWidget);
    expect(find.text('Maison Matcha'), findsOneWidget);
    expect(trendingRefreshes, 1);

    await _selectHomeTab(tester, 'MOST USED');
    expect(tester.takeException(), isNull, reason: 'most-used tab');
    expect(find.text('Trending Perks'), findsNothing);
    expect(find.text('Oro Coffee House'), findsOneWidget);
    await _selectHomeTab(tester, 'NEW');
    await _selectHomeTab(tester, 'TREND');
    expect(trendingRefreshes, 2);
    await _selectHomeTab(tester, 'MOST USED');

    await _scrollHomeToTop(tester);
    await tester.tap(find.byTooltip('Cart, 0 items'));
    await tester.tap(find.byTooltip('Notifications'));
    expect(cartOpened, isTrue);
    expect(notificationsOpened, isTrue);

    await tester.tap(find.byTooltip('Filter businesses'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'filter sheet');
    await tester.tap(find.text('Pet Care').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'filter selection');
    expect(selectedCategory, 'Pet Care');

    await _scrollHomeToFeed(tester);
    final stickyCartIcon = find.byTooltip('Cart, 0 items');
    expect(stickyCartIcon, findsOneWidget);
    expect(tester.getRect(stickyCartIcon).top, greaterThanOrEqualTo(0));
    await tester.ensureVisible(find.text('Oro Coffee House'));
    await tester.tap(find.text('Oro Coffee House'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home discovery uses live businesses when a stream is supplied', (
    tester,
  ) async {
    final business = Business.fromFirestore(
      id: 'web-cafe',
      data: {
        'name': 'Web Cafe',
        'category': 'CAFÉS',
        'rating': 4.7,
        'offer': 'A welcome treat',
        'published': true,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            businessesStream: Stream.value([business]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _scrollHomeToFeed(tester);
    expect(find.text('Web Cafe'), findsOneWidget);
    expect(find.text('Oro Coffee House'), findsNothing);
    expect(find.text('Demo businesses shown for preview.'), findsNothing);

    await _scrollHomeToTop(tester);
    await _selectHomeTab(tester, 'TREND');
    await _scrollHomeToFeed(tester);
    expect(find.text('Maison Matcha'), findsNothing);
    expect(find.text('Demo businesses shown for preview.'), findsNothing);
  });

  testWidgets('home cards show only configured Firestore listing details', (
    tester,
  ) async {
    final business = Business.fromFirestore(
      id: 'real-pet-groomer',
      data: {
        'name': 'Real Pet Groomer',
        'category': 'Pet Grooming',
        'published': true,
        'monthlyPriceInr': 299,
        'memberBenefits': ['Verified 10% grooming benefit'],
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            businessesStream: Stream.value([business]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _scrollHomeToFeed(tester);

    expect(find.text('Real Pet Groomer'), findsOneWidget);
    expect(find.textContaining('From ₹299/month'), findsOneWidget);
    expect(find.text('Discounts locked'), findsOneWidget);
    expect(find.textContaining('Verified 10% grooming benefit'), findsNothing);
    expect(find.text('Hyderabad, Telangana, India'), findsOneWidget);
    expect(find.text('0.0'), findsNothing);
    expect(find.text('Discover member benefits'), findsNothing);
  });

  testWidgets(
    'Home adds the Basic subscription directly and updates the cart count',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final business = Business.fromFirestore(
        id: 'new-business',
        data: {
          'name': 'New Local Cafe',
          'category': 'Cafe',
          'published': true,
          'monthlyPriceInr': 299,
          'yearlyPriceInr': 2690,
          'memberBenefits': ['A complimentary coffee'],
        },
      );
      final cart = CustomerCartService.instance;
      Business? openedBag;
      for (final item in cart.items) {
        cart.remove(item);
      }
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSubberryTheme(),
          home: Scaffold(
            body: HomeScreen(
              userName: null,
              onSearch: () {},
              onCategorySelected: (_) {},
              onCart: () {},
              onBusinessBag: (business) => openedBag = business,
              onNotifications: () {},
              businessesStream: Stream.value([business]),
              trendingBusinessesStream: Stream.value([business]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cart, 0 items'), findsOneWidget);
      final emptyCartButton = tester.getRect(find.byTooltip('Cart, 0 items'));
      expect(emptyCartButton.left, greaterThanOrEqualTo(0));
      expect(emptyCartButton.right, lessThanOrEqualTo(393));
      expect(tester.takeException(), isNull, reason: 'compact home header');
      await _scrollHomeToFeed(tester);

      expect(find.text('JUST ADDED'), findsNothing);
      expect(find.textContaining('New Local Cafe'), findsOneWidget);
      expect(find.text('Berry It'), findsOneWidget);
      final card = find.byType(BusinessFeedCard);
      final cardRect = tester.getRect(card);
      final buttonRect = tester.getRect(find.text('Berry It'));
      expect(
        find.descendant(
          of: card,
          matching: find.byIcon(Icons.arrow_forward_rounded),
        ),
        findsNothing,
      );
      expect(buttonRect.center.dx, greaterThan(cardRect.center.dx));
      expect(buttonRect.center.dy, greaterThan(cardRect.center.dy));

      await tester.tap(find.text('Berry It'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(cart.items.single.planId, businessBasicPlanRecord.id);
      expect(cart.items.single.priceInr, 100);
      ScaffoldMessenger.of(tester.element(find.byType(HomeScreen)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BusinessPhoto));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byTooltip('Cart, 1 items'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);

      await _selectHomeTab(tester, 'TREND');
      expect(find.text('Berry It'), findsOneWidget);
      await tester.tap(find.text('Berry It'));
      await tester.pumpAndSettle();
      expect(find.text('Already Picked!'), findsOneWidget);
      expect(find.text('New Local Cafe is in your Berry Bag.'), findsOneWidget);
      expect(cart.items, hasLength(1));
      await tester.tap(find.text('Open Bag'));
      await tester.pumpAndSettle();
      expect(openedBag?.id, business.id);

      for (final item in cart.items) {
        cart.remove(item);
      }
    },
  );

  testWidgets('Pet Care search category includes pet service types', (
    tester,
  ) async {
    final petClinic = Business.fromFirestore(
      id: 'pet-clinic',
      data: {
        'name': 'Pet Clinic',
        'category': 'Veterinary Services',
        'published': true,
      },
    );
    final cafe = Business.fromFirestore(
      id: 'food-place',
      data: {
        'name': 'Food Place',
        'category': 'Food & Dining',
        'published': true,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: SearchScreen(
            initialCategory: 'Pet Care',
            businessesStream: Stream.value([petClinic, cafe]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pet Clinic'), findsOneWidget);
    expect(find.text('Food Place'), findsNothing);
  });

  testWidgets('home does not show demo businesses without a feed stream', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _scrollHomeToFeed(tester);
    expect(
      find.text('Business listings are not connected to Firebase.'),
      findsOneWidget,
    );
    expect(find.text('Sunday Ritual'), findsNothing);
    expect(find.text('Oro Coffee House'), findsNothing);
    expect(find.text('Maison Matcha'), findsNothing);
  });

  testWidgets('live home tabs use ranked activity and customer usage', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final newest = Business.fromFirestore(
      id: 'newest',
      data: {
        'name': 'Newest Cafe',
        'category': 'Cafés',
        'published': true,
        'createdAt': DateTime(2026, 3, 5),
      },
    );
    final trending = Business.fromFirestore(
      id: 'trending',
      data: {
        'name': 'Trending Cafe',
        'category': 'Pet Care',
        'published': true,
        'trending': false,
      },
    );
    final mostUsed = Business.fromFirestore(
      id: 'most-used',
      data: {
        'name': 'Most Used Cafe',
        'category': 'Pet Care',
        'published': true,
        'mostUsed': false,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            customerId: 'customer',
            customerUsageLoader: (_) async => {'most-used': _customerUsage(4)},
            basicMembershipStream: Stream<FirestoreDocument?>.value(null),
            businessesStream: Stream.value([newest, trending, mostUsed]),
            trendingBusinessesStream: Stream.value([trending]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _scrollHomeToFeed(tester);
    expect(find.text('Newest Cafe'), findsOneWidget);
    expect(find.text('Trending Cafe'), findsOneWidget);
    expect(find.text('Most Used Cafe'), findsOneWidget);

    final cards = find.byType(BusinessFeedCard);
    expect(cards, findsNWidgets(3));
    final firstCard = tester.getRect(cards.at(0));
    final secondCard = tester.getRect(cards.at(1));
    expect(secondCard.left, firstCard.left);
    expect(secondCard.width, firstCard.width);
    expect(secondCard.top, greaterThan(firstCard.bottom));

    await _selectHomeTab(tester, 'TREND');
    expect(find.text('Trending Cafe'), findsOneWidget);
    expect(find.text('Newest Cafe'), findsNothing);
    expect(find.text('Most Used Cafe'), findsNothing);

    await _selectHomeTab(tester, 'MOST USED');
    expect(find.text('Most Used Cafe'), findsOneWidget);
    expect(find.text('Newest Cafe'), findsNothing);
    expect(find.text('Trending Cafe'), findsNothing);
  });

  testWidgets('trending feed loads when the new-business query fails', (
    tester,
  ) async {
    final trending = Business.fromFirestore(
      id: 'trending',
      data: const {
        'name': 'Trending Cafe',
        'category': 'Dining',
        'published': true,
        'trending': true,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            businessesStream: Stream<List<Business>>.error(
              FirebaseException(
                plugin: 'cloud_firestore',
                code: 'permission-denied',
              ),
            ),
            trendingBusinessesStream: Stream.value([trending]),
            basicMembershipStream: Stream<FirestoreDocument?>.value(null),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _scrollHomeToFeed(tester);
    expect(
      find.text(
        'You do not have permission to view published businesses. Check the Firestore rules.',
      ),
      findsOneWidget,
    );
    await _selectHomeTab(tester, 'TREND');
    expect(find.text('Trending Cafe'), findsOneWidget);
  });

  testWidgets('MOST USED shows its requested empty state without activity', (
    tester,
  ) async {
    final business = Business.fromFirestore(
      id: 'new-business',
      data: const {
        'name': 'New Business',
        'category': 'Fitness',
        'published': true,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            customerId: 'customer',
            customerUsageLoader: (_) async =>
                const <String, CustomerBusinessUsage>{},
            businessesStream: Stream.value([business]),
            basicMembershipStream: Stream<FirestoreDocument?>.value(null),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _selectHomeTab(tester, 'MOST USED');

    expect(
      find.text(
        "You haven't used any businesses yet. Explore NEW and TREND to discover businesses!",
      ),
      findsOneWidget,
    );
  });

  testWidgets('an empty business stream shows an error and offers retry', (
    tester,
  ) async {
    var retryCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            businessesStream: const Stream<List<Business>>.empty(),
            onRetryBusinesses: () => retryCount++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _scrollHomeToFeed(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.text('Businesses could not be loaded. Please retry.'),
      findsOneWidget,
    );
    expect(find.text('Sunday Ritual'), findsNothing);
    expect(
      find.text('Showing demo businesses · live listings unavailable.'),
      findsNothing,
    );
    await tester.ensureVisible(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    expect(retryCount, 1);
  });

  testWidgets('an empty Firestore snapshot shows an empty state', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            businessesStream: Stream.value(const <Business>[]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    await _scrollHomeToFeed(tester);
    expect(find.text('No new businesses are available yet.'), findsOneWidget);
    expect(find.text('Sunday Ritual'), findsNothing);
    expect(find.text('Web Cafe'), findsNothing);
  });

  testWidgets('real businesses populate the feed when the stream updates', (
    tester,
  ) async {
    final controller = StreamController<List<Business>>.broadcast();
    addTearDown(controller.close);
    final liveBusiness = Business.fromFirestore(
      id: 'published-cafe',
      data: {'name': 'Published Cafe', 'category': 'Cafés', 'published': true},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            businessesStream: controller.stream,
          ),
        ),
      ),
    );

    controller.add(const <Business>[]);
    await tester.pumpAndSettle();
    await _scrollHomeToFeed(tester);
    expect(find.text('No new businesses are available yet.'), findsOneWidget);
    expect(find.text('Sunday Ritual'), findsNothing);

    controller.add([liveBusiness]);
    await tester.pumpAndSettle();
    expect(find.text('Published Cafe'), findsOneWidget);
    expect(find.text('Sunday Ritual'), findsNothing);
  });

  testWidgets('Firestore errors show an error and allow retry', (tester) async {
    var retryCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            businessesStream: Stream<List<Business>>.error(
              FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
            ),
            onRetryBusinesses: () => retryCount++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _scrollHomeToFeed(tester);
    expect(
      find.text(
        'Businesses are temporarily unavailable. Check your connection and retry.',
      ),
      findsOneWidget,
    );
    expect(find.text('Sunday Ritual'), findsNothing);
    await tester.ensureVisible(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    expect(retryCount, 1);
  });

  testWidgets(
    'home links to business discounts without a Basic payment offer',
    (tester) async {
      CustomerQuickLink? selectedLink;
      final membership = FirestoreDocument(
        id: 'customer',
        data: {'planId': 'basic', 'subscriptionStatus': 'not_subscribed'},
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSubberryTheme(),
          home: Scaffold(
            body: HomeScreen(
              userName: null,
              onSearch: () {},
              onCategorySelected: (_) {},
              onCart: () {},
              onNotifications: () {},
              customerId: 'customer',
              customerUsageLoader: (_) async =>
                  const <String, CustomerBusinessUsage>{},
              basicMembershipStream: Stream.value(membership),
              onCustomerQuickLink: (link) => selectedLink = link,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Subscribe Now — ₹100'), findsNothing);
      await tester.tap(find.text('My Discounts'));
      expect(selectedLink, CustomerQuickLink.discounts);
    },
  );

  testWidgets(
    'legacy Basic payment does not unlock business discounts on home',
    (tester) async {
      CustomerQuickLink? selectedLink;
      final membership = FirestoreDocument(
        id: 'customer',
        data: {
          'planId': 'basic',
          'subscriptionStatus': 'active',
          'everActivated': true,
          'paymentVerificationStatus': 'verified',
          'paymentMethod': 'razorpay',
          'razorpayOrderId': 'order',
          'razorpayPaymentId': 'payment',
          'expiresAt': DateTime(2030, 1, 1),
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSubberryTheme(),
          home: Scaffold(
            body: HomeScreen(
              userName: null,
              onSearch: () {},
              onCategorySelected: (_) {},
              onCart: () {},
              onNotifications: () {},
              customerId: 'customer',
              customerUsageLoader: (_) async =>
                  const <String, CustomerBusinessUsage>{},
              basicMembershipStream: Stream.value(membership),
              onCustomerQuickLink: (link) => selectedLink = link,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Membership Active'), findsNothing);
      expect(find.text('Subscribe Now — ₹100'), findsNothing);
      await tester.tap(find.text('My Discounts'));
      expect(selectedLink, CustomerQuickLink.discounts);
    },
  );

  testWidgets('business account is exempt from customer Basic Membership fee', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: HomeScreen(
            userName: null,
            onSearch: () {},
            onCategorySelected: (_) {},
            onCart: () {},
            onNotifications: () {},
            customerId: 'business-owner',
            isBusinessAccount: true,
            basicMembershipStream: Stream.value(
              FirestoreDocument(
                id: 'business-owner',
                data: {
                  'planId': 'basic',
                  'subscriptionStatus': 'not_subscribed',
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('My Discounts'), findsNothing);
    expect(find.textContaining('₹100'), findsNothing);
    expect(find.textContaining('Subscribe'), findsNothing);
  });

  testWidgets('search uses live businesses when a stream is supplied', (
    tester,
  ) async {
    final business = Business.fromFirestore(
      id: 'web-cafe',
      data: {
        'name': 'Web Cafe',
        'category': 'CAFÉS',
        'rating': 4.7,
        'offer': 'A welcome treat',
        'published': true,
      },
    );
    final hm = Business.fromFirestore(
      id: 'h-and-m',
      data: const {'name': 'H&M', 'category': 'Shopping', 'published': true},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSubberryTheme(),
        home: Scaffold(
          body: SearchScreen(
            initialCategory: null,
            businessesStream: Stream.value([business, hm]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _scrollHomeToFeed(tester);
    expect(find.text('Web Cafe'), findsOneWidget);
    expect(find.text('H&M'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image == const AssetImage('assets/businesses/h-and-m.png'),
      ),
      findsOneWidget,
    );
    expect(find.text('Oro Coffee House'), findsNothing);
  });
}

Future<void> _scrollHomeToFeed(WidgetTester tester) async {
  await tester.drag(
    find.byType(CustomScrollView).first,
    const Offset(0, -1000),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollHomeToTop(WidgetTester tester) async {
  await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 1000));
  await tester.pumpAndSettle();
}

Future<void> _selectHomeTab(WidgetTester tester, String label) async {
  final tab = find.text(label);
  final scrollable = find.byType(CustomScrollView).first;
  final viewportHeight =
      tester.view.physicalSize.height / tester.view.devicePixelRatio;
  for (var attempt = 0; attempt < 8; attempt++) {
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    final centerY = tester.getCenter(tab).dy;
    if (centerY >= 0 && centerY <= viewportHeight) break;
    await tester.drag(scrollable, Offset(0, centerY < 0 ? 120 : -120));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
  await _scrollHomeToFeed(tester);
}

CustomerBusinessUsage _customerUsage(int count) =>
    CustomerBusinessUsage(count: count, lastActivityAt: DateTime(2026, 11, 26));
