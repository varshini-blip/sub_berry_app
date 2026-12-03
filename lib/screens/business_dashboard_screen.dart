import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../models/business_access.dart';
import '../models/business_management.dart';
import '../services/firestore_repository.dart';
import '../widgets/brand_components.dart';
import 'business_customers_screen.dart';
import 'business_analytics_screen.dart';
import 'business_loyalty_discounts_screen.dart';
import 'business_module_components.dart';
import 'business_profile_screen.dart';
import 'business_subscriptions_screen.dart';
import 'business_transactions_screen.dart';

enum BusinessSection {
  overview('Business Overview', Icons.space_dashboard_rounded),
  customers('Customers', Icons.people_alt_outlined),
  membershipPlans('Membership Plans', Icons.card_membership_rounded),
  subscriptions('Subscriptions', Icons.autorenew_rounded),
  transactions('Transactions', Icons.receipt_long_rounded),
  loyaltyDiscounts('Loyalty & Discounts', Icons.loyalty_rounded),
  qrScanner('QR Scanner', Icons.qr_code_scanner_rounded),
  refunds('Refunds', Icons.currency_exchange_rounded),
  analytics('Analytics', Icons.query_stats_rounded),
  branches('Branch Management', Icons.store_mall_directory_outlined),
  businessProfile('Business Profile', Icons.storefront_outlined),
  staffRoles('Staff & Roles', Icons.manage_accounts_outlined),
  campaigns('Campaigns', Icons.campaign_outlined),
  settings('Business Settings', Icons.settings_outlined);

  const BusinessSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

class _BusinessBasicCheckoutDialog extends StatefulWidget {
  const _BusinessBasicCheckoutDialog();

  @override
  State<_BusinessBasicCheckoutDialog> createState() =>
      _BusinessBasicCheckoutDialogState();
}

class _BusinessBasicCheckoutDialogState
    extends State<_BusinessBasicCheckoutDialog> {
  final _razorpay = Razorpay();
  final _functions = FirebaseFunctions.instanceFor(region: 'us-central1');
  bool _busy = false;
  String? _orderId;
  String? _message;
  DateTime? _expiresAt;

  @override
  void initState() {
    super.initState();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _verify);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse _) {
      _finish('Payment was interrupted. Tap below to check or retry.');
    });
  }

  @override
  void dispose() {
    _razorpay.clear();
    super.dispose();
  }

  void _finish(String? message, {DateTime? expiresAt}) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
      _expiresAt = expiresAt;
    });
  }

  Future<void> _pay() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await _functions
          .httpsCallable('createBusinessBasicOrder')
          .call<Map<String, dynamic>>();
      if (!mounted) return;
      final data = result.data;
      final expiry = data['expiresAt'];
      if (expiry is String) {
        _finish(null, expiresAt: DateTime.parse(expiry).toLocal());
        return;
      }
      final orderId = data['orderId'];
      final keyId = data['keyId'];
      if (orderId is! String || keyId is! String ||
          data['amount'] != 10000 || data['currency'] != 'INR') {
        throw StateError('Incomplete Razorpay order');
      }
      _orderId = orderId;
      runZonedGuarded(
        () => _razorpay.open({
          'key': keyId,
          'order_id': orderId,
          'amount': 10000,
          'currency': 'INR',
          'name': 'Subberry',
          'description': 'Business Basic Subscription · 30 days',
        }),
        (_, _) => _finish('Could not open Razorpay. Please try again.'),
      );
    } on FirebaseFunctionsException catch (error) {
      _finish(error.message ?? 'Could not start payment. Please try again.');
    } on Object {
      _finish('Could not start payment. Please try again.');
    }
  }

  Future<void> _verify(PaymentSuccessResponse response) async {
    if (_orderId == null || response.orderId != _orderId) return;
    try {
      final result = await _functions
          .httpsCallable('verifyBusinessBasicPayment')
          .call<Map<String, dynamic>>({
            'orderId': response.orderId,
            'paymentId': response.paymentId,
            'signature': response.signature,
          });
      final expiry = DateTime.parse(result.data['expiresAt'] as String);
      _finish(null, expiresAt: expiry.toLocal());
    } on Object {
      _finish('Payment verification is pending. Tap below to check again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final expiry = _expiresAt;
    return AlertDialog(
      title: const Text('Business Basic Subscription'),
      content: Text(
        expiry == null
            ? _message ?? 'Pay ₹100 with Razorpay for 30 days of access.'
            : 'Active until ${MaterialLocalizations.of(context).formatMediumDate(expiry)}.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(expiry == null ? 'Close' : 'Done'),
        ),
        if (expiry == null)
          FilledButton(
            onPressed: _busy ? null : _pay,
            child: Text(_busy ? 'Please wait…' : 'Continue to Razorpay'),
          ),
      ],
    );
  }
}

class BusinessDashboardScreen extends StatefulWidget {
  const BusinessDashboardScreen({
    super.key,
    required this.access,
    required this.onSwitchToCustomer,
    required this.onSignOut,
  });

  final BusinessAccess access;
  final VoidCallback onSwitchToCustomer;
  final Future<void> Function() onSignOut;

  @override
  State<BusinessDashboardScreen> createState() =>
      _BusinessDashboardScreenState();
}

class _BusinessDashboardScreenState extends State<BusinessDashboardScreen> {
  BusinessSection _selectedSection = BusinessSection.overview;

  bool get _canManageBusiness =>
      widget.access.role == BusinessRole.owner ||
      widget.access.role == BusinessRole.admin ||
      widget.access.role == BusinessRole.manager;

  bool get _canManageBilling =>
      widget.access.role == BusinessRole.owner ||
      widget.access.role == BusinessRole.admin;

  static const _primarySections = [
    BusinessSection.overview,
    BusinessSection.customers,
    BusinessSection.membershipPlans,
    BusinessSection.analytics,
  ];

  Future<void> _showSections() async {
    final section = await showModalBottomSheet<BusinessSection>(
      context: context,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 14),
              child: Text(
                'Business tools',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (_canManageBilling)
              ListTile(
                leading: const Icon(Icons.payments_outlined),
                title: const Text('Business Basic Subscription'),
                subtitle: const Text('₹100 for 30 days'),
                onTap: () {
                  Navigator.pop(context);
                  unawaited(showDialog<void>(
                    context: this.context,
                    builder: (_) => const _BusinessBasicCheckoutDialog(),
                  ));
                },
              ),
            for (final section in BusinessSection.values)
              ListTile(
                leading: Icon(section.icon, color: SubberryColors.berry),
                title: Text(section.label),
                selected: section == _selectedSection,
                selectedTileColor: SubberryColors.lavender,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onTap: () => Navigator.pop(context, section),
              ),
          ],
        ),
      ),
    );
    if (section != null) setState(() => _selectedSection = section);
  }

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _primarySections.indexOf(_selectedSection);
    return Scaffold(
      backgroundColor: SubberryColors.canvas,
      body: SafeArea(
        bottom: false,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: _selectedSection == BusinessSection.overview
              ? _BusinessOverview(
                  key: const ValueKey('business-overview'),
                  roleLabel: widget.access.roleLabel,
                  businessId: widget.access.businessId,
                  onNavigate: (section) =>
                      setState(() => _selectedSection = section),
                  onSwitchToCustomer: widget.onSwitchToCustomer,
                  onSignOut: widget.onSignOut,
                )
              : _selectedSection == BusinessSection.customers
              ? BusinessCustomersScreen(
                  key: const ValueKey('business-customers'),
                  businessId: widget.access.businessId,
                )
              : _selectedSection == BusinessSection.membershipPlans
              ? BusinessSubscriptionsScreen(
                  key: const ValueKey('business-plans'),
                  onSwitchToCustomer: widget.onSwitchToCustomer,
                  businessId: widget.access.businessId,
                  plansOnly: true,
                  canManage: _canManageBusiness,
                )
              : _selectedSection == BusinessSection.subscriptions
              ? BusinessSubscriptionsScreen(
                  key: const ValueKey('business-subscriptions'),
                  onSwitchToCustomer: widget.onSwitchToCustomer,
                  businessId: widget.access.businessId,
                  canManage: _canManageBusiness,
                )
              : _selectedSection == BusinessSection.transactions
              ? BusinessTransactionsScreen(
                  key: const ValueKey('business-transactions'),
                  onSwitchToCustomer: widget.onSwitchToCustomer,
                  businessId: widget.access.businessId,
                )
              : _selectedSection == BusinessSection.loyaltyDiscounts
              ? BusinessLoyaltyDiscountsScreen(
                  key: const ValueKey('business-loyalty-discounts'),
                  onSwitchToCustomer: widget.onSwitchToCustomer,
                  businessId: widget.access.businessId,
                  canManage: _canManageBusiness,
                )
              : _selectedSection == BusinessSection.analytics
              ? BusinessAnalyticsScreen(
                  key: const ValueKey('business-analytics'),
                  businessId: widget.access.businessId,
                )
              : _selectedSection == BusinessSection.branches ||
                    _selectedSection == BusinessSection.businessProfile ||
                    _selectedSection == BusinessSection.settings
              ? BusinessProfileScreen(
                  key: ValueKey(_selectedSection),
                  businessId: widget.access.businessId,
                  canEdit: _canManageBusiness,
                )
              : _BusinessSectionPlaceholder(
                  key: ValueKey(_selectedSection),
                  section: _selectedSection,
                  roleLabel: widget.access.roleLabel,
                  onSwitchToCustomer: widget.onSwitchToCustomer,
                ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex < 0 ? 4 : selectedIndex,
        onDestinationSelected: (index) {
          if (index == 4) {
            _showSections();
          } else {
            setState(() => _selectedSection = _primarySections[index]);
          }
        },
        destinations: [
          for (final section in _primarySections)
            NavigationDestination(
              icon: Icon(section.icon),
              label: section == BusinessSection.overview
                  ? 'Overview'
                  : section == BusinessSection.membershipPlans
                  ? 'Plans'
                  : section.label,
            ),
          const NavigationDestination(
            icon: Icon(Icons.grid_view_rounded),
            label: 'More',
          ),
        ],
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
    required this.onSignOut,
  });

  final String roleLabel;
  final String? businessId;
  final ValueChanged<BusinessSection> onNavigate;
  final VoidCallback onSwitchToCustomer;
  final Future<void> Function() onSignOut;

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
  bool _signingOut = false;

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

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _signingOut = true);
    try {
      await widget.onSignOut();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business sign out',
        ),
      );
      if (!mounted) return;
      setState(() => _signingOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign out failed. Please try again.')),
      );
    }
  }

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

    final repository = FirestoreRepository.instance;
    _businessListener = repository
        .watchBusinessRecord(id)
        .timeout(const Duration(seconds: 15))
        .listen(
          (record) => _receive('Business profile', () {
            _business = record;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Business profile', error, stackTrace),
        );
    _subscriptionsListener = repository
        .watchBusinessSubscriptions(id)
        .timeout(const Duration(seconds: 15))
        .listen(
          (records) => _receive('Subscriptions', () {
            _subscriptions = records;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Subscriptions', error, stackTrace),
        );
    _transactionsListener = repository
        .watchBusinessTransactions(id)
        .timeout(const Duration(seconds: 15))
        .listen(
          (records) => _receive('Transactions', () {
            _transactions = records;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Transactions', error, stackTrace),
        );
    _customersListener = repository
        .watchBusinessCustomers(id)
        .timeout(const Duration(seconds: 15))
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
                  const BrandLockup(compact: true),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _signingOut ? null : _confirmSignOut,
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Sign out'),
                  ),
                ],
              ),
              const SizedBox(height: 27),
              Container(
                padding: const EdgeInsets.all(21),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [SubberryColors.aubergine, SubberryColors.berry],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: SubberryColors.aubergine.withValues(alpha: .18),
                      blurRadius: 22,
                      offset: const Offset(0, 11),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.storefront_rounded,
                          size: 19,
                          color: SubberryColors.gold,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          widget.roleLabel.toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white70,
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
                        color: Colors.white,
                        fontSize: 27,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.7,
                        height: 1.12,
                      ),
                    ),
                    const SizedBox(height: 9),
                    const Text(
                      'A calm place to understand how your community is growing.',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        height: 1.45,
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
              _AnalyticsCard(
                title: 'Revenue analytics',
                icon: Icons.trending_up_rounded,
                message: data.transactions == null
                    ? 'Transaction analytics unavailable: ${data.errors['Transactions'] ?? 'Retry to load records.'}'
                    : '${successfulTransactions.length} successful transactions · '
                          '${formatBusinessCurrency(revenue)} revenue · '
                          '${formatBusinessCurrency(discounts)} discounts given.',
              ),
              const SizedBox(height: 12),
              _AnalyticsCard(
                title: 'Membership growth',
                icon: Icons.auto_graph_rounded,
                message: data.subscriptions == null
                    ? 'Membership analytics unavailable: ${data.errors['Subscriptions'] ?? 'Retry to load records.'}'
                    : '$activeMemberCount active members · '
                          '$newSubscribers new starts in the last 30 days.',
              ),
              const SizedBox(height: 12),
              _AnalyticsCard(
                title: 'Membership performance',
                icon: Icons.card_membership_outlined,
                message: membershipPerformanceMessage,
              ),
              const SizedBox(height: 23),
              const _SectionHeader(
                title: 'Activity',
                subtitle: 'Recent records from this business',
              ),
              const SizedBox(height: 12),
              if (data.transactions == null)
                _ActivityCard(
                  icon: Icons.receipt_long_rounded,
                  title: 'Recent transactions unavailable',
                  message:
                      data.errors['Transactions'] ??
                      'Transaction records could not be loaded.',
                )
              else if (transactions.isEmpty)
                const _ActivityCard(
                  icon: Icons.receipt_long_rounded,
                  title: 'Recent transactions',
                  message: 'No transaction records are available.',
                )
              else
                for (final transaction
                    in (transactions..sort(
                          (left, right) => right.date.compareTo(left.date),
                        ))
                        .take(3))
                  _ActivityCard(
                    icon: Icons.receipt_long_rounded,
                    title:
                        '${transaction.customer} · ${transaction.status.label}',
                    message:
                        'Bill ${formatBusinessCurrency(transaction.billAmount)} · '
                        'discount ${formatBusinessCurrency(transaction.discount)} · '
                        'paid ${formatBusinessCurrency(transaction.amount)} · '
                        '${formatBusinessDate(transaction.date)}',
                  ),
              const SizedBox(height: 10),
              if (data.subscriptions == null)
                _ActivityCard(
                  icon: Icons.person_add_alt_1_rounded,
                  title: 'Membership activity unavailable',
                  message:
                      data.errors['Subscriptions'] ??
                      'Membership records could not be loaded.',
                )
              else if (subscriptions.isEmpty)
                const _ActivityCard(
                  icon: Icons.person_add_alt_1_rounded,
                  title: 'Recently subscribed customers',
                  message: 'No membership records are available.',
                )
              else
                for (final subscription
                    in (subscriptions..sort(
                          (left, right) =>
                              right.startDate.compareTo(left.startDate),
                        ))
                        .take(3))
                  _ActivityCard(
                    icon: Icons.person_add_alt_1_rounded,
                    title: subscription.customer,
                    message:
                        '${subscription.plan} · ${formatBusinessDate(subscription.startDate)}',
                  ),
              const SizedBox(height: 12),
              if (data.customers != null && rawCustomers.isEmpty)
                const _ActivityCard(
                  icon: Icons.people_alt_outlined,
                  title: 'No customers yet',
                  message: 'Business customer summaries will appear here when the trusted backend records them.',
                )
              else if (data.customers == null)
                _ActivityCard(
                  icon: Icons.people_alt_outlined,
                  title: 'Customer records unavailable',
                  message:
                      data.errors['Customers'] ??
                      'Customer records could not be loaded.',
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _OverviewQuickAction(
                    label: 'Customers',
                    icon: Icons.people_alt_outlined,
                    onTap: () => widget.onNavigate(BusinessSection.customers),
                  ),
                  _OverviewQuickAction(
                    label: 'Plans',
                    icon: Icons.card_membership_outlined,
                    onTap: () =>
                        widget.onNavigate(BusinessSection.membershipPlans),
                  ),
                  _OverviewQuickAction(
                    label: 'Transactions',
                    icon: Icons.receipt_long_outlined,
                    onTap: () =>
                        widget.onNavigate(BusinessSection.transactions),
                  ),
                ],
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
            Container(
              padding: const EdgeInsets.all(21),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [SubberryColors.aubergine, SubberryColors.berry],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(26),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    roleLabel.toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Your business,\nat a glance.',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 27,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.7,
                      height: 1.12,
                    ),
                  ),
                  const SizedBox(height: 13),
                  const Text(
                    'Loading live business records…',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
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

class _OverviewQuickAction extends StatelessWidget {
  const _OverviewQuickAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: Icon(icon, size: 16),
    label: Text(label),
    onPressed: onTap,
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
          Icon(metric.icon, size: 19, color: SubberryColors.violet),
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

class _AnalyticsCard extends StatelessWidget {
  const _AnalyticsCard({
    required this.title,
    required this.icon,
    required this.message,
  });

  final String title;
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: SubberryColors.berry),
              const SizedBox(width: 9),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            height: 94,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: SubberryColors.lavender.withValues(alpha: .55),
              borderRadius: BorderRadius.circular(15),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: SubberryColors.muted,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Row(
        children: [
          Icon(icon, color: SubberryColors.violet, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 3),
                Text(
                  message,
                  style: const TextStyle(
                    color: SubberryColors.muted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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

class _BusinessSectionPlaceholder extends StatelessWidget {
  const _BusinessSectionPlaceholder({
    super.key,
    required this.section,
    required this.roleLabel,
    required this.onSwitchToCustomer,
  });

  final BusinessSection section;
  final String roleLabel;
  final VoidCallback onSwitchToCustomer;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 12, 8),
          child: Row(
            children: [const BrandLockup(compact: true), const Spacer()],
          ),
        ),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 70,
                    height: 70,
                    decoration: const BoxDecoration(
                      color: SubberryColors.lavender,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      section.icon,
                      color: SubberryColors.berry,
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    section.label,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'This business workspace is available to $roleLabel. '
                    'Management tools will be connected in upcoming phases.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
