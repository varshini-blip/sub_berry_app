import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../services/customer_cart_service.dart';
import '../services/firestore_repository.dart';
import 'customer_account_screens.dart';
import '../widgets/brand_components.dart';

enum _HomeFeedTab { newest, topPicks, trend, mostUsed }

typedef CustomerBusinessUsageLoader =
    Future<Map<String, CustomerBusinessUsage>> Function(String customerId);
typedef CustomerBusinessesLoader = Future<List<Business>> Function(
  List<String> businessIds,
);

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.userName,
    required this.onSearch,
    required this.onCategorySelected,
    required this.onCart,
    required this.onNotifications,
    required this.onBusinessTap,
    this.onProfile,
    this.businessesStream,
    this.trendingBusinessesStream,
    this.onRetryBusinesses,
    this.onRetryTrendingBusinesses,
    this.customerId,
    this.customerUsageLoader,
    this.customerBusinessesLoader,
    this.basicMembershipStream,
    this.customerSubscriptionsStream,
    this.customerTransactionsStream,
    this.onCustomerQuickLink,
    this.isBusinessAccount = false,
  });

  final String? userName;
  final VoidCallback onSearch;
  final ValueChanged<String> onCategorySelected;
  final VoidCallback onCart;
  final VoidCallback onNotifications;
  final VoidCallback? onProfile;
  final ValueChanged<Business> onBusinessTap;
  final Stream<List<Business>>? businessesStream;
  final Stream<List<Business>>? trendingBusinessesStream;
  final VoidCallback? onRetryBusinesses;
  final VoidCallback? onRetryTrendingBusinesses;
  final String? customerId;
  final CustomerBusinessUsageLoader? customerUsageLoader;
  final CustomerBusinessesLoader? customerBusinessesLoader;
  final Stream<FirestoreDocument?>? basicMembershipStream;
  final Stream<List<FirestoreDocument>>? customerSubscriptionsStream;
  final Stream<List<FirestoreDocument>>? customerTransactionsStream;
  final ValueChanged<CustomerQuickLink>? onCustomerQuickLink;
  final bool isBusinessAccount;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  _HomeFeedTab _selectedTab = _HomeFeedTab.newest;
  StreamSubscription<List<Business>>? _businessSubscription;
  StreamSubscription<List<Business>>? _trendingBusinessSubscription;
  Timer? _businessLoadTimer;
  Timer? _trendingBusinessLoadTimer;
  int _businessStreamGeneration = 0;
  int _trendingBusinessGeneration = 0;
  bool _receivedBusinessSnapshot = false;
  bool _receivedTrendingBusinessSnapshot = false;
  Stream<List<FirestoreDocument>>? _membershipStream;
  List<Business> _liveBusinesses = const [];
  List<Business> _trendingBusinesses = const [];
  List<Business> _customerBusinesses = const [];
  Map<String, CustomerBusinessUsage> _businessUsage = const {};
  Object? _businessLoadError;
  Object? _trendingBusinessLoadError;
  Object? _customerActivityError;
  bool _isLoadingBusinesses = false;
  bool _isLoadingTrendingBusinesses = false;
  bool _isLoadingCustomerActivity = false;
  bool _customerActivityLoaded = false;
  int _customerActivityGeneration = 0;
  StreamSubscription<List<FirestoreDocument>>? _membershipSubscription;
  List<FirestoreDocument> _membershipRecords = const [];

  @override
  void initState() {
    super.initState();
    _membershipStream = _createMembershipStream()?.asBroadcastStream();
    _listenToMembership(_membershipStream);
    _listenToBusinesses(widget.businessesStream);
    _listenToTrendingBusinesses(widget.trendingBusinessesStream);
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessesStream != widget.businessesStream) {
      _listenToBusinesses(widget.businessesStream);
    }
    if (oldWidget.trendingBusinessesStream != widget.trendingBusinessesStream) {
      _listenToTrendingBusinesses(widget.trendingBusinessesStream);
    }
    if (oldWidget.customerId != widget.customerId ||
        oldWidget.customerUsageLoader != widget.customerUsageLoader ||
        oldWidget.customerSubscriptionsStream !=
            widget.customerSubscriptionsStream ||
        oldWidget.isBusinessAccount != widget.isBusinessAccount) {
      _membershipStream = _createMembershipStream()?.asBroadcastStream();
      _listenToMembership(_membershipStream);
    }
    if (oldWidget.customerId != widget.customerId ||
        oldWidget.customerUsageLoader != widget.customerUsageLoader ||
        oldWidget.customerBusinessesLoader != widget.customerBusinessesLoader ||
        oldWidget.isBusinessAccount != widget.isBusinessAccount) {
      _businessUsage = const {};
      _customerBusinesses = const [];
      _customerActivityError = null;
      _isLoadingCustomerActivity = false;
      _customerActivityLoaded = false;
      if (_selectedTab == _HomeFeedTab.mostUsed) {
        unawaited(_loadCustomerActivity());
      }
    }
  }

  @override
  void dispose() {
    _businessLoadTimer?.cancel();
    _trendingBusinessLoadTimer?.cancel();
    _customerActivityGeneration++;
    unawaited(_businessSubscription?.cancel());
    unawaited(_trendingBusinessSubscription?.cancel());
    unawaited(_membershipSubscription?.cancel());
    super.dispose();
  }

  Stream<List<FirestoreDocument>>? _createMembershipStream() =>
      widget.isBusinessAccount ? null : widget.customerSubscriptionsStream;
  void _listenToBusinesses(Stream<List<Business>>? stream) {
    final generation = ++_businessStreamGeneration;
    _businessLoadTimer?.cancel();
    unawaited(_businessSubscription?.cancel());
    _liveBusinesses = const [];
    if (widget.trendingBusinessesStream == null) {
      _trendingBusinesses = const [];
    }
    _businessLoadError = null;
    _receivedBusinessSnapshot = false;
    _isLoadingBusinesses = stream != null;
    if (stream == null) {
      _businessLoadError = StateError('Business feed is not configured.');
      return;
    }

    _businessLoadTimer = Timer(const Duration(seconds: 15), () {
      if (!mounted ||
          generation != _businessStreamGeneration ||
          _receivedBusinessSnapshot) {
        return;
      }
      setState(() {
        _businessLoadError = TimeoutException(
          'The business feed did not respond in time.',
        );
        _isLoadingBusinesses = false;
      });
    });
    _businessSubscription = stream.listen(
      (businesses) {
        if (!mounted || generation != _businessStreamGeneration) return;
        _receivedBusinessSnapshot = true;
        _businessLoadTimer?.cancel();
        setState(() {
          _liveBusinesses = _eligibleBusinesses(businesses);
          if (widget.trendingBusinessesStream == null) {
            _trendingBusinesses = const [];
          }
          _businessLoadError = null;
          _isLoadingBusinesses = false;
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        if (generation != _businessStreamGeneration) return;
        _businessLoadTimer?.cancel();
        _logFirestoreQueryError(
          "NEW: businesses.where('published', isEqualTo: true)"
          ".orderBy('createdAt', descending: true).limit(100)",
          error,
          stackTrace,
        );
        if (!mounted) return;
        setState(() {
          _liveBusinesses = const [];
          _businessLoadError = error;
          _isLoadingBusinesses = false;
        });
      },
      onDone: () {
        if (!mounted || generation != _businessStreamGeneration) return;
        _businessLoadTimer?.cancel();
        if (!_receivedBusinessSnapshot && _businessLoadError == null) {
          setState(() {
            _businessLoadError = StateError(
              'The business feed ended before returning data.',
            );
            _isLoadingBusinesses = false;
          });
        }
      },
    );
  }

  void _listenToTrendingBusinesses(Stream<List<Business>>? stream) {
    final generation = ++_trendingBusinessGeneration;
    _trendingBusinessLoadTimer?.cancel();
    unawaited(_trendingBusinessSubscription?.cancel());
    _trendingBusinesses = const [];
    _trendingBusinessLoadError = stream == null
        ? StateError('Trending feed is not configured.')
        : null;
    _receivedTrendingBusinessSnapshot = false;
    _isLoadingTrendingBusinesses = stream != null;
    if (stream == null) return;

    _trendingBusinessLoadTimer = Timer(const Duration(seconds: 15), () {
      if (!mounted ||
          generation != _trendingBusinessGeneration ||
          _receivedTrendingBusinessSnapshot) {
        return;
      }
      setState(() {
        _trendingBusinessLoadError = TimeoutException(
          'The trending business feed did not respond in time.',
        );
        _isLoadingTrendingBusinesses = false;
      });
    });
    _trendingBusinessSubscription = stream.listen(
      (businesses) {
        if (!mounted || generation != _trendingBusinessGeneration) return;
        _receivedTrendingBusinessSnapshot = true;
        _trendingBusinessLoadTimer?.cancel();
        setState(() {
          _trendingBusinesses = _eligibleBusinesses(businesses);
          _trendingBusinessLoadError = null;
          _isLoadingTrendingBusinesses = false;
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        if (generation != _trendingBusinessGeneration) return;
        _trendingBusinessLoadTimer?.cancel();
        _logFirestoreQueryError(
          "TREND: businesses.where('published', isEqualTo: true)"
          ".orderBy('createdAt', descending: true).limit(100), "
          "then sum positive businesses/{id}/discounts/{id}.redemptions",
          error,
          stackTrace,
        );
        if (!mounted) return;
        setState(() {
          _trendingBusinesses = const [];
          _trendingBusinessLoadError = error;
          _isLoadingTrendingBusinesses = false;
        });
      },
      onDone: () {
        if (!mounted || generation != _trendingBusinessGeneration) return;
        _trendingBusinessLoadTimer?.cancel();
        if (!_receivedTrendingBusinessSnapshot &&
            _trendingBusinessLoadError == null) {
          setState(() {
            _trendingBusinessLoadError = StateError(
              'The trending business feed ended before returning data.',
            );
            _isLoadingTrendingBusinesses = false;
          });
        }
      },
    );
  }

  List<Business> _eligibleBusinesses(Iterable<Business> businesses) {
    final uniqueBusinesses = <String, Business>{};
    for (final business in businesses) {
      if (!business.published ||
          business.id.trim().isEmpty ||
          business.name.trim().isEmpty ||
          business.category.trim().isEmpty) {
        continue;
      }
      uniqueBusinesses.putIfAbsent(business.id, () => business);
    }
    return uniqueBusinesses.values.toList(growable: false);
  }

  void _logFirestoreQueryError(
    String queryDescription,
    Object error,
    StackTrace stackTrace,
  ) {
    debugPrint('Firestore query failed: $queryDescription');
    debugPrint('Complete exception: $error');
    if (error is FirebaseException && error.message != null) {
      debugPrint('FirebaseException.message: ${error.message}');
    }
    debugPrintStack(
      stackTrace: stackTrace,
      label: 'Firestore query stack: $queryDescription',
    );
  }

  String _businessErrorMessage(Object error) {
    if (error is StateError &&
        error.message == 'Business feed is not configured.') {
      return 'Business listings are not connected to Firebase.';
    }
    if (error is TimeoutException) {
      return 'Businesses are taking too long to load. Check your connection and retry.';
    }
    if (error is FirebaseException) {
      return switch (error.code) {
        'permission-denied' => 'You do not have permission to view published businesses. Check the Firestore rules.',
        'unavailable' => 'Businesses are temporarily unavailable. Check your connection and retry.',
        'failed-precondition' => 'The business query needs a Firestore index. Check the Firebase error details.',
        'unauthenticated' => 'Sign in again to load businesses.',
        _ => 'Businesses could not be loaded. Please retry.',
      };
    }
    return 'Businesses could not be loaded. Please retry.';
  }

  String _trendingErrorMessage(Object error) {
    if (error is StateError &&
        error.message == 'Trending feed is not configured.') {
      return 'Popularity data is not connected to Firebase.';
    }
    return _businessErrorMessage(error);
  }

  String get _displayName {
    final name = widget.userName?.trim();
    return name == null || name.isEmpty ? 'there' : name;
  }

  List<Business> get _mostUsedBusinesses {
    final candidates = widget.customerBusinessesLoader == null
        ? _liveBusinesses
        : _customerBusinesses;
    final businesses = candidates
        .where((business) => (_businessUsage[business.id]?.count ?? 0) > 0)
        .toList();
    businesses.sort((left, right) {
      final usageOrder = (_businessUsage[right.id]?.count ?? 0).compareTo(
        _businessUsage[left.id]?.count ?? 0,
      );
      if (usageOrder != 0) return usageOrder;
      return (_businessUsage[right.id]?.lastActivityAt ??
              DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(
            _businessUsage[left.id]?.lastActivityAt ??
                DateTime.fromMillisecondsSinceEpoch(0),
          );
    });
    return businesses;
  }

  List<Business> get _topPickBusinesses {
    final businesses = [..._liveBusinesses];
    businesses.sort((left, right) {
      final ratingOrder = (double.tryParse(right.rating) ?? 0).compareTo(
        double.tryParse(left.rating) ?? 0,
      );
      if (ratingOrder != 0) return ratingOrder;
      return left.name.toLowerCase().compareTo(right.name.toLowerCase());
    });
    return businesses;
  }

  void _listenToMembership(Stream<List<FirestoreDocument>>? stream) {
    unawaited(_membershipSubscription?.cancel());
    _membershipRecords = const [];
    if (stream == null) return;
    _membershipSubscription = stream.listen(
      (membership) {
        if (!mounted) return;
        setState(() => _membershipRecords = membership);
      },
      onError: (Object error, StackTrace stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'Subberry home membership status',
          ),
        );
      },
    );
  }

  void _selectFeedTab(_HomeFeedTab tab) {
    final isChangingTab = _selectedTab != tab;
    setState(() => _selectedTab = tab);
    if (!isChangingTab) return;
    if (tab == _HomeFeedTab.trend) {
      widget.onRetryTrendingBusinesses?.call();
    } else if (tab == _HomeFeedTab.mostUsed) {
      if (!_customerActivityLoaded && !_isLoadingCustomerActivity) {
        unawaited(_loadCustomerActivity());
      } else if (_customerActivityLoaded && !_isLoadingCustomerActivity) {
        unawaited(_loadCustomerActivity(showLoading: false));
      }
    }
  }

  Future<void> _loadCustomerActivity({bool showLoading = true}) async {
    final generation = ++_customerActivityGeneration;
    final customerId = widget.customerId;
    if (customerId == null || widget.isBusinessAccount) {
      if (mounted) {
        setState(() {
          _businessUsage = const {};
          _customerBusinesses = const [];
          _customerActivityError = null;
          _isLoadingCustomerActivity = false;
          _customerActivityLoaded = true;
        });
      }
      return;
    }

    if (showLoading && mounted) {
      setState(() {
        _isLoadingCustomerActivity = true;
        _customerActivityError = null;
      });
    }
    try {
      final loader =
          widget.customerUsageLoader ??
          FirestoreRepository.instance.loadCustomerBusinessUsage;
      final usage = await loader(customerId);
      if (!mounted || generation != _customerActivityGeneration) return;
      final sortedBusinessIds = usage.entries.toList()
        ..sort((left, right) {
          final countOrder = right.value.count.compareTo(left.value.count);
          if (countOrder != 0) return countOrder;
          return right.value.lastActivityAt.compareTo(
            left.value.lastActivityAt,
          );
        });
      final customerBusinessIds = sortedBusinessIds
          .take(30)
          .map((entry) => entry.key)
          .toList(growable: false);
      final businessLoader = widget.customerBusinessesLoader;
      final customerBusinesses = usage.isEmpty
          ? const <Business>[]
          : businessLoader == null
          ? _liveBusinesses
                .where((business) => usage.containsKey(business.id))
                .toList(growable: false)
          : await businessLoader(customerBusinessIds);
      if (!mounted || generation != _customerActivityGeneration) return;
      setState(() {
        _businessUsage = usage;
        _customerBusinesses = customerBusinesses;
        _customerActivityError = null;
        _isLoadingCustomerActivity = false;
        _customerActivityLoaded = true;
      });
    } catch (error, stackTrace) {
      _logFirestoreQueryError(
        'MOST USED: customer subscriptions, transactions, and redemptions',
        error,
        stackTrace,
      );
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry customer business activity',
        ),
      );
      if (!mounted || generation != _customerActivityGeneration) return;
      setState(() {
        _businessUsage = const {};
        _customerBusinesses = const [];
        _customerActivityError = error;
        _isLoadingCustomerActivity = false;
        _customerActivityLoaded = true;
      });
    }
  }

  List<Widget> _businessFeed() {
    return switch (_selectedTab) {
      _HomeFeedTab.newest => _businessFeedState(
        businesses: _liveBusinesses,
        badge: 'JUST ADDED',
        isLoading: _isLoadingBusinesses,
        error: _businessLoadError,
        emptyMessage: 'No new businesses are available yet.',
        onRetry: widget.onRetryBusinesses,
        showPlanAction: true,
      ),
      _HomeFeedTab.topPicks => _businessFeedState(
        businesses: _topPickBusinesses,
        badge: 'TOP PICKS',
        isLoading: _isLoadingBusinesses,
        error: _businessLoadError,
        emptyMessage: 'No top picks are available yet.',
        onRetry: widget.onRetryBusinesses,
        showPlanAction: true,
      ),
      _HomeFeedTab.trend => _businessFeedState(
        businesses: _trendingBusinesses,
        badge: 'TRENDING',
        isLoading: _isLoadingTrendingBusinesses,
        error: _trendingBusinessLoadError,
        errorMessageBuilder: _trendingErrorMessage,
        emptyMessage: 'No confirmed customer activity is recorded yet.',
        onRetry: widget.onRetryTrendingBusinesses,
        showPlanAction: true,
      ),
      _HomeFeedTab.mostUsed => _mostUsedFeed(),
    };
  }

  List<Widget> _mostUsedFeed() {
    if (widget.isBusinessAccount) {
      return _emptyFeed('Usage rankings are available to customer accounts.');
    }
    if (widget.customerId == null) {
      return _emptyFeed('Sign in to see businesses you have used.');
    }
    if (_isLoadingCustomerActivity || !_customerActivityLoaded) {
      return _loadingFeed();
    }
    if (_customerActivityError != null) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              Text(
                _activityErrorMessage(_customerActivityError!),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => unawaited(_loadCustomerActivity()),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      ];
    }
    return _businessFeedState(
      businesses: _mostUsedBusinesses,
      badge: 'MOST LOVED',
      isLoading: false,
      emptyMessage: "You haven't used any businesses yet. Explore NEW and TREND to discover businesses!",
      showPlanAction: true,
    );
  }

  List<Widget> _businessFeedState({
    required List<Business> businesses,
    required String badge,
    required bool isLoading,
    required String emptyMessage,
    Object? error,
    VoidCallback? onRetry,
    String Function(Object error)? errorMessageBuilder,
    bool showPlanAction = false,
  }) {
    if (isLoading) return _loadingFeed();
    if (error != null) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              Text(
                (errorMessageBuilder ?? _businessErrorMessage)(error),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                ),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Retry'),
                ),
              ],
            ],
          ),
        ),
      ];
    }
    if (businesses.isEmpty) return _emptyFeed(emptyMessage);
    return [
      for (final business in businesses)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: BusinessFeedCard(
            business: business,
            badge: badge,
            showMemberBenefits: _membershipRecords.any(
              (record) => hasActiveBusinessMembership(
                record.data,
                business.id,
                DateTime.now(),
              ),
            ),
            onTap: () => widget.onBusinessTap(business),
            planActionLabel: 'Add to Cart',
            onChoosePlan: showPlanAction
                ? () => _addBusinessBasicToCart(business)
                : null,
          ),
        ),
    ];
  }

  Future<void> _addBusinessBasicToCart(Business business) async {
    final now = DateTime.now();
    if (_membershipRecords.any(
      (record) => hasActiveBusinessMembership(record.data, business.id, now),
    )) {
      widget.onBusinessTap(business);
      return;
    }
    final data = businessBasicPlanRecord.data;
    final cart = CustomerCartService.instance;
    final item = CustomerCartItem(
      businessId: business.id,
      businessName: business.name,
      imageUrl: business.imageUrl,
      business: business,
      planId: businessBasicPlanRecord.id,
      planName: data['name'] as String,
      billingPeriod: 'Monthly',
      priceInr: (data['pricePaise'] as int) ~/ 100,
      validity: data['duration'] as String,
    );
    var result = cart.add(item);
    if (result == CustomerCartAddResult.replacementRequired) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace cart selection?'),
          content: Text('Add the ₹100 Basic Subscription for ${business.name}.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (!mounted || replace != true) return;
      result = cart.replacePlan(item);
    }
    final message = switch (result) {
      CustomerCartAddResult.added ||
      CustomerCartAddResult.replaced => '${business.name} added to your cart.',
      CustomerCartAddResult.duplicate => '${business.name} is already in your cart.',
      _ => 'Could not add this subscription. Please try again.',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        persist: false,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 76),
        action: SnackBarAction(label: 'View Cart', onPressed: widget.onCart),
      ));
  }

  List<Widget> _loadingFeed() => const [
    Padding(
      padding: EdgeInsets.symmetric(vertical: 36),
      child: Center(
        child: CircularProgressIndicator(color: SubberryColors.berry),
      ),
    ),
  ];

  String _activityErrorMessage(Object error) {
    if (error is FirebaseException) {
      return switch (error.code) {
        'permission-denied' =>
          'You do not have permission to view your activity.',
        'unavailable' => 'Your activity is temporarily unavailable. Check your connection and retry.',
        'failed-precondition' => 'Your activity query needs a Firestore index. Check the Firebase error details.',
        'unauthenticated' => 'Sign in again to load your activity.',
        _ => 'Your business activity could not be loaded. Please retry.',
      };
    }
    return 'Your business activity could not be loaded. Please retry.';
  }

  List<Widget> _emptyFeed(String message) => [
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Text(
        message,
        style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
      ),
    ),
  ];

  String get _sectionTitle => switch (_selectedTab) {
    _HomeFeedTab.newest => 'New around you',
    _HomeFeedTab.topPicks => 'Top picks',
    _HomeFeedTab.trend => 'Trending Perks',
    _HomeFeedTab.mostUsed => 'Most loved',
  };

  String get _sectionSubtitle => switch (_selectedTab) {
    _HomeFeedTab.newest => 'The latest local places to discover.',
    _HomeFeedTab.topPicks => 'Highly rated businesses from Hyderabad.',
    _HomeFeedTab.trend => 'A little something extra, right now.',
    _HomeFeedTab.mostUsed => 'Your neighbourhood favourites, ready to revisit.',
  };

  Future<void> _showFilters() async {
    final category = await showBusinessFilterSheet(context);
    if (!mounted || category == null) return;
    if (category == 'All') {
      widget.onSearch();
    } else {
      widget.onCategorySelected(category);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: _HomeHeaderDelegate(
              onCart: widget.onCart,
              onNotifications: widget.onNotifications,
              onProfile: widget.onProfile,
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hi, $_displayName!',
                    style: Theme.of(context).textTheme.headlineLarge
                        ?.copyWith(fontSize: 29, letterSpacing: -.8),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Discover. Save. Enjoy.',
                    style: TextStyle(color: SubberryColors.muted, fontSize: 13),
                  ),
                  const SizedBox(height: 7),
                  const Row(
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        color: SubberryColors.berry,
                        size: 15,
                      ),
                      SizedBox(width: 4),
                      Text(
                        subberryDefaultLocation,
                        style: TextStyle(
                          color: SubberryColors.muted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SearchField(
                    enabled: false,
                    hintText: 'Search businesses and subscriptions...',
                    onTap: widget.onSearch,
                    onFilterTap: _showFilters,
                  ),
                  const SizedBox(height: 18),
                  _CustomerDashboardOverview(
                    customerId: widget.customerId,
                    subscriptionsStream: _membershipStream,
                    transactionsStream: widget.customerTransactionsStream,
                    onQuickLink: widget.onCustomerQuickLink,
                    isBusinessAccount: widget.isBusinessAccount,
                  ),
                  const SizedBox(height: 20),
                  _HomeCategories(
                    onCategorySelected: widget.onCategorySelected,
                    onMore: widget.onSearch,
                  ),
                  const SizedBox(height: 20),
                  _HomeFeedTabs(
                    selectedTab: _selectedTab,
                    onSelected: _selectFeedTab,
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
            sliver: SliverToBoxAdapter(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, .025),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: Column(
                  key: ValueKey(_selectedTab),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeading(
                      title: _sectionTitle,
                      subtitle: _sectionSubtitle,
                    ),
                    ..._businessFeed(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerDashboardOverview extends StatelessWidget {
  const _CustomerDashboardOverview({
    required this.customerId,
    required this.subscriptionsStream,
    required this.transactionsStream,
    required this.onQuickLink,
    required this.isBusinessAccount,
  });

  final String? customerId;
  final Stream<List<FirestoreDocument>>? subscriptionsStream;
  final Stream<List<FirestoreDocument>>? transactionsStream;
  final ValueChanged<CustomerQuickLink>? onQuickLink;
  final bool isBusinessAccount;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!isBusinessAccount)
          ListTile(
            leading: const Icon(Icons.local_offer_outlined),
            title: const Text('My Discounts'),
            subtitle: const Text(
              'Offers from your active business memberships',
            ),
            onTap: onQuickLink == null
                ? null
                : () => onQuickLink?.call(CustomerQuickLink.discounts),
          ),
        const SizedBox(height: 17),
        _CustomerFinancialOverview(
          customerId: customerId,
          subscriptionsStream: subscriptionsStream,
          transactionsStream: transactionsStream,
          onQuickLink: onQuickLink,
        ),
      ],
    );
  }
}

class CustomerFinancialSummary {
  const CustomerFinancialSummary({
    required this.activeSubscriptions,
    required this.monthlyCommitmentInr,
    required this.totalSpentInr,
    required this.totalSavedInr,
  });

  static const zero = CustomerFinancialSummary(
    activeSubscriptions: 0,
    monthlyCommitmentInr: 0,
    totalSpentInr: 0,
    totalSavedInr: 0,
  );

  final int activeSubscriptions;
  final int monthlyCommitmentInr;
  final int totalSpentInr;
  final int totalSavedInr;

  factory CustomerFinancialSummary.fromDocuments({
    required Iterable<FirestoreDocument> subscriptions,
    required Iterable<FirestoreDocument> transactions,
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();
    var activeSubscriptions = 0;
    var monthlyCommitment = 0.0;
    for (final document in subscriptions) {
      final data = document.data;
      final businessId = data['businessId'];
      final expiry = _homeRecordDate(data['expiresAt']);
      final verified =
          data['paymentVerificationStatus'] == 'verified' &&
          data['razorpayPaymentId'] is String;
      final paidThroughExpiry =
          expiry != null &&
          expiry.isAfter(currentTime) &&
          verified &&
          (data['subscriptionStatus'] == 'active' ||
              (data['subscriptionStatus'] == 'cancelled' &&
                  data['cancelAtCycleEnd'] == true));
      if (businessId is! String || businessId.isEmpty || !paidThroughExpiry) {
        continue;
      }

      final amount = _homeAmountInRupees(
        data['amountInr'] ?? data['amountPaise'],
        isPaise: data['amountInr'] == null,
      );
      final billingPeriod = data['billingPeriod'];
      if (amount == null ||
          (billingPeriod != 'monthly' && billingPeriod != 'yearly')) {
        continue;
      }
      activeSubscriptions++;
      monthlyCommitment += billingPeriod == 'yearly' ? amount / 12 : amount;
    }

    var totalSpent = 0.0;
    var totalSaved = 0.0;
    for (final document in transactions) {
      final data = document.data;
      final status = data['status'];
      if (status != 'captured' &&
          status != 'successful' &&
          status != 'partially_refunded') {
        continue;
      }
      if (data['paymentVerificationStatus'] != null &&
          data['paymentVerificationStatus'] != 'verified') {
        continue;
      }
      final amount = _homeAmountInRupees(
        data['amountPaise'] ?? data['amountInr'] ?? data['amount'],
        isPaise: data['amountPaise'] != null,
      );
      if (amount == null) continue;
      final discount = _homeAmountInRupees(
        data['discountPaise'] ?? data['discountAmountInr'] ?? 0,
        isPaise: data['discountPaise'] != null,
      )!;
      final refunded = _homeRefundAmount(data, amount);
      final netBill = (amount - discount).clamp(0, amount).toDouble();
      final netPaid = (netBill - refunded).clamp(0, netBill).toDouble();
      totalSpent += netPaid;
      if (netBill > 0) totalSaved += discount * netPaid / netBill;
    }

    return CustomerFinancialSummary(
      activeSubscriptions: activeSubscriptions,
      monthlyCommitmentInr: monthlyCommitment.round(),
      totalSpentInr: totalSpent.round(),
      totalSavedInr: totalSaved.round(),
    );
  }
}

int? _homeAmountInRupees(Object? value, {required bool isPaise}) {
  if (value is! num || !value.isFinite || value < 0) return null;
  return (isPaise ? value / 100 : value).round();
}

double _homeRefundAmount(Map<String, dynamic> transaction, int amount) {
  final explicitRefund = _homeAmountInRupees(
    transaction['refundedAmountPaise'] ?? transaction['refundedAmountInr'],
    isPaise: transaction['refundedAmountPaise'] != null,
  );
  if (explicitRefund != null) return explicitRefund.toDouble();
  if (transaction['status'] == 'refunded') return amount.toDouble();
  final refunds = transaction['refunds'];
  if (refunds is! Iterable) return 0;
  return refunds.whereType<Map>().fold<double>(0, (total, refund) {
    final status = refund['status'];
    if (!{'completed', 'processed', 'succeeded', 'refunded'}.contains(status)) {
      return total;
    }
    final refundAmount = _homeAmountInRupees(
      refund['amountPaise'] ?? refund['amountInr'] ?? refund['amount'],
      isPaise: refund['amountPaise'] != null,
    );
    return total + (refundAmount ?? 0);
  });
}

DateTime? _homeRecordDate(Object? value) => switch (value) {
  Timestamp timestamp => timestamp.toDate(),
  DateTime date => date,
  String string => DateTime.tryParse(string),
  _ => null,
};

class _CustomerFinancialOverview extends StatelessWidget {
  const _CustomerFinancialOverview({
    required this.customerId,
    required this.subscriptionsStream,
    required this.transactionsStream,
    required this.onQuickLink,
  });

  final String? customerId;
  final Stream<List<FirestoreDocument>>? subscriptionsStream;
  final Stream<List<FirestoreDocument>>? transactionsStream;
  final ValueChanged<CustomerQuickLink>? onQuickLink;

  @override
  Widget build(BuildContext context) {
    if (customerId == null ||
        subscriptionsStream == null ||
        transactionsStream == null) {
      return _summary(context, CustomerFinancialSummary.zero);
    }
    return StreamBuilder<List<FirestoreDocument>>(
      stream: subscriptionsStream,
      builder: (context, subscriptions) =>
          StreamBuilder<List<FirestoreDocument>>(
            stream: transactionsStream,
            builder: (context, transactions) {
              if (subscriptions.hasError || transactions.hasError) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: SubberryColors.paper,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: SubberryColors.line),
                  ),
                  child: const Text(
                    'Your financial overview could not be loaded. Open Transactions or Subscriptions to retry.',
                    style: TextStyle(color: SubberryColors.muted, fontSize: 11),
                  ),
                );
              }
              if (subscriptions.connectionState == ConnectionState.waiting ||
                  transactions.connectionState == ConnectionState.waiting) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              return _summary(
                context,
                CustomerFinancialSummary.fromDocuments(
                  subscriptions: subscriptions.data ?? const [],
                  transactions: transactions.data ?? const [],
                ),
              );
            },
          ),
    );
  }

  Widget _summary(BuildContext context, CustomerFinancialSummary summary) {
    final metrics = [
      (
        'Active Subscriptions',
        '${summary.activeSubscriptions}',
        Icons.card_membership_outlined,
        CustomerQuickLink.subscriptions,
      ),
      (
        'Monthly Commitment',
        '₹${summary.monthlyCommitmentInr}',
        Icons.calendar_month_outlined,
        CustomerQuickLink.subscriptions,
      ),
      (
        'Total Spent',
        '₹${summary.totalSpentInr}',
        Icons.account_balance_wallet_outlined,
        CustomerQuickLink.transactions,
      ),
      (
        'Total Saved',
        '₹${summary.totalSavedInr}',
        Icons.savings_outlined,
        CustomerQuickLink.transactions,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Your finances',
          style: TextStyle(
            color: SubberryColors.ink,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 9),
        LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = constraints.maxWidth < 310
                ? constraints.maxWidth
                : (constraints.maxWidth - 9) / 2;
            return Wrap(
              spacing: 9,
              runSpacing: 9,
              children: [
                for (final metric in metrics)
                  SizedBox(
                    width: itemWidth,
                    child: _FinancialMetricCard(
                      label: metric.$1,
                      value: metric.$2,
                      icon: metric.$3,
                      onTap: onQuickLink == null
                          ? null
                          : () => onQuickLink!(metric.$4),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _FinancialMetricCard extends StatelessWidget {
  const _FinancialMetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: SubberryColors.paper,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        constraints: const BoxConstraints(minHeight: 82),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: SubberryColors.line),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: SubberryColors.berry),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 9,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: SubberryColors.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _HomeCategories extends StatelessWidget {
  const _HomeCategories({
    required this.onCategorySelected,
    required this.onMore,
  });

  final ValueChanged<String> onCategorySelected;
  final VoidCallback onMore;

  static const _categories = [
    ('Pet Care', Icons.pets_outlined),
    ('Food & Dining', Icons.restaurant_outlined),
    ('Fitness', Icons.fitness_center_outlined),
    ('Salon & Grooming', Icons.content_cut_outlined),
    ('Health & Wellness', Icons.spa_outlined),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Explore Categories',
        style: TextStyle(
          color: SubberryColors.ink,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 83,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final category in _categories)
              _CategoryTile(
                label: category.$1,
                icon: category.$2,
                onTap: () => onCategorySelected(category.$1),
              ),
            _CategoryTile(
              label: 'More',
              icon: Icons.more_horiz_rounded,
              onTap: onMore,
            ),
          ],
        ),
      ),
    ],
  );
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 82,
    child: Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(15),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: SubberryColors.line),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: SubberryColors.berry, size: 19),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SubberryColors.ink,
                    fontSize: 8,
                    height: 1.1,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.onCart,
    required this.onNotifications,
    required this.onProfile,
  });

  final VoidCallback onCart;
  final VoidCallback onNotifications;
  final VoidCallback? onProfile;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const BrandLockup(compact: true),
        const Spacer(),
        AnimatedBuilder(
          animation: CustomerCartService.instance,
          builder: (context, _) {
            final count = CustomerCartService.instance.items.length;
            return IconButton(
              tooltip: 'Cart, $count items',
              onPressed: onCart,
              style: IconButton.styleFrom(
                backgroundColor: SubberryColors.lavender,
                foregroundColor: SubberryColors.berry,
                fixedSize: const Size(42, 42),
              ),
              icon: Badge(
                isLabelVisible: true,
                label: Text('$count'),
                child: const Icon(Icons.shopping_cart_outlined, size: 19),
              ),
            );
          },
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Notifications',
          onPressed: onNotifications,
          style: IconButton.styleFrom(
            backgroundColor: SubberryColors.lavender,
            foregroundColor: SubberryColors.berry,
            fixedSize: const Size(42, 42),
          ),
          icon: const Icon(Icons.notifications_none_rounded, size: 20),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Profile',
          onPressed: onProfile,
          style: IconButton.styleFrom(
            backgroundColor: SubberryColors.lavender,
            foregroundColor: SubberryColors.berry,
            fixedSize: const Size(42, 42),
          ),
          icon: const Icon(Icons.person_outline_rounded, size: 20),
        ),
      ],
    );
  }
}

class _HomeHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _HomeHeaderDelegate({
    required this.onCart,
    required this.onNotifications,
    required this.onProfile,
  });

  final VoidCallback onCart;
  final VoidCallback onNotifications;
  final VoidCallback? onProfile;

  @override
  double get minExtent => 62;

  @override
  double get maxExtent => 62;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => Container(
    alignment: Alignment.center,
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
    color: SubberryColors.canvas,
    child: _HomeHeader(
      onCart: onCart,
      onNotifications: onNotifications,
      onProfile: onProfile,
    ),
  );

  @override
  bool shouldRebuild(_HomeHeaderDelegate oldDelegate) =>
      onCart != oldDelegate.onCart ||
      onNotifications != oldDelegate.onNotifications ||
      onProfile != oldDelegate.onProfile;
}

class _HomeFeedTabs extends StatelessWidget {
  const _HomeFeedTabs({required this.selectedTab, required this.onSelected});

  final _HomeFeedTab selectedTab;
  final ValueChanged<_HomeFeedTab> onSelected;

  static const _labels = {
    _HomeFeedTab.newest: 'NEW',
    _HomeFeedTab.topPicks: 'TOP PICKS',
    _HomeFeedTab.trend: 'TREND',
    _HomeFeedTab.mostUsed: 'MOST USED',
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      children: _HomeFeedTab.values.indexed.expand((entry) {
        final index = entry.$1;
        final tab = entry.$2;
        return [
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              button: true,
              selected: tab == selectedTab,
              label: _labels[tab],
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: tab == selectedTab
                      ? SubberryColors.berry
                      : SubberryColors.lavender,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: InkWell(
                  onTap: () => onSelected(tab),
                  borderRadius: BorderRadius.circular(15),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Center(
                      child: Text(
                        _labels[tab]!,
                        style: TextStyle(
                          color: tab == selectedTab
                              ? Colors.white
                              : SubberryColors.berry,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: .55,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ];
      }).toList(),
    );
  }
}
