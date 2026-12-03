import 'package:material_ui/material_ui.dart';

import '../data/cart_test_membership_plans.dart';
import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../services/customer_cart_service.dart';
import '../services/firestore_repository.dart';
import '../services/membership_eligibility.dart';
import 'payment_method_selection_screen.dart';
import '../widgets/brand_components.dart';
import '../widgets/membership_eligibility_notice.dart';

class MembershipCheckoutScreen extends StatefulWidget {
  const MembershipCheckoutScreen({
    super.key,
    required this.items,
    required this.onPayRealItem,
    this.planRecordsStreamBuilder,
    this.customerId,
    this.customerSubscriptionsStreamBuilder,
    this.onViewMyMembership,
  });

  final List<CustomerCartItem> items;
  final void Function(
    CustomerCartItem item,
    MembershipPaymentSelection selection,
  )
  onPayRealItem;
  final Stream<List<FirestoreDocument>> Function(String businessId)?
  planRecordsStreamBuilder;
  final String? customerId;
  final CustomerSubscriptionsStreamBuilder? customerSubscriptionsStreamBuilder;
  final VoidCallback? onViewMyMembership;

  @override
  State<MembershipCheckoutScreen> createState() =>
      _MembershipCheckoutScreenState();
}

class _MembershipCheckoutScreenState extends State<MembershipCheckoutScreen> {
  late final MembershipEligibilityController _eligibility;
  final Set<String> _openingPaymentOptionsFor = {};

  @override
  void initState() {
    super.initState();
    _eligibility = MembershipEligibilityController(
      customerId: widget.customerId,
      streamBuilder: widget.customerSubscriptionsStreamBuilder,
    )..addListener(_onEligibilityChanged);
  }

  @override
  void dispose() {
    _eligibility
      ..removeListener(_onEligibilityChanged)
      ..dispose();
    super.dispose();
  }

  void _onEligibilityChanged() {
    if (mounted) setState(() {});
  }

  MembershipEligibilityResult _eligibilityFor(CustomerCartItem item) =>
      _eligibility.resultFor(
        item.businessId,
        isDemoBusiness: isCartTestBusiness(item.businessId),
        selectedPlanId: item.planId,
        selectedBillingPeriod: item.billingPeriodLabel?.toLowerCase(),
        selectedAmountPaise: item.priceInr == null
            ? null
            : item.priceInr! * 100,
      );

  Future<void> _openPaymentOptions(CustomerCartItem item) async {
    if (_openingPaymentOptionsFor.contains(item.businessId)) return;
    setState(() => _openingPaymentOptionsFor.add(item.businessId));
    try {
      final selection = await Navigator.of(context)
          .push<MembershipPaymentSelection>(
            MaterialPageRoute<MembershipPaymentSelection>(
              builder: (_) => PaymentMethodSelectionScreen(
                item: item,
                business: item.business ?? _fallbackBusiness(item),
                customerId: widget.customerId,
                planRecordsStreamBuilder: widget.planRecordsStreamBuilder,
                customerSubscriptionsStreamBuilder:
                    widget.customerSubscriptionsStreamBuilder,
              ),
            ),
          );
      if (!mounted || selection == null) return;
      if (item.isTestPlan) {
        _showDemoPaymentPreview(context, item);
        return;
      }
      final eligibility = _eligibilityFor(item);
      if (!eligibility.canPurchase) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              eligibility.message ??
                  'Membership eligibility could not be verified.',
            ),
          ),
        );
        return;
      }
      widget.onPayRealItem(item, selection);
    } finally {
      _openingPaymentOptionsFor.remove(item.businessId);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = CustomerCartService.instance;
    return AnimatedBuilder(
      animation: cart,
      builder: (context, _) {
        final currentItems = cart.items;
        final selectedItems = widget.items
            .where(currentItems.contains)
            .toList(growable: false);
        final total = selectedItems.fold<int>(
          0,
          (sum, item) => sum + (item.priceInr ?? 0),
        );
        final hasDemoItems = selectedItems.any((item) => item.isTestPlan);
        return Scaffold(
          backgroundColor: SubberryColors.canvas,
          body: SafeArea(
            child: Column(
              children: [
                _CheckoutHeader(),
                Expanded(
                  child: selectedItems.isEmpty
                      ? _CheckoutEmptyState(
                          onBack: () => Navigator.of(context).maybePop(),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 22),
                          children: [
                            Text(
                              '${selectedItems.length} ${selectedItems.length == 1 ? 'membership' : 'memberships'} selected',
                              style: const TextStyle(
                                color: SubberryColors.muted,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (hasDemoItems) ...[
                              const SizedBox(height: 12),
                              const _DemoModeBadge(),
                            ],
                            const SizedBox(height: 14),
                            for (final item in selectedItems)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: Builder(
                                  builder: (context) {
                                    final eligibility = _eligibilityFor(item);
                                    return _CheckoutMembershipCard(
                                      item: item,
                                      eligibility: eligibility,
                                      onViewMyMembership:
                                          widget.onViewMyMembership,
                                      onRetry: _eligibility.retry,
                                      onPay:
                                          eligibility.canPurchase &&
                                              !_openingPaymentOptionsFor
                                                  .contains(item.businessId)
                                          ? () => _openPaymentOptions(item)
                                          : null,
                                    );
                                  },
                                ),
                              ),
                            const SizedBox(height: 4),
                            const Text(
                              'Each membership is billed separately according to its selected billing period.',
                              style: TextStyle(
                                color: SubberryColors.muted,
                                fontSize: 12,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                ),
                if (selectedItems.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                    decoration: const BoxDecoration(
                      color: SubberryColors.paper,
                      border: Border(
                        top: BorderSide(color: SubberryColors.line),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            selectedItems.length == 1
                                ? 'Total Amount'
                                : 'Total Membership Value',
                            style: const TextStyle(
                              color: SubberryColors.ink,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '₹$total',
                          style: const TextStyle(
                            color: SubberryColors.aubergine,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CheckoutHeader extends StatelessWidget {
  const _CheckoutHeader();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 20, 8),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Back to Cart',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_rounded),
          style: IconButton.styleFrom(
            foregroundColor: SubberryColors.aubergine,
            backgroundColor: SubberryColors.paper,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Membership Checkout',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _CheckoutMembershipCard extends StatelessWidget {
  const _CheckoutMembershipCard({
    required this.item,
    required this.eligibility,
    required this.onPay,
    this.onViewMyMembership,
    this.onRetry,
  });

  final CustomerCartItem item;
  final MembershipEligibilityResult eligibility;
  final VoidCallback? onPay;
  final VoidCallback? onViewMyMembership;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final business = item.business ?? _fallbackBusiness(item);
    final category = business.category.trim();
    final period = item.billingPeriodLabel;
    final billingUnit = period == 'Monthly'
        ? 'month'
        : period == 'Yearly'
        ? 'year'
        : 'billing period';
    return Container(
      key: ValueKey('checkout-membership-${item.businessId}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SubberryColors.line),
        boxShadow: [
          BoxShadow(
            color: SubberryColors.aubergine.withValues(alpha: .04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BusinessPhoto(
                business: business,
                imageUrl: item.imageUrl,
                width: 58,
                height: 58,
                radius: BorderRadius.circular(15),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.businessName,
                      style: const TextStyle(
                        color: SubberryColors.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (category.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        category,
                        style: const TextStyle(
                          color: SubberryColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (item.isTestPlan) ...[
                const SizedBox(width: 8),
                const _DemoModeBadge(compact: true),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Text(
            item.planName ?? 'Membership',
            style: const TextStyle(
              color: SubberryColors.aubergine,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            '₹${item.priceInr ?? 0} / $billingUnit',
            style: const TextStyle(
              color: SubberryColors.ink,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 7),
          if (period != null)
            Text(
              'Billing period: $period',
              style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
            ),
          Text(
            'Duration: ${item.validity ?? 'Not specified'}',
            style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            period == null
                ? 'Recurring membership'
                : '$period recurring membership',
            style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
          ),
          if (item.benefits.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              item.benefits.join(' · '),
              style: const TextStyle(
                color: SubberryColors.muted,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
          MembershipEligibilityNotice(
            result: eligibility,
            businessName: item.businessName,
            onViewMyMembership: onViewMyMembership,
            onRetry: onRetry,
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: ValueKey('checkout-pay-${item.businessId}'),
              onPressed: onPay,
              style: FilledButton.styleFrom(
                backgroundColor: SubberryColors.berry,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              child: Text('Pay ₹${item.priceInr ?? 0}'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DemoModeBadge extends StatelessWidget {
  const _DemoModeBadge({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: SubberryColors.lavender,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 5 : 7,
      ),
      child: Text(
        'Demo Mode',
        style: TextStyle(
          color: SubberryColors.aubergine,
          fontSize: compact ? 10 : 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class _CheckoutEmptyState extends StatelessWidget {
  const _CheckoutEmptyState({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.receipt_long_outlined,
            size: 44,
            color: SubberryColors.berry,
          ),
          const SizedBox(height: 12),
          Text(
            'No memberships selected',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onBack, child: const Text('Back to Cart')),
        ],
      ),
    ),
  );
}

Future<void> _showDemoPaymentPreview(
  BuildContext context,
  CustomerCartItem item,
) async {
  if (!item.isTestPlan || !isCartTestModeEnabled) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Demo checkout is only available in debug mode.'),
      ),
    );
    return;
  }
  final billingPeriod = item.billingPeriodLabel ?? 'Not specified';
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Demo Payment Preview'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _DemoModeBadge(),
            const SizedBox(height: 14),
            Text(
              item.businessName,
              style: const TextStyle(
                color: SubberryColors.ink,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              item.planName ?? 'Membership',
              style: const TextStyle(
                color: SubberryColors.aubergine,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text('Payment amount: ₹${item.priceInr ?? 0}'),
            Text('Billing period: $billingPeriod'),
            Text('Duration: ${item.validity ?? 'Not specified'}'),
            const SizedBox(height: 14),
            const Text(
              'This is a demo payment preview. No payment will be processed.',
              style: TextStyle(color: SubberryColors.ink, height: 1.4),
            ),
            const SizedBox(height: 8),
            const Text(
              'Actual Razorpay Test Mode payments require valid backend membership plans.',
              style: TextStyle(
                color: SubberryColors.muted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Back to Checkout'),
        ),
      ],
    ),
  );
}

Business _fallbackBusiness(CustomerCartItem item) => Business(
  id: item.businessId,
  name: item.businessName,
  category: '',
  rating: '',
  offer: '',
  imageUrl: item.imageUrl,
  tint: SubberryColors.lavender,
  icon: Icons.storefront_rounded,
  address: '',
  monthlyPrice: 0,
  yearlyPrice: 0,
);
