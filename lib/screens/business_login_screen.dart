import 'package:material_ui/material_ui.dart';

import '../services/auth_service.dart';
import 'welcome_screens.dart';

class BusinessLoginScreen extends StatelessWidget {
  const BusinessLoginScreen({
    super.key,
    required this.authService,
    required this.authenticationSetupError,
    required this.onAuthenticated,
    required this.onBack,
  });

  final AuthGateway authService;
  final String? authenticationSetupError;
  final VoidCallback onAuthenticated;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return AuthScreen(
      authService: authService,
      authenticationSetupError: authenticationSetupError,
      onAuthenticated: onAuthenticated,
      onContinueAsGuest: onBack,
      onBack: onBack,
      heading: 'Business sign in',
      subtitle: 'Sign in or register your business for a Subberry workspace.',
      showGuestOption: false,
      registrationLabel: 'Register your business',
    );
  }
}
