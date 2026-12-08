import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../services/firestore_repository.dart';
import '../services/membership_eligibility.dart';
import '../services/customer_cart_service.dart';
import 'customer_utility_screens.dart';
import 'membership_plans_screen.dart';

class BusinessDetailsScreen extends StatefulWidget {
  const BusinessDetailsScreen({
    super.key,
    required this.business,
    this.planRecordsStreamBuilder,
    this.customerId,
    this.customerSubscriptionsStreamBuilder,
    this.onViewMyMembership,
    this.onOpenCart,
    this.onProceedToCheckout,
    this.showBusinessBasicSubscription = false,
    this.scrollToMembershipPlans = false,
  });

  final Business business;
  final Stream<List<FirestoreDocument>> Function(String businessId)?
  planRecordsStreamBuilder;
  final String? customerId;
  final CustomerSubscriptionsStreamBuilder? customerSubscriptionsStreamBuilder;
  final VoidCallback? onViewMyMembership;
  final VoidCallback? onOpenCart;
  final VoidCallback? onProceedToCheckout;
  final bool showBusinessBasicSubscription;
  final bool scrollToMembershipPlans;

  @override
  State<BusinessDetailsScreen> createState() => _BusinessDetailsScreenState();
}

class _BusinessDetailsScreenState extends State<BusinessDetailsScreen> {
  final GlobalKey<MembershipPlansScreenState> _membershipPlansKey =
      GlobalKey<MembershipPlansScreenState>();
  bool _businessSubscriptionActive = false;
  late Stream<List<FirestoreDocument>>? _plansStream = _watchPlans();

  Stream<List<FirestoreDocument>>? _watchPlans() =>
      widget.planRecordsStreamBuilder?.call(widget.business.id);

  @override
  void didUpdateWidget(covariant BusinessDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.business.id != widget.business.id ||
        oldWidget.planRecordsStreamBuilder != widget.planRecordsStreamBuilder) {
      _plansStream = _watchPlans();
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.scrollToMembershipPlans) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final plansContext = _membershipPlansKey.currentContext;
        if (mounted && plansContext != null) {
          Scrollable.ensureVisible(plansContext);
        }
      });
    }
  }

  void _openCart(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CartScreen(
          planRecordsStreamBuilder: widget.planRecordsStreamBuilder,
          customerId: widget.customerId,
          customerSubscriptionsStreamBuilder:
              widget.customerSubscriptionsStreamBuilder,
          onViewMyMembership: widget.onViewMyMembership,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: SubberryColors.canvas,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _cover(context)),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(22, 23, 22, 28),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.business.category,
                        style: const TextStyle(
                          color: SubberryColors.action,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.15,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        widget.business.name,
                        style: Theme.of(context).textTheme.headlineLarge
                            ?.copyWith(fontSize: 30, letterSpacing: -.8),
                      ),
                      const SizedBox(height: 14),
                      const _DetailLabel(label: 'ABOUT'),
                      const SizedBox(height: 7),
                      Text(
                        widget.business.about,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: SubberryColors.ink.withValues(alpha: .8),
                          fontSize: 13,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: SubberryColors.selection,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              color: SubberryColors.action,
                              size: 18,
                            ),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'Eligible exclusive discounts appear in My Discounts after Basic Membership activation.',
                                style: TextStyle(
                                  color: SubberryColors.ink,
                                  fontSize: 11,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 19,
                            color: SubberryColors.action,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _DetailLabel(label: 'LOCATION'),
                                const SizedBox(height: 5),
                                Text(
                                  widget.business.address,
                                  style: TextStyle(
                                    color: SubberryColors.muted,
                                    fontSize: 12,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      MembershipPlansScreen(
                        key: _membershipPlansKey,
                        embedded: true,
                        showBusinessBasicSubscription:
                            widget.showBusinessBasicSubscription,
                        onBusinessSubscriptionActiveChanged: (active) {
                          if (active != _businessSubscriptionActive) {
                            setState(() => _businessSubscriptionActive = active);
                          }
                        },
                        business: widget.business,
                        planRecordsStream: _plansStream,
                        customerId: widget.customerId,
                        customerSubscriptionsStreamBuilder:
                            widget.customerSubscriptionsStreamBuilder,
                        onViewMyMembership: widget.onViewMyMembership,
                        onOpenCart:
                            widget.onOpenCart ?? () => _openCart(context),
                        onProceedToCheckout: widget.onProceedToCheckout,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: _businessSubscriptionActive &&
                widget.showBusinessBasicSubscription
            ? null
            : SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
            child: SizedBox(
              height: 54,
              child: FilledButton(
                onPressed: () {
                  final plans = _membershipPlansKey.currentState;
                  if (widget.showBusinessBasicSubscription) {
                    plans?.addBusinessBasicToCart(
                      proceedToCheckout: widget.onProceedToCheckout != null,
                    );
                  } else {
                    plans?.proceedToCheckout();
                  }
                },
                style: FilledButton.styleFrom(
                  backgroundColor: SubberryColors.accent,
                  foregroundColor: SubberryColors.ink,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(17),
                  ),
                ),
                child: Text(
                  widget.showBusinessBasicSubscription
                      ? 'Subscribe'
                      : 'Proceed to Payment',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cover(BuildContext context) {
    return SizedBox(
      height: 82,
      child: ColoredBox(
        color: SubberryColors.selection,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Go back',
                onPressed: () => Navigator.of(context).maybePop(),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: .92),
                  foregroundColor: SubberryColors.ink,
                ),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const Spacer(),
              AnimatedBuilder(
                animation: CustomerCartService.instance,
                builder: (context, _) => IconButton(
                  tooltip: 'Cart',
                  onPressed: widget.onOpenCart ?? () => _openCart(context),
                  icon: Badge(
                    label: Text('${CustomerCartService.instance.items.length}'),
                    child: const Icon(Icons.shopping_cart_outlined),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailLabel extends StatelessWidget {
  const _DetailLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: SubberryColors.action,
        fontSize: 9,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.1,
      ),
    );
  }
}
