import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';
import '../widgets/brand_components.dart';

String formatBusinessCurrency(num value) {
  final rounded = value.round();
  final sign = rounded < 0 ? '−' : '';
  final digits = rounded.abs().toString();
  if (digits.length <= 3) return '₹$sign$digits';

  final lastThree = digits.substring(digits.length - 3);
  var leading = digits.substring(0, digits.length - 3);
  final groups = <String>[];
  while (leading.length > 2) {
    groups.insert(0, leading.substring(leading.length - 2));
    leading = leading.substring(0, leading.length - 2);
  }
  groups.insert(0, leading);
  return '₹$sign${groups.join(',')},$lastThree';
}

String formatBusinessDate(DateTime date) {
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

class BusinessPageHeader extends StatelessWidget {
  const BusinessPageHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onSwitchToCustomer,
    this.actions = const [],
  });

  final String title;
  final String subtitle;
  final VoidCallback onSwitchToCustomer;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const BrandLockup(compact: true),
            const Spacer(),
            ...actions,
          ],
        ),
        const SizedBox(height: 22),
        Text(title, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 5),
        Text(
          subtitle,
          style: const TextStyle(
            color: SubberryColors.muted,
            fontSize: 12,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class BusinessMetric {
  const BusinessMetric(this.label, this.value, this.icon, {this.note});

  final String label;
  final String value;
  final IconData icon;
  final String? note;
}

class BusinessMetricGrid extends StatelessWidget {
  const BusinessMetricGrid({super.key, required this.metrics});

  final List<BusinessMetric> metrics;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 540 ? 3 : 2;
        final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final metric in metrics)
              SizedBox(
                width: width,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 103),
                  padding: const EdgeInsets.all(13),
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
                          Icon(
                            metric.icon,
                            color: SubberryColors.violet,
                            size: 18,
                          ),
                          const Spacer(),
                          if (metric.note != null)
                            Text(
                              metric.note!,
                              style: const TextStyle(
                                color: SubberryColors.muted,
                                fontSize: 9,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        metric.value,
                        style: const TextStyle(
                          color: SubberryColors.ink,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        metric.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SubberryColors.muted,
                          fontSize: 10,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class BusinessSectionHeading extends StatelessWidget {
  const BusinessSectionHeading({
    super.key,
    required this.title,
    this.subtitle,
    this.action,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  style: const TextStyle(
                    color: SubberryColors.muted,
                    fontSize: 11,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (action != null)
          TextButton.icon(
            onPressed: onAction,
            icon: const Icon(Icons.edit_outlined, size: 15),
            label: Text(action!),
            style: TextButton.styleFrom(
              foregroundColor: SubberryColors.berry,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            ),
          ),
      ],
    );
  }
}

class BusinessStatusBadge extends StatelessWidget {
  const BusinessStatusBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final normalized = label.toLowerCase();
    final Color foreground;
    final Color background;
    if (normalized == 'active' ||
        normalized.contains('success') ||
        normalized.contains('completed')) {
      foreground = const Color(0xFF287A54);
      background = const Color(0xFFE6F4EC);
    } else if (normalized.contains('pending') ||
        normalized.contains('scheduled') ||
        normalized.contains('past due')) {
      foreground = const Color(0xFF9A650A);
      background = const Color(0xFFFFF3D9);
    } else if (normalized.contains('failed') ||
        normalized.contains('cancel') ||
        normalized.contains('expired')) {
      foreground = const Color(0xFFAA4554);
      background = const Color(0xFFFFE9EC);
    } else {
      foreground = SubberryColors.berry;
      background = SubberryColors.lavender;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class BusinessEmptyState extends StatelessWidget {
  const BusinessEmptyState({
    super.key,
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.search_off_rounded,
            color: SubberryColors.violet,
            size: 27,
          ),
          const SizedBox(height: 8),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: SubberryColors.muted,
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

InputDecoration businessInputDecoration(
  String label, {
  String? hint,
  Widget? prefixIcon,
}) => InputDecoration(
  labelText: label,
  hintText: hint,
  prefixIcon: prefixIcon,
  isDense: true,
);
