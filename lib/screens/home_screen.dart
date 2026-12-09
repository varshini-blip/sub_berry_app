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
    this.onBusinessBag,
    this.onBusinessDiscounts,
    required this.onNotifications,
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
    this.onCustomerQuickLink,
    this.isBusinessAccount = false,
  });

  final String? userName;
  final VoidCallback onSearch;
  final ValueChanged<String> onCategorySelected;
  final VoidCallback onCart;
  final ValueChanged<Business>? onBusinessBag;
  final ValueChanged<Business>? onBusinessDiscounts;
  final VoidCallback onNotifications;
  final VoidCallback? onProfile;
  final Stream<List<Business>>? businessesStream;
  final Stream<List<Business>>? trendingBusinessesStream;
  final VoidCallback? onRetryBusinesses;
  final VoidCallback? onRetryTrendingBusinesses;
  final String? customerId;
  final CustomerBusinessUsageLoader? customerUsageLoader;
  final CustomerBusinessesLoader? customerBusinessesLoader;
  final Stream<FirestoreDocument?>? basicMembershipStream;
  final Stream<List<FirestoreDocument>>? customerSubscriptionsStream;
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
    _listenToMembership(_createMembershipStream());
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
      _listenToMembership(_createMembershipStream());
    }
    if (oldWidget.customerId != widget.customerId ||
        oldWidget.customerUsageLoader != widget.customerUsageLoader ||
        oldWidget.customerBusinessesLoader != widget.customerBusinessesLoader ||
        oldWidget.isBusinessAccount != widget.isBusinessAccount) {
      _customerActivityGeneration++;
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

  Widget _businessFeed() {
    return switch (_selectedTab) {
      _HomeFeedTab.newest => _businessFeedState(
        businesses: _liveBusinesses,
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

  Widget _mostUsedFeed() {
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
      return SliverToBoxAdapter(
        child: Padding(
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
      );
    }
    return _businessFeedState(
      businesses: _mostUsedBusinesses,
      badge: 'MOST LOVED',
      isLoading: false,
      emptyMessage: "You haven't used any businesses yet. Explore NEW and TREND to discover businesses!",
      showPlanAction: true,
    );
  }

  Widget _businessFeedState({
    required List<Business> businesses,
    String? badge,
    required bool isLoading,
    required String emptyMessage,
    Object? error,
    VoidCallback? onRetry,
    String Function(Object error)? errorMessageBuilder,
    bool showPlanAction = false,
  }) {
    if (isLoading) return _loadingFeed();
    if (error != null) {
      return SliverToBoxAdapter(
        child: Padding(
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
      );
    }
    if (businesses.isEmpty) return _emptyFeed(emptyMessage);
    final now = DateTime.now();
    return SliverList.separated(
      itemCount: businesses.length,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final business = businesses[index];
        final hasMembership = _membershipRecords.any(
          (record) =>
              hasActiveBusinessMembership(record.data, business.id, now),
        );
        return BusinessFeedCard(
          key: ValueKey(business.id),
          business: business,
          badge: badge,
          showMemberBenefits: hasMembership,
          planActionLabel: hasMembership ? 'My Discounts' : 'Berry It',
          onChoosePlan:
              showPlanAction &&
                  (!hasMembership ||
                      widget.onBusinessDiscounts != null ||
                      widget.onCustomerQuickLink != null)
              ? () => _addBusinessBasicToCart(business)
              : null,
        );
      },
    );
  }

  Future<void> _addBusinessBasicToCart(Business business) async {
    final now = DateTime.now();
    if (_membershipRecords.any(
      (record) => hasActiveBusinessMembership(record.data, business.id, now),
    )) {
      final openDiscounts = widget.onBusinessDiscounts;
      if (openDiscounts != null) {
        openDiscounts(business);
      } else {
        widget.onCustomerQuickLink?.call(CustomerQuickLink.discounts);
      }
      return;
    }
    final openPlans = widget.onBusinessBag;
    if (openPlans != null) openPlans(business);
    return;

    /* Retired legacy global subscription cart flow.
       This remains commented while the old source is removed in a follow-up.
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
          content: Text(
            'Add the ₹100 Basic Subscription for ${business.name}.',
          ),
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
    final isDuplicate = result == CustomerCartAddResult.duplicate;
    final message = switch (result) {
      CustomerCartAddResult.added ||
      CustomerCartAddResult.replaced => '${business.name} added to your cart.',
      CustomerCartAddResult.duplicate =>
        '${business.name} is in your Berry Bag.',
      _ => 'Could not add this subscription. Please try again.',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: isDuplicate
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Already Picked!',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(message),
                  ],
                )
              : Text(message),
          persist: false,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 76),
          action: SnackBarAction(
            label: isDuplicate ? 'Open Bag' : 'View Cart',
            onPressed: () {
              final openBag = widget.onBusinessBag;
              if (openBag != null) {
                openBag(business);
              } else {
                widget.onCart();
              }
            },
          ),
        ),
      );
  }

  */
  }

  Widget _loadingFeed() => const SliverToBoxAdapter(
    child: Padding(
      padding: EdgeInsets.symmetric(vertical: 36),
      child: Center(
        child: CircularProgressIndicator(color: SubberryColors.action),
      ),
    ),
  );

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

  Widget _emptyFeed(String message) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Text(
        message,
        style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
      ),
    ),
  );

  String get _sectionTitle => switch (_selectedTab) {
    _HomeFeedTab.newest => 'New around you',
    _HomeFeedTab.topPicks => 'Top picks',
    _HomeFeedTab.trend => 'Trending Perks',
    _HomeFeedTab.mostUsed => 'Most loved',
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
    return ColoredBox(
      color: SubberryColors.canvas,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _HomeHeaderDelegate(
                extraExtent: (MediaQuery.textScalerOf(context).scale(44) - 44)
                    .clamp(0.0, double.infinity)
                    .toDouble(),
                displayName: _displayName,
                onCart: widget.onCart,
                onNotifications: widget.onNotifications,
                onProfile: widget.onProfile,
                onSearch: widget.onSearch,
                onFilter: _showFilters,
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                SubberryStyles.pageInset,
                8,
                SubberryStyles.pageInset,
                16,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          color: SubberryColors.action,
                          size: 16,
                        ),
                        const SizedBox(width: 3),
                        const Flexible(
                          child: Text(
                            subberryDefaultLocation,
                            style: TextStyle(
                              color: SubberryColors.action,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _HomeCategories(
                      onCategorySelected: widget.onCategorySelected,
                      onMore: widget.onSearch,
                    ),
                    if (!widget.isBusinessAccount) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: widget.onCustomerQuickLink == null
                            ? null
                            : () => widget.onCustomerQuickLink!(
                                CustomerQuickLink.discounts,
                              ),
                        icon: const Icon(Icons.local_offer_outlined, size: 17),
                        label: const Text('My Discounts'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            DecoratedSliver(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: SubberryColors.line)),
              ),
              sliver: SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  SubberryStyles.pageInset,
                  16,
                  SubberryStyles.pageInset,
                  24,
                ),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _HomeFeedTabs(
                              selectedTab: _selectedTab,
                              onSelected: _selectFeedTab,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              _sectionTitle,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ],
                        ),
                      ),
                    ),
                    _businessFeed(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeCategories extends StatelessWidget {
  const _HomeCategories({
    required this.onCategorySelected,
    required this.onMore,
  });

  final ValueChanged<String> onCategorySelected;
  final VoidCallback onMore;

  static const _featuredCategories = [
    'Pet Care',
    'Food & Dining',
    'Fitness',
    'Salon & Grooming',
    'Health & Wellness',
    'Retail and Shopping',
    'Caf\u00e9s',
    'More',
  ];

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final categories = {
      for (final category in businessCategories) category.name: category,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Explore Categories',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final tileWidth = (constraints.maxWidth / 4 - 6).clamp(
              78.0 * textScale.clamp(1.0, 2.0),
              120.0 * textScale.clamp(1.0, 2.0),
            );
            return SizedBox(
              height: 70 + 42 * textScale,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _featuredCategories.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final label = _featuredCategories[index];
                  final category = categories[label]!;
                  return SizedBox(
                    width: tileWidth,
                    child: _CategoryTile(
                      category: category,
                      onTap: label == 'More'
                          ? onMore
                          : () => onCategorySelected(label),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.onTap});

  final BusinessCategory category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: SubberryColors.paper,
    shape: SubberryStyles.cardShape,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(3, 13, 3, 6),
        child: Column(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: SubberryColors.selection,
                borderRadius: BorderRadius.all(
                  Radius.circular(SubberryStyles.controlRadius),
                ),
              ),
              child: CategoryArtwork(category: category.name, size: 48),
            ),
            const SizedBox(height: 7),
            Flexible(
              child: Text(
                category.name,
                maxLines: 3,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SubberryColors.ink,
                  fontSize: 12,
                  height: 1.05,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.displayName,
    required this.onCart,
    required this.onNotifications,
    required this.onProfile,
  });

  final String displayName;
  final VoidCallback onCart;
  final VoidCallback onNotifications;
  final VoidCallback? onProfile;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Profile',
          onPressed: onProfile,
          style: IconButton.styleFrom(
            backgroundColor: SubberryColors.selection,
            foregroundColor: SubberryColors.action,
            fixedSize: const Size(42, 42),
          ),
          icon: const Icon(Icons.person_outline_rounded, size: 20),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: BrandLockup(compact: true, showMark: false),
                ),
                Text(
                  'Hi, $displayName!',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        AnimatedBuilder(
          animation: CustomerCartService.instance,
          builder: (context, _) {
            final count = CustomerCartService.instance.items.length;
            return IconButton(
              tooltip: 'Cart, $count items',
              onPressed: onCart,
              style: IconButton.styleFrom(
                backgroundColor: SubberryColors.selection,
                foregroundColor: SubberryColors.action,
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
            backgroundColor: SubberryColors.selection,
            foregroundColor: SubberryColors.action,
            fixedSize: const Size(42, 42),
          ),
          icon: const Icon(Icons.notifications_none_rounded, size: 20),
        ),
      ],
    );
  }
}

class _HomeHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _HomeHeaderDelegate({
    required this.extraExtent,
    required this.displayName,
    required this.onCart,
    required this.onNotifications,
    required this.onProfile,
    required this.onSearch,
    required this.onFilter,
  });

  final String displayName;
  final double extraExtent;
  final VoidCallback onCart;
  final VoidCallback onNotifications;
  final VoidCallback? onProfile;
  final VoidCallback onSearch;
  final VoidCallback onFilter;

  @override
  double get minExtent => 132 + extraExtent;

  @override
  double get maxExtent => minExtent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => Material(
    color: SubberryColors.canvas,
    elevation: overlapsContent ? 2 : 0,
    shadowColor: SubberryColors.selectionBorder,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        SubberryStyles.pageInset,
        4,
        SubberryStyles.pageInset,
        8,
      ),
      child: Column(
        children: [
          _HomeHeader(
            displayName: displayName,
            onCart: onCart,
            onNotifications: onNotifications,
            onProfile: onProfile,
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: SearchField(
                enabled: false,
                hintText: 'Search businesses',
                onTap: onSearch,
                onFilterTap: onFilter,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  bool shouldRebuild(_HomeHeaderDelegate oldDelegate) =>
      extraExtent != oldDelegate.extraExtent ||
      displayName != oldDelegate.displayName ||
      onCart != oldDelegate.onCart ||
      onNotifications != oldDelegate.onNotifications ||
      onProfile != oldDelegate.onProfile ||
      onSearch != oldDelegate.onSearch ||
      onFilter != oldDelegate.onFilter;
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        // Leave part of the last tab offscreen while keeping the first three visible.
        width: (constraints.maxWidth + 44)
            .clamp(369.0, double.infinity)
            .toDouble(),
        child: _buildTabRow(),
      ),
    ),
  );

  Widget _buildTabRow() {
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
                decoration: ShapeDecoration(
                  color: tab == selectedTab
                      ? SubberryColors.selection
                      : SubberryColors.paper,
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: tab == selectedTab
                          ? SubberryColors.selectionBorder
                          : SubberryColors.line,
                    ),
                  ),
                ),
                child: InkWell(
                  onTap: () => onSelected(tab),
                  customBorder: const StadiumBorder(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Center(
                      child: Text(
                        _labels[tab]!,
                        style: TextStyle(
                          color: tab == selectedTab
                              ? SubberryColors.action
                              : SubberryColors.muted,
                          fontSize: SubberryNavigationBar.labelFontSize,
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
