import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../design/subberry_theme.dart';
import '../services/auth_service.dart';
import '../widgets/brand_components.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _scale = CurvedAnimation(parent: _controller, curve: Curves.easeOutBack);
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _controller.forward();
    Future<void>.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          color: SubberryColors.canvas,
        ),
        child: Center(
          child: FadeTransition(
            opacity: _fade,
            child: ScaleTransition(
              scale: _scale,
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BerryMark(size: 66),
                  SizedBox(height: 12),
                  Text(
                    'GOOD THINGS GROW TOGETHER',
                    style: TextStyle(
                      color: SubberryColors.action,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2,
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

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.onComplete,
    required this.onSignIn,
  });

  final VoidCallback onComplete;
  final VoidCallback onSignIn;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pageController = PageController();
  int _page = 0;

  static const _pages = [
    _OnboardingContent(
      eyebrow: 'YOUR NEIGHBOURHOOD, WELL LOVED',
      title: 'Find the places\nthat feel like yours.',
      description: 'A little coffee spot. A dinner worth lingering over. Meet your new local favourites.',
      icon: Icons.near_me_rounded,
      colors: [SubberryColors.paper, SubberryColors.surface],
      label: 'GOOD THINGS, CLOSE BY',
    ),
    _OnboardingContent(
      eyebrow: 'EVERY VISIT GIVES BACK',
      title: 'Loyalty that feels\na little more lovely.',
      description: 'Collect points and thoughtful perks from the independent businesses you already adore.',
      icon: Icons.favorite_rounded,
      colors: [SubberryColors.paper, SubberryColors.surface],
      label: 'A LITTLE EXTRA, EVERY TIME',
    ),
    _OnboardingContent(
      eyebrow: 'ONE MEMBERSHIP. MORE MOMENTS.',
      title: 'More reasons to\nmake it a regular thing.',
      description: 'Discover handpicked offers, unlock new tiers and keep all your memberships in one place.',
      icon: Icons.auto_awesome_rounded,
      colors: [SubberryColors.paper, SubberryColors.surface],
      label: 'YOUR GOOD-THING ERA',
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _continue() {
    if (_page == _pages.length - 1) {
      widget.onComplete();
    } else {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
              child: Row(
                children: [
                  const BerryMark(size: 28),
                  const Spacer(),
                  TextButton(
                    onPressed: widget.onSignIn,
                    child: const Text('Sign in'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _pages.length,
                onPageChanged: (value) => setState(() => _page = value),
                itemBuilder: (context, index) =>
                    _OnboardingPage(content: _pages[index]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      _pages.length,
                      (index) => AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: _page == index ? 20 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: _page == index
                              ? SubberryColors.action
                              : SubberryColors.selectionBorder,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: FilledButton(
                      onPressed: _continue,
                      style: FilledButton.styleFrom(
                        backgroundColor: SubberryColors.accent,
                        foregroundColor: SubberryColors.ink,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(17),
                        ),
                      ),
                      child: Text(
                        _page == _pages.length - 1
                            ? 'Let’s get started'
                            : 'Continue',
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  TextButton(
                    onPressed: _page == _pages.length - 1
                        ? widget.onSignIn
                        : _continue,
                    child: Text(
                      _page == _pages.length - 1
                          ? 'I already have an account'
                          : 'Skip introduction',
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

class _OnboardingContent {
  const _OnboardingContent({
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.icon,
    required this.colors,
    required this.label,
  });

  final String eyebrow;
  final String title;
  final String description;
  final IconData icon;
  final List<Color> colors;
  final String label;
}

class _OnboardingPage extends StatelessWidget {
  const _OnboardingPage({required this.content});

  final _OnboardingContent content;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
      child: Column(
        children: [
          Expanded(
            flex: 11,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final dimension = constraints.maxHeight.clamp(250.0, 360.0);
                return Center(
                  child: Container(
                    width: dimension,
                    height: dimension,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(36),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: content.colors,
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned(
                          top: 24,
                          right: 24,
                          child: _circle(
                            78,
                            Colors.white.withValues(alpha: .26),
                          ),
                        ),
                        Positioned(
                          bottom: 30,
                          left: 21,
                          child: _circle(
                            45,
                            Colors.white.withValues(alpha: .30),
                          ),
                        ),
                        Container(
                          width: dimension * .53,
                          height: dimension * .53,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .43),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: SubberryColors.ink.withValues(
                                  alpha: .09,
                                ),
                                blurRadius: 30,
                                offset: const Offset(0, 15),
                              ),
                            ],
                          ),
                          child: Icon(
                            content.icon,
                            size: 78,
                            color: SubberryColors.ink,
                          ),
                        ),
                        Positioned(
                          bottom: 25,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .86),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              content.label,
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.15,
                                color: SubberryColors.ink,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 23),
          Text(
            content.eyebrow,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: SubberryColors.action,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            content.title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineLarge
                ?.copyWith(fontSize: 31),
          ),
          const SizedBox(height: 11),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 310),
            child: Text(
              content.description,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontSize: 14, height: 1.55),
            ),
          ),
          const Spacer(flex: 2),
        ],
      ),
    );
  }

  Widget _circle(double size, Color color) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.authService,
    required this.authenticationSetupError,
    required this.onAuthenticated,
    required this.onContinueAsGuest,
    required this.onBack,
    this.onGoogleSignInStarted,
    this.onGoogleSignInFinished,
    this.onGoogleAuthenticated,
    this.onCustomerRegistrationStateChanged,
    this.heading,
    this.subtitle,
    this.business = false,
    this.onBusinessRegistrationDetails,
    this.showGuestOption = true,
    this.registrationLabel = 'Create an account',
  });

  final AuthGateway authService;
  final String? authenticationSetupError;
  final VoidCallback onAuthenticated;
  final VoidCallback onContinueAsGuest;
  final VoidCallback onBack;
  final VoidCallback? onGoogleSignInStarted;
  final ValueChanged<bool>? onGoogleSignInFinished;
  final VoidCallback? onGoogleAuthenticated;
  final ValueChanged<bool>? onCustomerRegistrationStateChanged;
  final String? heading;
  final String? subtitle;
  final bool business;
  final ValueChanged<({String name, String mobile})?>?
  onBusinessRegistrationDetails;
  final bool showGuestOption;
  final String registrationLabel;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static const _lastLoginEmailKey = 'subberry.lastLoginEmail';
  static const _lastLoginNameKey = 'subberry.lastLoginName';

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _nameController = TextEditingController();
  final _mobileController = TextEditingController();
  final _businessNameController = TextEditingController();
  bool _isRegistering = false;
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _loadingProvider;
  String? _errorMessage;

  bool get _isBusinessRegistration => widget.business && _isRegistering;

  @override
  void initState() {
    super.initState();
    _errorMessage = widget.authenticationSetupError;
    unawaited(_restoreLastLoginDetails());
  }

  Future<void> _restoreLastLoginDetails() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final email = preferences.getString(_lastLoginEmailKey);
      final name = preferences.getString(_lastLoginNameKey);
      if (!mounted) return;
      if (_emailController.text.isEmpty && email != null) {
        _emailController.text = email;
      }
      if (_nameController.text.isEmpty && name != null) {
        _nameController.text = name;
      }
    } on Object catch (error, stackTrace) {
      debugPrint('Could not restore saved login details: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> _rememberLastLoginDetails() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final email = _emailController.text.trim().isNotEmpty
          ? _emailController.text.trim()
          : widget.authService.email?.trim();
      if (email == null || email.isEmpty) return;
      await preferences.setString(_lastLoginEmailKey, email);
      final name = widget.authService.displayName?.trim();
      if (name == null || name.isEmpty) {
        await preferences.remove(_lastLoginNameKey);
      } else {
        await preferences.setString(_lastLoginNameKey, name);
      }
    } on Object catch (error, stackTrace) {
      debugPrint('Could not save login autofill details: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _nameController.dispose();
    _mobileController.dispose();
    _businessNameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await _runAuth('email', () async {
      if (_isRegistering) {
        final returnToSignIn = !_isBusinessRegistration;
        if (returnToSignIn) {
          widget.onCustomerRegistrationStateChanged?.call(true);
        }
        final onDetails = _isBusinessRegistration
            ? widget.onBusinessRegistrationDetails
            : null;
        if (onDetails != null) {
          final digits = _mobileController.text.replaceAll(RegExp(r'\D'), '');
          onDetails((
            name: _businessNameController.text.trim(),
            mobile: '+91${digits.substring(digits.length - 10)}',
          ));
        }
        try {
          await widget.authService.createAccount(
            name: _nameController.text,
            email: _emailController.text,
            password: _passwordController.text,
          );
          if (returnToSignIn) {
            await widget.authService.signOut();
            if (!mounted) return;
            setState(() {
              _isRegistering = false;
              _passwordController.clear();
              _confirmPasswordController.clear();
            });
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Account created. Sign in with your email and password.',
                ),
              ),
            );
            return;
          }
        } catch (_) {
          onDetails?.call(null);
          rethrow;
        } finally {
          if (returnToSignIn) {
            widget.onCustomerRegistrationStateChanged?.call(false);
          }
        }
      } else {
        await widget.authService.signInWithEmail(
          email: _emailController.text,
          password: _passwordController.text,
        );
        await _rememberLastLoginDetails();
        TextInput.finishAutofillContext(shouldSave: true);
      }
      widget.onAuthenticated();
    });
  }

  Future<void> _signInWithGoogle() async {
    if (kDebugMode) {
      debugPrint('GOOGLE_LOGIN_STEP_1: Google Sign-In button tapped.');
    }
    widget.onGoogleSignInStarted?.call();
    var authenticated = false;
    try {
      await _runAuth('google', () async {
        authenticated = await widget.authService.signInWithGoogle();
        if (authenticated) {
          await _rememberLastLoginDetails();
          if (kDebugMode) {
            debugPrint(
              'GOOGLE_LOGIN_STEP_8: Welcome screen success callback executing.',
            );
          }
          (widget.onGoogleAuthenticated ?? widget.onAuthenticated).call();
        }
      });
    } finally {
      widget.onGoogleSignInFinished?.call(authenticated);
    }
  }

  Future<void> _signInWithApple() async {
    await _runAuth('apple', () async {
      if (await widget.authService.signInWithApple()) {
        widget.onAuthenticated();
      }
    });
  }

  Future<void> _requestPasswordReset() async {
    final email = _emailController.text.trim();
    if (!_isValidEmail(email)) {
      setState(() => _errorMessage = 'Enter your email address first.');
      return;
    }
    await _runAuth('reset', () async {
      await widget.authService.sendPasswordResetEmail(email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Password reset email sent.')),
        );
      }
    });
  }

  Future<void> _runAuth(String provider, Future<void> Function() action) async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _loadingProvider = provider;
      _errorMessage = null;
    });
    try {
      await action();
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        setState(
          () => _errorMessage = FirebaseAuthService.messageForFirebaseException(
            error,
            provider: provider,
          ),
        );
      }
    } on AuthServiceException catch (error) {
      if (mounted) setState(() => _errorMessage = error.message);
    } on FirebaseException catch (error) {
      if (mounted) {
        setState(
          () => _errorMessage = FirebaseAuthService.messageForFirebaseException(
            error,
            provider: provider,
          ),
        );
      }
    } on PlatformException catch (error, stackTrace) {
      if (mounted) {
        setState(
          () => _errorMessage = FirebaseAuthService.messageForPlatformException(
            error,
            provider: _providerLabel(provider),
          ),
        );
      }
      debugPrintStack(
        label: 'Subberry authentication platform error: $error',
        stackTrace: stackTrace,
      );
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry authentication',
        ),
      );
      if (mounted) {
        final details = error.toString().trim();
        setState(
          () => _errorMessage = details.isEmpty
              ? 'Unexpected authentication error (${error.runtimeType}).'
              : 'Unexpected authentication error (${error.runtimeType}): '
                    '$details',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadingProvider = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.business) return _businessPage(context);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                    style: IconButton.styleFrom(
                      backgroundColor: SubberryColors.paper,
                      foregroundColor: SubberryColors.ink,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 37),
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: SubberryColors.selection,
                  borderRadius: BorderRadius.circular(19),
                ),
                child: const Center(child: BerryMark(size: 34)),
              ),
              const SizedBox(height: 21),
              Text(
                _isRegistering
                    ? 'A little more\nlovely starts here.'
                    : widget.heading ?? 'Welcome back\nto the good stuff.',
                style: Theme.of(context).textTheme.headlineLarge
                    ?.copyWith(fontSize: 32),
              ),
              const SizedBox(height: 10),
              Text(
                _isRegistering
                    ? 'Create your Subberry account and find your next favourite.'
                    : widget.subtitle ?? 'Sign in to pick up right where the good things left off.',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontSize: 14),
              ),
              const SizedBox(height: 28),
              _authForm(context),
              const SizedBox(height: 12),
              Center(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _isRegistering
                          ? 'Already part of Subberry?'
                          : 'New around here?',
                      style: const TextStyle(
                        color: SubberryColors.muted,
                        fontSize: 13,
                      ),
                    ),
                    TextButton(
                      onPressed: _isLoading
                          ? null
                          : () => setState(() {
                              _isRegistering = !_isRegistering;
                              _errorMessage = null;
                            }),
                      child: Text(
                        _isRegistering ? 'Sign in' : widget.registrationLabel,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.showGuestOption) ...[
                const SizedBox(height: 5),
                Center(
                  child: TextButton.icon(
                    onPressed: _isLoading ? null : widget.onContinueAsGuest,
                    icon: const Icon(Icons.explore_outlined, size: 17),
                    label: const Text('Explore as a guest'),
                    style: TextButton.styleFrom(
                      foregroundColor: SubberryColors.muted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _businessPage(BuildContext context) {
    final theme = Theme.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(SubberryStyles.controlRadius),
    );
    return Scaffold(
      backgroundColor: SubberryColors.canvas,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          onPressed: widget.onBack,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _isRegistering
                        ? 'Create your business account'
                        : 'Business sign in',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _businessModeButton(
                        'Register Business',
                        registering: true,
                      ),
                      const SizedBox(width: 8),
                      _businessModeButton('Business Login', registering: false),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Theme(
                    data: theme.copyWith(
                      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                        filled: false,
                        enabledBorder: border.copyWith(
                          borderSide: BorderSide(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                        focusedBorder: border.copyWith(
                          borderSide: BorderSide(
                            color: theme.colorScheme.primary,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                    child: _authForm(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _businessModeButton(String label, {required bool registering}) {
    final selected = _isRegistering == registering;
    return Expanded(
      child: Semantics(
        selected: selected,
        child: TextButton(
          onPressed: _isLoading
              ? null
              : () {
                  if (selected) return;
                  setState(() {
                    _isRegistering = registering;
                    _errorMessage = null;
                  });
                },
          style: TextButton.styleFrom(
            backgroundColor: selected
                ? SubberryColors.action.withValues(alpha: 0.08)
                : Colors.transparent,
            foregroundColor: selected
                ? SubberryColors.action
                : SubberryColors.ink,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
            minimumSize: const Size(0, 48),
            textStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Text(label, textAlign: TextAlign.center),
        ),
      ),
    );
  }

  Widget _authForm(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Form(
        key: _formKey,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isRegistering) ...[
                _fieldLabel(_isBusinessRegistration ? 'Username' : 'Your name'),
                TextFormField(
                  enabled: !_isLoading,
                  controller: _nameController,
                  autofillHints: const [AutofillHints.name],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    hintText: _isBusinessRegistration
                        ? 'Enter username'
                        : 'How should we call you?',
                  ),
                  validator: (value) => (value == null || value.trim().isEmpty)
                      ? (_isBusinessRegistration
                            ? 'Enter a username'
                            : 'Please enter your name')
                      : null,
                ),
                const SizedBox(height: 17),
              ],
              if (_isBusinessRegistration) ...[
                _fieldLabel('Business name'),
                TextFormField(
                  enabled: !_isLoading,
                  controller: _businessNameController,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    hintText: 'Enter business name',
                    prefixIcon: Icon(Icons.storefront_outlined, size: 20),
                  ),
                  validator: (value) {
                    final name = value?.trim() ?? '';
                    if (name.isEmpty) return 'Enter a business name';
                    return name.length > 120
                        ? 'Use 120 characters or fewer'
                        : null;
                  },
                ),
                const SizedBox(height: 17),
              ],
              _fieldLabel(_isBusinessRegistration ? 'Email' : 'Email address'),
              TextFormField(
                enabled: !_isLoading,
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [
                  AutofillHints.username,
                  AutofillHints.email,
                ],
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  hintText: widget.business
                      ? 'Enter email address'
                      : 'you@example.com',
                  prefixIcon: const Icon(Icons.mail_outline_rounded, size: 20),
                ),
                validator: (value) {
                  if (!_isValidEmail(value ?? '')) {
                    return 'Enter a valid email address';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 17),
              if (_isBusinessRegistration) ...[
                _fieldLabel('Mobile number'),
                TextFormField(
                  enabled: !_isLoading,
                  controller: _mobileController,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    hintText: 'Enter mobile number',
                    prefixIcon: Icon(Icons.phone_outlined, size: 20),
                  ),
                  validator: (value) {
                    final mobile =
                        value?.replaceAll(RegExp(r'[\s()-]'), '') ?? '';
                    return RegExp(r'^(?:\+?91)?[6-9][0-9]{9}$').hasMatch(mobile)
                        ? null
                        : 'Enter a valid Indian mobile number';
                  },
                ),
                const SizedBox(height: 17),
              ],
              _fieldLabel('Password'),
              TextFormField(
                enabled: !_isLoading,
                controller: _passwordController,
                obscureText: _obscurePassword,
                autofillHints: const [AutofillHints.password],
                textInputAction: _isRegistering && !_isBusinessRegistration
                    ? TextInputAction.next
                    : TextInputAction.done,
                onFieldSubmitted: _isRegistering && !_isBusinessRegistration
                    ? null
                    : (_) => _submit(),
                decoration: InputDecoration(
                  hintText: 'At least 8 characters',
                  prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                  suffixIcon: IconButton(
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 20,
                    ),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Enter your password';
                  }
                  if (_isRegistering && value.length < 8) {
                    return 'Use at least 8 characters';
                  }
                  return null;
                },
              ),
              if (_isRegistering && !_isBusinessRegistration) ...[
                const SizedBox(height: 17),
                _fieldLabel('Confirm password'),
                TextFormField(
                  enabled: !_isLoading,
                  controller: _confirmPasswordController,
                  obscureText: _obscurePassword,
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    hintText: 'Re-enter your password',
                    prefixIcon: Icon(Icons.lock_outline_rounded, size: 20),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Confirm your password';
                    }
                    if (value != _passwordController.text) {
                      return 'Passwords do not match';
                    }
                    return null;
                  },
                ),
              ],
            ],
          ),
        ),
      ),
      if (!_isRegistering)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _isLoading ? null : _requestPasswordReset,
            child: const Text('Forgot password?'),
          ),
        )
      else
        const Padding(
          padding: EdgeInsets.only(top: 14),
          child: Text(
            'By continuing, you agree to our Terms of Service and Privacy Policy.',
            style: TextStyle(
              color: SubberryColors.muted,
              fontSize: 11,
              height: 1.5,
            ),
          ),
        ),
      if (_errorMessage != null) ...[
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: SubberryColors.surface,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: SubberryColors.ink,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _errorMessage!,
                  style: const TextStyle(
                    color: SubberryColors.ink,
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      SizedBox(
        width: double.infinity,
        height: widget.business ? 40 : 54,
        child: FilledButton(
          onPressed: _isLoading ? null : _submit,
          style: FilledButton.styleFrom(
            backgroundColor: SubberryColors.accent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(widget.business ? 11 : 17),
            ),
          ),
          child: _isLoading && _loadingProvider == 'email'
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: SubberryColors.ink,
                  ),
                )
              : Text(
                  _isBusinessRegistration
                      ? 'Register'
                      : _isRegistering
                      ? 'Create account'
                      : 'Sign in',
                ),
        ),
      ),
      if (!widget.business) ...[
        const SizedBox(height: 19),
        Row(
          children: [
            const Expanded(
              child: Divider(height: 1, color: SubberryColors.line),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'OR CONTINUE WITH',
                style: TextStyle(
                  color: SubberryColors.muted.withValues(alpha: .9),
                  fontSize: 8,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.15,
                ),
              ),
            ),
            const Expanded(
              child: Divider(height: 1, color: SubberryColors.line),
            ),
          ],
        ),
        const SizedBox(height: 13),
        _SocialAuthButton(
          label: 'Continue with Google',
          height: widget.business ? 38 : 49,
          onPressed: _isLoading ? null : _signInWithGoogle,
          isLoading: _loadingProvider == 'google',
          logo: Image.asset('assets/brand/google_g.png', width: 19, height: 19),
        ),
        const SizedBox(height: 9),
        _SocialAuthButton(
          label: 'Continue with Apple',
          height: widget.business ? 38 : 49,
          onPressed: _isLoading ? null : _signInWithApple,
          isLoading: _loadingProvider == 'apple',
          logo: const Icon(
            Icons.apple,
            color: SubberryColors.ink,
            size: 19,
          ),
        ),
      ],
    ],
  );

  Widget _fieldLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
    ),
  );

  bool _isValidEmail(String value) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim());

  String _providerLabel(String provider) => switch (provider) {
    'google' => 'Google sign-in',
    'apple' => 'Apple sign-in',
    'email' => 'Email authentication',
    'reset' => 'Password reset',
    _ => 'Authentication',
  };
}

class _SocialAuthButton extends StatelessWidget {
  const _SocialAuthButton({
    required this.label,
    required this.onPressed,
    required this.isLoading,
    required this.logo,
    required this.height,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final Widget logo;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: SubberryColors.paper,
          foregroundColor: SubberryColors.ink,
          side: const BorderSide(color: SubberryColors.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: isLoading
                  ? const CircularProgressIndicator(
                      strokeWidth: 2,
                      color: SubberryColors.action,
                    )
                  : Center(child: logo),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
            ),
          ],
        ),
      ),
    );
  }
}
