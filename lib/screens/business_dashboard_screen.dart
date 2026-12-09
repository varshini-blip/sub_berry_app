import 'dart:async';
import 'dart:ui';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../models/business_access.dart';
import '../models/business_management.dart';
import '../services/firestore_repository.dart';
import '../widgets/brand_components.dart';
import 'business_account_screen.dart';
import 'business_customers_screen.dart';
import 'business_module_components.dart';
import 'business_profile_screen.dart';
import 'business_subscriptions_screen.dart';

enum BusinessSection {
  overview('Overview', Icons.space_dashboard_rounded),
  customers('Customers', Icons.people_alt_outlined),
  membershipPlans('Plans', Icons.card_membership_rounded),
  businessProfile('Business Profile', Icons.storefront_outlined);

  const BusinessSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

class BusinessDashboardScreen extends StatefulWidget {
  const BusinessDashboardScreen({
    super.key,
    required this.access,
    required this.onSwitchToCustomer,
    required this.onSignOut,
    this.userName,
    this.userEmail,
    this.userPhoneNumber,
    this.onEditRegistration,
    this.repository,
  });

  final BusinessAccess access;
  final VoidCallback onSwitchToCustomer;
  final Future<void> Function() onSignOut;
  final String? userName;
  final String? userEmail;
  final String? userPhoneNumber;
  final ValueChanged<Map<String, dynamic>>? onEditRegistration;
  final FirestoreRepository? repository;

  @override
  State<BusinessDashboardScreen> createState() =>
      _BusinessDashboardScreenState();
}

class _BusinessDashboardScreenState extends State<BusinessDashboardScreen> {
  final _sectionHistory = [BusinessSection.overview];
  late final PageController _pageController;
  BusinessSection get _selectedSection => _sectionHistory.last;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _selectSection(BusinessSection section) {
    if (_selectedSection == section) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      if (section == BusinessSection.overview) _sectionHistory.clear();
      _sectionHistory.add(section);
    });
    final targetIndex = _primarySections.indexOf(section);
    if (targetIndex >= 0) _syncPrimaryPage(targetIndex, animate: true);
  }

  void _syncPrimaryPage(int index, {required bool animate}) {
    if (!_pageController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncPrimaryPage(index, animate: false);
      });
      return;
    }
    if (_pageController.page?.round() == index) return;
    if (animate) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } else {
      _pageController.jumpToPage(index);
    }
  }

  void _backToPreviousSection() {
    if (_sectionHistory.length < 2) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(_sectionHistory.removeLast);
    final targetIndex = _primarySections.indexOf(_selectedSection);
    if (targetIndex >= 0) _syncPrimaryPage(targetIndex, animate: false);
  }

  void _openAccountProfile() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => BusinessAccountScreen(
          name: widget.userName,
          email: widget.userEmail,
          phoneNumber: widget.userPhoneNumber,
          roleLabel: widget.access.roleLabel,
          businessId: widget.access.businessId,
          onSignOut: widget.onSignOut,
        ),
      ),
    );
  }

  bool get _canManageBusiness =>
      widget.access.role == BusinessRole.owner ||
      widget.access.role == BusinessRole.admin ||
      widget.access.role == BusinessRole.manager;

  static const _primarySections = [
    BusinessSection.overview,
    BusinessSection.customers,
    BusinessSection.membershipPlans,
  ];

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _primarySections.indexOf(_selectedSection);
    return PopScope<Object?>(
      canPop: _selectedSection == BusinessSection.overview,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToPreviousSection();
      },
      child: Scaffold(
        backgroundColor: SubberryColors.canvas,
        extendBody: true,
        body: Padding(
          padding: const EdgeInsets.only(
            bottom: SubberryStyles.floatingNavigationClearance,
          ),
          child: SafeArea(
            bottom: false,
            child: _selectedSection == BusinessSection.businessProfile
                ? BusinessProfileScreen(
                  key: const ValueKey(BusinessSection.businessProfile),
                  businessId: widget.access.businessId,
                  onBack: _backToPreviousSection,
                  repository: widget.repository,
                  onEditDetails: widget.access.role == BusinessRole.owner
                      ? widget.onEditRegistration
                      : null,
                )
                : PageView(
                  controller: _pageController,
                  physics: const BouncingScrollPhysics(),
                  onPageChanged: (index) =>
                      _selectSection(_primarySections[index]),
                  children: [
                    _BusinessOverview(
                      key: const ValueKey('business-overview'),
                      roleLabel: widget.access.roleLabel,
                      businessId: widget.access.businessId,
                      onNavigate: _selectSection,
                      onSwitchToCustomer: widget.onSwitchToCustomer,
                      onOpenProfile: _openAccountProfile,
                      repository: widget.repository ?? FirestoreRepository.instance,
                    ),
                    BusinessCustomersScreen(
                      key: const ValueKey('business-customers'),
                      businessId: widget.access.businessId,
                    ),
                    BusinessSubscriptionsScreen(
                      key: const ValueKey('business-plans'),
                      onSwitchToCustomer: widget.onSwitchToCustomer,
                      businessId: widget.access.businessId,
                      plansOnly: true,
                      canManage: _canManageBusiness,
                    ),
                  ],
                  ),
          ),
        ),
        bottomNavigationBar: _BusinessFloatingNavigationBar(
          selectedIndex: selectedIndex < 0 ? 0 : selectedIndex,
          sections: _primarySections,
          onSelected: (index) => _selectSection(_primarySections[index]),
        ),
      ),
    );
  }
}

class _BusinessFloatingNavigationBar extends StatelessWidget {
  const _BusinessFloatingNavigationBar({
    required this.selectedIndex,
    required this.sections,
    required this.onSelected,
  });

  final int selectedIndex;
  final List<BusinessSection> sections;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: SizedBox(
        height: 64,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(44),
                boxShadow: [
                  BoxShadow(
                    color: SubberryColors.ink.withValues(alpha: .10),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(44),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: SubberryColors.paper.withValues(alpha: .82),
                      borderRadius: BorderRadius.circular(44),
                      border: Border.all(
                        color: SubberryColors.paper.withValues(alpha: .72),
                      ),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: Row(
                        children: List.generate(sections.length, (index) {
                          final section = sections[index];
                          final selected = selectedIndex == index;
                          return Expanded(
                            child: Semantics(
                              button: true,
                              selected: selected,
                              label: section.label,
                              onTap: () => onSelected(index),
                              child: InkWell(
                                onTap: () => onSelected(index),
                                borderRadius: BorderRadius.circular(24),
                                excludeFromSemantics: true,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 7,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 240,
                                        ),
                                        curve: Curves.easeOutCubic,
                                        width: 44,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? SubberryColors.selection
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                        ),
                                        child: AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          transitionBuilder:
                                              (child, animation) =>
                                                  ScaleTransition(
                                                    scale: animation,
                                                    child: child,
                                                  ),
                                          child: Icon(
                                            section.icon,
                                            key: ValueKey(
                                              '${section.name}-$selected',
                                            ),
                                            size: 21,
                                            weight: 700,
                                            color: selected
                                                ? SubberryColors.action
                                                : SubberryColors.muted,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      AnimatedDefaultTextStyle(
                                        duration: const Duration(
                                          milliseconds: 180,
                                        ),
                                        style: TextStyle(
                                          color: selected
                                              ? SubberryColors.action
                                              : SubberryColors.muted,
                                          fontFamily: 'Inter',
                                          fontSize: 10,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                        child: Text(
                                          section.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BusinessOverview extends StatefulWidget {
  const _BusinessOverview({
    super.key,
    required this.roleLabel,
    required this.businessId,
    required this.onNavigate,
    required this.onSwitchToCustomer,
    required this.onOpenProfile,
    required this.repository,
  });

  final String roleLabel;
  final String? businessId;
  final ValueChanged<BusinessSection> onNavigate;
  final VoidCallback onSwitchToCustomer;
  final VoidCallback onOpenProfile;
  final FirestoreRepository repository;

  @override
  State<_BusinessOverview> createState() => _BusinessOverviewState();
}

class _BusinessOverviewState extends State<_BusinessOverview> {
  StreamSubscription<FirestoreDocument?>? _businessListener;
  StreamSubscription<List<FirestoreDocument>>? _subscriptionsListener;
  StreamSubscription<List<FirestoreDocument>>? _transactionsListener;
  StreamSubscription<List<FirestoreDocument>>? _customersListener;
  final Set<String> _receivedSources = {};
  final Map<String, String> _errors = {};
  FirestoreDocument? _business;
  List<FirestoreDocument>? _subscriptions;
  List<FirestoreDocument>? _transactions;
  List<FirestoreDocument>? _customers;
  int _pendingSources = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _watchData(notify: false);
  }

  @override
  void didUpdateWidget(covariant _BusinessOverview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) _watchData();
  }

  @override
  void dispose() {
    unawaited(_businessListener?.cancel());
    unawaited(_subscriptionsListener?.cancel());
    unawaited(_transactionsListener?.cancel());
    unawaited(_customersListener?.cancel());
    super.dispose();
  }

  void _retry() => _watchData();

  void _watchData({bool notify = true}) {
    unawaited(_businessListener?.cancel());
    unawaited(_subscriptionsListener?.cancel());
    unawaited(_transactionsListener?.cancel());
    unawaited(_customersListener?.cancel());

    _business = null;
    _subscriptions = null;
    _transactions = null;
    _customers = null;
    _errors.clear();
    _receivedSources.clear();
    _pendingSources = 4;
    _loading = true;
    if (notify && mounted) setState(() {});

    final id = widget.businessId;
    if (id == null || id.trim().isEmpty) {
      _loading = false;
      _errors['Business access'] =
          'This account has no verified business workspace claim.';
      if (notify && mounted) setState(() {});
      return;
    }

    final repository = widget.repository;
    _businessListener = repository
        .watchBusinessRecord(id)
        .listen(
          (record) => _receive('Business profile', () {
            _business = record;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Business profile', error, stackTrace),
        );
    _subscriptionsListener = repository
        .watchBusinessSubscriptions(id)
        .listen(
          (records) => _receive('Subscriptions', () {
            _subscriptions = records;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Subscriptions', error, stackTrace),
        );
    _transactionsListener = repository
        .watchBusinessTransactions(id)
        .listen(
          (records) => _receive('Transactions', () {
            _transactions = records;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Transactions', error, stackTrace),
        );
    _customersListener = repository
        .watchBusinessCustomers(id)
        .listen(
          (records) => _receive('Customers', () {
            _customers = records;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Customers', error, stackTrace),
        );
  }

  void _receive(String source, VoidCallback update) {
    if (!mounted) return;
    setState(() {
      update();
      _errors.remove(source);
      _finishInitialRead(source);
    });
  }

  void _fail(String source, Object error, StackTrace stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'Subberry business dashboard · $source',
      ),
    );
    if (!mounted) return;
    setState(() {
      _errors[source] = error is FirebaseException
          ? 'Firebase ${error.code}: ${error.message ?? 'No additional details.'}'
          : error.toString();
      _finishInitialRead(source);
    });
  }

  void _finishInitialRead(String source) {
    if (!_receivedSources.add(source)) return;
    _pendingSources--;
    if (_pendingSources == 0) _loading = false;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.businessId == null || widget.businessId!.trim().isEmpty) {
      return const _OverviewMessage(
        title: 'Business workspace unavailable',
        message: 'Sign in with an account that has valid business access.',
      );
    }
    if (_loading) {
      return _BusinessOverviewLoading(roleLabel: widget.roleLabel);
    }
    return _buildDashboard(
      context,
      _BusinessOverviewData(
        business: _business,
        subscriptions: _subscriptions,
        transactions: _transactions,
        customers: _customers,
        errors: Map.unmodifiable(_errors),
      ),
    );
  }

  Widget _buildDashboard(BuildContext context, _BusinessOverviewData data) {
    final rawSubscriptions = data.subscriptions ?? const <FirestoreDocument>[];
    final rawTransactions = data.transactions ?? const <FirestoreDocument>[];
    final rawCustomers = data.customers ?? const <FirestoreDocument>[];
    final subscriptions = rawSubscriptions
        .map(
          (document) => BusinessSubscription.fromFirestore(
            id: document.id,
            data: document.data,
          ),
        )
        .toList();
    final transactions = rawTransactions
        .map(
          (document) => BusinessTransaction.fromFirestore(
            id: document.id,
            data: document.data,
          ),
        )
        .toList();
    final revenueTransactions = transactions
        .where(
          (transaction) =>
              transaction.status == TransactionStatus.successful ||
              transaction.status == TransactionStatus.partiallyRefunded ||
              transaction.status == TransactionStatus.refunded,
        )
        .toList();
    final successfulTransactions = transactions
        .where(
          (transaction) => transaction.status == TransactionStatus.successful,
        )
        .toList();
    final revenue = revenueTransactions.fold<int>(
      0,
      (total, transaction) => total + transaction.netRevenue,
    );
    final discounts = successfulTransactions.fold<int>(
      0,
      (total, transaction) => total + transaction.discount,
    );
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final todayRevenue = transactions.fold<int>(
      0,
      (total, transaction) =>
          total + transaction.revenueDuring(todayStart, tomorrow),
    );
    final monthStart = DateTime(now.year, now.month);
    final monthRevenue = transactions.fold<int>(
      0,
      (total, transaction) =>
          total + transaction.revenueDuring(monthStart, tomorrow),
    );
    final recentStart = now.subtract(const Duration(days: 30));
    final newSubscriberIds = rawSubscriptions
        .where((document) {
          final date = _overviewDate(
            document.data['startedAt'] ?? document.data['createdAt'],
          );
          return date != null &&
              !date.isBefore(recentStart) &&
              _isConfirmedSubscription(document.data) &&
              document.data['isRenewal'] != true &&
              document.data['type'] != 'renewal';
        })
        .map(_membershipCustomerId)
        .toSet();
    final newSubscribers = newSubscriberIds.length;
    final renewals = rawSubscriptions.where((document) {
      final value = document.data;
      final subscriptionStatus = _normalizedStatus(
        value['subscriptionStatus'] ?? value['status'],
      );
      final paymentStatus = _normalizedStatus(value['paymentStatus']);
      final confirmed =
          paymentStatus == 'success' ||
          paymentStatus == 'successful' ||
          paymentStatus == 'captured' ||
          paymentStatus == 'paid' ||
          subscriptionStatus == 'active';
      return confirmed &&
          (value['isRenewal'] == true || value['type'] == 'renewal');
    }).length;
    final cancelledRecently = rawSubscriptions.where((document) {
      final date = _overviewDate(
        document.data['cancelledAt'] ?? document.data['cancellationDate'],
      );
      return _normalizedStatus(
                document.data['subscriptionStatus'] ?? document.data['status'],
              ) ==
              'cancelled' &&
          date != null &&
          !date.isBefore(recentStart);
    }).length;
    final activeSubscriptions = rawSubscriptions
        .where((document) => _isCurrentlyActiveSubscription(document, now))
        .toList();
    final activeMemberCount = activeSubscriptions
        .map(_membershipCustomerId)
        .toSet()
        .length;
    final expiringSoon = activeSubscriptions.where((document) {
      final expiry = _subscriptionExpiry(document.data);
      return expiry != null &&
          !expiry.isBefore(now) &&
          expiry.isBefore(now.add(const Duration(days: 30)));
    }).length;
    final averageBill = successfulTransactions.isEmpty
        ? null
        : (successfulTransactions.fold<int>(
                    0,
                    (total, transaction) => total + transaction.billAmount,
                  ) /
                  successfulTransactions.length)
              .round();
    final discountTransactions = successfulTransactions
        .where((transaction) => transaction.discount > 0)
        .length;
    final planDistribution = <String, int>{};
    for (final document in rawSubscriptions) {
      final plan = (document.data['planName'] ?? document.data['planId'])
          ?.toString()
          .trim();
      if (plan != null && plan.isNotEmpty) {
        planDistribution.update(
          plan,
          (amount) => amount + 1,
          ifAbsent: () => 1,
        );
      }
    }
    final membershipStatusCounts = {
      'Active': activeSubscriptions.length,
      'Expired': subscriptions
          .where((item) => item.status == SubscriptionStatus.expired)
          .length,
      'Cancelled': subscriptions
          .where((item) => item.status == SubscriptionStatus.cancelled)
          .length,
      'Pending': subscriptions
          .where((item) => item.status == SubscriptionStatus.pending)
          .length,
    };
    final planDistributionMessage = planDistribution.isEmpty
        ? 'No plan records'
        : planDistribution.entries
              .map((entry) => '${entry.key} (${entry.value})')
              .join(' · ');
    final membershipPerformanceMessage = data.subscriptions == null
        ? 'Membership status and plan data are unavailable.'
        : [
            'Active memberships ${membershipStatusCounts['Active']} · '
                'Expired ${membershipStatusCounts['Expired']} · '
                'Cancelled ${membershipStatusCounts['Cancelled']} · '
                'Pending ${membershipStatusCounts['Pending']}',
            'Plans: $planDistributionMessage',
          ].join('\n');
    final metrics = [
      _MetricData(
        'Total revenue',
        Icons.account_balance_wallet_outlined,
        data.transactions == null
            ? 'Unavailable'
            : formatBusinessCurrency(revenue),
      ),
      _MetricData(
        'Revenue today',
        Icons.today_rounded,
        data.transactions == null
            ? 'Unavailable'
            : formatBusinessCurrency(todayRevenue),
      ),
      _MetricData(
        'Revenue this month',
        Icons.calendar_month_rounded,
        data.transactions == null
            ? 'Unavailable'
            : formatBusinessCurrency(monthRevenue),
      ),
      _MetricData(
        'Active members',
        Icons.card_membership_outlined,
        data.subscriptions == null ? 'Unavailable' : '$activeMemberCount',
      ),
      _MetricData(
        'Total customers',
        Icons.people_alt_outlined,
        data.customers == null ? 'Unavailable' : '${rawCustomers.length}',
      ),
      _MetricData(
        'New subscribers · 30 days',
        Icons.person_add_alt_1_rounded,
        data.subscriptions == null ? 'Unavailable' : '$newSubscribers',
      ),
      _MetricData(
        'Membership renewals',
        Icons.autorenew_rounded,
        data.subscriptions == null ? 'Unavailable' : '$renewals',
      ),
      _MetricData(
        'Cancelled · 30 days',
        Icons.event_busy_rounded,
        data.subscriptions == null ? 'Unavailable' : '$cancelledRecently',
      ),
      _MetricData(
        'Expiring · 30 days',
        Icons.schedule_rounded,
        data.subscriptions == null ? 'Unavailable' : '$expiringSoon',
      ),
      _MetricData(
        'Total transactions',
        Icons.receipt_long_rounded,
        data.transactions == null ? 'Unavailable' : '${transactions.length}',
      ),
      _MetricData(
        'Discounts given',
        Icons.local_offer_outlined,
        data.transactions == null
            ? 'Unavailable'
            : formatBusinessCurrency(discounts),
      ),
      _MetricData(
        'Discount redemptions',
        Icons.redeem_rounded,
        data.transactions == null ? 'Unavailable' : '$discountTransactions',
      ),
      _MetricData(
        'Average bill value',
        Icons.receipt_outlined,
        data.transactions == null
            ? 'Unavailable'
            : averageBill == null
            ? formatBusinessCurrency(0)
            : formatBusinessCurrency(averageBill),
      ),
    ];

    return CustomScrollView(
      key: const ValueKey('overview-scroll'),
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
          sliver: SliverList.list(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: BrandLockup(compact: true),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Profile',
                    onPressed: widget.onOpenProfile,
                    icon: const Icon(Icons.person_outline_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 27),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.storefront_rounded,
                          size: 19,
                          color: SubberryColors.action,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          widget.roleLabel.toUpperCase(),
                          style: const TextStyle(
                            color: SubberryColors.muted,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Your business,\nat a glance.',
                      style: TextStyle(
                        color: SubberryColors.ink,
                        fontSize: 27,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.7,
                        height: 1.12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 23),
              const _SectionHeader(
                title: 'Business overview',
                subtitle: 'Summary from this business’s Firestore records',
              ),
              if (data.business != null) ...[
                const SizedBox(height: 12),
                _BusinessIdentityCard(
                  document: data.business!,
                  onTap: () =>
                      widget.onNavigate(BusinessSection.businessProfile),
                ),
              ],
              if (data.errors.isNotEmpty) ...[
                const SizedBox(height: 12),
                _BusinessDataWarning(errors: data.errors, onRetry: _retry),
              ] else if (data.business == null) ...[
                const SizedBox(height: 12),
                _BusinessDataWarning(
                  errors: const {
                    'Business profile': 'No businesses/{businessId} document exists for the businessId claim.',
                  },
                  onRetry: _retry,
                ),
              ],
              const SizedBox(height: 13),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 520 ? 3 : 2;
                  final width =
                      (constraints.maxWidth - (columns - 1) * 11) / columns;
                  return Wrap(
                    spacing: 11,
                    runSpacing: 11,
                    children: [
                      for (final metric in metrics)
                        SizedBox(
                          width: width,
                          child: _MetricCard(metric: metric),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 23),
              _AnalyticsSummary(
                title: 'Revenue analytics',
                icon: Icons.trending_up_rounded,
                message: data.transactions == null
                    ? 'Transaction analytics unavailable: ${data.errors['Transactions'] ?? 'Retry to load records.'}'
                    : '${successfulTransactions.length} successful transactions · '
                          '${formatBusinessCurrency(revenue)} revenue · '
                          '${formatBusinessCurrency(discounts)} discounts given.',
              ),
              const SizedBox(height: 12),
              _AnalyticsSummary(
                title: 'Membership growth',
                icon: Icons.auto_graph_rounded,
                message: data.subscriptions == null
                    ? 'Membership analytics unavailable: ${data.errors['Subscriptions'] ?? 'Retry to load records.'}'
                    : '$activeMemberCount active members · '
                          '$newSubscribers new starts in the last 30 days.',
              ),
              const SizedBox(height: 12),
              _AnalyticsSummary(
                title: 'Membership performance',
                icon: Icons.card_membership_outlined,
                message: membershipPerformanceMessage,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BusinessOverviewLoading extends StatelessWidget {
  const _BusinessOverviewLoading({required this.roleLabel});

  final String roleLabel;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    physics: const BouncingScrollPhysics(),
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
        sliver: SliverList.list(
          children: [
            const Row(children: [BrandLockup(compact: true)]),
            const SizedBox(height: 27),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    roleLabel.toUpperCase(),
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Your business,\nat a glance.',
                    style: TextStyle(
                      color: SubberryColors.ink,
                      fontSize: 27,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.7,
                      height: 1.12,
                    ),
                  ),
                  const SizedBox(height: 13),
                  const Text(
                    'Loading live business records…',
                    style: TextStyle(color: SubberryColors.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _BusinessOverviewData {
  const _BusinessOverviewData({
    required this.business,
    required this.subscriptions,
    required this.transactions,
    required this.customers,
    this.errors = const {},
  });

  final FirestoreDocument? business;
  final List<FirestoreDocument>? subscriptions;
  final List<FirestoreDocument>? transactions;
  final List<FirestoreDocument>? customers;
  final Map<String, String> errors;
}

class _BusinessIdentityCard extends StatelessWidget {
  const _BusinessIdentityCard({required this.document, required this.onTap});

  final FirestoreDocument document;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final data = document.data;
    final business = Business.fromFirestore(id: document.id, data: data);
    final details = <String>[];
    _addDetail(details, 'Category', data['category']);
    _addDetail(details, 'Location', data['address']);
    _addDetail(details, 'Email', data['contactEmail']);
    _addDetail(details, 'Phone', data['phone']);
    _addDetail(details, 'Verification', data['verificationStatus']);
    _addDetail(details, 'Approval', data['approvalStatus']);
    _addDetail(details, 'Status', data['status']);
    if (data['published'] is bool) {
      details.add(
        'Publication: ${data['published'] == true ? 'Published' : 'Unpublished'}',
      );
    }
    final createdAt = _createdAt(data['createdAt']);
    if (createdAt != null) {
      details.add('Created: ${formatBusinessDate(createdAt)}');
    }
    final about = data['about'];

    return Material(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            border: Border.all(color: SubberryColors.line),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  BusinessPhoto(
                    business: business,
                    width: 76,
                    height: 76,
                    radius: BorderRadius.circular(14),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          business.name.isEmpty
                              ? 'Business name not provided'
                              : business.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SubberryColors.ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (details.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            details.take(2).join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SubberryColors.muted,
                              fontSize: 11,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: SubberryColors.muted,
                  ),
                ],
              ),
              if (about is String && about.trim().isNotEmpty) ...[
                const SizedBox(height: 11),
                Text(
                  about.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SubberryColors.muted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
              if (details.length > 2) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 5,
                  children: [
                    for (final detail in details.skip(2))
                      Text(
                        detail,
                        style: const TextStyle(
                          color: SubberryColors.muted,
                          fontSize: 10,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static void _addDetail(List<String> details, String label, Object? value) {
    if (value is String && value.trim().isNotEmpty) {
      details.add('$label: ${value.trim()}');
    }
  }

  static DateTime? _createdAt(Object? value) => switch (value) {
    Timestamp timestamp => timestamp.toDate(),
    DateTime date => date,
    String string => DateTime.tryParse(string),
    _ => null,
  };
}

class _BusinessDataWarning extends StatelessWidget {
  const _BusinessDataWarning({required this.errors, required this.onRetry});

  final Map<String, String> errors;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Some business data could not be loaded',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        for (final entry in errors.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '${entry.key}: ${entry.value}',
              style: const TextStyle(
                color: SubberryColors.muted,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ),
      ],
    ),
  );
}

DateTime? _overviewDate(Object? value) => switch (value) {
  Timestamp timestamp => timestamp.toDate(),
  DateTime date => date,
  String string => DateTime.tryParse(string),
  _ => null,
};

String _normalizedStatus(Object? value) => (value ?? '')
    .toString()
    .trim()
    .toLowerCase()
    .replaceAll('-', '_')
    .replaceAll(' ', '_');

DateTime? _subscriptionExpiry(Map<String, dynamic> data) => _overviewDate(
  data['expiresAt'] ??
      data['expiryDate'] ??
      data['renewalAt'] ??
      data['renewalDate'],
);

bool _isCurrentlyActiveSubscription(FirestoreDocument document, DateTime now) {
  final status = _normalizedStatus(
    document.data['subscriptionStatus'] ?? document.data['status'],
  );
  final paymentStatus = _normalizedStatus(document.data['paymentStatus']);
  final refundStatus = _normalizedStatus(document.data['refundStatus']);
  if (status != 'active' ||
      paymentStatus == 'refunded' ||
      paymentStatus == 'partially_refunded' ||
      document.data['refunded'] == true ||
      refundStatus == 'refunded' ||
      refundStatus == 'complete' ||
      refundStatus == 'completed') {
    return false;
  }
  final expiry = _subscriptionExpiry(document.data);
  return expiry == null || expiry.isAfter(now);
}

bool _isConfirmedSubscription(Map<String, dynamic> data) {
  final paymentStatus = _normalizedStatus(data['paymentStatus']);
  if (const {
    'success',
    'successful',
    'captured',
    'paid',
    'succeeded',
  }.contains(paymentStatus)) {
    return true;
  }
  return const {
    'active',
    'past_due',
    'expired',
    'cancelled',
  }.contains(_normalizedStatus(data['subscriptionStatus'] ?? data['status']));
}

String _membershipCustomerId(FirestoreDocument document) {
  final customerId =
      document.data['customerId'] ??
      document.data['customerUid'] ??
      document.data['uid'];
  if (customerId is String && customerId.trim().isNotEmpty) {
    return customerId.trim();
  }
  return document.id;
}

class _OverviewMessage extends StatelessWidget {
  const _OverviewMessage({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [BusinessEmptyState(title: title, message: message)],
      ),
    ),
  );
}

class _MetricData {
  const _MetricData(this.label, this.icon, this.value);

  final String label;
  final IconData icon;
  final String value;
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.metric});

  final _MetricData metric;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 112),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(metric.icon, size: 19, color: SubberryColors.action),
          const SizedBox(height: 10),
          Text(
            metric.label,
            style: const TextStyle(
              color: SubberryColors.muted,
              fontSize: 11,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            metric.value,
            style: TextStyle(
              color: SubberryColors.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _AnalyticsSummary extends StatelessWidget {
  const _AnalyticsSummary({
    required this.title,
    required this.icon,
    required this.message,
  });

  final String title;
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, color: SubberryColors.action),
    title: Text(title, style: Theme.of(context).textTheme.titleMedium),
    subtitle: Text(message),
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: const TextStyle(color: SubberryColors.muted, fontSize: 11),
        ),
      ],
    );
  }
}
