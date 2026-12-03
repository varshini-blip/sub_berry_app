import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';

enum MembershipPaymentResult { successful, failed, pending }

class MembershipPaymentResultScreen extends StatelessWidget {
  const MembershipPaymentResultScreen({
    super.key,
    required this.result,
    required this.businessName,
    required this.planName,
    required this.amountInr,
    required this.message,
    required this.checkingStatus,
    required this.canRetry,
    this.paymentReference,
    this.onViewSubscriptions,
    this.onContinueShopping,
    this.onRetry,
    this.onCheckStatus,
    this.onBackToCheckout,
    this.isBasicSubscription = false,
  });

  final MembershipPaymentResult result;
  final String businessName;
  final String planName;
  final int amountInr;
  final String message;
  final String? paymentReference;
  final bool checkingStatus;
  final bool canRetry;
  final VoidCallback? onViewSubscriptions;
  final VoidCallback? onContinueShopping;
  final VoidCallback? onRetry;
  final VoidCallback? onCheckStatus;
  final VoidCallback? onBackToCheckout;
  final bool isBasicSubscription;

  @override
  Widget build(BuildContext context) {
    final successful = result == MembershipPaymentResult.successful;
    final failed = result == MembershipPaymentResult.failed;
    final title = successful
        ? (isBasicSubscription
              ? 'Subscription Successful!'
              : 'Payment Successful')
        : failed
        ? 'Payment Failed'
        : 'Payment Pending';
    final icon = successful
        ? Icons.check_circle_rounded
        : failed
        ? Icons.error_rounded
        : Icons.hourglass_top_rounded;
    final color = successful
        ? const Color(0xFF218653)
        : failed
        ? const Color(0xFFB3261E)
        : SubberryColors.berry;

    return Scaffold(
      backgroundColor: SubberryColors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(icon, size: 72, color: color),
                  const SizedBox(height: 18),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: SubberryColors.ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: SubberryColors.muted, height: 1.45),
                  ),
                  const SizedBox(height: 24),
                  _PaymentDetail(label: 'Business', value: businessName),
                  _PaymentDetail(label: 'Membership plan', value: planName),
                  _PaymentDetail(
                    label: successful ? 'Paid amount' : 'Subscription amount',
                    value: '₹$amountInr',
                  ),
                  if (successful && paymentReference != null)
                    _PaymentDetail(
                      label: 'Verified payment reference',
                      value: paymentReference!,
                    ),
                  const SizedBox(height: 24),
                  if (successful) ...[
                    if (!isBasicSubscription) ...[
                      FilledButton(
                        onPressed: onViewSubscriptions,
                        child: const Text('View My Subscriptions'),
                      ),
                      const SizedBox(height: 10),
                    ],
                    OutlinedButton(
                      onPressed: onContinueShopping,
                      child: Text(
                        isBasicSubscription
                            ? 'Back to Home'
                            : 'Continue Shopping',
                      ),
                    ),
                  ] else ...[
                    if (result == MembershipPaymentResult.pending)
                      FilledButton.icon(
                        onPressed: checkingStatus ? null : onCheckStatus,
                        icon: checkingStatus
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh_rounded),
                        label: Text(
                          checkingStatus ? 'Checking…' : 'Check Status',
                        ),
                      )
                    else if (canRetry)
                      FilledButton(
                        onPressed: onRetry,
                        child: const Text('Retry Payment'),
                      ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: onBackToCheckout,
                      child: const Text('Back to Checkout'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PaymentDetail extends StatelessWidget {
  const _PaymentDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: SubberryColors.muted, fontSize: 13),
          ),
        ),
        const SizedBox(width: 14),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: SubberryColors.ink,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}
