import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../design/subberry_theme.dart';

const String demoPaymentQrPayload = 'SUBBERRY-DEMO-NOT-PAYABLE-v1';

enum DemoPaymentMethod {
  googlePay('Google Pay'),
  phonePe('PhonePe'),
  paytm('Paytm'),
  bhimUpi('BHIM UPI'),
  qr('Scan & Pay via QR');

  const DemoPaymentMethod(this.label);

  final String label;

  bool get isQr => this == DemoPaymentMethod.qr;
}

enum DemoPaymentOutcome {
  successful('Payment Successful'),
  failed('Payment Failed'),
  pending('Payment Pending'),
  cancelled('Payment Cancelled');

  const DemoPaymentOutcome(this.label);

  final String label;
}

enum _RazorpayOption {
  cards('Cards', Icons.credit_card_rounded),
  netbanking('Netbanking', Icons.account_balance_rounded),
  wallet('Wallet', Icons.account_balance_wallet_rounded),
  payLater('Pay Later', Icons.schedule_rounded);

  const _RazorpayOption(this.label, this.icon);

  final String label;
  final IconData icon;
}

class DemoPaymentOptionsScreen extends StatefulWidget {
  const DemoPaymentOptionsScreen({
    super.key,
    required this.onContinueWithRazorpay,
  });

  final VoidCallback onContinueWithRazorpay;

  @override
  State<DemoPaymentOptionsScreen> createState() =>
      _DemoPaymentOptionsScreenState();
}

class _DemoPaymentOptionsScreenState extends State<DemoPaymentOptionsScreen> {
  DemoPaymentMethod? _selectedUpi;
  _RazorpayOption? _selectedRazorpayOption;

  bool get _hasSelection =>
      _selectedUpi != null || _selectedRazorpayOption != null;

  void _selectUpi(DemoPaymentMethod method) {
    setState(() {
      _selectedUpi = method;
      _selectedRazorpayOption = null;
    });
  }

  void _selectRazorpayOption(_RazorpayOption option) {
    setState(() {
      _selectedUpi = null;
      _selectedRazorpayOption = option;
    });
  }

  void _continue() {
    final method = _selectedUpi;
    if (method == null) {
      if (_selectedRazorpayOption != null) {
        widget.onContinueWithRazorpay();
      }
      return;
    }

    final navigator = Navigator.of(context);
    navigator.pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => DemoPaymentFlowScreen(
          method: method,
          onChangePaymentMethod: () {
            navigator.pushReplacement<void, void>(
              MaterialPageRoute<void>(
                builder: (_) => DemoPaymentOptionsScreen(
                  onContinueWithRazorpay: widget.onContinueWithRazorpay,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _showDetails() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Payment details', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            const _AmountRow(label: 'Basic Membership · 30 days', amount: '₹100'),
            const SizedBox(height: 10),
            const Text(
              'Demo UPI and QR choices only simulate outcomes. They do not charge money or activate membership. Cards, Netbanking, Wallet and Pay Later continue to the existing Razorpay Checkout.',
              style: TextStyle(color: SubberryColors.muted, height: 1.45),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SubberryColors.canvas,
      appBar: AppBar(
        title: const Text('Payment options'),
        backgroundColor: SubberryColors.canvas,
        foregroundColor: SubberryColors.ink,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 22),
        children: [
          const _DemoModeBanner(),
          const SizedBox(height: 20),
          Text('UPI Payment Options', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 10),
          for (final method in DemoPaymentMethod.values)
            _DemoUpiOptionTile(
              method: method,
              selected: _selectedUpi == method,
              onTap: () => _selectUpi(method),
            ),
          const SizedBox(height: 15),
          Text(
            'Other Payment Options',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 5),
          const Text(
            'Continue securely with the existing Razorpay Standard Checkout.',
            style: TextStyle(color: SubberryColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in _RazorpayOption.values)
                ChoiceChip(
                  avatar: Icon(option.icon, size: 17),
                  label: Text(option.label),
                  selected: _selectedRazorpayOption == option,
                  onSelected: (_) => _selectRazorpayOption(option),
                  selectedColor: SubberryColors.selection,
                  side: BorderSide(
                    color: _selectedRazorpayOption == option
                        ? SubberryColors.action
                        : SubberryColors.line,
                  ),
                  labelStyle: const TextStyle(
                    color: SubberryColors.ink,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
          decoration: const BoxDecoration(
            color: SubberryColors.paper,
            border: Border(top: BorderSide(color: SubberryColors.line)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: _AmountRow(label: 'Total amount', amount: '₹100'),
                  ),
                  TextButton(
                    onPressed: _showDetails,
                    child: const Text('View Details'),
                  ),
                ],
              ),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _hasSelection ? _continue : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: SubberryColors.accent,
                    foregroundColor: SubberryColors.paper,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DemoPaymentFlowScreen extends StatefulWidget {
  const DemoPaymentFlowScreen({
    super.key,
    required this.method,
    required this.onChangePaymentMethod,
  });

  final DemoPaymentMethod method;
  final VoidCallback onChangePaymentMethod;

  @override
  State<DemoPaymentFlowScreen> createState() => _DemoPaymentFlowScreenState();
}

class _DemoPaymentFlowScreenState extends State<DemoPaymentFlowScreen> {
  DemoPaymentOutcome _selectedOutcome = DemoPaymentOutcome.successful;
  DemoPaymentOutcome? _result;
  bool _processing = false;
  bool _checkingStatus = false;
  bool _statusChecked = false;
  DateTime? _paidAt;
  String? _demoReference;

  Future<void> _simulatePayment() async {
    if (_processing) return;
    setState(() => _processing = true);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;

    final paidAt = DateTime.now();
    setState(() {
      _processing = false;
      _result = _selectedOutcome;
      if (_selectedOutcome == DemoPaymentOutcome.successful) {
        _paidAt = paidAt;
        _demoReference = 'DEMO-${paidAt.microsecondsSinceEpoch}';
      }
    });
  }

  Future<void> _checkDemoStatus() async {
    if (_checkingStatus) return;
    setState(() => _checkingStatus = true);
    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (!mounted) return;
    setState(() {
      _checkingStatus = false;
      _statusChecked = true;
    });
  }

  void _retry() {
    setState(() {
      _result = null;
      _statusChecked = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final method = widget.method;
    return Scaffold(
      backgroundColor: SubberryColors.canvas,
      appBar: AppBar(
        title: Text(method.isQr ? 'Demo QR Payment' : 'Demo UPI Payment'),
        backgroundColor: SubberryColors.canvas,
        foregroundColor: SubberryColors.ink,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            const _DemoModeBanner(),
            const SizedBox(height: 18),
            if (_result == null) ...[
              if (method.isQr)
                const _DemoQrPanel()
              else
                _DemoUpiConfirmation(method: method),
              const SizedBox(height: 18),
              _DemoOutcomeSelector(
                selected: _selectedOutcome,
                onSelected: (outcome) =>
                    setState(() => _selectedOutcome = outcome),
              ),
              const SizedBox(height: 16),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: _processing
                    ? const _ProcessingPanel(key: ValueKey('processing'))
                    : const SizedBox.shrink(key: ValueKey('idle')),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _processing ? null : _simulatePayment,
                  style: FilledButton.styleFrom(
                    backgroundColor: SubberryColors.accent,
                    foregroundColor: SubberryColors.paper,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(
                    _processing
                        ? 'Processing…'
                        : method.isQr
                        ? 'Simulate Payment'
                        : 'Pay ₹100',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Demo only. No UPI app will open, no money will be deducted, and no real membership will be activated.',
                textAlign: TextAlign.center,
                style: TextStyle(color: SubberryColors.muted, fontSize: 11),
              ),
            ] else
              _buildOutcome(context),
          ],
        ),
      ),
    );
  }

  Widget _buildOutcome(BuildContext context) {
    return switch (_result!) {
      DemoPaymentOutcome.successful => _DemoSuccessPanel(
        methodLabel: widget.method.isQr ? 'UPI QR' : widget.method.label,
        paidAt: _paidAt!,
        reference: _demoReference!,
        onDone: () => Navigator.of(context).pop(),
        onExploreDiscounts: () {
          Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => const DemoDiscountPreviewScreen(),
            ),
          );
        },
      ),
      DemoPaymentOutcome.failed => _DemoFailurePanel(
        onRetry: _retry,
        onChangePaymentMethod: widget.onChangePaymentMethod,
      ),
      DemoPaymentOutcome.pending => _DemoPendingPanel(
        checking: _checkingStatus,
        checked: _statusChecked,
        onCheckStatus: _checkDemoStatus,
        onBack: _retry,
      ),
      DemoPaymentOutcome.cancelled => _DemoCancelledPanel(
        onReturnToOptions: widget.onChangePaymentMethod,
      ),
    };
  }
}

class DemoDiscountPreviewScreen extends StatelessWidget {
  const DemoDiscountPreviewScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: SubberryColors.canvas,
    appBar: AppBar(
      title: const Text('Discounts preview'),
      backgroundColor: SubberryColors.canvas,
      foregroundColor: SubberryColors.ink,
    ),
    body: ListView(
      padding: const EdgeInsets.all(22),
      children: const [
        _DemoModeBanner(),
        SizedBox(height: 20),
        Text(
          'A little preview',
          style: TextStyle(
            color: SubberryColors.ink,
            fontSize: 27,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: 8),
        Text(
          'This screen is a local demo only. Real offers are not unlocked by simulated payments.',
          style: TextStyle(color: SubberryColors.muted, height: 1.5),
        ),
        SizedBox(height: 18),
        _DemoPreviewCard(
          title: 'Your member offers',
          message: 'Eligible local discounts would appear here.',
          icon: Icons.local_offer_rounded,
        ),
        SizedBox(height: 12),
        _DemoPreviewCard(
          title: 'Explore Subberry',
          message: 'Browse participating places and their available perks.',
          icon: Icons.storefront_rounded,
        ),
      ],
    ),
  );
}

class _DemoModeBanner extends StatelessWidget {
  const _DemoModeBanner();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      color: SubberryColors.selection,
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: SubberryColors.selectionBorder),
    ),
    child: const Row(
      children: [
        Icon(Icons.science_outlined, color: SubberryColors.action, size: 19),
        SizedBox(width: 9),
        Expanded(
          child: Text(
            'DEMO MODE · NOT A REAL PAYMENT',
            style: TextStyle(
              color: SubberryColors.ink,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: .5,
            ),
          ),
        ),
      ],
    ),
  );
}

class _DemoUpiOptionTile extends StatelessWidget {
  const _DemoUpiOptionTile({
    required this.method,
    required this.selected,
    required this.onTap,
  });

  final DemoPaymentMethod method;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? SubberryColors.action : SubberryColors.line,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              _DemoUpiBrandMark(method: method, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      method.label,
                      style: const TextStyle(
                        color: SubberryColors.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (method.isQr)
                      const Text(
                        'Demo QR · Not payable',
                        style: TextStyle(
                          color: SubberryColors.muted,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? SubberryColors.action : SubberryColors.muted,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DemoUpiBrandMark extends StatelessWidget {
  const _DemoUpiBrandMark({required this.method, this.size = 46});

  final DemoPaymentMethod method;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: switch (method) {
      DemoPaymentMethod.googlePay => Image.asset(
        'assets/brand/google_g.png',
        fit: BoxFit.contain,
      ),
      DemoPaymentMethod.phonePe => DecoratedBox(
        decoration: const BoxDecoration(
          color: Color(0xFF5F259F),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Text(
            'पे',
            style: TextStyle(
              color: Colors.white,
              fontSize: size * .49,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
      DemoPaymentMethod.paytm => Center(
        child: FittedBox(
          child: Text.rich(
            const TextSpan(
              children: [
                TextSpan(
                  text: 'pay',
                  style: TextStyle(color: Color(0xFF00A5E6)),
                ),
                TextSpan(
                  text: 'tm',
                  style: TextStyle(color: Color(0xFF203A8F)),
                ),
              ],
            ),
            style: TextStyle(
              fontSize: size * .31,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
      DemoPaymentMethod.bhimUpi => DecoratedBox(
        decoration: BoxDecoration(
          color: SubberryColors.surface,
          borderRadius: BorderRadius.circular(size * .22),
          border: Border.all(color: SubberryColors.line),
        ),
        child: Center(
          child: Text(
            'BHIM',
            style: TextStyle(
              color: SubberryColors.action,
              fontSize: size * .25,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
      DemoPaymentMethod.qr => DecoratedBox(
        decoration: BoxDecoration(
          color: SubberryColors.selection,
          borderRadius: BorderRadius.circular(size * .22),
        ),
        child: Icon(
          Icons.qr_code_2_rounded,
          color: SubberryColors.action,
          size: size * .72,
        ),
      ),
    },
  );
}

class _DemoUpiConfirmation extends StatelessWidget {
  const _DemoUpiConfirmation({required this.method});

  final DemoPaymentMethod method;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(19),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      children: [
        _DemoUpiBrandMark(method: method, size: 58),
        const SizedBox(height: 10),
        Text(
          method.label,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 18),
        const _AmountRow(label: 'Merchant', amount: 'Subberry'),
        const Divider(height: 24),
        const _AmountRow(label: 'Amount', amount: '₹100'),
        const SizedBox(height: 10),
        const Text(
          'Simulated confirmation · no UPI app will open',
          textAlign: TextAlign.center,
          style: TextStyle(color: SubberryColors.muted, fontSize: 11),
        ),
      ],
    ),
  );
}

class _DemoQrPanel extends StatelessWidget {
  const _DemoQrPanel();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(17, 18, 17, 16),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: SubberryColors.surface,
            borderRadius: BorderRadius.circular(30),
          ),
          child: const Text(
            'Demo QR – Not payable',
            style: TextStyle(
              color: SubberryColors.ink,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
        const SizedBox(height: 14),
        QrImageView(
          key: const ValueKey('demo-non-payment-qr'),
          data: demoPaymentQrPayload,
          version: QrVersions.auto,
          size: 220,
          backgroundColor: Colors.white,
          errorCorrectionLevel: QrErrorCorrectLevel.M,
        ),
        const SizedBox(height: 8),
        const Text(
          '₹100',
          style: TextStyle(
            color: SubberryColors.ink,
            fontSize: 25,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Scan & Pay ₹100',
          style: TextStyle(color: SubberryColors.muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        const Wrap(
          alignment: WrapAlignment.center,
          spacing: 13,
          runSpacing: 9,
          children: [
            _CompactUpiBrand(method: DemoPaymentMethod.googlePay),
            _CompactUpiBrand(method: DemoPaymentMethod.phonePe),
            _CompactUpiBrand(method: DemoPaymentMethod.paytm),
            _CompactUpiBrand(method: DemoPaymentMethod.bhimUpi),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          'This code contains demo text only. It is not a UPI payment QR.',
          textAlign: TextAlign.center,
          style: TextStyle(color: SubberryColors.muted, fontSize: 10),
        ),
      ],
    ),
  );
}

class _CompactUpiBrand extends StatelessWidget {
  const _CompactUpiBrand({required this.method});

  final DemoPaymentMethod method;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _DemoUpiBrandMark(method: method, size: 23),
      const SizedBox(width: 4),
      Text(
        method.label,
        style: const TextStyle(
          color: SubberryColors.ink,
          fontSize: 9,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _DemoOutcomeSelector extends StatelessWidget {
  const _DemoOutcomeSelector({
    required this.selected,
    required this.onSelected,
  });

  final DemoPaymentOutcome selected;
  final ValueChanged<DemoPaymentOutcome> onSelected;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Choose a simulated outcome',
          style: TextStyle(
            color: SubberryColors.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 9),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final outcome in DemoPaymentOutcome.values)
              ChoiceChip(
                label: Text(outcome.label),
                selected: selected == outcome,
                onSelected: (_) => onSelected(outcome),
                selectedColor: SubberryColors.selection,
                side: BorderSide(
                  color: selected == outcome
                      ? SubberryColors.action
                      : SubberryColors.line,
                ),
                labelStyle: const TextStyle(
                  color: SubberryColors.ink,
                  fontSize: 11,
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class _ProcessingPanel extends StatelessWidget {
  const _ProcessingPanel({super.key});

  @override
  Widget build(BuildContext context) => Container(
    key: key,
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: SubberryColors.selection,
      borderRadius: BorderRadius.circular(16),
    ),
    child: const Row(
      children: [
        SizedBox(
          width: 23,
          height: 23,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: SubberryColors.action,
          ),
        ),
        SizedBox(width: 12),
        Expanded(
          child: Text(
            'Processing demo payment securely…',
            style: TextStyle(
              color: SubberryColors.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _DemoSuccessPanel extends StatelessWidget {
  const _DemoSuccessPanel({
    required this.methodLabel,
    required this.paidAt,
    required this.reference,
    required this.onDone,
    required this.onExploreDiscounts,
  });

  final String methodLabel;
  final DateTime paidAt;
  final String reference;
  final VoidCallback onDone;
  final VoidCallback onExploreDiscounts;

  String _formatDateTime(DateTime value) {
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${twoDigits(value.day)}/${twoDigits(value.month)}/${value.year} '
        'at ${twoDigits(value.hour)}:${twoDigits(value.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final expiry = paidAt.add(const Duration(days: 30));
    return Column(
      children: [
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: .55, end: 1),
          duration: const Duration(milliseconds: 650),
          curve: Curves.elasticOut,
          builder: (context, scale, _) => Transform.scale(
            scale: scale,
            child: SizedBox(
              width: 112,
              height: 112,
              child: CustomPaint(
                painter: _SuccessCheckPainter(progress: scale.clamp(0, 1)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Payment Successful',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 5),
        const Text(
          'Demo transaction · no payment was taken',
          style: TextStyle(color: SubberryColors.muted, fontSize: 12),
        ),
        const SizedBox(height: 18),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            color: SubberryColors.paper,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: SubberryColors.line),
          ),
          child: Column(
            children: [
              const Text(
                'Amount Paid',
                style: TextStyle(color: SubberryColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 3),
              const Text(
                '₹100',
                style: TextStyle(
                  color: SubberryColors.ink,
                  fontSize: 29,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Divider(height: 24),
              _AmountRow(label: 'Payment Method', amount: methodLabel),
              _AmountRow(label: 'Demo reference', amount: reference),
              _AmountRow(label: 'Payment date', amount: _formatDateTime(paidAt)),
              const Divider(height: 24),
              const _AmountRow(
                label: 'Basic Membership',
                amount: 'Demo Active',
              ),
              _AmountRow(
                label: 'Membership validity',
                amount: '30 days · until ${_formatDateTime(expiry).split(' at').first}',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: onDone,
            style: FilledButton.styleFrom(
              backgroundColor: SubberryColors.accent,
              foregroundColor: SubberryColors.paper,
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            child: const Text('Done'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: onExploreDiscounts,
            child: const Text('Explore Discounts preview'),
          ),
        ),
      ],
    );
  }
}

class _SuccessCheckPainter extends CustomPainter {
  const _SuccessCheckPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    canvas.drawCircle(center, radius, Paint()..color = SubberryColors.action);
    final path = Path()
      ..moveTo(size.width * .28, size.height * .52)
      ..lineTo(size.width * .44, size.height * .67)
      ..lineTo(size.width * .73, size.height * .36);
    final metrics = path.computeMetrics().iterator;
    if (!metrics.moveNext()) return;
    final metric = metrics.current;
    final checkPath = metric.extractPath(
      0,
      metric.length * progress,
    );
    canvas.drawPath(
      checkPath,
      Paint()
        ..color = Colors.white
        ..strokeWidth = size.width * .075
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _SuccessCheckPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _DemoFailurePanel extends StatelessWidget {
  const _DemoFailurePanel({
    required this.onRetry,
    required this.onChangePaymentMethod,
  });

  final VoidCallback onRetry;
  final VoidCallback onChangePaymentMethod;

  @override
  Widget build(BuildContext context) => _DemoOutcomeCard(
    icon: Icons.error_outline_rounded,
    color: SubberryColors.ink,
    title: 'Payment Failed',
    message: 'The simulated UPI attempt failed. No money was deducted.',
    children: [
      FilledButton(
        onPressed: onRetry,
        child: const Text('Retry Payment'),
      ),
      OutlinedButton(
        onPressed: onChangePaymentMethod,
        child: const Text('Change Payment Method'),
      ),
    ],
  );
}

class _DemoPendingPanel extends StatelessWidget {
  const _DemoPendingPanel({
    required this.checking,
    required this.checked,
    required this.onCheckStatus,
    required this.onBack,
  });

  final bool checking;
  final bool checked;
  final VoidCallback onCheckStatus;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => _DemoOutcomeCard(
    icon: Icons.hourglass_top_rounded,
    color: SubberryColors.action,
    title: 'Payment Pending',
    message: checked
        ? 'Still processing in this demo. No payment or membership record exists.'
        : 'The simulated payment is awaiting confirmation.',
    children: [
      FilledButton.icon(
        onPressed: checking ? null : onCheckStatus,
        icon: checking
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh_rounded),
        label: Text(checking ? 'Checking…' : 'Check Demo Status'),
      ),
      OutlinedButton(onPressed: onBack, child: const Text('Back')),
    ],
  );
}

class _DemoCancelledPanel extends StatelessWidget {
  const _DemoCancelledPanel({required this.onReturnToOptions});

  final VoidCallback onReturnToOptions;

  @override
  Widget build(BuildContext context) => _DemoOutcomeCard(
    icon: Icons.cancel_outlined,
    color: SubberryColors.muted,
    title: 'Payment Cancelled',
    message: 'The simulated payment was cancelled. No money was deducted.',
    children: [
      FilledButton(
        onPressed: onReturnToOptions,
        child: const Text('Return to payment options'),
      ),
    ],
  );
}

class _DemoOutcomeCard extends StatelessWidget {
  const _DemoOutcomeCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
    required this.children,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String message;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      children: [
        Icon(icon, size: 67, color: color),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: SubberryColors.muted,
            fontSize: 13,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 18),
        for (final child in children)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: SizedBox(width: double.infinity, child: child),
          ),
      ],
    ),
  );
}

class _DemoPreviewCard extends StatelessWidget {
  const _DemoPreviewCard({
    required this.title,
    required this.message,
    required this.icon,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Row(
      children: [
        Icon(icon, color: SubberryColors.action, size: 25),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: SubberryColors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                message,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({required this.label, required this.amount});

  final String label;
  final String amount;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: SubberryColors.muted)),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            amount,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: SubberryColors.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}
