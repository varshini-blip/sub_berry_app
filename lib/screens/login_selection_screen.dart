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
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [SubberryColors.canvas, SubberryColors.lavender],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: BrandLockup()),
                    const SizedBox(height: 8),
                    const Text(
                      'Grow. Reward. Retain.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: SubberryColors.berry,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.15,
                      ),
                    ),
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
                    _LoginOptionCard(
                      icon: Icons.favorite_rounded,
                      title: 'Customer Login',
                      description:
                          'Discover businesses, subscribe to memberships '
                          'and enjoy exclusive rewards.',
                      action: 'Continue as Customer',
                      onTap: onCustomerLogin,
                    ),
                    const SizedBox(height: 14),
                    _LoginOptionCard(
                      icon: Icons.storefront_rounded,
                      title: 'Business Login',
                      description:
                          'Manage your business, customers, subscriptions '
                          'and loyalty programs.',
                      action: 'Continue as Business',
                      onTap: onBusinessLogin,
                      isBusiness: true,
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
      ),
    );
  }
}

class _LoginOptionCard extends StatelessWidget {
  const _LoginOptionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.action,
    required this.onTap,
    this.isBusiness = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final String action;
  final VoidCallback onTap;
  final bool isBusiness;

  @override
  Widget build(BuildContext context) {
    final foreground = isBusiness ? Colors.white : SubberryColors.ink;
    final muted = isBusiness ? Colors.white70 : SubberryColors.muted;
    return Semantics(
      button: true,
      label: '$title. $description. $action',
      child: Material(
        color: isBusiness ? SubberryColors.aubergine : SubberryColors.paper,
        borderRadius: BorderRadius.circular(23),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(23),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(23),
              border: isBusiness
                  ? null
                  : Border.all(color: SubberryColors.line),
              gradient: isBusiness
                  ? const LinearGradient(
                      colors: [SubberryColors.aubergine, SubberryColors.berry],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              boxShadow: [
                BoxShadow(
                  color: SubberryColors.aubergine.withValues(alpha: .07),
                  blurRadius: 18,
                  offset: const Offset(0, 7),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: isBusiness
                            ? Colors.white.withValues(alpha: .12)
                            : SubberryColors.lavender,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        icon,
                        color: isBusiness ? Colors.white : SubberryColors.berry,
                        size: 23,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.arrow_forward_rounded,
                      color: isBusiness ? Colors.white70 : SubberryColors.berry,
                      size: 20,
                    ),
                  ],
                ),
                const SizedBox(height: 15),
                Text(
                  title,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  description,
                  style: TextStyle(color: muted, fontSize: 12, height: 1.4),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isBusiness
                        ? Colors.white.withValues(alpha: .15)
                        : SubberryColors.lavender,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Text(
                    action,
                    style: TextStyle(
                      color: isBusiness ? Colors.white : SubberryColors.berry,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
