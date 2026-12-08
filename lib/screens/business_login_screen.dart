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
    required this.onRegistrationDetails,
  });

  final AuthGateway authService;
  final String? authenticationSetupError;
  final VoidCallback onAuthenticated;
  final VoidCallback onBack;
  final ValueChanged<({String name, String mobile})?> onRegistrationDetails;

  @override
  Widget build(BuildContext context) {
    return AuthScreen(
      authService: authService,
      authenticationSetupError: authenticationSetupError,
      onAuthenticated: onAuthenticated,
      onContinueAsGuest: onBack,
      onBack: onBack,
      business: true,
      onBusinessRegistrationDetails: onRegistrationDetails,
      showGuestOption: false,
    );
  }
}
