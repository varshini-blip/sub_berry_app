import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../services/auth_service.dart';
import '../services/firestore_repository.dart';
import '../widgets/brand_components.dart';

enum ProfileDestination {
  subscriptions,
  activeSubscriptions,
  transactions,
  membership,
  discounts,
  notifications,
  neighbourhood,
  settings,
  help,
  privacy,
  terms,
}

class MembershipsScreen extends StatelessWidget {
  const MembershipsScreen({super.key, required this.onBusinessTap});

  final ValueChanged<Business> onBusinessTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
        children: [
          Text(
            'YOUR GOOD THINGS',
            style: TextStyle(
              color: SubberryColors.berry,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Memberships',
            style: Theme.of(context).textTheme.headlineLarge
                ?.copyWith(fontSize: 30),
          ),
          const SizedBox(height: 7),
          const Text(
            'All your lovely local perks, in one place.',
            style: TextStyle(color: SubberryColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 22),
          const MembershipCard(),
          const SizedBox(height: 22),
          const SectionHeading(
            title: 'Your inner circle',
            subtitle: '4 places, plenty of reasons to visit',
          ),
          ...featuredBusinesses.map(
            (business) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: BusinessListTile(
                business: business,
                onTap: () => onBusinessTap(business),
              ),
            ),
          ),
          ...trendingBusinesses
              .take(1)
              .map(
                (business) => BusinessListTile(
                  business: business,
                  onTap: () => onBusinessTap(business),
                ),
              ),
          const SizedBox(height: 19),
          _TierNotice(),
        ],
      ),
    );
  }
}

class _TierNotice extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF0E8F2),
        borderRadius: BorderRadius.circular(19),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.auto_awesome_rounded,
            color: SubberryColors.berry,
            size: 19,
          ),
          SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'The next tier is closer than you think',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                ),
                SizedBox(height: 4),
                Text(
                  'Keep showing up at the places you love. Violet is only 760 points away.',
                  style: TextStyle(
                    color: SubberryColors.muted,
                    fontSize: 11,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    super.key,
    required this.userName,
    required this.email,
    required this.authenticationMethod,
    required this.isGuest,
    required this.onEditProfile,
    required this.onNavigate,
    required this.onSignOut,
    this.onSwitchToBusiness,
  });

  final String? userName;
  final String? email;
  final AuthenticationMethod? authenticationMethod;
  final bool isGuest;
  final VoidCallback onEditProfile;
  final ValueChanged<ProfileDestination> onNavigate;
  final Future<void> Function() onSignOut;
  final VoidCallback? onSwitchToBusiness;

  String get _accountType {
    if (isGuest) return 'Guest session';
    return switch (authenticationMethod) {
      AuthenticationMethod.email => 'Email account',
      AuthenticationMethod.google => 'Google account',
      AuthenticationMethod.apple => 'Apple account',
      AuthenticationMethod.other => 'Connected account',
      null => 'Account',
    };
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isGuest ? 'Leave guest session?' : 'Sign out?'),
        content: Text(
          isGuest
              ? 'Your guest profile details on this device will be cleared.'
              : 'You can sign back in to access your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(isGuest ? 'Leave' : 'Sign out'),
          ),
        ],
      ),
    );
    if (confirmed == true) await onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    final trimmedName = userName?.trim();
    final profileName = trimmedName?.isNotEmpty == true ? trimmedName : null;
    return SafeArea(
      bottom: false,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
        children: [
          Text(
            'YOUR SUBBERRY',
            style: TextStyle(
              color: SubberryColors.berry,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Your profile',
            style: Theme.of(context).textTheme.headlineLarge
                ?.copyWith(fontSize: 30),
          ),
          const SizedBox(height: 21),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: SubberryColors.paper,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: SubberryColors.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: SubberryColors.lavender,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  alignment: Alignment.center,
                  child: profileName != null
                      ? Text(
                          profileName[0].toUpperCase(),
                          style: const TextStyle(
                            fontSize: 23,
                            color: SubberryColors.berry,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      : const Icon(
                          Icons.person_outline_rounded,
                          color: SubberryColors.berry,
                          size: 25,
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profileName ??
                            (isGuest ? 'Guest account' : 'Subberry member'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        email ?? _accountType,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SubberryColors.muted,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _accountType,
                        style: const TextStyle(
                          color: SubberryColors.berry,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit profile',
                  onPressed: onEditProfile,
                  icon: const Icon(
                    Icons.edit_outlined,
                    size: 19,
                    color: SubberryColors.berry,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 23),
          if (onSwitchToBusiness != null) ...[
            _ProfileAction(
              icon: Icons.storefront_outlined,
              title: 'Business Mode',
              subtitle: 'Open your authorised business workspace',
              onTap: onSwitchToBusiness!,
            ),
            const SizedBox(height: 12),
          ],
          const SectionHeading(title: 'Your account'),
          _ProfileAction(
            icon: Icons.card_membership_outlined,
            title: 'My subscriptions',
            subtitle: 'Manage your Subberry memberships',
            onTap: () => onNavigate(ProfileDestination.subscriptions),
          ),
          _ProfileAction(
            icon: Icons.autorenew_rounded,
            title: 'Active subscriptions',
            subtitle: 'View current plans and upcoming renewals',
            onTap: () => onNavigate(ProfileDestination.activeSubscriptions),
          ),
          _ProfileAction(
            icon: Icons.receipt_long_rounded,
            title: 'Transaction history',
            subtitle: 'Review your account activity',
            onTap: () => onNavigate(ProfileDestination.transactions),
          ),
          _ProfileAction(
            icon: Icons.workspace_premium_outlined,
            title: 'My membership',
            subtitle: 'Tier, points and member benefits',
            onTap: () => onNavigate(ProfileDestination.membership),
          ),
          _ProfileAction(
            icon: Icons.local_offer_outlined,
            title: 'My discounts',
            subtitle: 'Offers available for your membership tier',
            onTap: () => onNavigate(ProfileDestination.discounts),
          ),
          _ProfileAction(
            icon: Icons.notifications_none_rounded,
            title: 'Notifications',
            subtitle: 'View updates and offers',
            onTap: () => onNavigate(ProfileDestination.notifications),
          ),
          _ProfileAction(
            icon: Icons.location_on_outlined,
            title: 'Your neighbourhood',
            subtitle: subberryDefaultLocation,
            onTap: () => onNavigate(ProfileDestination.neighbourhood),
          ),
          _ProfileAction(
            icon: Icons.settings_outlined,
            title: 'Settings',
            subtitle: 'Account and app preferences',
            onTap: () => onNavigate(ProfileDestination.settings),
          ),
          _ProfileAction(
            icon: Icons.help_outline_rounded,
            title: 'Help & support',
            subtitle: 'Get help with your account',
            onTap: () => onNavigate(ProfileDestination.help),
          ),
          _ProfileAction(
            icon: Icons.privacy_tip_outlined,
            title: 'Privacy policy',
            subtitle: 'How account information is handled',
            onTap: () => onNavigate(ProfileDestination.privacy),
          ),
          _ProfileAction(
            icon: Icons.description_outlined,
            title: 'Terms and conditions',
            subtitle: 'Review the terms for using Subberry',
            onTap: () => onNavigate(ProfileDestination.terms),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => _confirmSignOut(context),
            icon: const Icon(Icons.logout_rounded, size: 19),
            label: Text(isGuest ? 'Leave guest session' : 'Sign out'),
            style: TextButton.styleFrom(
              foregroundColor: SubberryColors.berry,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
          ),
          const SizedBox(height: 20),
          const Center(child: BrandLockup(compact: true)),
        ],
      ),
    );
  }
}

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({
    super.key,
    required this.authService,
    required this.isGuest,
    required this.initialName,
    required this.initialEmail,
    this.initialMobile,
    required this.onGuestProfileSaved,
  });

  final AuthGateway authService;
  final bool isGuest;
  final String? initialName;
  final String? initialEmail;
  final String? initialMobile;
  final void Function(String name, String? email) onGuestProfileSaved;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _mobileController;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName ?? '');
    _emailController = TextEditingController(text: widget.initialEmail ?? '');
    _mobileController = TextEditingController(text: widget.initialMobile ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _mobileController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      if (widget.isGuest) {
        widget.onGuestProfileSaved(
          _nameController.text.trim(),
          _emailController.text.trim().isEmpty
              ? null
              : _emailController.text.trim(),
        );
        if (mounted) {
          final messenger = ScaffoldMessenger.of(context);
          Navigator.pop(context);
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Guest profile updated for this session only.'),
            ),
          );
        }
      } else {
        final emailVerificationSent = await widget.authService.updateProfile(
          name: _nameController.text,
          email: _emailController.text,
        );
        final customerId = widget.authService.userId;
        if (customerId == null) {
          throw const AuthServiceException(
            'Sign in to a registered account before saving your mobile number.',
          );
        }
        await FirestoreRepository.instance.saveCustomerProfile(
          customerId: customerId,
          displayName: null,
          email: null,
          mobile: _mobileController.text.trim(),
        );
        if (mounted) {
          final messenger = ScaffoldMessenger.of(context);
          Navigator.pop(context);
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                emailVerificationSent
                    ? 'Name updated. Check your email to confirm the new address.'
                    : 'Profile updated.',
              ),
            ),
          );
        }
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        setState(
          () => _errorMessage = FirebaseAuthService.messageForFirebaseException(
            error,
          ),
        );
      }
    } on AuthServiceException catch (error) {
      if (mounted) setState(() => _errorMessage = error.message);
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry profile update',
        ),
      );
      if (mounted) {
        setState(
          () => _errorMessage =
              'We couldn’t update your profile. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  bool _isValidEmail(String value) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim());

  String? _validateMobile(String? value) {
    final mobile = value?.trim() ?? '';
    if (mobile.isEmpty) return 'Please enter your mobile number';
    if (!RegExp(r'^\+?[0-9\s().-]+$').hasMatch(mobile)) {
      return 'Enter a valid mobile number';
    }
    final digitCount = mobile.replaceAll(RegExp(r'\D'), '').length;
    if (digitCount < 7 || digitCount > 15) {
      return 'Enter a valid mobile number';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
        children: [
          if (widget.isGuest) ...[
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: SubberryColors.lavender,
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Text(
                'Guest profile changes are kept only for this session.',
                style: TextStyle(
                  color: SubberryColors.ink,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 18),
          ],
          Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Name',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 7),
                TextFormField(
                  controller: _nameController,
                  enabled: !_isSaving,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(hintText: 'Your name'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Please enter your name'
                      : null,
                ),
                const SizedBox(height: 17),
                const Text(
                  'Email address',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 7),
                TextFormField(
                  controller: _emailController,
                  enabled: !_isSaving,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    hintText: 'you@example.com',
                  ),
                  validator: (value) {
                    if (widget.isGuest && (value == null || value.isEmpty)) {
                      return null;
                    }
                    return _isValidEmail(value ?? '')
                        ? null
                        : 'Enter a valid email address';
                  },
                ),
                if (!widget.isGuest) ...[
                  const SizedBox(height: 17),
                  const Text(
                    'Mobile number',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 7),
                  TextFormField(
                    controller: _mobileController,
                    enabled: !_isSaving,
                    keyboardType: TextInputType.phone,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    decoration: const InputDecoration(
                      hintText: '+91 98765 43210',
                    ),
                    validator: _validateMobile,
                  ),
                ],
              ],
            ),
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              style: const TextStyle(color: Color(0xFF813A45), fontSize: 12),
            ),
          ],
          const SizedBox(height: 22),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _isSaving ? null : _save,
              child: _isSaving
                  ? const SizedBox(
                      width: 19,
                      height: 19,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save profile'),
            ),
          ),
        ],
      ),
    );
  }
}

class CustomerMobileNumberScreen extends StatefulWidget {
  const CustomerMobileNumberScreen({
    super.key,
    required this.authService,
    required this.onContinue,
    this.initialPhoneNumber,
  });

  final AuthGateway authService;
  final VoidCallback onContinue;
  final String? initialPhoneNumber;

  @override
  State<CustomerMobileNumberScreen> createState() =>
      _CustomerMobileNumberScreenState();
}

class _CustomerMobileNumberScreenState
    extends State<CustomerMobileNumberScreen> {
  static const _countryCodes = <String, String>{
    '+91': 'India',
    '+1': 'United States / Canada',
    '+44': 'United Kingdom',
    '+61': 'Australia',
    '+971': 'United Arab Emirates',
    '+65': 'Singapore',
    '+64': 'New Zealand',
    '+81': 'Japan',
    '+49': 'Germany',
    '+33': 'France',
    '+39': 'Italy',
    '+34': 'Spain',
    '+31': 'Netherlands',
    '+46': 'Sweden',
    '+27': 'South Africa',
    '+234': 'Nigeria',
    '+254': 'Kenya',
    '+55': 'Brazil',
    '+82': 'South Korea',
    '+62': 'Indonesia',
    '+63': 'Philippines',
    '+66': 'Thailand',
    '+86': 'China',
    '+92': 'Pakistan',
    '+880': 'Bangladesh',
  };

  final _formKey = GlobalKey<FormState>();
  final _mobileController = TextEditingController();
  String _countryCode = '+91';
  bool _isLoadingProfile = true;
  bool _isSaving = false;
  String? _profileError;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.authService is FirebaseAuthService && Firebase.apps.isNotEmpty) {
      _loadCustomerProfile();
    } else {
      _mobileController.text = widget.initialPhoneNumber ?? '';
      _isLoadingProfile = false;
    }
  }

  @override
  void dispose() {
    _mobileController.dispose();
    super.dispose();
  }

  Future<void> _loadCustomerProfile() async {
    final customerId = widget.authService.userId;
    if (customerId == null) {
      setState(() {
        _isLoadingProfile = false;
        _profileError = 'Your signed-in account could not be found.';
      });
      return;
    }

    setState(() {
      _isLoadingProfile = true;
      _profileError = null;
    });
    try {
      final profile = await FirestoreRepository.instance
          .watchCustomerProfile(customerId)
          .first;
      if (!mounted) return;
      _applySavedContact(profile?.data);
      setState(() => _isLoadingProfile = false);
    } on FirebaseException catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry mobile profile load',
        ),
      );
      if (mounted) {
        setState(() {
          _isLoadingProfile = false;
          _profileError = 'Your saved contact number could not be loaded. You can retry or enter a number below.';
        });
        if (_mobileController.text.isEmpty) {
          _mobileController.text = widget.initialPhoneNumber ?? '';
        }
      }
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry mobile profile load',
        ),
      );
      if (mounted) {
        setState(() {
          _isLoadingProfile = false;
          _profileError = 'Your saved contact number could not be loaded. You can retry or enter a number below.';
        });
        if (_mobileController.text.isEmpty) {
          _mobileController.text = widget.initialPhoneNumber ?? '';
        }
      }
    }
  }

  void _applySavedContact(Map<String, dynamic>? profile) {
    final savedMobile = profile?['mobile'];
    final savedCountryCode = profile?['countryCode'];
    var mobile = savedMobile is String && savedMobile.trim().isNotEmpty
        ? savedMobile.trim()
        : widget.initialPhoneNumber?.trim() ?? '';

    var countryCode =
        savedCountryCode is String &&
            _countryCodes.containsKey(savedCountryCode)
        ? savedCountryCode
        : '+91';
    final embeddedCountryCode = _countryCodes.keys
        .toList()
        .where((code) => mobile.replaceAll(RegExp(r'\s+'), '').startsWith(code))
        .fold<String?>(
          null,
          (longest, candidate) =>
              longest == null || candidate.length > longest.length
              ? candidate
              : longest,
        );
    if (embeddedCountryCode != null && !mobile.startsWith(countryCode)) {
      countryCode = embeddedCountryCode;
    }
    if (mobile.startsWith(countryCode)) {
      mobile = mobile.substring(countryCode.length).trim();
    }

    _countryCode = countryCode;
    _mobileController.text = mobile;
  }

  String? _validateMobile(String? value) {
    final mobile = value?.trim() ?? '';
    if (mobile.isEmpty) return 'Enter your mobile number';
    if (!RegExp(r'^[0-9\s().-]+$').hasMatch(mobile)) {
      return 'Enter a valid number without the country code';
    }
    final digitCount = mobile.replaceAll(RegExp(r'\D'), '').length;
    if (digitCount < 7 || digitCount > 15) {
      return 'Enter a valid mobile number';
    }
    return null;
  }

  Future<void> _save() async {
    if (_isLoadingProfile ||
        _isSaving ||
        !(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final customerId = widget.authService.userId;
    if (customerId == null) {
      setState(
        () => _errorMessage =
            'Your account is no longer signed in. Please sign in again.',
      );
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      final digits = _mobileController.text.replaceAll(RegExp(r'\D'), '');
      await FirestoreRepository.instance.saveCustomerProfile(
        customerId: customerId,
        displayName: null,
        email: null,
        mobile: '$_countryCode $digits',
      );
      if (mounted) widget.onContinue();
    } on FirebaseException catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry mobile profile save',
        ),
      );
      if (mounted) {
        setState(
          () => _errorMessage = switch (error.code) {
            'permission-denied' => 'Firestore rules rejected this profile update. Deploy customer rules that allow customers to write their own mobile field.',
            'unauthenticated' =>
              'Your sign-in expired. Please sign in again and retry.',
            _ =>
              'We couldn’t save your contact number (${error.code}). Check your connection and try again.',
          },
        );
      }
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry mobile profile save',
        ),
      );
      if (mounted) {
        setState(
          () => _errorMessage =
              'We couldn’t save your contact number. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Enter Your Mobile Number'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
          children: [
            Text(
              'Add a contact number to your Subberry profile.',
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: SubberryColors.muted, height: 1.45),
            ),
            const SizedBox(height: 8),
            const Text(
              'This is an unverified contact number. No OTP will be sent.',
              style: TextStyle(
                color: SubberryColors.muted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            if (_isLoadingProfile) ...[
              const SizedBox(height: 18),
              const LinearProgressIndicator(),
            ],
            if (_profileError != null) ...[
              const SizedBox(height: 16),
              Text(
                _profileError!,
                style: const TextStyle(
                  color: Color(0xFF813A45),
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _isLoadingProfile ? null : _loadCustomerProfile,
                  child: const Text('Retry loading saved number'),
                ),
              ),
            ],
            const SizedBox(height: 24),
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Country code',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 7),
                  DropdownButtonFormField<String>(
                    initialValue: _countryCode,
                    decoration: const InputDecoration(
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                    ),
                    selectedItemBuilder: (context) => _countryCodes.keys
                        .map(
                          (code) => Align(
                            alignment: Alignment.centerLeft,
                            child: Text(code),
                          ),
                        )
                        .toList(),
                    items: _countryCodes.entries
                        .map(
                          (entry) => DropdownMenuItem<String>(
                            value: entry.key,
                            child: Text('${entry.value} (${entry.key})'),
                          ),
                        )
                        .toList(),
                    onChanged: _isSaving
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _countryCode = value);
                            }
                          },
                  ),
                  const SizedBox(height: 17),
                  const Text(
                    'Mobile number',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 7),
                  TextFormField(
                    controller: _mobileController,
                    enabled: !_isLoadingProfile && !_isSaving,
                    keyboardType: TextInputType.phone,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    decoration: const InputDecoration(hintText: '98765 43210'),
                    validator: _validateMobile,
                  ),
                ],
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 16),
              Text(
                _errorMessage!,
                style: const TextStyle(color: Color(0xFF813A45), fontSize: 12),
              ),
            ],
            const SizedBox(height: 22),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _isLoadingProfile || _isSaving ? null : _save,
                child: _isSaving
                    ? const SizedBox(
                        width: 19,
                        height: 19,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Continue'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileAction extends StatelessWidget {
  const _ProfileAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 9),
        decoration: BoxDecoration(
          border: Border.all(color: SubberryColors.line),
          borderRadius: BorderRadius.circular(16),
        ),
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 3,
          ),
          leading: Icon(icon, size: 20, color: SubberryColors.berry),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          subtitle: Text(
            subtitle,
            style: const TextStyle(color: SubberryColors.muted, fontSize: 10),
          ),
          trailing: const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: SubberryColors.muted,
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}
