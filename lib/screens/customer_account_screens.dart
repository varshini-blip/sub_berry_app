import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../config/demo_payment_config.dart';
import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../services/firestore_repository.dart';
import '../widgets/brand_components.dart';
import 'demo_payment_screens.dart';

String _customerMoney(num amount) => '₹${amount.round()}';

String _customerDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day.toString().padLeft(2, '0')} '
      '${months[date.month - 1]} ${date.year}';
}

DateTime? _customerRecordDate(Object? value) => switch (value) {
  Timestamp timestamp => timestamp.toDate(),
  DateTime date => date,
  String string => DateTime.tryParse(string),
  _ => null,
};

String _customerRecordValue(Object? value) {
  if (value == null || value.toString().trim().isEmpty) {
    return 'Not recorded';
  }
  return value.toString();
}

const _businessCustomerActionDeniedMessage =
    'Basic Membership and customer discounts are for customer accounts. Business accounts are exempt.';
const _customerActionUnavailableMessage =
    'Basic Membership is only available to customer accounts. This Firebase account is linked to a Subberry business. If this is incorrect, contact support to review its business access.';

enum CustomerQuickLink {
  subscriptions,
  activeSubscriptions,
  transactions,
  membership,
  discounts,
  basicSubscription,
}

enum _SubscriptionState { active, pastDue, pending, cancelled, expired }

class _CustomerSubscription {
  const _CustomerSubscription({
    required this.id,
    required this.businessId,
    required this.name,
    required this.business,
    required this.plan,
    required this.price,
    required this.startDate,
    required this.renewalDate,
    required this.duration,
    required this.state,
    required this.benefits,
    required this.cancelAtCycleEnd,
    this.razorpaySubscriptionId,
  });

  final String id;
  final String businessId;
  final String name;
  final String business;
  final String plan;
  final int price;
  final DateTime? startDate;
  final DateTime? renewalDate;
  final String duration;
  final _SubscriptionState state;
  final List<String> benefits;
  final bool cancelAtCycleEnd;
  final String? razorpaySubscriptionId;

  static _CustomerSubscription? fromDocument(FirestoreDocument document) {
    final data = document.data;
    final businessId = data['businessId'];
    final period = data['billingPeriod'];
    if (businessId is! String || !['monthly', 'yearly'].contains(period)) {
      return null;
    }
    final expiry = _customerRecordDate(data['expiresAt']);
    final rawStatus = data['subscriptionStatus']?.toString();
    final verified =
        data['paymentVerificationStatus'] == 'verified' &&
        data['razorpayPaymentId'] is String;
    final isExpired = expiry != null && !expiry.isAfter(DateTime.now());
    final status = switch (rawStatus) {
      'active' when isExpired => _SubscriptionState.expired,
      'active' when !verified || expiry == null => _SubscriptionState.pending,
      'active' => _SubscriptionState.active,
      'past_due' => _SubscriptionState.pastDue,
      'payment_pending' => _SubscriptionState.pending,
      'cancelled'
          when data['cancelAtCycleEnd'] == true &&
              verified &&
              expiry != null &&
              expiry.isAfter(DateTime.now()) =>
        _SubscriptionState.active,
      'cancelled' => _SubscriptionState.cancelled,
      'expired' || 'completed' => _SubscriptionState.expired,
      _ => _SubscriptionState.pending,
    };
    final amountPaise = data['amountPaise'];
    final amountInr = data['amountInr'];
    final price = amountInr is num
        ? amountInr.round()
        : amountPaise is num
        ? (amountPaise / 100).round()
        : 0;
    final benefits = data['benefits'];
    return _CustomerSubscription(
      id: document.id,
      businessId: businessId,
      name: data['planName']?.toString() ?? 'Business membership',
      business: data['businessName']?.toString() ?? 'Business',
      plan: period == 'monthly' ? 'Monthly' : 'Yearly',
      price: price,
      startDate: _customerRecordDate(data['startedAt']),
      renewalDate: expiry,
      duration: period == 'monthly' ? 'Renews monthly' : 'Renews yearly',
      state: status,
      benefits: benefits is Iterable
          ? benefits.whereType<String>().toList(growable: false)
          : const [],
      cancelAtCycleEnd: data['cancelAtCycleEnd'] == true,
      razorpaySubscriptionId: data['razorpaySubscriptionId'] is String
          ? data['razorpaySubscriptionId'] as String
          : null,
    );
  }

  String get statusLabel => switch (state) {
    _SubscriptionState.active => 'Active',
    _SubscriptionState.pastDue => 'Payment issue',
    _SubscriptionState.pending => 'Awaiting payment',
    _SubscriptionState.cancelled => 'Cancelled',
    _SubscriptionState.expired => 'Expired',
  };
}

class CustomerSubscriptionsScreen extends StatefulWidget {
  const CustomerSubscriptionsScreen({
    super.key,
    required this.activeOnly,
    required this.customerId,
    required this.repository,
    required this.onBusinessTap,
  });

  final bool activeOnly;
  final String? customerId;
  final CustomerDataRepository repository;
  final ValueChanged<Business> onBusinessTap;

  @override
  State<CustomerSubscriptionsScreen> createState() =>
      _CustomerSubscriptionsScreenState();
}

class _CustomerSubscriptionsScreenState
    extends State<CustomerSubscriptionsScreen> {
  late bool _activeOnly = widget.activeOnly;

  @override
  Widget build(BuildContext context) {
    final uid = widget.customerId;
    if (uid == null) {
      return const Scaffold(
        body: _CustomerEmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Memberships',
          message: 'Sign in to view subscriptions. Your verified business memberships appear here.',
        ),
      );
    }
    return StreamBuilder<List<FirestoreDocument>>(
      stream: widget.repository.watchCustomerSubscriptions(uid),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Scaffold(
            body: _CustomerEmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Subscriptions unavailable',
              message: 'We could not load your subscriptions. Try again later.',
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final allSubscriptions = (snapshot.data ?? const [])
            .map(_CustomerSubscription.fromDocument)
            .whereType<_CustomerSubscription>()
            .toList();
        final visible = allSubscriptions
            .where(
              (subscription) =>
                  !_activeOnly ||
                  subscription.state == _SubscriptionState.active,
            )
            .toList();
        return _buildSubscriptions(context, visible);
      },
    );
  }

  Widget _buildSubscriptions(
    BuildContext context,
    List<_CustomerSubscription> visible,
  ) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 15, 20, 28),
          children: [
            const _CustomerPageTopline(),
            const SizedBox(height: 22),
            const _Eyebrow('YOUR GOOD THINGS'),
            const SizedBox(height: 7),
            Text(
              _activeOnly ? 'Active subscriptions' : 'My subscriptions',
              style: Theme.of(context).textTheme.headlineLarge
                  ?.copyWith(fontSize: 29),
            ),
            const SizedBox(height: 5),
            const Text(
              'Plans, renewals and the perks you already love.',
              style: TextStyle(color: SubberryColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            _CustomerSegmentedChoice(
              firstLabel: 'All subscriptions',
              secondLabel: 'Active only',
              secondSelected: _activeOnly,
              onChanged: (active) => setState(() => _activeOnly = active),
            ),
            const SizedBox(height: 14),
            if (visible.isEmpty)
              const _CustomerEmptyState(
                icon: Icons.card_membership_outlined,
                title: 'No subscriptions yet',
                message: 'Explore a local favourite and start collecting lovely perks.',
              )
            else
              for (final subscription in visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _CustomerSubscriptionCard(
                    subscription: subscription,
                    onTap: () => _showDetails(subscription),
                  ),
                ),
            const SizedBox(height: 13),
            _ExploreMembershipsCard(onTap: _showExploreMemberships),
            const SizedBox(height: 18),
          ],
        ),
      ),
    );
  }

  Future<void> _showDetails(_CustomerSubscription subscription) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        backgroundColor: SubberryColors.canvas,
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(21, 4, 21, 22),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    subscription.name,
                    style: Theme.of(sheetContext).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${subscription.business} · ${subscription.plan}',
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 15),
                  _AccountInfoRow('Status', subscription.statusLabel),
                  _AccountInfoRow(
                    'Subscription price',
                    _customerMoney(subscription.price),
                  ),
                  _AccountInfoRow('Duration', subscription.duration),
                  _AccountInfoRow(
                    'Started',
                    subscription.startDate == null
                        ? 'Not recorded'
                        : _customerDate(subscription.startDate!),
                  ),
                  _AccountInfoRow(
                    subscription.state == _SubscriptionState.active
                        ? 'Next renewal'
                        : 'Ended / renewal date',
                    subscription.renewalDate == null
                        ? 'Not recorded'
                        : _customerDate(subscription.renewalDate!),
                  ),
                  if (subscription.cancelAtCycleEnd)
                    const _AccountInfoRow(
                      'Auto-renewal',
                      'Cancelled at the end of the current paid period',
                    ),
                  const SizedBox(height: 13),
                  Text(
                    'Included benefits',
                    style: Theme.of(sheetContext).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 7),
                  for (final benefit in subscription.benefits)
                    _BenefitLine(text: benefit),
                  if (subscription.state == _SubscriptionState.active &&
                      !subscription.cancelAtCycleEnd) ...[
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () async {
                          try {
                            await FirebaseFunctions.instance
                                .httpsCallable('cancelSubscription')
                                .call({'businessId': subscription.businessId});
                            if (sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                            }
                            _showSubscriptionMessage(
                              'Auto-renewal is cancelled. Benefits remain available through this paid period.',
                            );
                          } on FirebaseFunctionsException catch (error) {
                            _showSubscriptionMessage(
                              error.message ??
                                  'Could not cancel this subscription.',
                            );
                          } on Object catch (error, stackTrace) {
                            FlutterError.reportError(
                              FlutterErrorDetails(
                                exception: error,
                                stack: stackTrace,
                                library: 'Subberry subscription cancellation',
                              ),
                            );
                            _showSubscriptionMessage(
                              'Could not cancel this subscription. Please try again.',
                            );
                          }
                        },
                        child: const Text('Cancel future renewals'),
                      ),
                    ),
                  ],
                  if (subscription.state == _SubscriptionState.pending &&
                      subscription.razorpaySubscriptionId != null) ...[
                    const SizedBox(height: 14),
                    OutlinedButton(
                      onPressed: () async {
                        Navigator.of(sheetContext).pop();
                        try {
                          final result = await FirebaseFunctions.instance
                              .httpsCallable('refreshSubscriptionStatus')
                              .call<Map<String, dynamic>>({
                                'businessId': subscription.businessId,
                                'subscriptionId': subscription.razorpaySubscriptionId,
                              });
                          if (!mounted) return;
                          _showSubscriptionMessage(result.data['active'] == true
                              ? 'Payment verified. Your subscription is active.'
                              : 'Razorpay has not confirmed an active subscription yet.');
                        } on FirebaseFunctionsException catch (error) {
                          if (!mounted) return;
                          _showSubscriptionMessage(error.message ?? 'Could not check payment status.');
                        }
                      },
                      child: const Text('Check payment status'),
                    ),
                  ] else if (subscription.state != _SubscriptionState.active) ...[
                    const SizedBox(height: 14),
                    const _AccountInfoRow(
                      'Subscription history',
                      'This plan is no longer active.',
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );

  void _showSubscriptionMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showExploreMemberships() async {
    final business = await showModalBottomSheet<Business>(
      context: context,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (sheetContext) => StreamBuilder<List<Business>>(
        stream: FirestoreRepository.instance.watchPublishedBusinesses(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const _CustomerEmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Businesses unavailable',
              message: 'We could not load published memberships.',
            );
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final businesses = snapshot.data ?? const [];
          if (businesses.isEmpty) {
            return const _CustomerEmptyState(
              icon: Icons.storefront_outlined,
              title: 'No published plans yet',
              message: 'Published business memberships will appear here.',
            );
          }
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              children: [
                Text(
                  'Explore memberships',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: 9),
                for (final item in businesses)
                  BusinessListTile(
                    business: item,
                    onTap: () => Navigator.pop(sheetContext, item),
                  ),
              ],
            ),
          );
        },
      ),
    );
    if (business != null) widget.onBusinessTap(business);
  }
}

class CustomerMembershipScreen extends StatelessWidget {
  const CustomerMembershipScreen({super.key, this.customerName});

  final String? customerName;

  @override
  Widget build(BuildContext context) {
    final name = customerName?.trim();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 15, 20, 28),
          children: [
            const _CustomerPageTopline(),
            const SizedBox(height: 22),
            const _Eyebrow('YOUR MEMBERSHIP'),
            const SizedBox(height: 7),
            Text(
              name == null || name.isEmpty
                  ? 'My membership'
                  : '$name’s membership',
              style: Theme.of(context).textTheme.headlineLarge
                  ?.copyWith(fontSize: 28),
            ),
            const SizedBox(height: 5),
            const Text(
              'Your Subberry tier, progress and member-only benefits.',
              style: TextStyle(color: SubberryColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 17),
            Container(
              padding: const EdgeInsets.all(19),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [SubberryColors.aubergine, SubberryColors.berry],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(23),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.workspace_premium_rounded,
                        color: SubberryColors.gold,
                        size: 20,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'GOLD MEMBER',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 13),
                  const Text(
                    'Subberry Gold',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'A little more of the good things, with every visit.',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 17),
                  const Wrap(
                    spacing: 18,
                    runSpacing: 12,
                    children: [
                      _WhiteMetric(label: 'Points', value: '1,240'),
                      _WhiteMetric(label: 'Qualifying spend', value: '₹18,400'),
                      _WhiteMetric(label: 'Member since', value: '12 Mar 2025'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 17),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: SubberryColors.paper,
                borderRadius: BorderRadius.circular(19),
                border: Border.all(color: SubberryColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Progress to Platinum',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      const Text(
                        'Gold · highest achieved',
                        style: TextStyle(
                          color: SubberryColors.berry,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 11),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: const LinearProgressIndicator(
                      value: .61,
                      minHeight: 8,
                      backgroundColor: SubberryColors.lavender,
                      color: SubberryColors.berry,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    '₹11,600 more qualifying spend to reach Platinum.',
                    style: TextStyle(color: SubberryColors.muted, fontSize: 10),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const _AccountSectionTitle(
              title: 'Your Gold benefits',
              subtitle: 'A few reasons to keep coming back',
            ),
            const SizedBox(height: 9),
            const _InfoCard(
              children: [
                _BenefitLine(text: '15% off eligible purchases'),
                _BenefitLine(text: 'Earn 5 points for every ₹100 spent'),
                _BenefitLine(text: 'A birthday treat at participating places'),
                _BenefitLine(text: 'Early access to seasonal offers'),
              ],
            ),
            const SizedBox(height: 18),
            const _AccountSectionTitle(
              title: 'Membership tiers',
              subtitle: 'See what is waiting just around the corner',
            ),
            const SizedBox(height: 9),
            for (final tier in const [
              _TierSummary('Starter', '₹0 spend', '5% off', false),
              _TierSummary('Silver', '₹5,000 spend', '10% off', false),
              _TierSummary('Gold', '₹15,000 spend', '15% off', true),
              _TierSummary('Platinum', '₹30,000 spend', '20% off', false),
              _TierSummary('Diamond', '₹60,000 spend', '25% off', false),
            ])
              _TierCard(tier: tier),
            const SizedBox(height: 11),
            FilledButton.icon(
              onPressed: () => _showUpgradeOptions(context),
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('Explore membership upgrades'),
            ),
            const SizedBox(height: 12),
            const _DemoDataNote(),
          ],
        ),
      ),
    );
  }

  void _showUpgradeOptions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your next level',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 7),
              const Text(
                'Platinum unlocks 20% off and priority member experiences. '
                'This sample upgrade is not a purchase.',
                style: TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Got it'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _DiscountState { available, redeemed, expired }

class _CustomerDiscount {
  const _CustomerDiscount({
    required this.businessId,
    required this.businessName,
    required this.id,
    required this.name,
    required this.description,
    required this.value,
    required this.isPercent,
    required this.tiers,
    required this.products,
    required this.branches,
    required this.minimumPurchase,
    required this.usageLimit,
    required this.redemptions,
    required this.startsAt,
    required this.endsAt,
    required this.status,
    required this.customerTier,
    required this.state,
    this.claimCode,
    this.claimExpiresAt,
  });

  final String businessId;
  final String businessName;
  final String id;
  final String name;
  final String description;
  final num value;
  final bool isPercent;
  final List<String> tiers;
  final List<String> products;
  final List<String> branches;
  final int minimumPurchase;
  final int usageLimit;
  final int redemptions;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final String status;
  final String? customerTier;
  final _DiscountState state;
  final String? claimCode;
  final DateTime? claimExpiresAt;

  String get tier => tiers.isEmpty ? 'All members' : tiers.join(', ');
  String get productLabel =>
      products.isEmpty ? 'All products and services' : products.join(', ');
  String get validity => endsAt == null
      ? 'No end date set'
      : 'Valid until ${_customerDate(endsAt!)}';
  String get usage => '$redemptions of $usageLimit used';
  bool get isTierEligible {
    final allowedTiers = tiers
        .map((tier) => tier.trim().toLowerCase())
        .toList();
    if (allowedTiers.isEmpty ||
        allowedTiers.any(
          (tier) =>
              ['all members', 'all tiers', 'all customers'].contains(tier),
        )) {
      return true;
    }
    return customerTier != null &&
        allowedTiers.contains(customerTier!.trim().toLowerCase());
  }

  factory _CustomerDiscount.fromDocument(FirestoreDocument document) {
    final data = document.data;
    List<String> strings(Object? value) => value is Iterable
        ? value.whereType<String>().toList(growable: false)
        : const [];
    DateTime? date(Object? value) {
      if (value is DateTime) return value;
      if (value != null && value is Timestamp) return value.toDate();
      return null;
    }

    return _CustomerDiscount(
      businessId: data['businessId']?.toString() ?? '',
      businessName: data['businessName']?.toString() ?? '',
      id: document.id,
      name: data['name']?.toString() ?? 'Member offer',
      description: data['description']?.toString() ?? '',
      value: data['value'] is num ? data['value'] as num : 0,
      isPercent: data['isPercentage'] == true,
      tiers: strings(data['tiers']),
      products: strings(data['products']),
      branches: strings(data['branches']),
      minimumPurchase: (data['minimumPurchaseInr'] as num?)?.round() ?? 0,
      usageLimit: (data['usageLimit'] as num?)?.round() ?? 0,
      redemptions: (data['redemptions'] as num?)?.round() ?? 0,
      startsAt: date(data['startsAt']),
      endsAt: date(data['endsAt']),
      status: data['status']?.toString() ?? 'inactive',
      customerTier: data['customerTier']?.toString(),
      state: _DiscountState.available,
    );
  }

  _CustomerDiscount copyWith({
    _DiscountState? state,
    String? claimCode,
    DateTime? claimExpiresAt,
  }) => _CustomerDiscount(
    businessId: businessId,
    businessName: businessName,
    id: id,
    name: name,
    description: description,
    value: value,
    isPercent: isPercent,
    tiers: tiers,
    products: products,
    branches: branches,
    minimumPurchase: minimumPurchase,
    usageLimit: usageLimit,
    redemptions: redemptions,
    startsAt: startsAt,
    endsAt: endsAt,
    status: status,
    customerTier: customerTier,
    state: state ?? this.state,
    claimCode: claimCode ?? this.claimCode,
    claimExpiresAt: claimExpiresAt ?? this.claimExpiresAt,
  );
}

class CustomerDiscountsScreen extends StatefulWidget {
  const CustomerDiscountsScreen({
    super.key,
    this.customerName,
    this.customerId,
    this.customerEmail,
    this.customerPhone,
    this.onSignInRequired,
    this.autoStartSubscription = false,
    this.isBusinessAccount = false,
  });

  final String? customerName;
  final String? customerId;
  final String? customerEmail;
  final String? customerPhone;
  final VoidCallback? onSignInRequired;
  final bool autoStartSubscription;
  final bool isBusinessAccount;

  @override
  State<CustomerDiscountsScreen> createState() =>
      _CustomerDiscountsScreenState();
}

class _CustomerDiscountsScreenState extends State<CustomerDiscountsScreen> {
  var _selectedState = _DiscountState.available;
  final Razorpay _razorpay = Razorpay();
  List<_CustomerDiscount> _discounts = const [];
  Map<String, Map<String, dynamic>> _redemptions = const {};
  bool _loadingDiscounts = true;
  bool _startingPayment = false;
  bool _checkoutInProgress = false;
  bool _paymentCallbackInProgress = false;
  String? _discountLoadError;
  String? _pendingOrderId;
  final Set<String> _verifiedPaymentIds = <String>{};
  Stream<FirestoreDocument?>? _subscriptionStream;
  Stream<List<FirestoreDocument>>? _businessMembershipStream;
  Stream<List<FirestoreDocument>>? _redemptionStream;

  @override
  void initState() {
    super.initState();
    _bindCustomerStreams();
    _razorpay
      ..on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess)
      ..on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentFailure)
      ..on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
    _loadDiscounts();
    if (widget.autoStartSubscription &&
        widget.customerId != null &&
        !widget.isBusinessAccount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startSubscription();
      });
    }
  }

  @override
  void didUpdateWidget(covariant CustomerDiscountsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.customerId != widget.customerId ||
        oldWidget.isBusinessAccount != widget.isBusinessAccount) {
      _bindCustomerStreams();
    }
  }

  void _bindCustomerStreams() {
    final customerId = widget.customerId;
    _subscriptionStream = customerId == null ||
            widget.isBusinessAccount ||
            !widget.autoStartSubscription
        ? null
        : FirestoreRepository.instance.watchCustomerBasicSubscription(
            customerId,
          );
    _redemptionStream = customerId == null || widget.isBusinessAccount
        ? null
        : FirestoreRepository.instance.watchCustomerDiscountRedemptions(
            customerId,
          );
    _businessMembershipStream = customerId == null || widget.isBusinessAccount
        ? null
        : FirestoreRepository.instance.watchCustomerSubscriptions(customerId);
  }

  void _retryCustomerStreams() {
    if (widget.customerId == null) return;
    setState(_bindCustomerStreams);
  }

  String _firestoreReadError(Object? error, String dataName) {
    if (error is FirebaseException) {
      return switch (error.code) {
        'permission-denied' =>
          '$dataName access was denied by Firestore rules (permission-denied). Check the signed-in UID and deployed rules.',
        'unavailable' =>
          '$dataName could not be reached. Check the device connection and retry.',
        'failed-precondition' =>
          '$dataName query needs a Firestore index (failed-precondition).',
        'unauthenticated' =>
          'Sign in again to load $dataName (unauthenticated).',
        _ => '$dataName could not be loaded (Firebase ${error.code}).',
      };
    }
    return '$dataName could not be loaded. Check the connection and retry.';
  }

  String _basicPaymentErrorMessage(
    FirebaseFunctionsException error,
    String fallback,
  ) {
    if (error.code == 'not-found') {
      return 'Payment service is unavailable right now. Please try again later.';
    }
    if (error.code == 'unauthenticated') {
      return 'Sign in again before starting or verifying a payment.';
    }
    if (error.code == 'permission-denied' &&
        error.message == _businessCustomerActionDeniedMessage) {
      return _customerActionUnavailableMessage;
    }
    return error.message?.trim().isNotEmpty == true ? error.message! : fallback;
  }

  @override
  void dispose() {
    _razorpay.clear();
    super.dispose();
  }

  Future<void> _loadDiscounts() async {
    try {
      final documents = await FirestoreRepository.instance
          .loadPublishedDiscounts(customerId: widget.customerId);
      if (!mounted) return;
      setState(() {
        _discounts = documents
            .map(_CustomerDiscount.fromDocument)
            .toList(growable: false);
        _loadingDiscounts = false;
        _discountLoadError = null;
      });
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry customer discounts',
        ),
      );
      if (!mounted) return;
      setState(() {
        _loadingDiscounts = false;
        _discountLoadError = _firestoreReadError(error, 'Published offers');
      });
    }
  }

  void _updateRedemptions(List<FirestoreDocument> documents) {
    _redemptions = {
      for (final document in documents)
        '${document.data['businessId']}_${document.data['discountId']}':
            document.data,
    };
  }

  List<_CustomerDiscount> _visibleDiscounts(DateTime now) {
    final result = <_CustomerDiscount>[];
    for (final discount in _discounts) {
      final redemption = _redemptions['${discount.businessId}_${discount.id}'];
      final redeemed = redemption?['status'] == 'redeemed';
      final expired =
          discount.status == 'expired' ||
          (discount.endsAt != null && discount.endsAt!.isBefore(now));
      final activeNow =
          discount.status == 'active' &&
          (discount.startsAt == null || !discount.startsAt!.isAfter(now)) &&
          (discount.endsAt == null || !discount.endsAt!.isBefore(now));
      if (!redeemed && !expired && !activeNow) continue;

      final state = redeemed
          ? _DiscountState.redeemed
          : expired
          ? _DiscountState.expired
          : _DiscountState.available;
      final expiresAt = redemption?['claimExpiresAt'];
      final claimExpiresAt = expiresAt is Timestamp ? expiresAt.toDate() : null;
      final claimCodeValue = redemption == null
          ? null
          : redemption['claimCode']?.toString();
      final claimCode =
          redemption?['status'] == 'pending' &&
              claimExpiresAt != null &&
              claimExpiresAt.isAfter(now)
          ? claimCodeValue
          : null;
      result.add(
        discount.copyWith(
          state: state,
          claimCode: claimCode,
          claimExpiresAt: claimExpiresAt,
        ),
      );
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<FirestoreDocument?>(
      stream: _subscriptionStream,
      builder: (context, subscriptionSnapshot) =>
          StreamBuilder<List<FirestoreDocument>>(
            stream: _businessMembershipStream,
            builder: (context, memberships) =>
                StreamBuilder<List<FirestoreDocument>>(
                  stream: _redemptionStream,
                  builder: (context, redemptionSnapshot) {
                    _updateRedemptions(redemptionSnapshot.data ?? const []);
                    final subscription = subscriptionSnapshot.data?.data;
                    final subscriptionActive =
                        !widget.isBusinessAccount &&
                        isActiveBasicMembership(subscription);
                    final now = DateTime.now();
                    final eligibleBusinesses = <String>{
                      for (final record
                          in memberships.data ?? const <FirestoreDocument>[])
                        if (hasActiveBusinessMembership(
                          record.data,
                          record.data['businessId'],
                          now,
                        ))
                          record.data['businessId'] as String,
                    };
                    final visible = _visibleDiscounts(now)
                        .where(
                          (discount) =>
                              discount.state == _selectedState &&
                              (discount.state == _DiscountState.redeemed ||
                                  eligibleBusinesses.contains(
                                    discount.businessId,
                                  )),
                        )
                        .toList();
                    return Scaffold(
                      backgroundColor: SubberryColors.canvas,
                      body: Material(
                        color: SubberryColors.canvas,
                        child: SafeArea(
                          bottom: false,
                          child: ListView(
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(20, 15, 20, 28),
                            children: [
                              const _CustomerPageTopline(),
                              const SizedBox(height: 22),
                              const _Eyebrow('MEMBER-ONLY PERKS'),
                              const SizedBox(height: 7),
                              Text(
                                'My discounts',
                                style: Theme.of(context).textTheme.headlineLarge
                                    ?.copyWith(fontSize: 29),
                              ),
                              const SizedBox(height: 5),
                              const Text(
                                'An active membership unlocks eligible offers at that business.',
                                style: TextStyle(
                                  color: SubberryColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 15),
                              if (widget.autoStartSubscription)
                                _membershipPanel(
                                  subscription: subscription,
                                  active: subscriptionActive,
                                  isLoading:
                                      widget.customerId != null &&
                                      subscriptionSnapshot.connectionState ==
                                          ConnectionState.waiting,
                                  statusError: subscriptionSnapshot.hasError,
                                ),
                              if (widget.autoStartSubscription &&
                                  widget.customerId != null &&
                                  subscriptionSnapshot.hasError)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Column(
                                    children: [
                                      Text(
                                        _firestoreReadError(
                                          subscriptionSnapshot.error,
                                          'Membership status',
                                        ),
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                          fontSize: 11,
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: _retryCustomerStreams,
                                        icon: const Icon(
                                          Icons.refresh_rounded,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          'Retry membership status',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 16),
                              _DiscountStateSelector(
                                selectedState: _selectedState,
                                onSelected: (state) =>
                                    setState(() => _selectedState = state),
                              ),
                              const SizedBox(height: 13),
                              if (widget.customerId != null &&
                                  memberships.connectionState ==
                                      ConnectionState.waiting)
                                const _CustomerEmptyState(
                                  icon: Icons.lock_outline_rounded,
                                  title: 'Checking business memberships',
                                  message: 'Discounts stay locked until membership status is verified.',
                                )
                              else if (memberships.hasError)
                                const _CustomerEmptyState(
                                  icon: Icons.cloud_off_outlined,
                                  title: 'Discounts locked',
                                  message: 'Membership status could not be verified. Discounts remain locked until your account is checked.',
                                )
                              else if (eligibleBusinesses.isEmpty &&
                                  _selectedState != _DiscountState.redeemed)
                                const _CustomerEmptyState(
                                  icon: Icons.lock_outline_rounded,
                                  title: 'Discounts locked',
                                  message: 'Join a business membership to unlock its eligible discounts.',
                                )
                              else if (_loadingDiscounts)
                                const Center(child: CircularProgressIndicator())
                              else if (_discountLoadError != null)
                                _CustomerEmptyState(
                                  icon: Icons.cloud_off_outlined,
                                  title: 'Offers unavailable',
                                  message: _discountLoadError!,
                                )
                              else if (visible.isEmpty)
                                _CustomerEmptyState(
                                  icon: Icons.local_offer_outlined,
                                  title:
                                      'No ${_discountStateLabel(_selectedState).toLowerCase()} discounts',
                                  message: 'Eligible member offers will appear here.',
                                )
                              else
                                for (final discount in visible)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: _DiscountOfferCard(
                                      discount: discount,
                                      onTap: () => _showDiscountDetails(
                                        discount,
                                        subscriptionActive: eligibleBusinesses
                                            .contains(discount.businessId),
                                      ),
                                    ),
                                  ),
                              if (_discountLoadError != null)
                                Align(
                                  alignment: Alignment.center,
                                  child: TextButton.icon(
                                    onPressed: _loadDiscounts,
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: const Text('Retry'),
                                  ),
                                ),
                              const SizedBox(height: 20),
                              const _AccountSectionTitle(
                                title: 'Redemption history',
                                subtitle: 'Offers confirmed by participating businesses.',
                              ),
                              const SizedBox(height: 10),
                              _redemptionHistory(redemptionSnapshot),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
          ),
    );
  }

  Widget _redemptionHistory(AsyncSnapshot<List<FirestoreDocument>> snapshot) {
    if (widget.customerId == null) {
      return const _CustomerEmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'Sign in to view redemption history',
        message:
            'Your redemption records are private to your customer account.',
      );
    }
    if (snapshot.hasError) {
      return Column(
        children: [
          _CustomerEmptyState(
            icon: Icons.cloud_off_outlined,
            title: 'Redemption history unavailable',
            message: _firestoreReadError(snapshot.error, 'Redemption history'),
          ),
          TextButton.icon(
            onPressed: _retryCustomerStreams,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry redemption history'),
          ),
        ],
      );
    }
    if (snapshot.connectionState == ConnectionState.waiting &&
        !snapshot.hasData) {
      return const Padding(
        padding: EdgeInsets.all(14),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final redeemed =
        (snapshot.data ?? const <FirestoreDocument>[])
            .where((document) => document.data['status'] == 'redeemed')
            .toList()
          ..sort((left, right) {
            final leftDate = _customerRecordDate(left.data['redeemedAt']);
            final rightDate = _customerRecordDate(right.data['redeemedAt']);
            if (leftDate == null) return rightDate == null ? 0 : 1;
            if (rightDate == null) return -1;
            return rightDate.compareTo(leftDate);
          });
    if (redeemed.isEmpty) {
      return const _CustomerEmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'No redemptions yet',
        message: 'Confirmed offer redemptions will appear here.',
      );
    }
    return Column(
      children: [
        for (final document in redeemed)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: _redemptionHistoryCard(document),
          ),
      ],
    );
  }

  Widget _redemptionHistoryCard(FirestoreDocument document) {
    final data = document.data;
    final businessId = data['businessId']?.toString();
    final discountId = data['discountId']?.toString();
    _CustomerDiscount? offer;
    for (final discount in _discounts) {
      if (discount.businessId == businessId && discount.id == discountId) {
        offer = discount;
        break;
      }
    }
    final businessName = _customerRecordValue(
      data['businessName'] ?? offer?.businessName,
    );
    final discountName = _customerRecordValue(
      data['discountName'] ?? offer?.name,
    );
    final redeemedAt = _customerRecordDate(data['redeemedAt']);
    final discountAmount = data['discountAmountInr'];
    final purchaseAmount = data['eligiblePurchaseAmountInr'];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.storefront_outlined,
                color: SubberryColors.berry,
                size: 19,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  businessName,
                  style: const TextStyle(
                    color: SubberryColors.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const _SubscriptionStateBadge(label: 'Redeemed'),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            discountName,
            style: const TextStyle(color: SubberryColors.muted, fontSize: 11),
          ),
          const SizedBox(height: 6),
          _AccountInfoRow(
            'Redemption date',
            redeemedAt == null ? 'Not recorded' : _customerDate(redeemedAt),
          ),
          _AccountInfoRow(
            'Discount amount',
            discountAmount is num
                ? _customerMoney(discountAmount)
                : 'Not recorded',
          ),
          if (purchaseAmount is num)
            _AccountInfoRow(
              'Eligible purchase',
              _customerMoney(purchaseAmount),
            ),
        ],
      ),
    );
  }

  Widget _membershipBenefit(String label) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(
        Icons.check_circle_rounded,
        color: Color(0xFFEED9A4),
        size: 15,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(
            color: Color(0xFFF4EFF8),
            fontSize: 11,
            height: 1.25,
          ),
        ),
      ),
    ],
  );

  Widget _membershipDetail(IconData icon, String label) => Row(
    children: [
      Icon(icon, color: const Color(0xFFEED9A4), size: 13),
      const SizedBox(width: 7),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(
            color: Color(0xFFF4EFF8),
            fontSize: 10,
            height: 1.25,
          ),
        ),
      ),
    ],
  );

  void _openDemoPaymentOptions({required bool renew}) {
    if (!demoPaymentsEnabled) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DemoPaymentOptionsScreen(
          onContinueWithRazorpay: () {
            Navigator.of(context).pop();
            unawaited(_startSubscription(renew: renew));
          },
        ),
      ),
    );
  }

  Widget _membershipPanel({
    required Map<String, dynamic>? subscription,
    required bool active,
    required bool isLoading,
    required bool statusError,
  }) {
    if (widget.isBusinessAccount) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [SubberryColors.aubergine, SubberryColors.berry],
          ),
          borderRadius: BorderRadius.circular(19),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'BUSINESS ACCOUNT',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
              ),
            ),
            SizedBox(height: 7),
            Text(
              'Business accounts are exempt from the customer Basic Membership fee. No ₹100 payment is required.',
              style: TextStyle(color: Colors.white, fontSize: 12),
            ),
          ],
        ),
      );
    }
    final status = subscription?['subscriptionStatus']?.toString();
    final paymentStatus = subscription?['paymentStatus']?.toString();
    final wasActivated = subscription?['everActivated'] == true;
    final razorpayPaymentVerified =
        subscription?['paymentMethod'] == 'razorpay' &&
        subscription?['paymentVerificationStatus'] == 'verified' &&
        subscription?['razorpayPaymentId'] is String &&
        (subscription?['razorpayOrderId'] is String ||
            subscription?['razorpayQrCodeId'] is String);
    final activationDate = _customerRecordDate(
      subscription?['activatedAt'] ?? subscription?['startedAt'],
    );
    final expiryDate = _customerRecordDate(subscription?['expiresAt']);
    final remainingDays = expiryDate == null
        ? null
        : (expiryDate.difference(DateTime.now()).inSeconds /
                  Duration.secondsPerDay)
              .ceil();
    final hasActiveMembershipDates =
        activationDate != null || expiryDate != null || remainingDays != null;
    final statusLabel = isLoading
        ? 'Checking membership…'
        : statusError
        ? 'Status unavailable'
        : active
        ? 'Active'
        : status == 'active' && !razorpayPaymentVerified
        ? 'Payment not verified'
        : status == 'payment_pending' ||
              status == 'pending' ||
              paymentStatus == 'pending'
        ? 'Payment pending'
        : status == 'failed' ||
              status == 'payment_failed' ||
              paymentStatus == 'failed'
        ? 'Payment failed'
        : status == 'cancelled'
        ? 'Cancelled'
        : wasActivated || status == 'expired'
        ? 'Membership expired'
        : 'Not subscribed';
    final heading = active
        ? 'Your membership is active'
        : isLoading
        ? 'Checking membership…'
        : statusError
        ? 'Membership status unavailable'
        : 'Unlock Exclusive Benefits';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [SubberryColors.aubergine, SubberryColors.berry],
        ),
        borderRadius: BorderRadius.circular(19),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.card_membership_rounded,
                color: Color(0xFFEED9A4),
                size: 26,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'BASIC MEMBERSHIP',
                      style: TextStyle(
                        color: Color(0xFFEED9A4),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.25,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      heading,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text(
                '₹100',
                style: TextStyle(
                  color: Color(0xFFEED9A4),
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  height: 1,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(width: 10),
              const Padding(
                padding: EdgeInsets.only(bottom: 2),
                child: Text(
                  'for 30 days',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          const Text(
            'One-time payment · Renew when needed',
            style: TextStyle(
              color: Color(0xFFE6DCEF),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 11),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0x1FFFFFFF),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0x33FFFFFF)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  active
                      ? Icons.verified_rounded
                      : statusLabel == 'Payment failed'
                      ? Icons.error_outline_rounded
                      : statusLabel == 'Payment pending'
                      ? Icons.hourglass_top_rounded
                      : Icons.info_outline_rounded,
                  color: const Color(0xFFEED9A4),
                  size: 15,
                ),
                const SizedBox(width: 6),
                Text(
                  statusLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (active && hasActiveMembershipDates) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0x14FFFFFF),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (activationDate != null)
                    _membershipDetail(
                      Icons.calendar_today_rounded,
                      'Activated ${_customerDate(activationDate)}',
                    ),
                  if (expiryDate != null) ...[
                    if (activationDate != null) const SizedBox(height: 6),
                    _membershipDetail(
                      Icons.event_available_rounded,
                      'Expires ${_customerDate(expiryDate)}',
                    ),
                  ],
                  if (remainingDays != null) ...[
                    if (activationDate != null || expiryDate != null)
                      const SizedBox(height: 6),
                    _membershipDetail(
                      Icons.hourglass_bottom_rounded,
                      '$remainingDays ${remainingDays == 1 ? 'day' : 'days'} remaining',
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 13),
          _membershipBenefit('Exclusive member discounts'),
          const SizedBox(height: 6),
          _membershipBenefit('Access to participating businesses'),
          const SizedBox(height: 6),
          _membershipBenefit('Enjoy savings for 30 days'),
          const SizedBox(height: 6),
          _membershipBenefit('No automatic deductions'),
          const SizedBox(height: 11),
          const Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                color: Color(0xFFEED9A4),
                size: 14,
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Secure payments powered by Razorpay',
                  style: TextStyle(
                    color: Color(0xFFE6DCEF),
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          if (widget.customerId == null) ...[
            const SizedBox(height: 12),
            const Text(
              'Sign in to subscribe and redeem member-only offers.',
              style: TextStyle(color: Colors.white, fontSize: 11),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: widget.onSignInRequired,
                style: FilledButton.styleFrom(
                  backgroundColor: SubberryColors.gold,
                  foregroundColor: SubberryColors.aubergine,
                ),
                child: const Text('Sign in to subscribe · ₹100'),
              ),
            ),
          ] else if (statusError) ...[
            const SizedBox(height: 12),
            const Text(
              'Membership status could not be verified. Retry the status check before starting a payment.',
              style: TextStyle(color: Colors.white, fontSize: 11),
            ),
          ] else if (active) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed:
                    isLoading ||
                        _startingPayment ||
                        _checkoutInProgress ||
                        _paymentCallbackInProgress
                    ? null
                    : () => _startSubscription(renew: true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: SubberryColors.gold,
                  side: const BorderSide(color: SubberryColors.gold),
                ),
                child: const Text('Renew Now — ₹100'),
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed:
                    isLoading ||
                        _startingPayment ||
                        _checkoutInProgress ||
                        _paymentCallbackInProgress
                    ? null
                    : () => _startSubscription(renew: wasActivated),
                style: FilledButton.styleFrom(
                  backgroundColor: SubberryColors.gold,
                  foregroundColor: SubberryColors.aubergine,
                ),
                child: _startingPayment
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        wasActivated
                            ? 'Renew Now — ₹100'
                            : 'Subscribe Now — ₹100',
                      ),
              ),
            ),
          ],
          if (demoPaymentsEnabled && !isLoading && !statusError) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed:
                    _startingPayment ||
                        _checkoutInProgress ||
                        _paymentCallbackInProgress
                    ? null
                    : () => _openDemoPaymentOptions(renew: active),
                icon: const Icon(Icons.science_outlined),
                label: const Text('Demo payment options'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: SubberryColors.berry,
                  side: const BorderSide(color: SubberryColors.berry),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _startSubscription({bool renew = false}) async {
    if (_startingPayment || _checkoutInProgress || _paymentCallbackInProgress) {
      return;
    }
    if (widget.isBusinessAccount) {
      _showMessage(_customerActionUnavailableMessage);
      return;
    }
    final uid = widget.customerId;
    if (uid == null) {
      _showMessage('Sign in to subscribe to Basic Membership.');
      return;
    }
    setState(() => _startingPayment = true);
    try {
      final functions = FirebaseFunctions.instanceFor(region: 'us-central1');
      final result = await functions
          .httpsCallable(
            renew ? 'renewMembership' : 'createBasicSubscriptionOrder',
          )
          .call();
      if (result.data is! Map) {
        throw StateError('The payment order response was invalid.');
      }
      final data = Map<String, dynamic>.from(result.data as Map);
      if (data['alreadySubscribed'] == true) {
        _pendingOrderId = null;
        if (mounted) _retryCustomerStreams();
        _showMessage('Your Basic membership is already active.');
        return;
      }
      if (data['active'] == true) {
        _pendingOrderId = null;
        if (mounted) _retryCustomerStreams();
        _showMessage('Your Basic membership is already active.');
        return;
      }

      final keyId = data['keyId'];
      final orderId = data['orderId'];
      final amountValue = data['amount'];
      final currency = data['currency'];
      if (keyId is! String ||
          !keyId.startsWith('rzp_test_') ||
          orderId is! String ||
          orderId.isEmpty ||
          amountValue is! num ||
          amountValue <= 0 ||
          amountValue != amountValue.roundToDouble() ||
          currency is! String ||
          currency.isEmpty) {
        throw StateError(
          'The payment order response was incomplete or invalid.',
        );
      }

      _pendingOrderId = orderId;
      if (!mounted) return;
      setState(() => _checkoutInProgress = true);
      runZonedGuarded<void>(
        () => _razorpay.open({
          'key': keyId,
          'amount': amountValue.toInt(),
          'currency': currency,
          'order_id': orderId,
          'name': 'Subberry',
          'description': 'Basic Membership · 30 days',
          'prefill': {
            if (widget.customerEmail != null) 'email': widget.customerEmail,
            if (widget.customerPhone != null) 'contact': widget.customerPhone,
          },
          'theme': {'color': '#642A70'},
        }),
        _handleCheckoutLaunchError,
      );
    } on FirebaseFunctionsException catch (error) {
      _pendingOrderId = null;
      if (mounted) setState(() => _checkoutInProgress = false);
      _showMessage(
        _basicPaymentErrorMessage(
          error,
          'Could not start the test payment. Please try again.',
        ),
      );
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry Basic subscription checkout',
        ),
      );
      _pendingOrderId = null;
      if (mounted) setState(() => _checkoutInProgress = false);
      _showMessage('Could not start the test payment. Please try again.');
    } finally {
      if (mounted) setState(() => _startingPayment = false);
    }
  }

  void _handleCheckoutLaunchError(Object error, StackTrace stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'Subberry Razorpay Checkout launch',
      ),
    );
    if (!mounted) return;
    setState(() => _checkoutInProgress = false);
    _showMessage(
      'Razorpay Checkout could not open. Please check your connection and try again. Your membership has not been activated.',
    );
  }

  Future<void> _handlePaymentSuccess(PaymentSuccessResponse response) async {
    final orderId = response.orderId ?? _pendingOrderId;
    final paymentId = response.paymentId;
    final signature = response.signature;
    if (orderId == null || paymentId == null || signature == null) {
      if (mounted) {
        setState(() => _checkoutInProgress = false);
        _showMessage(
          'Razorpay returned incomplete payment details. Your membership is not active yet.',
        );
      }
      return;
    }
    if (_paymentCallbackInProgress || _verifiedPaymentIds.contains(paymentId)) {
      return;
    }

    if (mounted) {
      setState(() {
        _checkoutInProgress = false;
        _paymentCallbackInProgress = true;
      });
    } else {
      _paymentCallbackInProgress = true;
      _checkoutInProgress = false;
    }
    var verified = false;
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('verifyBasicSubscriptionPayment')
          .call({
            'orderId': orderId,
            'paymentId': paymentId,
            'signature': signature,
          });
      if (result.data is! Map) {
        throw StateError('The payment verification response was invalid.');
      }
      final data = Map<String, dynamic>.from(result.data as Map);
      if (data['active'] != true) {
        throw StateError(
          'Firebase has not confirmed an active membership for this payment.',
        );
      }
      verified = true;
      _verifiedPaymentIds.add(paymentId);
      _pendingOrderId = null;
      if (mounted) {
        _retryCustomerStreams();
        _showMessage('Payment verified. Your Basic membership is active.');
      }
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        _showMessage(
          _basicPaymentErrorMessage(
            error,
            'Payment verification is pending. Your membership remains inactive.',
          ),
        );
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry payment verification',
        ),
      );
      if (mounted) {
        _showMessage(
          'Payment could not be verified yet. Your membership remains inactive.',
        );
      }
    } finally {
      if (!verified) _verifiedPaymentIds.remove(paymentId);
      if (mounted) {
        setState(() => _paymentCallbackInProgress = false);
      } else {
        _paymentCallbackInProgress = false;
      }
    }
  }

  Future<void> _handlePaymentFailure(PaymentFailureResponse response) async {
    if (_paymentCallbackInProgress) return;
    final orderId = _pendingOrderId;
    final cancelled = response.code == Razorpay.PAYMENT_CANCELLED;
    final paymentId = response.error?['razorpay_payment_id'];
    if (mounted) {
      setState(() {
        _checkoutInProgress = false;
        _paymentCallbackInProgress = true;
      });
    } else {
      _checkoutInProgress = false;
      _paymentCallbackInProgress = true;
    }

    try {
      if (orderId != null) {
        try {
          final result =
              await FirebaseFunctions.instanceFor(region: 'us-central1')
                  .httpsCallable('markBasicSubscriptionPaymentInactive')
                  .call({
                    'orderId': orderId,
                    'status': cancelled ? 'cancelled' : 'failed',
                    if (paymentId is String) 'paymentId': paymentId,
                  });
          if (result.data is Map) {
            final data = Map<String, dynamic>.from(result.data as Map);
            if (data['paymentVerified'] == true && data['active'] == true) {
              _pendingOrderId = null;
              if (mounted) {
                _retryCustomerStreams();
                _showMessage(
                  'Payment verified. Your Basic membership is active.',
                );
              }
              return;
            }
          }
        } on FirebaseFunctionsException catch (error) {
          if (mounted) {
            _showMessage(
              _basicPaymentErrorMessage(
                error,
                'Payment was not completed. Membership status could not be updated.',
              ),
            );
          }
          return;
        } on Object catch (error, stackTrace) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stackTrace,
              library: 'Subberry payment status',
            ),
          );
          if (mounted) {
            _showMessage(
              'Payment was not completed. Membership status could not be updated.',
            );
          }
          return;
        }
      }
      if (mounted) {
        _showMessage(
          cancelled
              ? 'Payment cancelled. Your membership has not changed.'
              : response.message ??
                    'Payment failed. Your membership has not changed.',
        );
      }
    } finally {
      _pendingOrderId = null;
      if (mounted) {
        setState(() => _paymentCallbackInProgress = false);
      } else {
        _paymentCallbackInProgress = false;
      }
    }
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    _showMessage(
      'External wallet selected: ${response.walletName ?? 'unknown wallet'}.',
    );
  }

  Future<void> _requestRedemption(_CustomerDiscount discount) async {
    if (widget.isBusinessAccount) {
      _showMessage(_customerActionUnavailableMessage);
      return;
    }
    final uid = widget.customerId;
    if (uid == null) {
      _showMessage('Sign in to redeem member-only offers.');
      return;
    }
    try {
      final result = await FirebaseFunctions.instance
          .httpsCallable('requestDiscountRedemption')
          .call({'businessId': discount.businessId, 'discountId': discount.id});
      final data = Map<String, dynamic>.from(result.data as Map);
      final code = data['code'] as String?;
      if (code == null) throw StateError('A claim code was not returned.');
      if (!mounted) return;
      final expiry = DateTime.tryParse(data['expiresAt'] as String? ?? '');
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Show this code to business staff'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                code,
                style: Theme.of(dialogContext).textTheme.headlineMedium
                    ?.copyWith(
                      color: SubberryColors.berry,
                      letterSpacing: 2,
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                expiry == null
                    ? 'A business team member must confirm the bill.'
                    : 'Valid until ${_customerDate(expiry)} ${expiry.hour.toString().padLeft(2, '0')}:${expiry.minute.toString().padLeft(2, '0')}.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      final message =
          error.code == 'permission-denied' &&
              error.message == _businessCustomerActionDeniedMessage
          ? _customerActionUnavailableMessage
          : error.message ?? 'This offer could not be claimed.';
      _showMessage(message);
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry discount redemption request',
        ),
      );
      _showMessage('This offer could not be claimed. Please try again.');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showDiscountDetails(
    _CustomerDiscount discount, {
    required bool subscriptionActive,
  }) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: SubberryColors.canvas,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                discount.name,
                style: Theme.of(sheetContext).textTheme.headlineMedium,
              ),
              const SizedBox(height: 5),
              Text(
                discount.description,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                ),
              ),
              if (discount.businessName.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  discount.businessName,
                  style: const TextStyle(
                    color: SubberryColors.berry,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _AccountInfoRow(
                'Offer',
                discount.isPercent
                    ? '${discount.value}% off'
                    : '${_customerMoney(discount.value)} off',
              ),
              _AccountInfoRow('Eligible tier', discount.tier),
              _AccountInfoRow('Products / services', discount.productLabel),
              _AccountInfoRow(
                'Branches',
                discount.branches.isEmpty
                    ? 'All branches'
                    : discount.branches.join(', '),
              ),
              _AccountInfoRow(
                'Minimum purchase',
                _customerMoney(discount.minimumPurchase),
              ),
              _AccountInfoRow('Validity', discount.validity),
              _AccountInfoRow('Usage', discount.usage),
              if (discount.state == _DiscountState.available &&
                  !subscriptionActive) ...[
                const SizedBox(height: 12),
                Text(
                  widget.isBusinessAccount
                      ? 'Business accounts do not pay the customer Basic Membership fee. Customer discounts require a separate customer account.'
                      : 'Join this business membership to unlock its discounts.',
                  style: TextStyle(
                    color: SubberryColors.berry,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ] else if (discount.state == _DiscountState.available &&
                  !discount.isTierEligible) ...[
                const SizedBox(height: 12),
                const Text(
                  'This offer is not available for your current loyalty tier.',
                  style: TextStyle(color: SubberryColors.muted, fontSize: 11),
                ),
              ] else if (discount.state == _DiscountState.available &&
                  discount.claimCode != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: SubberryColors.lavender,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Claim code: ${discount.claimCode}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: SubberryColors.aubergine,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Show this code to authorized business staff. They will verify your eligible purchase before redemption.',
                  style: TextStyle(color: SubberryColors.muted, fontSize: 11),
                ),
              ] else if (discount.state == _DiscountState.available) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: subscriptionActive && discount.isTierEligible
                        ? () => _requestRedemption(discount)
                        : null,
                    child: const Text('Get one-time claim code'),
                  ),
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CustomerPageTopline extends StatelessWidget {
  const _CustomerPageTopline();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Back',
        onPressed: () => Navigator.maybePop(context),
        icon: const Icon(Icons.arrow_back_rounded),
        color: SubberryColors.aubergine,
      ),
      const Spacer(),
      const BrandLockup(compact: true),
    ],
  );
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: const TextStyle(
      color: SubberryColors.berry,
      fontSize: 9,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.4,
    ),
  );
}

class _CustomerSegmentedChoice extends StatelessWidget {
  const _CustomerSegmentedChoice({
    required this.firstLabel,
    required this.secondLabel,
    required this.secondSelected,
    required this.onChanged,
  });

  final String firstLabel;
  final String secondLabel;
  final bool secondSelected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: SubberryColors.lavender,
      borderRadius: BorderRadius.circular(15),
    ),
    child: Row(
      children: [
        _SegmentButton(
          label: firstLabel,
          selected: !secondSelected,
          onTap: () => onChanged(false),
        ),
        _SegmentButton(
          label: secondLabel,
          selected: secondSelected,
          onTap: () => onChanged(true),
        ),
      ],
    ),
  );
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: selected ? SubberryColors.paper : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 3),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? SubberryColors.aubergine : SubberryColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    ),
  );
}

class _CustomerSubscriptionCard extends StatelessWidget {
  const _CustomerSubscriptionCard({
    required this.subscription,
    required this.onTap,
  });

  final _CustomerSubscription subscription;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: SubberryColors.paper,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: SubberryColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 39,
                  height: 39,
                  decoration: BoxDecoration(
                    color: SubberryColors.lavender,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.card_membership_rounded,
                    color: SubberryColors.berry,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subscription.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${subscription.business} · ${subscription.plan}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SubberryColors.muted,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                _SubscriptionStateBadge(label: subscription.statusLabel),
              ],
            ),
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: _SmallDatum(
                    'Amount paid',
                    _customerMoney(subscription.price),
                  ),
                ),
                Expanded(
                  child: _SmallDatum(
                    'Started',
                    subscription.startDate == null
                        ? 'Not recorded'
                        : _customerDate(subscription.startDate!),
                  ),
                ),
                Expanded(
                  child: _SmallDatum(
                    subscription.state == _SubscriptionState.active
                        ? 'Next renewal'
                        : 'Ended',
                    subscription.renewalDate == null
                        ? 'Not recorded'
                        : _customerDate(subscription.renewalDate!),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.auto_awesome_outlined,
                  size: 15,
                  color: SubberryColors.violet,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    subscription.benefits.isEmpty
                        ? 'Business membership benefits'
                        : subscription.benefits.first,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 10,
                    ),
                  ),
                ),
                const Text(
                  'Details  ›',
                  style: TextStyle(
                    color: SubberryColors.berry,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _ExploreMembershipsCard extends StatelessWidget {
  const _ExploreMembershipsCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: SubberryColors.lavender.withValues(alpha: .7),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.explore_outlined,
          color: SubberryColors.berry,
          size: 22,
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Find a new favourite',
                style: TextStyle(
                  color: SubberryColors.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 3),
              Text(
                'Explore local memberships and perks.',
                style: TextStyle(color: SubberryColors.muted, fontSize: 10),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Explore memberships',
          onPressed: onTap,
          icon: const Icon(Icons.arrow_forward_rounded),
          color: SubberryColors.berry,
        ),
      ],
    ),
  );
}

class _SmallDatum extends StatelessWidget {
  const _SmallDatum(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: SubberryColors.muted, fontSize: 8),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: SubberryColors.ink,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _SubscriptionStateBadge extends StatelessWidget {
  const _SubscriptionStateBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final active = label == 'Active';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: active ? const Color(0xFFE6F4EC) : const Color(0xFFF3E8FA),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: active ? const Color(0xFF287A54) : SubberryColors.berry,
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _AccountSectionTitle extends StatelessWidget {
  const _AccountSectionTitle({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 3),
      Text(
        subtitle,
        style: const TextStyle(color: SubberryColors.muted, fontSize: 10),
      ),
    ],
  );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(children: children),
  );
}

class _BenefitLine extends StatelessWidget {
  const _BenefitLine({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        const Icon(
          Icons.check_circle_rounded,
          color: SubberryColors.violet,
          size: 16,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: SubberryColors.ink, fontSize: 11),
          ),
        ),
      ],
    ),
  );
}

class _WhiteMetric extends StatelessWidget {
  const _WhiteMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: Colors.white70, fontSize: 9)),
      const SizedBox(height: 3),
      Text(
        value,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _TierSummary {
  const _TierSummary(this.name, this.threshold, this.discount, this.current);
  final String name;
  final String threshold;
  final String discount;
  final bool current;
}

class _TierCard extends StatelessWidget {
  const _TierCard({required this.tier});
  final _TierSummary tier;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    decoration: BoxDecoration(
      color: tier.current ? SubberryColors.lavender : SubberryColors.paper,
      borderRadius: BorderRadius.circular(15),
      border: Border.all(
        color: tier.current ? SubberryColors.lilac : SubberryColors.line,
      ),
    ),
    child: Row(
      children: [
        Icon(
          tier.current
              ? Icons.workspace_premium_rounded
              : Icons.circle_outlined,
          size: 18,
          color: SubberryColors.berry,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tier.name,
                style: const TextStyle(
                  color: SubberryColors.ink,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                tier.threshold,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 9,
                ),
              ),
            ],
          ),
        ),
        Text(
          tier.discount,
          style: const TextStyle(
            color: SubberryColors.berry,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (tier.current) ...[
          const SizedBox(width: 6),
          const Icon(Icons.check_circle, color: SubberryColors.berry, size: 15),
        ],
      ],
    ),
  );
}

String _discountStateLabel(_DiscountState state) => switch (state) {
  _DiscountState.available => 'Available',
  _DiscountState.redeemed => 'Redeemed',
  _DiscountState.expired => 'Expired',
};

class _DiscountStateSelector extends StatelessWidget {
  const _DiscountStateSelector({
    required this.selectedState,
    required this.onSelected,
  });

  final _DiscountState selectedState;
  final ValueChanged<_DiscountState> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 7,
    children: [
      for (final state in _DiscountState.values)
        ChoiceChip(
          label: Text(_discountStateLabel(state)),
          selected: state == selectedState,
          onSelected: (_) => onSelected(state),
          selectedColor: SubberryColors.lavender,
          labelStyle: TextStyle(
            color: state == selectedState
                ? SubberryColors.berry
                : SubberryColors.muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
          side: BorderSide(
            color: state == selectedState
                ? SubberryColors.lilac
                : SubberryColors.line,
          ),
        ),
    ],
  );
}

class _DiscountOfferCard extends StatelessWidget {
  const _DiscountOfferCard({required this.discount, required this.onTap});
  final _CustomerDiscount discount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isAvailable = discount.state == _DiscountState.available;
    return Material(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: SubberryColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 39,
                    height: 39,
                    decoration: BoxDecoration(
                      color: SubberryColors.lavender,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Icon(
                      Icons.local_offer_outlined,
                      color: SubberryColors.berry,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          discount.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          discount.tier,
                          style: const TextStyle(
                            color: SubberryColors.muted,
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    discount.isPercent
                        ? '${discount.value}%'
                        : _customerMoney(discount.value),
                    style: const TextStyle(
                      color: SubberryColors.berry,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                discount.description,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 10,
                ),
              ),
              const SizedBox(height: 10),
              _AccountInfoRow('Eligible on', discount.productLabel),
              _AccountInfoRow(
                'Minimum purchase',
                _customerMoney(discount.minimumPurchase),
              ),
              _AccountInfoRow('Validity', discount.validity),
              _AccountInfoRow('Usage', discount.usage),
              const SizedBox(height: 9),
              Row(
                children: [
                  _SubscriptionStateBadge(
                    label: _discountStateLabel(discount.state),
                  ),
                  const Spacer(),
                  Text(
                    isAvailable ? 'View offer  ›' : 'View details  ›',
                    style: const TextStyle(
                      color: SubberryColors.berry,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountInfoRow extends StatelessWidget {
  const _AccountInfoRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: SubberryColors.muted, fontSize: 10),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: SubberryColors.ink,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _CustomerEmptyState extends StatelessWidget {
  const _CustomerEmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      children: [
        Icon(icon, size: 27, color: SubberryColors.violet),
        const SizedBox(height: 8),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: SubberryColors.muted,
            fontSize: 10,
            height: 1.4,
          ),
        ),
      ],
    ),
  );
}

class _DemoDataNote extends StatelessWidget {
  const _DemoDataNote();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(
      color: SubberryColors.lavender.withValues(alpha: .65),
      borderRadius: BorderRadius.circular(13),
    ),
    child: const Row(
      children: [
        Icon(Icons.info_outline_rounded, size: 15, color: SubberryColors.berry),
        SizedBox(width: 7),
        Expanded(
          child: Text(
            'Sample customer data for preview; it is not connected to payments.',
            style: TextStyle(color: SubberryColors.muted, fontSize: 9),
          ),
        ),
      ],
    ),
  );
}
