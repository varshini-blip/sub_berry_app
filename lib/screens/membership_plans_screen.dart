import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../data/cart_test_membership_plans.dart';
import '../data/customer_membership_plans.dart';
import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../services/customer_cart_service.dart';
import '../services/firestore_repository.dart';
import '../services/membership_eligibility.dart';
import '../widgets/brand_components.dart';
import '../widgets/membership_eligibility_notice.dart';
import 'plan_selection_screen.dart';

class MembershipPlansScreen extends StatefulWidget {
  const MembershipPlansScreen({
    super.key,
    required this.business,
    this.isCartItemFlow = false,
    this.initialPlanId,
    this.expectedCartItem,
    this.planRecordsStream,
    this.onPaymentVerified,
    this.onOpenCart,
    this.hasInvalidActivePlanConfiguration = false,
    this.customerId,
    this.customerSubscriptionsStreamBuilder,
    this.onViewMyMembership,
    this.embedded = false,
    this.onProceedToCheckout,
    this.showBusinessBasicSubscription = false,
    this.onBusinessSubscriptionActiveChanged,
  });

  final Business business;
  final bool isCartItemFlow;
  final String? initialPlanId;
  final CustomerCartItem? expectedCartItem;
  final Stream<List<FirestoreDocument>>? planRecordsStream;
  final VoidCallback? onPaymentVerified;
  final VoidCallback? onOpenCart;
  final bool hasInvalidActivePlanConfiguration;
  final String? customerId;
  final CustomerSubscriptionsStreamBuilder? customerSubscriptionsStreamBuilder;
  final VoidCallback? onViewMyMembership;
  final bool embedded;
  final VoidCallback? onProceedToCheckout;
  final bool showBusinessBasicSubscription;
  final ValueChanged<bool>? onBusinessSubscriptionActiveChanged;

  @override
  MembershipPlansScreenState createState() => MembershipPlansScreenState();
}

class MembershipPlansScreenState extends State<MembershipPlansScreen> {
  late List<MembershipPlan> _demoPlans;
  late List<MembershipPlan> _plans;
  String? _selectedPlanId;
  int _selectedMembershipIndex = 2;
  StreamSubscription<List<FirestoreDocument>>? _planSubscription;
  Business? _businessWithPlans;
  bool _isLoadingPlans = false;
  bool _hasInvalidActivePlanConfiguration = false;
  bool _hasDemoPlans = false;
  Object? _planLoadError;
  late final MembershipEligibilityController _eligibility;

  @override
  void initState() {
    super.initState();
    _eligibility = MembershipEligibilityController(
      customerId: widget.customerId,
      streamBuilder: widget.customerSubscriptionsStreamBuilder,
    )..addListener(_onEligibilityChanged);
    final demoRecords = !widget.isCartItemFlow && isCartTestModeEnabled
        ? cartTestPlanRecordsFor(widget.business.id)
        : const <Map<String, dynamic>>[];
    final demoBusiness = demoRecords.isEmpty
        ? null
        : Business.fromFirestore(
            id: widget.business.id,
            data: {
              ...widget.business.toFirestore(),
              'monthlyPriceInr': 0,
              'yearlyPriceInr': 0,
            },
            plans: demoRecords,
          );
    _demoPlans = demoBusiness?.membershipPlans ?? const [];
    _hasDemoPlans = _demoPlans.isNotEmpty;
    _businessWithPlans = demoBusiness;
    _plans = widget.isCartItemFlow || widget.planRecordsStream != null
        ? const []
        : plansFor(widget.business);
    final initialPlans = [..._demoPlans, ..._plans];
    _selectedPlanId =
        widget.initialPlanId ??
        (initialPlans.length == 1 ? initialPlans.single.id : null);
    _hasInvalidActivePlanConfiguration =
        widget.hasInvalidActivePlanConfiguration;
    if (widget.isCartItemFlow || widget.planRecordsStream != null) {
      _isLoadingPlans = true;
      _listenToCartItemPlans();
    }
  }

  @override
  void dispose() {
    unawaited(_planSubscription?.cancel());
    _eligibility
      ..removeListener(_onEligibilityChanged)
      ..dispose();
    super.dispose();
  }

  void _onEligibilityChanged() {
    if (!mounted) return;
    setState(() {});
    widget.onBusinessSubscriptionActiveChanged?.call(
      _eligibilityResult.status == MembershipEligibilityStatus.activeMembership,
    );
  }

  MembershipEligibilityResult _eligibilityForPlan(MembershipPlan? plan) {
    final business = _businessWithPlans ?? widget.business;
    return _eligibility.resultFor(
      widget.business.id,
      isDemoBusiness: isCartTestBusiness(widget.business.id),
      selectedPlanId: plan == null
          ? null
          : business.hasNestedPlans
          ? plan.id
          : plan.period.toLowerCase(),
      selectedBillingPeriod: plan?.period.toLowerCase(),
      selectedAmountPaise: plan == null ? null : plan.price * 100,
    );
  }

  MembershipEligibilityResult get _eligibilityResult =>
      _eligibilityForPlan(_selectedPlan);

  Widget _demoEligibilityTestingControl() {
    final fixtures = DemoMembershipEligibilityFixtures.instance;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1C7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE7B94F)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'DEBUG ONLY · MEMBERSHIP ELIGIBILITY TEST',
            style: TextStyle(
              color: SubberryColors.ink,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: .35,
            ),
          ),
          const SizedBox(height: 7),
          DropdownButtonFormField<DemoMembershipEligibilityFixture>(
            initialValue: fixtures.fixtureFor(widget.business.id),
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Simulated state for this demo business',
              isDense: true,
            ),
            items: DemoMembershipEligibilityFixture.values
                .map(
                  (fixture) => DropdownMenuItem(
                    value: fixture,
                    child: Text(fixture.label, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(growable: false),
            onChanged: (fixture) {
              if (fixture != null) {
                fixtures.setFixture(widget.business.id, fixture);
              }
            },
          ),
          const SizedBox(height: 5),
          const Text(
            'Local simulation only. It does not create memberships or payments.',
            style: TextStyle(
              color: SubberryColors.muted,
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  void _listenToCartItemPlans() {
    final businessId = widget.business.id.trim();
    if (businessId.isEmpty) {
      _isLoadingPlans = false;
      _planLoadError = StateError('The selected business has no document ID.');
      return;
    }

    final planStream =
        widget.planRecordsStream ??
        FirestoreRepository.instance.watchBusinessPlans(businessId);
    _planSubscription = planStream
        .timeout(const Duration(seconds: 15), onTimeout: (sink) {
          if (_isLoadingPlans) sink.addError(TimeoutException('Loading membership plans'));
        })
        .listen(
          (records) {
            final planRecords = records
                .map((record) => {...record.data, 'id': record.id})
                .toList(growable: false);
            final businessWithPlans = Business.fromFirestore(
              id: businessId,
              data: {
                ...widget.business.toFirestore(),
                'monthlyPriceInr': 0,
                'yearlyPriceInr': 0,
              },
              plans: planRecords,
            );
            final configuredPlans = plansFor(businessWithPlans);
            final plans =
                widget.expectedCartItem?.planId == businessBasicPlanRecord.id
                ? configuredPlans
                      .where((plan) => plan.id == businessBasicPlanRecord.id)
                      .toList()
                : configuredPlans;
            final enabledPlanCount = planRecords
                .where((record) => record['enabled'] == true)
                .length;
            final previousSelection = _selectedPlanId;
            final availablePlans = [..._demoPlans, ...plans];
            final selectionExists = availablePlans.any(
              (plan) => plan.id == previousSelection,
            );
            if (!mounted) return;
            setState(() {
              _businessWithPlans = businessWithPlans;
              _plans = plans;
              _hasInvalidActivePlanConfiguration =
                  enabledPlanCount > configuredPlans.length;
              _selectedPlanId = selectionExists
                  ? previousSelection
                  : availablePlans.length == 1
                  ? availablePlans.single.id
                  : null;
              _isLoadingPlans = false;
              _planLoadError = null;
            });
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!mounted) return;
            setState(() {
              _plans = const [];
              _isLoadingPlans = false;
              _planLoadError = error;
            });
          },
        );
  }

  void _retryCartItemPlans() {
    unawaited(_planSubscription?.cancel());
    setState(() {
      _plans = const [];
      _isLoadingPlans = true;
      _planLoadError = null;
    });
    _listenToCartItemPlans();
  }

  void _openPaymentOptions() {
    final selectedPlan = _selectedPlan;
    if (selectedPlan == null ||
        selectedPlan.isTestPlan ||
        widget.initialPlanId?.startsWith('cart-test-') == true) {
      return;
    }
    if (!_eligibilityResult.canPurchase) {
      _showCartMessage(
        _eligibilityResult.message ??
            'Membership eligibility could not be verified.',
      );
      return;
    }
    final savedItem = widget.expectedCartItem;
    if (widget.isCartItemFlow &&
        savedItem != null &&
        selectedPlan.id == savedItem.planId &&
        _hasChangedSavedPlanDetails(selectedPlan, savedItem)) {
      unawaited(_confirmUpdatedPlanDetails(selectedPlan, savedItem));
      return;
    }
    _continueToPayment(selectedPlan);
  }

  bool _hasChangedSavedPlanDetails(
    MembershipPlan plan,
    CustomerCartItem savedItem,
  ) {
    final savedPeriod = savedItem.billingPeriodLabel?.toLowerCase();
    var benefitsChanged = plan.benefits.length != savedItem.benefits.length;
    for (
      var index = 0;
      !benefitsChanged && index < plan.benefits.length;
      index++
    ) {
      benefitsChanged = plan.benefits[index] != savedItem.benefits[index];
    }
    return plan.name != savedItem.planName ||
        plan.price != savedItem.priceInr ||
        plan.period.toLowerCase() != savedPeriod ||
        plan.duration != savedItem.validity ||
        benefitsChanged;
  }

  Future<void> _confirmUpdatedPlanDetails(
    MembershipPlan plan,
    CustomerCartItem savedItem,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Membership details changed'),
        content: Text(
          'Saved Cart: ${savedItem.planName}, ₹${savedItem.priceInr} / '
          '${savedItem.billingPeriodLabel ?? 'Billing period not set'}, '
          '${savedItem.validity}.\n\n'
          'Current plan: ${plan.name}, ₹${plan.price} / ${plan.period}, '
          '${plan.duration}. Review the updated membership details before '
          'continuing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Back to Cart'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Continue with updated price'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    _continueToPayment(plan);
  }

  void _continueToPayment(MembershipPlan plan) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => PlanSelectionScreen(
          business: _businessWithPlans ?? widget.business,
          plan: plan,
          onPaymentVerified: widget.onPaymentVerified,
          onViewMySubscriptions: widget.onViewMyMembership,
        ),
      ),
    );
  }

  String get _noPlansMessage {
    final businessName = widget.business.name.trim();
    final businessLabel = businessName.isEmpty ? 'This business' : businessName;
    if (_hasInvalidActivePlanConfiguration) {
      return 'Some enabled plans for $businessLabel are not eligible for checkout. Plans need a valid name, INR price, and monthly or yearly billing period.';
    }
    return 'No active subscription plans are configured for $businessLabel. Ask the business to enable an INR monthly or yearly plan.';
  }

  String get _invalidPlansWarning {
    final businessName = widget.business.name.trim();
    final businessLabel = businessName.isEmpty ? 'This business' : businessName;
    return 'Some enabled plans for $businessLabel are not eligible for checkout because their name, INR price, or billing period is invalid.';
  }

  String get _planLoadErrorMessage {
    final error = _planLoadError;
    if (error is FirebaseException) {
      switch (error.code) {
        case 'permission-denied':
          return 'Subscription plans could not be loaded because access was denied. Check the business plan permissions.';
        case 'unauthenticated':
          return "Sign in to load this business's subscription plans.";
        case 'unavailable':
        case 'deadline-exceeded':
        case 'network-request-failed':
          return 'Subscription plans could not be loaded because of a network problem. Check your connection and retry.';
      }
    }
    if (error is TimeoutException) {
      return 'Loading subscription plans timed out. Check your connection and retry.';
    }
    return 'Subscription plans could not be loaded. Please retry.';
  }

  MembershipPlan? get _selectedPlan {
    final selectedPlanId = _selectedPlanId;
    if (selectedPlanId == null) return null;
    for (final plan in [..._demoPlans, ..._plans]) {
      if (plan.id == selectedPlanId) return plan;
    }
    return null;
  }

  bool get _isDemoCartItem =>
      widget.isCartItemFlow &&
      widget.initialPlanId?.startsWith('cart-test-') == true;

  List<MembershipPlan> get _availablePlans => [..._demoPlans, ..._plans];

  bool get _canAddSelectedPlanToCart {
    final plan = _selectedPlan;
    if (plan == null) return false;
    if (!_eligibilityResult.canPurchase) return false;
    if (plan.isTestPlan) return _hasDemoPlans && isCartTestModeEnabled;
    return !_isLoadingPlans && _planLoadError == null;
  }

  Future<void> _addSelectedPlanToCart({bool proceedToCheckout = false}) async {
    final selectedPlan = _selectedPlan;
    if (selectedPlan == null) return;
    if (!_eligibilityResult.canPurchase) {
      _showCartMessage(
        _eligibilityResult.message ??
            'Membership eligibility could not be verified.',
      );
      return;
    }
    final business = _businessWithPlans ?? widget.business;
    final item = CustomerCartItem(
      businessId: business.id,
      businessName: business.name,
      imageUrl: business.imageUrl,
      business: business,
      planId: selectedPlan.id,
      planName: selectedPlan.name,
      billingPeriod: selectedPlan.period,
      priceInr: selectedPlan.price,
      validity: selectedPlan.duration,
      benefits: List.unmodifiable(selectedPlan.benefits),
      isTestPlan: selectedPlan.isTestPlan,
    );

    final cart = CustomerCartService.instance;
    final result = cart.add(item);
    switch (result) {
      case CustomerCartAddResult.added:
        if (cart.activeCustomerUid != null &&
            !await _waitForCartPersistence(cart)) {
          return;
        }
        if (proceedToCheckout) {
          widget.onProceedToCheckout?.call();
        } else {
          await _showCartConfirmation('${selectedPlan.name} added to cart.');
        }
      case CustomerCartAddResult.duplicate:
        if (proceedToCheckout) {
          widget.onProceedToCheckout?.call();
        } else {
          _showCartMessage('${selectedPlan.name} is already in your cart.');
        }
      case CustomerCartAddResult.replacementRequired:
        final existing = cart.itemForBusiness(
          item.businessId,
          isTestPlan: item.isTestPlan,
        );
        final shouldReplace = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Replace your cart selection?'),
            content: Text(
              '${existing?.planName ?? 'The current plan'} from '
              '${business.name} is already in your cart. Replace it with '
              '${selectedPlan.name}?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Keep current plan'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Replace plan'),
              ),
            ],
          ),
        );
        if (!mounted || shouldReplace != true) return;
        final replacementResult = cart.replacePlan(item);
        if (replacementResult == CustomerCartAddResult.replaced) {
          if (cart.activeCustomerUid != null &&
              !await _waitForCartPersistence(cart)) {
            return;
          }
          if (proceedToCheckout) {
            widget.onProceedToCheckout?.call();
          } else {
            await _showCartConfirmation(
              '${selectedPlan.name} replaced the cart selection.',
            );
          }
        } else if (replacementResult == CustomerCartAddResult.duplicate) {
          if (proceedToCheckout) {
            widget.onProceedToCheckout?.call();
          } else {
            _showCartMessage('${selectedPlan.name} is already in your cart.');
          }
        } else {
          _showCartMessage('This plan could not be added to your cart.');
        }
      case CustomerCartAddResult.replaced:
        if (cart.activeCustomerUid != null &&
            !await _waitForCartPersistence(cart)) {
          return;
        }
        if (proceedToCheckout) {
          widget.onProceedToCheckout?.call();
        } else {
          await _showCartConfirmation(
            '${selectedPlan.name} replaced the cart selection.',
          );
        }
      case CustomerCartAddResult.invalidItem:
        _showCartMessage('This plan could not be added to your cart.');
      case CustomerCartAddResult.storageNotReady:
        _showCartMessage('Your Cart is still restoring. Please try again.');
    }
  }

  Future<void> proceedToCheckout() async {
    if (_selectedPlan == null) {
      _showCartMessage('Select a membership plan to continue.');
      return;
    }
    if (!_eligibilityResult.canPurchase) {
      _showCartMessage(
        _eligibilityResult.message ??
            'Membership eligibility could not be verified.',
      );
      return;
    }
    if (_isLoadingPlans || _planLoadError != null) {
      _showCartMessage(_planLoadErrorMessage);
      return;
    }
    if (widget.onProceedToCheckout == null) return;
    await _addSelectedPlanToCart(proceedToCheckout: true);
  }

  Future<void> addBusinessBasicToCart({bool proceedToCheckout = false}) async {
    if (_isLoadingPlans || _planLoadError != null) {
      _showCartMessage(_planLoadErrorMessage);
      return;
    }
    setState(() => _selectedPlanId = businessBasicPlanRecord.id);
    await _addSelectedPlanToCart(proceedToCheckout: proceedToCheckout);
  }

  Future<void> _selectAndAddPlan(String planId) async {
    setState(() => _selectedPlanId = planId);
    await _addSelectedPlanToCart();
  }

  Future<bool> _waitForCartPersistence(CustomerCartService cart) async {
    await cart.waitForPendingWrites();
    if (cart.storageError == null) return true;
    _showCartMessage(
      'Your Cart changed, but could not be saved on this device. '
      'Please try again before leaving.',
    );
    return false;
  }

  Future<void> _showCartConfirmation(String message) async {
    final openCart = widget.onOpenCart;
    if (openCart == null) {
      _showCartMessage(message);
      return;
    }
    final shouldOpenCart = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          widget.showBusinessBasicSubscription
              ? 'Added to Cart!'
              : 'Cart updated',
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continue Shopping'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('View Cart'),
          ),
        ],
      ),
    );
    if (!mounted || shouldOpenCart != true) return;
    openCart();
  }

  void _showCartMessage(String message) {
    final openCart = widget.onOpenCart;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 3),
          persist: false,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 76),
          action: openCart == null
              ? null
              : SnackBarAction(label: 'View Cart', onPressed: openCart),
        ),
      );
  }

  Widget _demoPlansBanner() => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF1C7),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE7B94F)),
    ),
    child: const Text(
      'DEMO PLANS',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: SubberryColors.ink,
        fontSize: 10,
        fontWeight: FontWeight.w800,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildEmbeddedCustomerPlanList(context);
    final selectedPlan = _selectedPlan;
    final demoMonthlyPrice = _demoPlans
        .where((plan) => plan.period.toLowerCase() == 'monthly')
        .map((plan) => plan.price)
        .firstOrNull;
    final actualMonthlyPrice = _plans
        .where((plan) => plan.period.toLowerCase() == 'monthly')
        .map((plan) => plan.price)
        .firstOrNull;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(17, 8, 22, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back to business',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                    style: IconButton.styleFrom(
                      foregroundColor: SubberryColors.aubergine,
                      backgroundColor: SubberryColors.paper,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const BrandLockup(compact: true),
                  const Spacer(),
                  Text(
                    widget.isCartItemFlow ? 'SUBSCRIPTION' : 'MEMBERSHIP',
                    style: TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.isCartItemFlow)
              Expanded(child: _buildCartItemSubscriptionContent(context))
            else
              Expanded(
                child: _buildCustomerPlanList(
                  context,
                  demoMonthlyPrice,
                  actualMonthlyPrice,
                ),
              ),
            if (widget.isCartItemFlow &&
                (selectedPlan?.isTestPlan == true || _isDemoCartItem))
              const _SubscribeBar(
                label: 'Test plans cannot be purchased',
                onTap: null,
              )
            else if (widget.isCartItemFlow)
              _SubscribeBar(
                label: _eligibilityResult.canPurchase
                    ? 'Subscribe'
                    : _eligibilityActionLabel(_eligibilityResult),
                onTap:
                    _isLoadingPlans ||
                        _planLoadError != null ||
                        !_eligibilityResult.canPurchase ||
                        selectedPlan == null
                    ? null
                    : _openPaymentOptions,
              )
            else if (!widget.isCartItemFlow && _availablePlans.isNotEmpty)
              _SubscribeBar(
                label: 'Add to Cart',
                onTap: _canAddSelectedPlanToCart
                    ? _addSelectedPlanToCart
                    : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmbeddedCustomerPlanList(BuildContext context) {
    final showBasic = widget.showBusinessBasicSubscription;
    final isSubscribed =
        _eligibilityResult.status ==
        MembershipEligibilityStatus.activeMembership;
    if (showBasic && isSubscribed) {
      return _buildPaidMembershipPlans(context);
    }
    final displayedPlans = showBasic
        ? _plans.where((plan) => plan.id == businessBasicPlanRecord.id)
        : _availablePlans;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 22),
        Text(
          showBasic ? 'Subscription' : 'Membership plans',
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: SubberryColors.ink,
          ),
        ),
        const SizedBox(height: 12),
        MembershipEligibilityNotice(
          result: _eligibilityResult,
          businessName: widget.business.name,
          onRetry: _eligibility.retry,
          onViewMyMembership: widget.onViewMyMembership,
        ),
        if (_isLoadingPlans)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(
              child: CircularProgressIndicator(color: SubberryColors.berry),
            ),
          )
        else if (_planLoadError != null)
          Center(
            child: Column(
              children: [
                Text(_planLoadErrorMessage),
                TextButton(
                  onPressed: _retryCartItemPlans,
                  child: const Text('Retry'),
                ),
              ],
            ),
          )
        else if (displayedPlans.isEmpty)
          Text(
            _noPlansMessage,
            style: const TextStyle(color: SubberryColors.muted),
          )
        else ...[
          if (_hasDemoPlans && !showBasic) _demoPlansBanner(),
          for (final plan in displayedPlans)
            if (showBasic)
              ListTile(
                title: Text(plan.name),
                subtitle: Text(
                  '₹${plan.price} / month\n${plan.note}',
                ),
              )
            else
              _InlineMembershipPlanCard(
                plan: plan,
                selected: plan.id == _selectedPlanId,
                eligible:
                    _eligibilityForPlan(plan).canPurchase &&
                    (plan.isTestPlan
                        ? isCartTestModeEnabled
                        : !_isLoadingPlans),
                onSelect: () => setState(() => _selectedPlanId = plan.id),
                onAdd: () => _selectAndAddPlan(plan.id),
              ),
          if (_hasInvalidActivePlanConfiguration)
            Text(
              _invalidPlansWarning,
              style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
            ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildPaidMembershipPlans(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final selected = customerMembershipPlans[_selectedMembershipIndex];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 22),
        Text('Membership Plans', style: textTheme.titleLarge),
        const SizedBox(height: 4),
        Text('Choose your plan', style: textTheme.bodyMedium),
        const SizedBox(height: 14),
        for (final (index, plan) in customerMembershipPlans.indexed)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: index == _selectedMembershipIndex
                    ? SubberryColors.berry
                    : Theme.of(context).dividerColor,
                width: index == _selectedMembershipIndex ? 2 : 1,
              ),
            ),
            child: Semantics(
              selected: index == _selectedMembershipIndex,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => setState(() => _selectedMembershipIndex = index),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            index == _selectedMembershipIndex
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            color: SubberryColors.berry,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(plan.name, style: textTheme.titleMedium)),
                          Text('${plan.discount}% OFF', style: textTheme.titleMedium?.copyWith(
                            color: const Color(0xFF006B43),
                          )),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('₹${plan.price} / month', style: textTheme.titleMedium),
                    ],
                  ),
                ),
              ),
            ),
          ),
        FilledButton(
          onPressed: null,
          child: Text('Pay ₹${selected.price} in-app'),
        ),
      ],
    );
  }

  Widget _buildCartItemSubscriptionContent(BuildContext context) {
    final monthlyPrice = _plans
        .where((plan) => plan.period.toLowerCase() == 'monthly')
        .map((plan) => plan.price)
        .firstOrNull;
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 104),
      children: [
        _SubscriptionBusinessSummary(business: widget.business),
        if (_isDemoCartItem) _demoPlansBanner() else const SizedBox(height: 22),
        if (isCartTestBusiness(widget.business.id) &&
            DemoMembershipEligibilityFixtures.instance.enabled)
          _demoEligibilityTestingControl(),
        MembershipEligibilityNotice(
          result: _eligibilityResult,
          businessName: widget.business.name,
          onRetry: _eligibility.retry,
          onViewMyMembership: widget.onViewMyMembership,
        ),
        if (_isLoadingPlans)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 38),
            child: Column(
              children: [
                CircularProgressIndicator(color: SubberryColors.berry),
                SizedBox(height: 13),
                Text(
                  'Loading subscription plans...',
                  style: TextStyle(color: SubberryColors.muted, fontSize: 12),
                ),
              ],
            ),
          )
        else if (_planLoadError != null)
          Column(
            children: [
              Text(
                _planLoadErrorMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _retryCartItemPlans,
                child: const Text('Retry'),
              ),
            ],
          )
        else if (_plans.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              _isDemoCartItem
                  ? 'Demo membership plans are for Cart testing only.'
                  : _noPlansMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: SubberryColors.muted,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          )
        else if (_plans.length == 1)
          _CartSubscriptionPlanCard(plan: _plans.single)
        else ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Choose a plan to continue.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: SubberryColors.muted,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
          ..._plans.map(
            (plan) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _MembershipPlanCard(
                plan: plan,
                selected: plan.id == _selectedPlanId,
                monthlyPrice: monthlyPrice,
                onTap: () => setState(() => _selectedPlanId = plan.id),
              ),
            ),
          ),
          if (_hasInvalidActivePlanConfiguration)
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Text(
                _invalidPlansWarning,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildCustomerPlanList(
    BuildContext context,
    int? demoMonthlyPrice,
    int? actualMonthlyPrice,
  ) => ListView(
    physics: const BouncingScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(22, 12, 22, 104),
    children: [
      if (_hasDemoPlans) _demoPlansBanner(),
      _PlansIntroduction(business: widget.business),
      MembershipEligibilityNotice(
        result: _eligibilityResult,
        businessName: widget.business.name,
        onRetry: _eligibility.retry,
        onViewMyMembership: widget.onViewMyMembership,
      ),
      if (_isLoadingPlans)
        const Padding(
          padding: EdgeInsets.only(top: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: SubberryColors.berry,
                ),
              ),
              SizedBox(width: 9),
              Text(
                'Checking business plans...',
                style: TextStyle(color: SubberryColors.muted, fontSize: 11),
              ),
            ],
          ),
        )
      else if (_planLoadError != null)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Column(
            children: [
              Text(
                _planLoadErrorMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              TextButton(
                onPressed: _retryCartItemPlans,
                child: const Text('Retry'),
              ),
            ],
          ),
        )
      else if (_demoPlans.isEmpty && _plans.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text(
            _noPlansMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: SubberryColors.muted,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        )
      else if (_hasDemoPlans && _plans.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 14),
          child: Text(
            'No business membership plans are currently configured.',
            textAlign: TextAlign.center,
            style: TextStyle(color: SubberryColors.muted, fontSize: 11),
          ),
        ),
      const SizedBox(height: 22),
      const Text(
        'CHOOSE YOUR RHYTHM',
        style: TextStyle(
          color: SubberryColors.berry,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.4,
        ),
      ),
      const SizedBox(height: 11),
      if (_demoPlans.isNotEmpty) ...[
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text(
            'DEMO PLAN OPTIONS',
            style: TextStyle(
              color: SubberryColors.berry,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: .5,
            ),
          ),
        ),
        for (final plan in _demoPlans)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _MembershipPlanCard(
              plan: plan,
              selected: plan.id == _selectedPlanId,
              monthlyPrice: demoMonthlyPrice,
              onTap: () => setState(() => _selectedPlanId = plan.id),
            ),
          ),
      ],
      if (isCartTestBusiness(widget.business.id) &&
          DemoMembershipEligibilityFixtures.instance.enabled)
        _demoEligibilityTestingControl(),
      if (_plans.isNotEmpty) ...[
        const SizedBox(height: 8),
        for (final plan in _plans)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _MembershipPlanCard(
              plan: plan,
              selected: plan.id == _selectedPlanId,
              monthlyPrice: actualMonthlyPrice,
              onTap: () => setState(() => _selectedPlanId = plan.id),
            ),
          ),
      ],
      if (_hasInvalidActivePlanConfiguration)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            _invalidPlansWarning,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: SubberryColors.muted,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
      const SizedBox(height: 4),
      Text(
        'Select a plan to view its benefits and validity.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 10),
      ),
    ],
  );

  String _eligibilityActionLabel(MembershipEligibilityResult result) =>
      switch (result.status) {
        MembershipEligibilityStatus.checking => 'Checking eligibility...',
        MembershipEligibilityStatus.activeMembership => 'Already a member',
        MembershipEligibilityStatus.paymentPending =>
          'Payment verification pending',
        MembershipEligibilityStatus.unavailable => 'Membership unavailable',
        MembershipEligibilityStatus.eligible => 'Subscribe',
      };
}

class _SubscriptionBusinessSummary extends StatelessWidget {
  const _SubscriptionBusinessSummary({required this.business});

  final Business business;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: SubberryColors.lavender,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(business.icon, color: SubberryColors.berry, size: 23),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  business.name,
                  style: const TextStyle(
                    color: SubberryColors.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (business.category.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    business.category,
                    style: const TextStyle(
                      color: SubberryColors.berry,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (business.address.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    business.address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 10,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CartSubscriptionPlanCard extends StatelessWidget {
  const _CartSubscriptionPlanCard({required this.plan});

  final MembershipPlan plan;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            plan.name,
            style: const TextStyle(
              color: SubberryColors.aubergine,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '₹${plan.price}',
                style: const TextStyle(
                  color: SubberryColors.aubergine,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '/ ${plan.period.toLowerCase()}',
                  style: const TextStyle(
                    color: SubberryColors.muted,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            plan.duration,
            style: const TextStyle(color: SubberryColors.muted, fontSize: 11),
          ),
          if (plan.note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              plan.note,
              style: const TextStyle(
                color: SubberryColors.muted,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ],
          if (plan.benefits.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 11),
              child: Divider(height: 1, color: SubberryColors.line),
            ),
            ...plan.benefits.map(
              (benefit) => Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: Color(0xFF628C73),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        benefit,
                        style: const TextStyle(
                          color: SubberryColors.ink,
                          fontSize: 11,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlansIntroduction extends StatelessWidget {
  const _PlansIntroduction({required this.business});

  final Business business;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 12, 21),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF55315D), Color(0xFF2D1938), Color(0xFF28142F)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -3,
            top: -13,
            child: Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: .08),
                  width: 19,
                ),
              ),
            ),
          ),
          Positioned(
            right: 23,
            bottom: -34,
            child: Opacity(
              opacity: .8,
              child: const BerryMark(size: 48, light: true),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Text(
                      'A LITTLE MORE LOCAL',
                      style: TextStyle(
                        color: SubberryColors.pink,
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              Text(
                'Make room for\n${business.name}.',
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                  color: Colors.white,
                  fontSize: 27,
                  height: 1.08,
                  letterSpacing: -.7,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'The best kind of regular comes with perks.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: .74),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InlineMembershipPlanCard extends StatelessWidget {
  const _InlineMembershipPlanCard({
    required this.plan,
    required this.selected,
    required this.eligible,
    required this.onSelect,
    required this.onAdd,
  });

  final MembershipPlan plan;
  final bool selected;
  final bool eligible;
  final VoidCallback onSelect;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Card(
    color: SubberryColors.paper,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(19),
      side: BorderSide(
        color: selected ? SubberryColors.berry : SubberryColors.line,
        width: selected ? 1.5 : 1,
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onSelect,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    plan.name,
                    style: const TextStyle(
                      color: SubberryColors.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: SubberryColors.berry,
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '₹${plan.price}',
                style: const TextStyle(
                  color: SubberryColors.ink,
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 7),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '/ ${plan.period.toLowerCase()}',
                  style: const TextStyle(
                    color: SubberryColors.muted,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          Text(
            plan.duration,
            style: const TextStyle(color: SubberryColors.muted, fontSize: 11),
          ),
          if (plan.note.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              plan.note,
              style: const TextStyle(
                color: SubberryColors.muted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: const Text(
              'View Benefits',
              style: TextStyle(
                color: SubberryColors.berry,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            children: [
              for (final benefit in plan.benefits)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: Color(0xFF628C73),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          benefit,
                          style: const TextStyle(
                            color: SubberryColors.ink,
                            fontSize: 11,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: ValueKey('add-plan-${plan.name}'),
              onPressed: eligible ? onAdd : null,
              icon: const Icon(Icons.add_shopping_cart_rounded, size: 17),
              label: const Text('Add to Cart'),
            ),
          ),
        ],
      ),
    ),
  );
}

class _MembershipPlanCard extends StatelessWidget {
  const _MembershipPlanCard({
    required this.plan,
    required this.selected,
    required this.monthlyPrice,
    required this.onTap,
  });

  final MembershipPlan plan;
  final bool selected;
  final int? monthlyPrice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isYearly = plan.period == 'Yearly';
    final effectiveMonthly = monthlyPrice == null
        ? null
        : (plan.price / 12).round();
    final hasMonthlyPrice = monthlyPrice != null && monthlyPrice! > 0;
    return Semantics(
      button: true,
      selected: selected,
      label: '${plan.period} ${plan.name} membership, ₹${plan.price}',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF4EDF5) : SubberryColors.paper,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected ? SubberryColors.berry : SubberryColors.line,
            width: selected ? 1.5 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: SubberryColors.aubergine.withValues(
                alpha: selected ? .08 : .035,
              ),
              blurRadius: selected ? 19 : 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(22),
            child: Padding(
              padding: const EdgeInsets.all(17),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 21,
                        height: 21,
                        decoration: BoxDecoration(
                          color: selected
                              ? SubberryColors.berry
                              : Colors.transparent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? SubberryColors.berry
                                : SubberryColors.lilac,
                            width: 1.5,
                          ),
                        ),
                        child: selected
                            ? const Icon(
                                Icons.check_rounded,
                                size: 14,
                                color: Colors.white,
                              )
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              plan.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: SubberryColors.aubergine,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${plan.period.toUpperCase()} PLAN',
                              style: const TextStyle(
                                color: SubberryColors.berry,
                                fontSize: 7,
                                fontWeight: FontWeight.w800,
                                letterSpacing: .65,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (plan.recommended)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: SubberryColors.berry,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Text(
                            'BEST VALUE',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              letterSpacing: .6,
                            ),
                          ),
                        )
                      else
                        Text(
                          'FLEXIBLE',
                          style: const TextStyle(
                            color: SubberryColors.muted,
                            fontSize: 8,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .8,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 15),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '₹${plan.price}',
                        style: const TextStyle(
                          color: SubberryColors.aubergine,
                          fontSize: 28,
                          height: 1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                        ),
                      ),
                      const Spacer(),
                      if (isYearly && hasMonthlyPrice)
                        Text(
                          'SAVE ₹${(monthlyPrice! * 12) - plan.price}',
                          style: const TextStyle(
                            color: Color(0xFF50785E),
                            fontSize: 8,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .2,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    isYearly
                        ? effectiveMonthly == null
                              ? plan.duration
                              : '${plan.duration} · about ₹$effectiveMonthly per month'
                        : '${plan.duration} · billed ${plan.period.toLowerCase()}',
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 9,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    plan.note,
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 10,
                    ),
                  ),
                  if (plan.recommended && hasMonthlyPrice) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Save ₹${(monthlyPrice! * 12) - plan.price} over monthly',
                      style: const TextStyle(
                        color: SubberryColors.berry,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Divider(
                      height: 1,
                      color: SubberryColors.berry.withValues(alpha: .12),
                    ),
                  ),
                  ...plan.benefits.map(
                    (benefit) => Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.check_rounded,
                            size: 15,
                            color: Color(0xFF628C73),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              benefit,
                              style: const TextStyle(
                                color: SubberryColors.ink,
                                fontSize: 11,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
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
}

class _SubscribeBar extends StatelessWidget {
  const _SubscribeBar({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 11, 22, 9),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        boxShadow: [
          BoxShadow(
            color: SubberryColors.aubergine.withValues(alpha: .07),
            blurRadius: 18,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 50,
          width: double.infinity,
          child: FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(
              backgroundColor: SubberryColors.aubergine,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              label,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
          ),
        ),
      ),
    );
  }
}
