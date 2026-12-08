import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/cart_test_membership_plans.dart';
import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../services/customer_cart_service.dart';
import '../services/firestore_repository.dart';
import '../services/membership_eligibility.dart';

enum MembershipPaymentMethod { paytmUpi, googlePayUpi, phonePeUpi, card }

extension MembershipPaymentMethodCategory on MembershipPaymentMethod {
  String get razorpayCategory =>
      this == MembershipPaymentMethod.card ? 'card' : 'upi';
}

class MembershipPaymentSelection {
  const MembershipPaymentSelection({
    required this.method,
    required this.business,
    required this.plan,
  });

  final MembershipPaymentMethod method;
  final Business business;
  final MembershipPlan plan;
}

class PaymentMethodSelectionScreen extends StatefulWidget {
  const PaymentMethodSelectionScreen({
    super.key,
    required this.item,
    required this.business,
    required this.customerId,
    this.planRecordsStreamBuilder,
    this.customerSubscriptionsStreamBuilder,
  });

  final CustomerCartItem item;
  final Business business;
  final String? customerId;
  final Stream<List<FirestoreDocument>> Function(String businessId)?
  planRecordsStreamBuilder;
  final CustomerSubscriptionsStreamBuilder? customerSubscriptionsStreamBuilder;

  @override
  State<PaymentMethodSelectionScreen> createState() =>
      _PaymentMethodSelectionScreenState();
}

class _PaymentMethodSelectionScreenState
    extends State<PaymentMethodSelectionScreen> {
  late final MembershipEligibilityController _eligibility;
  StreamSubscription<List<FirestoreDocument>>? _planSubscription;
  Business? _currentBusiness;
  MembershipPlan? _currentPlan;
  Object? _planLoadError;
  bool _isLoadingPlan = false;
  bool _isSelecting = false;

  bool get _isDemo => widget.item.isTestPlan;

  MembershipEligibilityResult get _eligibilityResult => _eligibility.resultFor(
    widget.item.businessId,
    isDemoBusiness: isCartTestBusiness(widget.item.businessId),
    selectedPlanId: widget.item.planId,
    selectedBillingPeriod: widget.item.billingPeriodLabel?.toLowerCase(),
    selectedAmountPaise: widget.item.priceInr == null
        ? null
        : widget.item.priceInr! * 100,
  );

  bool get _canSelect => _isDemo
      ? _eligibilityResult.canPurchase
      : !_isLoadingPlan &&
            _planLoadError == null &&
            _currentPlan != null &&
            _savedPlanStillMatches(_currentPlan!) &&
            _eligibilityResult.canPurchase;

  @override
  void initState() {
    super.initState();
    _eligibility = MembershipEligibilityController(
      customerId: widget.customerId,
      streamBuilder: widget.customerSubscriptionsStreamBuilder,
    )..addListener(_refresh);
    if (!_isDemo) _listenToPlan();
  }

  @override
  void dispose() {
    unawaited(_planSubscription?.cancel());
    _eligibility
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _listenToPlan() {
    final businessId = widget.item.businessId.trim();
    if (businessId.isEmpty) {
      _planLoadError = StateError('The selected business has no document ID.');
      _isLoadingPlan = false;
      return;
    }

    final stream =
        widget.planRecordsStreamBuilder?.call(businessId) ??
        FirestoreRepository.instance.watchBusinessPlans(businessId);
    _isLoadingPlan = true;
    _planSubscription = stream
        .timeout(const Duration(seconds: 15), onTimeout: (sink) {
          if (_isLoadingPlan) sink.addError(TimeoutException('Loading checkout plan'));
        })
        .listen(
          _setCurrentPlan,
          onError: (Object error, StackTrace stackTrace) {
            if (!mounted) return;
            setState(() {
              _currentBusiness = null;
              _currentPlan = null;
              _isLoadingPlan = false;
              _planLoadError = error;
            });
          },
        );
  }

  void _setCurrentPlan(List<FirestoreDocument> records) {
    final recordsWithIds = records
        .map((record) => {...record.data, 'id': record.id})
        .toList(growable: false);
    final business = Business.fromFirestore(
      id: widget.item.businessId,
      data: {
        ...widget.business.toFirestore(),
        'monthlyPriceInr': 0,
        'yearlyPriceInr': 0,
      },
      plans: recordsWithIds,
    );
    final matches = business.membershipPlans.where(
      (plan) => plan.id == widget.item.planId,
    );
    final plan = matches.length == 1 ? matches.single : null;
    if (!mounted) return;
    setState(() {
      _currentBusiness = business;
      _currentPlan = plan;
      _isLoadingPlan = false;
      _planLoadError = null;
    });
  }

  bool _savedPlanStillMatches(MembershipPlan plan) {
    final item = widget.item;
    final savedPeriod = item.billingPeriodLabel?.toLowerCase();
    final benefitsMatch =
        plan.benefits.length == item.benefits.length &&
        List.generate(
          plan.benefits.length,
          (index) => plan.benefits[index] == item.benefits[index],
        ).every((matches) => matches);
    return !plan.isTestPlan &&
        plan.price == item.priceInr &&
        plan.name == item.planName &&
        plan.period.toLowerCase() == savedPeriod &&
        plan.duration == item.validity &&
        benefitsMatch;
  }

  String? get _statusMessage {
    if (!_eligibilityResult.canPurchase) {
      return _eligibilityResult.message ??
          'Membership eligibility could not be verified.';
    }
    if (_isDemo) return null;
    if (_isLoadingPlan) return 'Checking the latest membership plan…';
    if (_planLoadError != null) {
      return 'The latest membership plan could not be verified. Retry before paying.';
    }
    final plan = _currentPlan;
    if (plan == null) {
      return 'This membership plan is no longer available. Return to Cart and choose an active plan.';
    }
    if (!_savedPlanStillMatches(plan)) {
      return 'Membership details have changed. Return to Cart and review the current plan before paying.';
    }
    return null;
  }

  Future<void> _retryPlan() async {
    await _planSubscription?.cancel();
    if (!mounted) return;
    setState(() {
      _currentBusiness = null;
      _currentPlan = null;
      _planLoadError = null;
      _isLoadingPlan = true;
    });
    _listenToPlan();
  }

  void _select(MembershipPaymentMethod method) {
    if (!_canSelect || _isSelecting) return;
    final business = _currentBusiness;
    final plan = _currentPlan;
    if (!_isDemo &&
        (business == null || plan == null || !_savedPlanStillMatches(plan))) {
      return;
    }
    setState(() => _isSelecting = true);
    if (_isDemo) {
      Navigator.of(context).pop(
        MembershipPaymentSelection(
          method: method,
          business: widget.business,
          plan: MembershipPlan(
            id: widget.item.planId ?? '',
            name: widget.item.planName ?? 'Demo membership',
            period: widget.item.billingPeriodLabel ?? 'Monthly',
            duration: widget.item.validity ?? '',
            price: widget.item.priceInr ?? 0,
            note: '',
            benefits: widget.item.benefits,
            isTestPlan: true,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).pop(
      MembershipPaymentSelection(
        method: method,
        business: business!,
        plan: plan!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final statusMessage = _statusMessage;
    return Scaffold(
      backgroundColor: SubberryColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 20, 2),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back to Checkout',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                    color: SubberryColors.ink,
                  ),
                  const Spacer(),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
                children: [
                  const Text(
                    'Bill total',
                    style: TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '₹${widget.item.priceInr ?? 0}',
                    key: const ValueKey('payment-method-total'),
                    style: const TextStyle(
                      color: SubberryColors.ink,
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.5,
                    ),
                  ),
                  const SizedBox(height: 29),
                  if (widget.item.planId != businessBasicPlanRecord.id) ...[
                    const _MethodSectionTitle('Recommended'),
                    const SizedBox(height: 12),
                    _MethodCard(
                      children: [
                        _PaymentMethodRow(
                          key: const ValueKey('paytm-upi-option'),
                          label: 'Paytm UPI',
                          logo: const _PaytmLogo(),
                          enabled: _canSelect && !_isSelecting,
                          onTap: () =>
                              _select(MembershipPaymentMethod.paytmUpi),
                        ),
                        _PaymentMethodRow(
                          key: const ValueKey('google-pay-upi-option'),
                          label: 'Google Pay UPI',
                          logo: const _GooglePayLogo(),
                          enabled: _canSelect && !_isSelecting,
                          onTap: () =>
                              _select(MembershipPaymentMethod.googlePayUpi),
                        ),
                        _PaymentMethodRow(
                          key: const ValueKey('phonepe-upi-option'),
                          label: 'PhonePe UPI',
                          logo: const _PhonePeLogo(),
                          enabled: _canSelect && !_isSelecting,
                          onTap: () =>
                              _select(MembershipPaymentMethod.phonePeUpi),
                          showDivider: false,
                        ),
                      ],
                    ),
                    const SizedBox(height: 29),
                  ],
                  const _MethodSectionTitle('Cards'),
                  const SizedBox(height: 12),
                  _MethodCard(
                    children: [
                      _PaymentMethodRow(
                        key: const ValueKey('card-option'),
                        label: widget.item.planId == businessBasicPlanRecord.id
                            ? 'Pay with a Razorpay test card'
                            : 'Add credit or debit card',
                        logo: const _CardLogo(),
                        trailing: const Text(
                          'ADD',
                          style: TextStyle(
                            color: SubberryColors.action,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: .5,
                          ),
                        ),
                        enabled: _canSelect && !_isSelecting,
                        onTap: () => _select(MembershipPaymentMethod.card),
                        showDivider: false,
                      ),
                    ],
                  ),
                  if (statusMessage != null) ...[
                    const SizedBox(height: 18),
                    Text(
                      statusMessage,
                      key: const ValueKey('payment-method-status'),
                      style: const TextStyle(
                        color: SubberryColors.muted,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    if (_planLoadError != null) ...[
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: _retryPlan,
                        child: const Text('Retry'),
                      ),
                    ],
                  ],
                  const SizedBox(height: 21),
                  Text(
                    widget.item.planId == businessBasicPlanRecord.id
                        ? 'Razorpay is in test mode. Use a Razorpay test card. PhonePe and Google Pay app payments require live mode.'
                        : 'UPI app availability and recurring authorization are confirmed securely in Razorpay Checkout. Card details and mandate consent are never collected by Subberry.',
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MethodSectionTitle extends StatelessWidget {
  const _MethodSectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: const TextStyle(
      color: SubberryColors.ink,
      fontSize: 23,
      fontWeight: FontWeight.w700,
      letterSpacing: -.3,
    ),
  );
}

class _MethodCard extends StatelessWidget {
  const _MethodCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: SubberryColors.line),
      boxShadow: const [
        BoxShadow(
          color: Color(0x08000000),
          blurRadius: 16,
          offset: Offset(0, 5),
        ),
      ],
    ),
    child: Column(children: children),
  );
}

class _PaymentMethodRow extends StatelessWidget {
  const _PaymentMethodRow({
    super.key,
    required this.label,
    required this.logo,
    required this.enabled,
    required this.onTap,
    this.trailing,
    this.showDivider = true,
  });

  final String label;
  final Widget logo;
  final bool enabled;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool showDivider;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Opacity(
        opacity: enabled ? 1 : .55,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 73,
            child: Row(
              children: [
                SizedBox(width: 48, height: 48, child: Center(child: logo)),
                const SizedBox(width: 13),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: SubberryColors.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                trailing ??
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: SubberryColors.muted,
                      size: 25,
                    ),
              ],
            ),
          ),
        ),
      ),
      if (showDivider)
        const Divider(height: 1, thickness: 1, color: SubberryColors.line),
    ],
  );
}

class _PaytmLogo extends StatelessWidget {
  const _PaytmLogo();

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: SubberryColors.surface,
      borderRadius: BorderRadius.circular(10),
    ),
    alignment: Alignment.center,
    child: const Text(
      'paytm',
      style: TextStyle(
        color: Color(0xFF00A8E8),
        fontSize: 11,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _GooglePayLogo extends StatelessWidget {
  const _GooglePayLogo();

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/brand/google_g.png',
    width: 34,
    height: 34,
    errorBuilder: (_, _, _) => const Icon(
      Icons.account_balance_wallet_outlined,
      color: Color(0xFF4285F4),
      size: 31,
    ),
  );
}

class _PhonePeLogo extends StatelessWidget {
  const _PhonePeLogo();

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      color: Color(0xFF5F259F),
      shape: BoxShape.circle,
    ),
    child: const Text(
      'पे',
      style: TextStyle(
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _CardLogo extends StatelessWidget {
  const _CardLogo();

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 32,
    decoration: BoxDecoration(
      color: SubberryColors.surface,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: SubberryColors.line),
    ),
    child: const Icon(
      Icons.credit_card_rounded,
      color: SubberryColors.muted,
      size: 23,
    ),
  );
}
