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
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: BerryMark(size: 46)),
                  const SizedBox(height: 30),
                  Text(
                    'Welcome to Subberry',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineLarge
                        ?.copyWith(fontSize: 29, letterSpacing: -.8),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Choose how you want to continue.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 24),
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
                  const SizedBox(height: 11),
                  Center(
                    child: TextButton.icon(
                      onPressed: onContinueAsGuest,
                      icon: const Icon(Icons.explore_outlined, size: 17),
                      label: const Text('Explore as a guest'),
                      style: TextButton.styleFrom(
                        foregroundColor: SubberryColors.muted,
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
  Widget build(BuildContext context) => Material(
    color: SubberryColors.paper,
    elevation: 3,
    shadowColor: SubberryColors.ink.withValues(alpha: .18),
    surfaceTintColor: Colors.transparent,
    borderRadius: BorderRadius.circular(20),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: SubberryColors.selection,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: SubberryColors.action, size: 28),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(description, style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 8),
                  Text(
                    action,
                    style: const TextStyle(
                      color: SubberryColors.action,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.chevron_right_rounded,
              color: SubberryColors.muted,
              size: 22,
            ),
          ],
        ),
      ),
    ),
  );
}
