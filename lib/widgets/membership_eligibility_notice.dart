import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';
import '../services/membership_eligibility.dart';

class MembershipEligibilityNotice extends StatelessWidget {
  const MembershipEligibilityNotice({
    super.key,
    required this.result,
    this.businessName,
    this.onRetry,
    this.onViewMyMembership,
    this.pendingTitle = 'Membership needs attention',
    this.boxed = true,
  });

  final MembershipEligibilityResult result;
  final String? businessName;
  final VoidCallback? onRetry;
  final VoidCallback? onViewMyMembership;
  final String pendingTitle;
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    if (result.canPurchase) return const SizedBox.shrink();
    final isActive =
        result.status == MembershipEligibilityStatus.activeMembership;
    final isChecking = result.status == MembershipEligibilityStatus.checking;
    final title = isActive
        ? 'You are already a member'
        : isChecking
        ? 'Checking membership eligibility'
        : result.status == MembershipEligibilityStatus.paymentPending
        ? pendingTitle
        : 'Membership status could not be verified';
    final membership = result.membership;
    final displayBusiness = businessName?.trim().isNotEmpty == true
        ? businessName!.trim()
        : membership?.businessName;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: boxed
          ? const EdgeInsets.all(14)
          : const EdgeInsets.only(top: 10),
      decoration: boxed
          ? BoxDecoration(
              color: isActive ? SubberryColors.selection : SubberryColors.surface,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: isActive ? SubberryColors.line : SubberryColors.line,
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isChecking)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: SubberryColors.action,
                  ),
                )
              else
                Icon(
                  isActive
                      ? Icons.verified_rounded
                      : Icons.info_outline_rounded,
                  size: 19,
                  color: SubberryColors.action,
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: SubberryColors.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (displayBusiness != null && displayBusiness.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              displayBusiness,
              style: const TextStyle(
                color: SubberryColors.ink,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (membership != null) ...[
            const SizedBox(height: 4),
            Text(
              '${membership.planName} · ${membership.statusLabel}',
              style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
            ),
            if (membership.priceInr != null)
              Text(
                '₹${membership.priceInr} / ${membership.billingPeriod}',
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                ),
              ),
            if (membership.expiresAt != null)
              Text(
                'Valid until ${_formatMembershipDate(membership.expiresAt!)}',
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                ),
              ),
          ],
          if (result.message != null) ...[
            const SizedBox(height: 7),
            Text(
              result.message!,
              style: const TextStyle(
                color: SubberryColors.ink,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
          if (onViewMyMembership != null || onRetry != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (isActive && onViewMyMembership != null)
                  TextButton(
                    onPressed: onViewMyMembership,
                    child: const Text('View My Membership'),
                  ),
                if (result.status == MembershipEligibilityStatus.unavailable &&
                    onRetry != null)
                  TextButton(onPressed: onRetry, child: const Text('Retry')),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String _formatMembershipDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')} '
    '${_membershipMonth(date.month)} ${date.year}';

String _membershipMonth(int month) => const [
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
][month - 1];
