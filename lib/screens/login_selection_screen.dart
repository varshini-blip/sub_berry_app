import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';
import '../widgets/brand_components.dart';

class LoginSelectionScreen extends StatelessWidget {
  const LoginSelectionScreen({
    super.key,
    required this.onCustomerLogin,
    required this.onBusinessLogin,
    required this.onContinueAsGuest,
  });

  final VoidCallback onCustomerLogin;
  final VoidCallback onBusinessLogin;
  final VoidCallback onContinueAsGuest;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: SubberryStyles.pageInset,
                vertical: 24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: BerryMark(size: 42)),
                  const SizedBox(height: 22),
                  Text(
                    'Welcome to Subberry',
                    textAlign: TextAlign.center,
                    style: textTheme.headlineLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Choose how you want to continue.',
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 28),
                  _LoginOption(
                    icon: Icons.favorite_rounded,
                    title: 'Customer Login',
                    description:
                        'Discover businesses, subscribe to memberships '
                        'and enjoy exclusive rewards.',
                    action: 'Continue as Customer',
                    onTap: onCustomerLogin,
                  ),
                  const SizedBox(height: 16),
                  _LoginOption(
                    icon: Icons.storefront_rounded,
                    title: 'Business Login',
                    description:
                        'Manage your business, customers, subscriptions '
                        'and loyalty programs.',
                    action: 'Continue as Business',
                    onTap: onBusinessLogin,
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: TextButton.icon(
                      onPressed: onContinueAsGuest,
                      icon: const Icon(Icons.explore_outlined, size: 17),
                      label: const Text('Explore as a guest'),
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

class _LoginOption extends StatelessWidget {
  const _LoginOption({
    required this.icon,
    required this.title,
    required this.description,
    required this.action,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: SubberryStyles.card,
      child: Material(
        type: MaterialType.transparency,
        shape: SubberryStyles.cardShape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(
                    color: SubberryColors.selection,
                    borderRadius: BorderRadius.all(
                      Radius.circular(SubberryStyles.controlRadius),
                    ),
                  ),
                  child: Icon(icon, color: SubberryColors.action, size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(description, style: textTheme.bodyMedium),
                      const SizedBox(height: 9),
                      Text(
                        action,
                        style: textTheme.labelLarge?.copyWith(
                          color: SubberryColors.action,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: SubberryColors.action,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
