import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../data/cart_test_membership_plans.dart';
import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../services/customer_cart_service.dart';
import '../services/firestore_repository.dart';
import '../services/membership_eligibility.dart';
import '../widgets/brand_components.dart' show CustomerTabBackground, businessLogoAsset;
import '../widgets/membership_eligibility_notice.dart';
import 'membership_checkout_screen.dart';
import 'membership_plans_screen.dart';
import 'payment_method_selection_screen.dart';
import 'plan_selection_screen.dart';

class _CartSurface extends StatelessWidget {
  const _CartSurface({required this.body});

  final Widget body;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: SubberryColors.canvas,
    body: body,
  );
}

typedef CartLoyaltyStreamBuilder = Stream<FirestoreDocument?> Function({
  required String businessId,
  required String customerId,
});

class CartScreen extends StatefulWidget {
  const CartScreen({
    super.key,
    this.business,
    this.onOpenBusinessBag,
    this.onOpenBusinessDiscounts,
    this.planRecordsStreamBuilder,
    this.customerId,
    this.customerSubscriptionsStreamBuilder,
    this.watchLoyaltyMember,
    this.onViewMyMembership,
    this.onViewBusinessPlans,
  });

  final Business? business;
  final ValueChanged<Business>? onOpenBusinessBag;
  final ValueChanged<Business>? onOpenBusinessDiscounts;
  final Stream<List<FirestoreDocument>> Function(String businessId)?
  planRecordsStreamBuilder;
  final String? customerId;
  final CustomerSubscriptionsStreamBuilder? customerSubscriptionsStreamBuilder;
  final CartLoyaltyStreamBuilder? watchLoyaltyMember;
  final VoidCallback? onViewMyMembership;
  final ValueChanged<Business>? onViewBusinessPlans;

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  late final MembershipEligibilityController _eligibility;

  Widget? _purchaseJourneyFor(String businessId) {
    final customerId = widget.customerId;
    final watch = widget.watchLoyaltyMember;
    if (customerId == null || watch == null) return null;
    return _CartPurchaseJourney(
      businessId: businessId,
      customerId: customerId,
      watch: watch,
    );
  }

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

  @override
  Widget build(BuildContext context) {
    final cart = CustomerCartService.instance;
    final business = widget.business;
    return AnimatedBuilder(
      animation: cart,
      builder: (context, _) {
        if (cart.isRestoring) {
          return _CartSurface(
            body: SafeArea(
              child: Column(
                children: [
                  _CartHeader(itemCount: 0, businessName: business?.name),
                  const Expanded(
                    child: Center(
                      child: CircularProgressIndicator(
                        color: SubberryColors.action,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        final customerItems = business == null
            ? cart.customerItems
            : cart.customerItems
                  .where((item) => item.businessId == business.id)
                  .toList();
        final testItems = business == null
            ? cart.testItems
            : cart.testItems
                  .where((item) => item.businessId == business.id)
                  .toList();
        final items = [...customerItems, ...testItems];
        if (items.isEmpty) {
          return _EmptyCartScreen(
            businessName: business?.name,
            onContinueShopping: () => _continueShopping(context),
            showStorageWarning: cart.storageError != null,
          );
        }
        final customerTotal = customerItems.fold<int>(
          0,
          (total, item) => total + (item.priceInr ?? 0),
        );
        final testTotal = testItems.fold<int>(
          0,
          (total, item) => total + (item.priceInr ?? 0),
        );
        final cartTotal = customerTotal + testTotal;
        return _CartSurface(
          body: SafeArea(
            child: Column(
              children: [
                _CartHeader(
                  itemCount: items.length,
                  businessName: business?.name,
                ),
                if (cart.storageError != null) const _CartStorageWarning(),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    children: [
                      if (business != null &&
                          widget.onOpenBusinessDiscounts != null)
                        TextButton.icon(
                          onPressed: () =>
                              widget.onOpenBusinessDiscounts!(business),
                          icon: const Icon(Icons.local_offer_outlined),
                          label: const Text('My Discounts'),
                        ),
                      if (customerItems.isNotEmpty)
                        const _CartSectionHeading(
                          title: 'Your handpicked privileges',
                        ),
                      for (final item in customerItems)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _CartItemTile(
                            item: item,
                            onOpenBusinessBag:
                                business == null &&
                                    widget.onOpenBusinessBag != null
                                ? () => widget.onOpenBusinessBag!(
                                    _cartBusinessForItem(item),
                                  )
                                : null,
                            purchaseJourney: _purchaseJourneyFor(
                              item.businessId,
                            ),
                            eligibility: _eligibility.resultFor(
                              item.businessId,
                              isDemoBusiness: isCartTestBusiness(
                                item.businessId,
                              ),
                            ),
                            onRemove: () => cart.remove(item),
                            onSubscribe: () => _openCartSubscription(
                              context,
                              item,
                              widget.planRecordsStreamBuilder,
                              customerId: widget.customerId,
                              customerSubscriptionsStreamBuilder:
                                  widget.customerSubscriptionsStreamBuilder,
                              onViewMyMembership: widget.onViewMyMembership,
                            ),
                            onChangePlan: () => _openChangePlan(
                              context,
                              item,
                              widget.planRecordsStreamBuilder,
                              customerId: widget.customerId,
                              customerSubscriptionsStreamBuilder:
                                  widget.customerSubscriptionsStreamBuilder,
                              onViewMyMembership: widget.onViewMyMembership,
                            ),
                            onViewMyMembership: widget.onViewMyMembership,
                            onRetryEligibility: _eligibility.retry,
                          ),
                        ),
                      if (testItems.isNotEmpty) ...[
                        const _CartSectionHeading(title: 'DEMO PLANS'),
                        for (final item in testItems)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: _CartItemTile(
                              item: item,
                              eligibility: _eligibility.resultFor(
                                item.businessId,
                                isDemoBusiness: isCartTestBusiness(
                                  item.businessId,
                                ),
                              ),
                              onRemove: () => cart.remove(item),
                              onSubscribe: () => _openCartSubscription(
                                context,
                                item,
                                widget.planRecordsStreamBuilder,
                                customerId: widget.customerId,
                                customerSubscriptionsStreamBuilder:
                                    widget.customerSubscriptionsStreamBuilder,
                                onViewMyMembership: widget.onViewMyMembership,
                              ),
                              onChangePlan: () => _openChangePlan(
                                context,
                                item,
                                widget.planRecordsStreamBuilder,
                                customerId: widget.customerId,
                                customerSubscriptionsStreamBuilder:
                                    widget.customerSubscriptionsStreamBuilder,
                                onViewMyMembership: widget.onViewMyMembership,
                              ),
                              onViewMyMembership: widget.onViewMyMembership,
                              onRetryEligibility: _eligibility.retry,
                            ),
                          ),
                      ],
                      const SizedBox(height: 4),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => _continueShopping(context),
                          icon: const Icon(Icons.arrow_back_rounded, size: 18),
                          label: const Text('discover More Perks'),
                        ),
                      ),
                      const SizedBox(height: 18),
                      _OrderSummary(
                        items: items,
                        customerItems: customerItems,
                        testItems: testItems,
                        customerTotal: customerTotal,
                        testTotal: testTotal,
                        cartTotal: cartTotal,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                  child: Column(
                    children: [
                      if (testItems.isNotEmpty)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 6),
                          child: Text(
                            'Demo checkout is available, but demo payments are not processed.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: SubberryColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => MembershipCheckoutScreen(
                                items: List.unmodifiable(items),
                                planRecordsStreamBuilder:
                                    widget.planRecordsStreamBuilder,
                                onPayRealItem: (item, selection) =>
                                    startCartPayment(
                                      context,
                                      item,
                                      selection,
                                      onViewMySubscriptions:
                                          item.planId ==
                                                  businessBasicPlanRecord.id &&
                                              widget.onViewBusinessPlans != null
                                          ? () => widget.onViewBusinessPlans!(
                                              _cartBusinessForItem(item),
                                            )
                                          : widget.onViewMyMembership,
                                      onContinueShopping: () =>
                                          _continueShopping(context),
                                    ),
                                customerId: widget.customerId,
                                customerSubscriptionsStreamBuilder:
                                    widget.customerSubscriptionsStreamBuilder,
                                onViewMyMembership: widget.onViewMyMembership,
                              ),
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: SubberryColors.accent,
                            foregroundColor: SubberryColors.ink,
                            elevation: 3,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.credit_card_outlined, size: 22),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  items.every(
                                        (item) =>
                                            item.planId ==
                                            businessBasicPlanRecord.id,
                                      )
                                      ? 'unlock my Perks'
                                      : 'Proceed to Checkout',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(Icons.chevron_right_rounded, size: 20),
                            ],
                          ),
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

class _CartHeader extends StatelessWidget {
  const _CartHeader({required this.itemCount, this.businessName});

  final int itemCount;
  final String? businessName;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 20, 8),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Go back',
          onPressed: () => Navigator.of(context).maybePop(),
          color: SubberryColors.action,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            businessName == null ? 'My Berry bag' : '$businessName Berry Bag',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontSize: 22, fontWeight: FontWeight.w800),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: SubberryColors.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.shopping_bag_outlined,
                  size: 18,
                  color: SubberryColors.action,
                ),
                const SizedBox(width: 5),
                Text(
                  '$itemCount ${itemCount == 1 ? 'pass' : 'passes'}',
                  style: const TextStyle(
                    color: SubberryColors.action,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

void _continueShopping(BuildContext context) {
  Navigator.of(context).popUntil((route) => route.isFirst);
}

class _EmptyCartScreen extends StatelessWidget {
  const _EmptyCartScreen({
    required this.onContinueShopping,
    required this.showStorageWarning,
    this.businessName,
  });

  final VoidCallback onContinueShopping;
  final bool showStorageWarning;
  final String? businessName;

  @override
  Widget build(BuildContext context) => _CartSurface(
    body: SafeArea(
      child: Column(
        children: [
          _CartHeader(itemCount: 0, businessName: businessName),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.shopping_cart_outlined,
                      size: 48,
                      color: SubberryColors.action,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Your Cart is empty',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Explore businesses and add your favourite membership plans.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: SubberryColors.muted),
                    ),
                    if (showStorageWarning) ...[
                      const SizedBox(height: 12),
                      const _CartStorageWarning(),
                    ],
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: onContinueShopping,
                      child: const Text('discover More Perks'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _CartStorageWarning extends StatelessWidget {
  const _CartStorageWarning();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(20, 2, 20, 8),
    child: Text(
      'Your Cart could not be saved or restored on this device. '
      'Changes may not be available after restarting the app.',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: SubberryColors.ink,
        fontSize: 12,
        height: 1.35,
      ),
    ),
  );
}

class _OrderSummary extends StatelessWidget {
  const _OrderSummary({
    required this.items,
    required this.customerItems,
    required this.testItems,
    required this.customerTotal,
    required this.testTotal,
    required this.cartTotal,
  });

  final List<CustomerCartItem> items;
  final List<CustomerCartItem> customerItems;
  final List<CustomerCartItem> testItems;
  final int customerTotal;
  final int testTotal;
  final int cartTotal;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Order Summary',
                style: TextStyle(
                  color: SubberryColors.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (testItems.isNotEmpty)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: SubberryColors.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  child: Text(
                    'Demo Mode',
                    style: TextStyle(
                      color: SubberryColors.ink,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        for (final item in items) _OrderSummaryItem(item: item),
        if (customerItems.isNotEmpty && testItems.isNotEmpty) ...[
          const SizedBox(height: 8),
          _OrderSummaryAmount(
            label: 'Membership subtotal',
            amount: customerTotal,
          ),
        ],
        if (testItems.isNotEmpty) ...[
          const SizedBox(height: 5),
          _OrderSummaryAmount(label: 'Demo subtotal', amount: testTotal),
        ],
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 10),
          child: Divider(height: 1, color: SubberryColors.line),
        ),
        _OrderSummaryAmount(
          label: 'Total to Unlock',
          amount: cartTotal,
          emphasize: true,
        ),
        if (testItems.isNotEmpty) ...[
          const SizedBox(height: 6),
          _OrderSummaryAmount(label: 'Payable Now', amount: customerTotal),
        ],
        const SizedBox(height: 10),
        const Text(
          'Each membership is billed separately according to its selected billing period.',
          style: TextStyle(
            color: SubberryColors.muted,
            fontSize: 12,
            height: 1.35,
          ),
        ),
      ],
    ),
  );
}

class _OrderSummaryItem extends StatelessWidget {
  const _OrderSummaryItem({required this.item});

  final CustomerCartItem item;

  @override
  Widget build(BuildContext context) {
    final period = item.billingPeriodLabel;
    final label = [
      '${item.businessName} – ${item.planName ?? 'Membership'}',
      ?period,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              key: ValueKey('cart-summary-${item.businessId}-${item.planId}'),
              style: const TextStyle(
                color: SubberryColors.muted,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '₹${item.priceInr ?? 0}',
            style: const TextStyle(
              color: SubberryColors.ink,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderSummaryAmount extends StatelessWidget {
  const _OrderSummaryAmount({
    required this.label,
    required this.amount,
    this.emphasize = false,
  });

  final String label;
  final int amount;
  final bool emphasize;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            color: emphasize ? SubberryColors.ink : SubberryColors.muted,
            fontSize: emphasize ? 19 : 12,
            fontWeight: emphasize ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
      ),
      Text(
        '₹$amount',
        key: ValueKey('cart-summary-amount-$label'),
        style: TextStyle(
          color: emphasize ? SubberryColors.ink : SubberryColors.ink,
          fontSize: emphasize ? 22 : 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class _CartSectionHeading extends StatelessWidget {
  const _CartSectionHeading({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      title,
      style: const TextStyle(
        color: SubberryColors.action,
        fontSize: 16,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

void _openCartSubscription(
  BuildContext context,
  CustomerCartItem item,
  Stream<List<FirestoreDocument>> Function(String businessId)?
  planRecordsStreamBuilder, {
  String? customerId,
  CustomerSubscriptionsStreamBuilder? customerSubscriptionsStreamBuilder,
  VoidCallback? onViewMyMembership,
}) {
  if (item.isTestPlan) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Test plans cannot be purchased.')),
    );
    return;
  }
  final business = _cartBusinessForItem(item);
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => MembershipPlansScreen(
        business: business,
        isCartItemFlow: true,
        initialPlanId: item.planId,
        expectedCartItem: item,
        planRecordsStream: planRecordsStreamBuilder?.call(item.businessId),
        onPaymentVerified: () => CustomerCartService.instance.remove(item),
        customerId: customerId,
        customerSubscriptionsStreamBuilder: customerSubscriptionsStreamBuilder,
        onViewMyMembership: onViewMyMembership,
      ),
    ),
  );
}

void startCartPayment(
  BuildContext context,
  CustomerCartItem item,
  MembershipPaymentSelection selection, {
  VoidCallback? onViewMySubscriptions,
  VoidCallback? onContinueShopping,
}) {
  if (item.isTestPlan || selection.plan.isTestPlan) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Test plans cannot be purchased.')),
    );
    return;
  }
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PlanSelectionScreen(
        business: selection.business,
        plan: selection.plan,
        razorpayMethod: selection.method.razorpayCategory,
        launchImmediately: true,
        onPaymentVerified: () => CustomerCartService.instance.remove(item),
        onViewMySubscriptions: onViewMySubscriptions,
        onContinueShopping: onContinueShopping,
      ),
    ),
  );
}

Business _cartBusinessForItem(CustomerCartItem item) {
  final storedBusiness = item.business;
  if (storedBusiness == null) {
    return Business(
      id: item.businessId,
      name: item.businessName,
      category: '',
      rating: '',
      offer: '',
      imageUrl: item.imageUrl,
      tint: SubberryColors.surface,
      icon: Icons.storefront_rounded,
      address: '',
      monthlyPrice: 0,
      yearlyPrice: 0,
    );
  }
  if (storedBusiness.id == item.businessId) return storedBusiness;
  return Business.fromFirestore(
    id: item.businessId,
    data: storedBusiness.toFirestore(),
  );
}

void _openChangePlan(
  BuildContext context,
  CustomerCartItem item,
  Stream<List<FirestoreDocument>> Function(String businessId)?
  planRecordsStreamBuilder, {
  String? customerId,
  CustomerSubscriptionsStreamBuilder? customerSubscriptionsStreamBuilder,
  VoidCallback? onViewMyMembership,
}) {
  if (item.isTestPlan && planRecordsStreamBuilder == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Test plans could not be verified. Please try again.'),
      ),
    );
    return;
  }
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => MembershipPlansScreen(
        business: _cartBusinessForItem(item),
        planRecordsStream: planRecordsStreamBuilder?.call(item.businessId),
        onOpenCart: () => Navigator.of(context).pop(),
        customerId: customerId,
        customerSubscriptionsStreamBuilder: customerSubscriptionsStreamBuilder,
        onViewMyMembership: onViewMyMembership,
      ),
    ),
  );
}

class _CartItemTile extends StatelessWidget {
  const _CartItemTile({
    required this.item,
    required this.eligibility,
    this.purchaseJourney,
    required this.onRemove,
    required this.onSubscribe,
    required this.onChangePlan,
    this.onViewMyMembership,
    this.onOpenBusinessBag,
    this.onRetryEligibility,
  });

  final CustomerCartItem item;
  final MembershipEligibilityResult eligibility;
  final Widget? purchaseJourney;
  final VoidCallback onRemove;
  final VoidCallback onSubscribe;
  final VoidCallback onChangePlan;
  final VoidCallback? onViewMyMembership;
  final VoidCallback? onOpenBusinessBag;
  final VoidCallback? onRetryEligibility;

  @override
  Widget build(BuildContext context) {
    final business = item.business;
    final category = business?.category.trim() ?? '';
    final billingPeriod = item.billingPeriodLabel;
    return Material(
      key: ValueKey('cart-item-${item.businessId}-${item.planId}'),
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: item.isTestPlan ? null : onSubscribe,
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _CartBusinessLogo(item: item),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.businessName,
                          style: const TextStyle(
                            color: SubberryColors.ink,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                          softWrap: true,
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
                  if (eligibility.status ==
                          MembershipEligibilityStatus.activeMembership &&
                      !item.isTestPlan)
                    const Tooltip(
                      message: 'Active membership',
                      child: Icon(
                        Icons.check_circle,
                        size: 20,
                        color: SubberryColors.action,
                      ),
                    ),
                  IconButton(
                    tooltip:
                        'Remove cart item ${item.planName ?? item.businessName}',
                    onPressed: onRemove,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ],
              ),
              if (!item.isBusinessEntry) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: SubberryColors.surface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.planName ?? 'Membership',
                        key: ValueKey(
                          'cart-plan-title-${item.businessId}-${item.planId}',
                        ),
                        style: const TextStyle(
                          color: SubberryColors.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 7,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (billingPeriod != null)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: SubberryColors.surface,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                child: Text(
                                  billingPeriod,
                                  style: const TextStyle(
                                    color: SubberryColors.ink,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          Text(
                            '${item.validity ?? 'Duration not specified'} · ₹${item.priceInr ?? 0}',
                            style: const TextStyle(
                              color: SubberryColors.ink,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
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
                    ],
                  ),
                ),
                ?purchaseJourney,
                MembershipEligibilityNotice(
                  result: eligibility,
                  businessName: item.businessName,
                  pendingTitle: 'Unlock Pending',
                  onRetry: onRetryEligibility,
                  onViewMyMembership: onViewMyMembership,
                  boxed: false,
                ),
                const SizedBox(height: 5),
                if (onOpenBusinessBag != null)
                  TextButton(
                    onPressed: onOpenBusinessBag,
                    child: const Text('Open Business Bag'),
                  ),
                Row(
                  children: [
                    if (item.planId != businessBasicPlanRecord.id)
                      TextButton.icon(
                        onPressed: onChangePlan,
                        icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                        label: const Text('Change Plan'),
                      ),
                    if (item.isTestPlan)
                      const Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: Text(
                          'DEMO PLAN',
                          style: TextStyle(
                            color: SubberryColors.ink,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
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
}

class _CartPurchaseJourney extends StatefulWidget {
  const _CartPurchaseJourney({
    required this.businessId,
    required this.customerId,
    required this.watch,
  });

  final String businessId;
  final String customerId;
  final CartLoyaltyStreamBuilder watch;

  @override
  State<_CartPurchaseJourney> createState() => _CartPurchaseJourneyState();
}

class _CartPurchaseJourneyState extends State<_CartPurchaseJourney> {
  late var _loyaltyStream = _watchLoyalty();

  Stream<FirestoreDocument?> _watchLoyalty() => widget.watch(
    businessId: widget.businessId,
    customerId: widget.customerId,
  );

  @override
  void didUpdateWidget(covariant _CartPurchaseJourney oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.businessId != oldWidget.businessId ||
        widget.customerId != oldWidget.customerId ||
        widget.watch != oldWidget.watch) {
      _loyaltyStream = _watchLoyalty();
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<FirestoreDocument?>(
    stream: _loyaltyStream,
    builder: (context, snapshot) {
      final record = snapshot.data?.data;
      if (record == null ||
          snapshot.hasError ||
          snapshot.connectionState == ConnectionState.waiting) {
        return const SizedBox.shrink();
      }
      final tier = (record['currentTier'] ?? record['tier'])?.toString().trim();
      final paise = record['qualifyingSpendPaise'] ?? record['spendPaise'];
      final rupees = record['qualifyingSpendInr'];
      final spend = paise is num
          ? paise / 100
          : rupees is num
          ? rupees
          : null;
      final hasSpend = spend != null && spend.isFinite && spend >= 0;
      final hasTier = tier != null && tier.isNotEmpty;
      if (!hasSpend && !hasTier) return const SizedBox.shrink();
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: SubberryColors.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Your Purchase Journey',
              style: TextStyle(
                color: SubberryColors.action,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (hasSpend)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '\u20b9${spend.toStringAsFixed(spend == spend.roundToDouble() ? 0 : 2)}',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const Text('Total Qualifying Spend'),
                    ],
                  ),
                if (hasTier)
                  Chip(
                    backgroundColor: SubberryColors.surface,
                    avatar: const Icon(Icons.emoji_events_outlined, size: 18),
                    label: Text('$tier Tier'),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _CartBusinessLogo extends StatelessWidget {
  const _CartBusinessLogo({required this.item});

  final CustomerCartItem item;

  @override
  Widget build(BuildContext context) {
    final imageUrl = item.imageUrl.trim();
    final logoAsset = businessLogoAsset(item.businessName);
    final image = logoAsset != null
        ? Image.asset(logoAsset, fit: BoxFit.cover, excludeFromSemantics: true)
        : imageUrl.isEmpty
        ? null
        : Image.network(
            imageUrl,
            key: ValueKey('cart-business-logo-${item.businessId}'),
            width: 48,
            height: 48,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) =>
                const Icon(Icons.storefront_rounded, color: SubberryColors.action),
          );
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: SubberryColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      child:
          image ??
          const Icon(Icons.storefront_rounded, color: SubberryColors.action),
    );
  }
}

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({
    super.key,
    required this.customerId,
    required this.repository,
  });

  final String? customerId;
  final CustomerDataRepository repository;

  @override
  Widget build(BuildContext context) {
    final uid = customerId;
    if (uid == null) {
      return const _UtilityEmptyScreen(
        title: 'Notifications',
        message: 'Sign in to receive membership and renewal updates.',
        icon: Icons.notifications_none_rounded,
      );
    }
    return StreamBuilder<List<FirestoreDocument>>(
      stream: repository.watchCustomerNotifications(uid),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const _UtilityEmptyScreen(
            title: 'Notifications unavailable',
            message: 'We could not load your updates. Please try again later.',
            icon: Icons.cloud_off_outlined,
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final notifications = snapshot.data ?? const [];
        if (notifications.isEmpty) {
          return const _UtilityEmptyScreen(
            title: 'Notifications',
            message: 'You’re all caught up. Renewal updates will appear here.',
            icon: Icons.notifications_none_rounded,
          );
        }
        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            children: [
              Text(
                'YOUR UPDATES',
                style: TextStyle(
                  color: SubberryColors.action,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Notifications',
                style: Theme.of(context).textTheme.headlineLarge
                    ?.copyWith(fontSize: 28),
              ),
              const SizedBox(height: 15),
              for (final notification in notifications)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: SubberryColors.paper,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: SubberryColors.line),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.notifications_active_outlined,
                          color: SubberryColors.action,
                          size: 19,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                notification.data['title']?.toString() ??
                                    'Subberry update',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                notification.data['body']?.toString() ?? '',
                                style: const TextStyle(
                                  color: SubberryColors.muted,
                                  fontSize: 11,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

enum _CustomerPaymentStatus { successful, pending, failed, refunded }

extension _CustomerPaymentStatusLabel on _CustomerPaymentStatus {
  String get label => switch (this) {
    _CustomerPaymentStatus.successful => 'Successful',
    _CustomerPaymentStatus.pending => 'Pending',
    _CustomerPaymentStatus.failed => 'Failed',
    _CustomerPaymentStatus.refunded => 'Refunded',
  };
}

class _CustomerTransaction {
  const _CustomerTransaction({
    required this.id,
    required this.purchase,
    required this.business,
    required this.amount,
    required this.discount,
    required this.paymentMethod,
    required this.date,
    required this.status,
  });

  final String id;
  final String purchase;
  final String business;
  final int amount;
  final int discount;
  final String paymentMethod;
  final DateTime? date;
  final _CustomerPaymentStatus status;

  int get finalAmount => amount - discount;

  static _CustomerTransaction fromDocument(FirestoreDocument document) {
    final data = document.data;
    final rawStatus = data['status']?.toString();
    final status = switch (rawStatus) {
      'captured' || 'successful' => _CustomerPaymentStatus.successful,
      'pending' => _CustomerPaymentStatus.pending,
      'failed' => _CustomerPaymentStatus.failed,
      'refunded' || 'partially_refunded' => _CustomerPaymentStatus.refunded,
      _ => _CustomerPaymentStatus.pending,
    };
    final amountPaise = data['amountPaise'];
    final discountPaise = data['discountPaise'];
    final createdAt = data['createdAt'];
    return _CustomerTransaction(
      id: document.id,
      purchase:
          data['planName']?.toString() ??
          data['planId']?.toString() ??
          'Membership payment',
      business: data['businessName']?.toString() ?? 'Subberry',
      amount: amountPaise is num
          ? (amountPaise / 100).round()
          : data['amount'] is num
          ? (data['amount'] as num).round()
          : 0,
      discount: discountPaise is num
          ? (discountPaise / 100).round()
          : data['discountAmountInr'] is num
          ? (data['discountAmountInr'] as num).round()
          : 0,
      paymentMethod: 'Razorpay',
      date: createdAt is Timestamp
          ? createdAt.toDate()
          : createdAt is DateTime
          ? createdAt
          : null,
      status: status,
    );
  }
}

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({
    super.key,
    this.userName,
    required this.customerId,
    required this.repository,
  });

  final String? userName;
  final String? customerId;
  final CustomerDataRepository repository;

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  final _searchController = TextEditingController();
  late Stream<List<FirestoreDocument>>? _transactions = _watchTransactions();
  String _statusFilter = 'All';
  String _dateFilter = 'All dates';

  Stream<List<FirestoreDocument>>? _watchTransactions() {
    final uid = widget.customerId;
    return uid == null ? null : widget.repository.watchCustomerTransactions(uid);
  }

  @override
  void didUpdateWidget(covariant TransactionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.customerId != widget.customerId ||
        oldWidget.repository != widget.repository) {
      _transactions = _watchTransactions();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_CustomerTransaction> _visibleTransactions(
    List<_CustomerTransaction> transactions,
  ) {
    final query = _searchController.text.trim().toLowerCase();
    final now = DateTime.now();
    return transactions.where((transaction) {
      final matchesQuery =
          query.isEmpty ||
          transaction.id.toLowerCase().contains(query) ||
          transaction.purchase.toLowerCase().contains(query) ||
          transaction.business.toLowerCase().contains(query);
      final matchesStatus =
          _statusFilter == 'All' || transaction.status.label == _statusFilter;
      final matchesDate = switch (_dateFilter) {
        'Last 7 days' =>
          transaction.date != null &&
              !transaction.date!.isBefore(
                DateTime(
                  now.year,
                  now.month,
                  now.day,
                ).subtract(const Duration(days: 6)),
              ),
        'Last 30 days' =>
          transaction.date != null &&
              !transaction.date!.isBefore(
                DateTime(
                  now.year,
                  now.month,
                  now.day,
                ).subtract(const Duration(days: 29)),
              ),
        _ => true,
      };
      return matchesQuery && matchesStatus && matchesDate;
    }).toList();
  }

  @override
  Widget build(BuildContext context) =>
      CustomerTabBackground(child: _buildPage(context));

  Widget _buildPage(BuildContext context) {
    final uid = widget.customerId;
    if (uid == null) {
      return const SafeArea(
        child: _EmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Sign in to view transactions',
          message: 'Your verified membership payment history appears here.',
        ),
      );
    }
    return StreamBuilder<List<FirestoreDocument>>(
      stream: _transactions,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const SafeArea(
            child: _EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Transactions unavailable',
              message:
                  'We could not load your history. Please try again later.',
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final transactions =
            (snapshot.data ?? const [])
                .map(_CustomerTransaction.fromDocument)
                .toList()
              ..sort((left, right) {
                final leftDate = left.date;
                final rightDate = right.date;
                if (leftDate == null) return rightDate == null ? 0 : 1;
                if (rightDate == null) return -1;
                return rightDate.compareTo(leftDate);
              });
        return _buildTransactions(context, transactions);
      },
    );
  }

  Widget _buildTransactions(
    BuildContext context,
    List<_CustomerTransaction> transactions,
  ) {
    final name = widget.userName?.trim();
    final visible = _visibleTransactions(transactions);
    return SafeArea(
      bottom: false,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        children: [
          Text(
            name == null || name.isEmpty
                ? 'My transactions'
                : '$name’s transactions',
            style: Theme.of(context).textTheme.headlineLarge
                ?.copyWith(fontSize: 28),
          ),
          const SizedBox(height: 17),
          TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search ID, purchase or business',
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: SubberryColors.action,
              ),
              isDense: true,
              filled: true,
              fillColor: SubberryColors.paper,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: SubberryColors.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: SubberryColors.line),
              ),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _statusFilter,
                  isExpanded: true,
                  decoration: _transactionFilterDecoration('Payment status'),
                  items:
                      [
                            'All',
                            for (final status in _CustomerPaymentStatus.values)
                              status.label,
                          ]
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(
                                value,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                  onChanged: (value) =>
                      setState(() => _statusFilter = value ?? 'All'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _dateFilter,
                  isExpanded: true,
                  decoration: _transactionFilterDecoration('Date range'),
                  items: const [
                    DropdownMenuItem(
                      value: 'All dates',
                      child: Text('All dates'),
                    ),
                    DropdownMenuItem(
                      value: 'Last 7 days',
                      child: Text('Last 7 days'),
                    ),
                    DropdownMenuItem(
                      value: 'Last 30 days',
                      child: Text('Last 30 days'),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _dateFilter = value ?? 'All dates'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (visible.isEmpty)
            const _EmptyState(
              icon: Icons.search_off_rounded,
              title: 'No transactions found',
              message: 'Verified membership payments will appear here.',
            )
          else
            for (final transaction in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: _CustomerTransactionCard(
                  transaction: transaction,
                  onTap: () => _showReceipt(transaction),
                ),
              ),
          const SizedBox(height: 9),
        ],
      ),
    );
  }

  InputDecoration _transactionFilterDecoration(String label) => InputDecoration(
    labelText: label,
    isDense: true,
    filled: true,
    fillColor: SubberryColors.paper,
    contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 13),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: SubberryColors.line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: SubberryColors.line),
    ),
  );

  Future<void> _showReceipt(
    _CustomerTransaction transaction,
  ) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: SubberryColors.canvas,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Payment receipt',
              style: Theme.of(sheetContext).textTheme.headlineMedium,
            ),
            const SizedBox(height: 4),
            Text(
              transaction.id,
              style: const TextStyle(color: SubberryColors.muted, fontSize: 11),
            ),
            const SizedBox(height: 14),
            _receiptRow('Purchase', transaction.purchase),
            _receiptRow('Business', transaction.business),
            _receiptRow(
              'Date',
              transaction.date == null
                  ? 'Not recorded'
                  : _formatTransactionDate(transaction.date!),
            ),
            _receiptRow('Payment method', transaction.paymentMethod),
            _receiptRow('Payment status', transaction.status.label),
            const Divider(height: 22),
            _receiptRow('Amount', _formatTransactionMoney(transaction.amount)),
            _receiptRow(
              'Applied discount',
              '−${_formatTransactionMoney(transaction.discount)}',
            ),
            _receiptRow(
              'Final amount paid',
              _formatTransactionMoney(transaction.finalAmount),
              emphasize: true,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => Navigator.pop(sheetContext),
                icon: const Icon(Icons.check_rounded),
                label: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CustomerTransactionCard extends StatelessWidget {
  const _CustomerTransactionCard({
    required this.transaction,
    required this.onTap,
  });

  final _CustomerTransaction transaction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: SubberryColors.paper,
    borderRadius: BorderRadius.circular(17),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(17),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: SubberryColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    transaction.purchase,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                _PaymentStatusBadge(label: transaction.status.label),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              '${transaction.business} · ${transaction.id}',
              style: const TextStyle(color: SubberryColors.muted, fontSize: 9),
            ),
            const Divider(height: 18),
            Row(
              children: [
                Expanded(
                  child: _TransactionDatum(
                    'Amount',
                    _formatTransactionMoney(transaction.amount),
                  ),
                ),
                Expanded(
                  child: _TransactionDatum(
                    'Discount',
                    '−${_formatTransactionMoney(transaction.discount)}',
                  ),
                ),
                Expanded(
                  child: _TransactionDatum(
                    'Paid',
                    _formatTransactionMoney(transaction.finalAmount),
                    emphasize: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                const Icon(
                  Icons.payments_outlined,
                  size: 15,
                  color: SubberryColors.action,
                ),
                const SizedBox(width: 5),
                Text(
                  transaction.paymentMethod,
                  style: const TextStyle(fontSize: 9),
                ),
                const Spacer(),
                Text(
                  transaction.date == null
                      ? 'Not recorded'
                      : _formatTransactionDate(transaction.date!),
                  style: const TextStyle(
                    color: SubberryColors.muted,
                    fontSize: 9,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Align(
              alignment: Alignment.centerRight,
              child: Text(
                'View receipt  ›',
                style: TextStyle(
                  color: SubberryColors.action,
                  fontSize: 9,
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

class _TransactionDatum extends StatelessWidget {
  const _TransactionDatum(this.label, this.value, {this.emphasize = false});

  final String label;
  final String value;
  final bool emphasize;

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
        style: TextStyle(
          color: emphasize ? SubberryColors.action : SubberryColors.ink,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _PaymentStatusBadge extends StatelessWidget {
  const _PaymentStatusBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = switch (label) {
      'Successful' => SubberryColors.action,
      'Pending' => SubberryColors.muted,
      'Failed' => SubberryColors.ink,
      _ => SubberryColors.action,
    };
    final background = switch (label) {
      'Successful' => SubberryColors.selection,
      'Pending' => SubberryColors.surface,
      'Failed' => SubberryColors.surface,
      _ => SubberryColors.selection,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

Widget _receiptRow(String label, String value, {bool emphasize = false}) =>
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: SubberryColors.muted, fontSize: 11),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: SubberryColors.ink,
                fontSize: 11,
                fontWeight: emphasize ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

String _formatTransactionMoney(num amount) => '₹${amount.round()}';

String _formatTransactionDate(DateTime date) {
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

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.onEditProfile,
    required this.onNotifications,
    required this.onPrivacy,
    required this.onTerms,
  });

  final VoidCallback onEditProfile;
  final VoidCallback onNotifications;
  final VoidCallback onPrivacy;
  final VoidCallback onTerms;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _SettingsAction(
            icon: Icons.person_outline_rounded,
            title: 'Profile details',
            subtitle: 'Update your name and email address',
            onTap: onEditProfile,
          ),
          _SettingsAction(
            icon: Icons.notifications_none_rounded,
            title: 'Notifications',
            subtitle: 'View your latest updates',
            onTap: onNotifications,
          ),
          _SettingsAction(
            icon: Icons.privacy_tip_outlined,
            title: 'Privacy policy',
            subtitle: 'How account information is handled',
            onTap: onPrivacy,
          ),
          _SettingsAction(
            icon: Icons.description_outlined,
            title: 'Terms and conditions',
            subtitle: 'Review the terms for using Subberry',
            onTap: onTerms,
          ),
        ],
      ),
    );
  }
}

class HelpSupportScreen extends StatelessWidget {
  const HelpSupportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Help & support')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Text(
            'How can we help?',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text(
            'Helpful answers for this Subberry demo.',
            style: TextStyle(color: SubberryColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 16),
          const _HelpAnswer(
            title: 'I cannot sign in',
            answer:
                'Check that your Firebase project is configured and that the '
                'selected sign-in provider is enabled. Use “Forgot password?” '
                'on the sign-in screen to request an email reset.',
          ),
          const _HelpAnswer(
            title: 'How do subscriptions work?',
            answer:
                'Choose a business, select a plan, then review the confirmation. '
                'This demo does not collect payment or activate a real subscription.',
          ),
          const _HelpAnswer(
            title: 'How do I update my profile?',
            answer:
                'Open Profile and tap the edit icon. Email changes require '
                'verification from the address you enter.',
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: SubberryColors.selection,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text(
              'A support email address has not been configured for this build.',
              style: TextStyle(
                color: SubberryColors.ink,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum LegalDocument { privacy, terms }

class LegalDocumentScreen extends StatelessWidget {
  const LegalDocumentScreen({super.key, required this.document});

  final LegalDocument document;

  @override
  Widget build(BuildContext context) {
    final title = document == LegalDocument.privacy
        ? 'Privacy policy'
        : 'Terms and conditions';
    final message = document == LegalDocument.privacy
        ? 'The approved privacy policy has not been configured for this app. '
              'This build uses Firebase Authentication for account sign-in '
              'when Firebase is configured, and the business listings are '
              'local sample data. Do not treat this notice as a production '
              'privacy policy.'
        : 'The approved terms and conditions have not been configured for '
              'this app. Subscription selection and confirmation are a demo; '
              'no payment is collected and no real subscription is activated.';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: SubberryColors.selection,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              message,
              style: const TextStyle(
                color: SubberryColors.ink,
                fontSize: 13,
                height: 1.55,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class NeighbourhoodScreen extends StatelessWidget {
  const NeighbourhoodScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Your neighbourhood')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'DEFAULT LOCATION',
            style: TextStyle(
              color: SubberryColors.action,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: SubberryColors.paper,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: SubberryColors.line),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  color: SubberryColors.action,
                ),
                SizedBox(width: 11),
                Expanded(
                  child: Text(
                    'Hyderabad, Telangana, India',
                    style: TextStyle(
                      color: SubberryColors.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Business listings and offers are shown for Hyderabad. Subberry '
            'does not access device location or change this location '
            'automatically.',
            style: TextStyle(
              color: SubberryColors.muted,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _HelpAnswer extends StatelessWidget {
  const _HelpAnswer({required this.title, required this.answer});

  final String title;
  final String answer;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      color: SubberryColors.paper,
      child: ExpansionTile(
        title: Text(
          title,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text(
            answer,
            style: const TextStyle(
              color: SubberryColors.muted,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsAction extends StatelessWidget {
  const _SettingsAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(16),
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: SubberryColors.line),
          ),
          leading: Icon(icon, color: SubberryColors.action),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        ),
      ),
    );
  }
}

class _UtilityEmptyScreen extends StatelessWidget {
  const _UtilityEmptyScreen({
    required this.title,
    required this.message,
    required this.icon,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 20, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Go back',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 36),
                  child: _EmptyState(
                    icon: icon,
                    message: message,
                    title: title,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.message, this.title});

  final IconData icon;
  final String message;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 68,
          height: 68,
          decoration: BoxDecoration(
            color: SubberryColors.selection,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Icon(icon, color: SubberryColors.action, size: 29),
        ),
        const SizedBox(height: 17),
        if (title != null) ...[
          Text(
            title!,
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
        ],
        Text(
          message,
          style: const TextStyle(
            color: SubberryColors.muted,
            fontSize: 12,
            height: 1.5,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
