import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';

import 'data/mock_data.dart';
import 'design/subberry_theme.dart';
import 'models/business_application.dart';
import 'screens/account_screens.dart';
import 'screens/business_details_screen.dart';
import 'screens/business_dashboard_screen.dart';
import 'screens/business_login_screen.dart';
import 'screens/business_onboarding_screen.dart';
import 'screens/business_verification_admin_screen.dart';
import 'screens/customer_account_screens.dart';
import 'screens/customer_utility_screens.dart';
import 'screens/membership_checkout_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_selection_screen.dart';
import 'screens/search_screen.dart';
import 'screens/welcome_screens.dart';
import 'models/business_access.dart';
import 'models/business_kyc.dart';
import 'models/business_logo.dart';
import 'services/auth_service.dart';
import 'services/customer_cart_service.dart';
import 'services/customer_notification_service.dart';
import 'services/firestore_repository.dart';
import 'widgets/brand_components.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  runApp(const SubberryApp());
}

class SubberryApp extends StatelessWidget {
  const SubberryApp({super.key, this.authService, this.customerRepository});

  final AuthGateway? authService;
  final CustomerDataRepository? customerRepository;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Subberry',
      debugShowCheckedModeBanner: false,
      theme: buildSubberryTheme(),
      home: AppFlow(
        authService: authService ?? FirebaseAuthService.instance,
        customerRepository: customerRepository,
      ),
    );
  }
}

enum _AppStage {
  splash,
  loginSelection,
  customerLogin,
  customerMobileNumber,
  businessLogin,
  businessOnboarding,
  businessVerificationAdmin,
  resolvingAccess,
  customer,
  business,
}

enum _LoginIntent { customer, business }

class AppFlow extends StatefulWidget {
  const AppFlow({
    super.key,
    required this.authService,
    this.customerRepository,
  });

  final AuthGateway authService;
  final CustomerDataRepository? customerRepository;

  @override
  State<AppFlow> createState() => _AppFlowState();
}

class _AppFlowState extends State<AppFlow> {
  _AppStage _stage = _AppStage.splash;
  final _customerTabHistory = <int>[0];
  int get _selectedTab => _customerTabHistory.last;
  String? _searchCategory;
  int _searchRequest = 0;
  String? _authSetupError;
  bool _isGuestSession = false;
  bool _googleMobileSetupPending = false;
  bool _customerRegistrationInProgress = false;
  bool _suppressRegistrationAuthEvents = false;
  bool _leavingSetup = false;
  ({String name, String mobile})? _businessRegistrationDetails;
  bool _startedBusinessRegistration = false;
  bool _showActiveSubscriptionsOnly = false;
  bool _isBusinessAccount = false;
  BusinessAccess _businessAccess = const BusinessAccess.none();
  BusinessWorkspaceResolution? _businessWorkspaceResolution;
  _LoginIntent? _loginIntent;
  int _accessResolutionGeneration = 0;
  bool _returnToBusinessLoginAfterSignOut = false;
  String? _guestName;
  String? _guestEmail;
  final Set<String> _customerProfileSyncs = {};

  StreamSubscription<bool>? _authSubscription;

  CustomerDataRepository get _customerRepository =>
      widget.customerRepository ?? FirestoreRepository.instance;

  @override
  void initState() {
    super.initState();
    _restoreAuthSession();
  }

  Future<void> _restoreAuthSession() async {
    try {
      await widget.authService.initialize();

      if (!mounted) return;

      _authSubscription = widget.authService.authStateChanges.listen(
        _onAuthStateChanged,
        onError: (Object error, StackTrace stackTrace) {
          if (error is FirebaseAuthException) {
            _setAuthError(
              FirebaseAuthService.messageForFirebaseException(error),
            );
          } else if (error is AuthServiceException) {
            _setAuthError(error.message);
          } else {
            FlutterError.reportError(
              FlutterErrorDetails(exception: error, stack: stackTrace),
            );
          }
        },
      );
    } on AuthServiceException catch (error) {
      if (mounted) {
        setState(() => _authSetupError = error.message);
      }
    }
  }

  void _onAuthStateChanged(bool isAuthenticated) {
    if (!mounted) return;
    if (_customerRegistrationInProgress || _suppressRegistrationAuthEvents) {
      if (!isAuthenticated) _suppressRegistrationAuthEvents = false;
      return;
    }

    if (isAuthenticated) {
      if (_googleMobileSetupPending ||
          (_startedBusinessRegistration && _stage == _AppStage.businessLogin)) {
        return;
      }
      setState(() {
        _isGuestSession = false;
        _guestName = null;
        _guestEmail = null;
        _stage = _AppStage.resolvingAccess;
        _recordCustomerTab(0);
      });
      unawaited(_resolveAuthenticatedExperience());
    } else {
      unawaited(CustomerCartService.instance.activateCustomer(null));
      if (!_isGuestSession &&
          (_stage == _AppStage.customer ||
              _stage == _AppStage.business ||
              _stage == _AppStage.businessOnboarding ||
              _stage == _AppStage.businessVerificationAdmin ||
              _stage == _AppStage.resolvingAccess)) {
        _clearSignedOutSession(
          returnToBusinessLogin: _returnToBusinessLoginAfterSignOut,
        );
      }
    }
  }

  void _startLogin(_LoginIntent intent) {
    setState(() {
      _customerRegistrationInProgress = false;
      _suppressRegistrationAuthEvents = false;
      _businessRegistrationDetails = null;
      _startedBusinessRegistration = false;
      _loginIntent = intent;
      _isBusinessAccount = false;
      _businessAccess = const BusinessAccess.none();
      _businessWorkspaceResolution = null;
      _stage = intent == _LoginIntent.business
          ? _AppStage.businessLogin
          : _AppStage.customerLogin;
    });
  }

  void _onAuthenticated() {
    _customerRegistrationInProgress = false;
    _suppressRegistrationAuthEvents = false;
    setState(() {
      _isGuestSession = false;
      _guestName = null;
      _guestEmail = null;
      _stage = _AppStage.resolvingAccess;
    });
    unawaited(_resolveAuthenticatedExperience());
  }

  void _onCustomerRegistrationStateChanged(bool inProgress) {
    _customerRegistrationInProgress = inProgress;
    _suppressRegistrationAuthEvents = !inProgress;
  }

  void _onGoogleSignInStarted() {
    _googleMobileSetupPending = true;
  }

  void _onGoogleSignInFinished(bool authenticated) {
    if (!authenticated) _googleMobileSetupPending = false;
  }

  void _onGoogleAuthenticated() {
    if (kDebugMode) {
      debugPrint(
        'GOOGLE_LOGIN_STEP_9_START: Navigating to customer mobile-number setup.',
      );
    }
    setState(() {
      _isGuestSession = false;
      _guestName = null;
      _guestEmail = null;
      _authSetupError = null;
      _stage = _AppStage.customerMobileNumber;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _stage != _AppStage.customerMobileNumber) return;
      if (kDebugMode) {
        debugPrint(
          'GOOGLE_LOGIN_STEP_9_COMPLETE: Customer mobile-number setup page '
          'rendered.',
        );
      }
    });
  }

  void _onGoogleMobileNumberSaved() {
    _googleMobileSetupPending = false;
    _onAuthenticated();
  }

  Future<BusinessWorkspaceResolution> _submitBusinessRegistration(
    Map<String, String> values,
    Map<BusinessKycKind, BusinessKycDocument> documents,
    Map<String, String> kycDetails,
    BusinessLogo? logo,
  ) async {
    final gateway = switch (widget.authService) {
      BusinessWorkspaceGateway value => value,
      _ => throw const AuthServiceException(
        'Business registration is not connected to the secure backend.',
      ),
    };
    final resolution = await gateway.submitBusinessRegistration(
      businessName: values['businessName'] ?? '',
      category: values['category'] ?? '',
      businessRegistrationId: values['businessRegistrationId'] ?? '',
      pan: values['pan'] ?? '',
      businessEmail: values['businessEmail'] ?? '',
      businessPhone: values['businessPhone'] ?? '',
      ownerName: values['ownerName'] ?? '',
      registeredAddress: values['registeredAddress'] ?? '',
      operatingAddress: values['operatingAddress'] ?? '',
      gstin: values['gstin'],
      documents: documents,
      kycDetails: kycDetails,
      logo: logo,
    );
    if (mounted) {
      setState(() => _businessWorkspaceResolution = resolution);
    }
    return resolution;
  }

  Future<BusinessWorkspaceResolution> _refreshBusinessWorkspace() async {
    final generation = _accessResolutionGeneration;
    final gateway = switch (widget.authService) {
      BusinessWorkspaceGateway value => value,
      _ => throw const AuthServiceException(
        'Business access is not connected to the secure backend.',
      ),
    };
    final resolution = await gateway.resolveBusinessWorkspace();
    if (mounted && generation == _accessResolutionGeneration) {
      setState(() => _businessWorkspaceResolution = resolution);
    }
    return resolution;
  }

  bool _openingRegistrationEditor = false;

  Future<void> _editBusinessRegistration(
    BuildContext context,
    Map<String, dynamic> profile,
  ) async {
    final auth = widget.authService;
    final gateway = switch (auth) {
      BusinessWorkspaceGateway value => value,
      _ => null,
    };
    final businessId = _businessAccess.businessId;
    if (_openingRegistrationEditor ||
        gateway == null ||
        _businessAccess.role != BusinessRole.owner ||
        _stage != _AppStage.business ||
        businessId == null) {
      return;
    }
    _openingRegistrationEditor = true;
    try {
      final cached = _businessWorkspaceResolution;
      bool isApproved(BusinessWorkspaceResolution? resolution) =>
          resolution?.businessId == businessId &&
          resolution?.status == BusinessWorkspaceStatus.approved;
      bool hasSavedKycDetails(BusinessWorkspaceResolution? resolution) =>
          resolution?.kycDetails.isNotEmpty ?? false;

      Future<BusinessWorkspaceResolution>? pendingWorkspace;

      Widget editor(BusinessWorkspaceResolution resolution) {
        return BusinessOnboardingScreen(
          resolution: BusinessWorkspaceResolution(
            status: resolution.status,
            businessId: resolution.businessId,
            registrationPan: resolution.registrationPan,
            kycDetails: resolution.kycDetails,
            kycDocuments: resolution.kycDocuments,
            business: {
              ...resolution.business,
              for (final key in [
                'name',
                'category',
                'contactEmail',
                'phone',
                'address',
                'imageUrl',
              ])
                if (profile[key] case final String value) key: value,
            },
          ),
          editingProfile: true,
          username: auth.displayName,
          onRefresh: _refreshBusinessWorkspace,
          onApproved: _openApprovedBusinessWorkspace,
          onSignOut: () => unawaited(_signOut()),
          onViewDocument: auth is FirebaseAuthService
              ? (kind) => auth.viewBusinessKycDocument(
                  businessId: businessId,
                  kind: kind,
                )
              : null,
          onSubmit: (values, documents, details, logo) =>
              gateway.submitBusinessRegistration(
                businessName: values['businessName']!,
                category: values['category']!,
                businessRegistrationId: businessId,
                pan: values['pan']!,
                businessEmail: values['businessEmail']!,
                businessPhone: values['businessPhone']!,
                ownerName: values['ownerName']!,
                registeredAddress: values['registeredAddress']!,
                operatingAddress: values['operatingAddress']!,
                gstin: values['gstin'],
                documents: documents,
                kycDetails: details,
                logo: logo,
                profileUpdate: true,
              ),
        );
      }

      final result = await Navigator.of(context)
          .push<BusinessWorkspaceResolution>(
            MaterialPageRoute(
              // Refresh an older in-memory workspace result that predates the
              // owner-only KYC response. This prevents the editor from opening
              // with blank address and bank fields after an app/backend update.
              builder: (_) => isApproved(cached) && hasSavedKycDetails(cached)
                  ? editor(cached!)
                  : FutureBuilder<BusinessWorkspaceResolution>(
                      future: pendingWorkspace ??= _refreshBusinessWorkspace(),
                      builder: (context, snapshot) {
                        final resolution = snapshot.data;
                        if (isApproved(resolution)) return editor(resolution!);
                        return Scaffold(
                          appBar: AppBar(title: const Text('Edit Details')),
                          body: Center(
                            child:
                                snapshot.connectionState == ConnectionState.done
                                ? const Text(
                                    'Your approved business is unavailable.',
                                  )
                                : const CircularProgressIndicator(),
                          ),
                        );
                      },
                    ),
            ),
          );
      if (!mounted ||
          result == null ||
          _stage != _AppStage.business ||
          _businessAccess.businessId != businessId) {
        return;
      }
      setState(() {
        _businessWorkspaceResolution = result;
        _stage = _AppStage.businessOnboarding;
      });
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is AuthServiceException
                  ? error.message
                  : 'Could not open Edit Details. Please try again.',
            ),
          ),
        );
      }
    } finally {
      _openingRegistrationEditor = false;
    }
  }

  Future<void> _openApprovedBusinessWorkspace() async {
    final generation = _accessResolutionGeneration;
    final access = await widget.authService.loadBusinessAccess();
    if (!mounted || generation != _accessResolutionGeneration) return;
    if (!access.canAccessBusiness ||
        access.businessId != _businessWorkspaceResolution?.businessId) {
      throw const AuthServiceException(
        'The approved workspace claim is unavailable. Sign in again or contact support.',
      );
    }
    setState(() {
      _businessAccess = access;
      _isBusinessAccount = true;
      _stage = _AppStage.business;
      _authSetupError = null;
      _recordCustomerTab(0);
    });
  }

  Future<List<BusinessApplication>> _loadPendingBusinessApplications() {
    final gateway = switch (widget.authService) {
      BusinessReviewGateway value => value,
      _ => throw const AuthServiceException(
        'Business application review is not connected to the secure backend.',
      ),
    };
    return gateway.loadPendingBusinessApplications();
  }

  Future<void> _reviewBusinessApplication(
    BusinessApplication application,
    String decision,
    String? reason,
  ) async {
    final gateway = switch (widget.authService) {
      BusinessReviewGateway value => value,
      _ => throw const AuthServiceException(
        'Business application review is not connected to the secure backend.',
      ),
    };
    await gateway.reviewBusinessApplication(
      businessId: application.businessId,
      decision: decision,
      reason: reason,
      registrationRevision: application.registrationRevision,
    );
  }

  Future<void> _resolveAuthenticatedExperience() async {
    final generation = ++_accessResolutionGeneration;
    final loginIntent = _loginIntent;
    final customerId = widget.authService.userId;
    try {
      await CustomerCartService.instance.activateCustomer(customerId);
      if (!mounted ||
          generation != _accessResolutionGeneration ||
          widget.authService.userId != customerId) {
        return;
      }
      final reviewGateway = switch (widget.authService) {
        BusinessReviewGateway value => value,
        _ => null,
      };
      if (loginIntent != _LoginIntent.customer && reviewGateway != null) {
        final canReview = await reviewGateway.canReviewBusinessApplications();
        if (!mounted || generation != _accessResolutionGeneration) return;
        if (canReview) {
          setState(() {
            _authSetupError = null;
            _stage = _AppStage.businessVerificationAdmin;
          });
          return;
        }
      }

      final businessGateway = switch (widget.authService) {
        BusinessWorkspaceGateway value => value,
        _ => null,
      };
      if (loginIntent == _LoginIntent.business && businessGateway != null) {
        final resolution = await businessGateway.resolveBusinessWorkspace();
        if (!mounted || generation != _accessResolutionGeneration) return;
        final auth = widget.authService;
        if (resolution.status == BusinessWorkspaceStatus.registrationRequired &&
            resolution.businessId != null &&
            auth is FirebaseAuthService) {
          final draft = await auth.syncBusinessRegistrationDraft(
            _businessRegistrationDetails,
            businessId: resolution.businessId!,
          );
          if (!mounted || generation != _accessResolutionGeneration) return;
          _businessRegistrationDetails = draft;
        }
        if (resolution.status == BusinessWorkspaceStatus.approved) {
          final access = await widget.authService.loadBusinessAccess();
          if (!mounted || generation != _accessResolutionGeneration) return;
          if (!access.canAccessBusiness ||
              access.businessId != resolution.businessId) {
            throw const AuthServiceException(
              'Verified business access could not be loaded. Please try again.',
            );
          }
          setState(() {
            _businessAccess = access;
            _isBusinessAccount = true;
            _businessWorkspaceResolution = resolution;
            _authSetupError = null;
            _stage = _AppStage.business;
            _recordCustomerTab(0);
          });
        } else {
          setState(() {
            _businessAccess = const BusinessAccess.none();
            _isBusinessAccount = false;
            _businessWorkspaceResolution = resolution;
            _authSetupError = null;
            _stage = _AppStage.businessOnboarding;
            _recordCustomerTab(0);
          });
        }
        return;
      }

      var access = loginIntent == _LoginIntent.customer
          ? const BusinessAccess.none()
          : await widget.authService.loadBusinessAccess();
      if (!mounted || generation != _accessResolutionGeneration) return;
      var isBusinessAccount = false;
      BusinessWorkspaceResolution? workspaceResolution;
      if (businessGateway != null && loginIntent != _LoginIntent.customer) {
        final resolution = await businessGateway.resolveBusinessWorkspace();
        if (!mounted || generation != _accessResolutionGeneration) return;
        workspaceResolution = resolution;
        isBusinessAccount = resolution.isTrustedBusinessAccount;
        if (resolution.status == BusinessWorkspaceStatus.approved &&
            isBusinessAccount) {
          access = await widget.authService.loadBusinessAccess();
          if (!mounted || generation != _accessResolutionGeneration) return;
          if (!access.canAccessBusiness ||
              access.businessId != resolution.businessId) {
            throw const AuthServiceException(
              'Verified business access could not be loaded. Please try again.',
            );
          }
        } else {
          access = const BusinessAccess.none();
        }
      } else if (loginIntent == _LoginIntent.business) {
        isBusinessAccount = access.canAccessBusiness;
      } else {
        access = const BusinessAccess.none();
      }
      final hasBusinessAccess = access.canAccessBusiness;
      final accountUid = widget.authService.userId ?? 'unavailable';
      final missingBusinessAccessMessage =
          'This account is signed in, but has no business workspace access. '
          'An authorized admin must assign the businessId and businessRole '
          'claims. Account UID: $accountUid. '
          'Sign out and back in after access is provisioned.';
      setState(() {
        _businessAccess = access;
        _businessWorkspaceResolution = workspaceResolution;
        _isBusinessAccount = isBusinessAccount;
        if (loginIntent == _LoginIntent.business && !hasBusinessAccess) {
          _authSetupError = missingBusinessAccessMessage;
          _stage = _AppStage.businessLogin;
        } else {
          _authSetupError = null;
          _stage = switch (loginIntent) {
            _LoginIntent.customer => _AppStage.customer,
            _LoginIntent.business => _AppStage.business,
            null => hasBusinessAccess ? _AppStage.business : _AppStage.customer,
          };
        }
        _recordCustomerTab(0);
      });
      final isCustomer =
          loginIntent == _LoginIntent.customer ||
          (loginIntent == null && !hasBusinessAccess);
      if (isCustomer) {
        unawaited(
          _syncCustomerProfile(
            recordLastLogin: loginIntent == _LoginIntent.customer,
          ),
        );
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business access',
        ),
      );
      if (!mounted || generation != _accessResolutionGeneration) return;
      setState(() {
        _businessAccess = const BusinessAccess.none();
        _isBusinessAccount = false;
        _businessWorkspaceResolution = null;
        _authSetupError = loginIntent == _LoginIntent.business
            ? error is AuthServiceException
                  ? error.message
                  : error is FormatException
                  ? error.message
                  : 'Business access could not be verified. Please try again.'
            : null;
        _stage = loginIntent == _LoginIntent.business
            ? _AppStage.businessLogin
            : _AppStage.customer;
        _recordCustomerTab(0);
      });
    }
  }

  Future<void> _syncCustomerProfile({bool recordLastLogin = false}) async {
    if (widget.authService is! FirebaseAuthService) return;
    final customerId = widget.authService.userId;
    if (customerId == null) return;
    if (!_customerProfileSyncs.add(customerId)) return;

    try {
      await FirestoreRepository.instance.saveCustomerProfile(
        customerId: customerId,
        displayName: widget.authService.displayName,
        email: widget.authService.email,
        photoUrl: widget.authService.photoUrl,
      );
      await CustomerNotificationService.instance.registerCustomer(customerId);
      if (recordLastLogin) {
        await FirestoreRepository.instance.recordCustomerLastLogin(
          customerId: customerId,
        );
      }
    } on Object catch (error, stackTrace) {
      _customerProfileSyncs.remove(customerId);
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry customer profile sync',
        ),
      );
      _showAuthError(
        recordLastLogin
            ? 'Your customer profile or last login time could not be saved: '
                  '$error'
            : 'Your profile could not be synced to Firestore: $error',
      );
    } finally {
      _customerProfileSyncs.remove(customerId);
    }
  }

  void _switchToBusiness() {
    if (_isGuestSession || !_businessAccess.canAccessBusiness) return;
    setState(() {
      _loginIntent = _LoginIntent.business;
      _stage = _AppStage.business;
    });
  }

  void _switchToCustomer() {
    if (_isGuestSession) return;
    setState(() {
      _loginIntent = _LoginIntent.customer;
      _stage = _AppStage.customer;
      _recordCustomerTab(0);
    });
  }

  void _backToLoginSelection() {
    _clearAppSnackBars();
    setState(() {
      _loginIntent = null;
      _authSetupError = null;
      _businessWorkspaceResolution = null;
      _stage = _AppStage.loginSelection;
    });
  }

  void _setAuthError(String message) {
    if (mounted) {
      setState(() => _authSetupError = message);
    }
  }

  Future<void> _signOutBusiness() => _signOut(
    unregisterCustomerNotifications: false,
    returnToBusinessLogin: true,
  );

  Future<void> _signOut({
    bool unregisterCustomerNotifications = true,
    bool returnToBusinessLogin = false,
  }) async {
    _clearAppSnackBars();
    if (returnToBusinessLogin) {
      _returnToBusinessLoginAfterSignOut = true;
    }
    try {
      if (unregisterCustomerNotifications) {
        await CustomerNotificationService.instance.unregisterCustomer();
      }
      if (!_isGuestSession) await widget.authService.signOut();
      _clearSignedOutSession(returnToBusinessLogin: returnToBusinessLogin);
    } on FirebaseAuthException catch (error) {
      if (returnToBusinessLogin && !widget.authService.isAuthenticated) {
        _clearSignedOutSession(returnToBusinessLogin: true);
      } else {
        _returnToBusinessLoginAfterSignOut = false;
      }
      _showAuthError(FirebaseAuthService.messageForFirebaseException(error));
    } on AuthServiceException catch (error) {
      if (returnToBusinessLogin && !widget.authService.isAuthenticated) {
        _clearSignedOutSession(returnToBusinessLogin: true);
      } else {
        _returnToBusinessLoginAfterSignOut = false;
      }
      _showAuthError(error.message);
    }
  }

  void _clearSignedOutSession({required bool returnToBusinessLogin}) {
    _clearAppSnackBars();
    _returnToBusinessLoginAfterSignOut = false;
    unawaited(CustomerCartService.instance.activateCustomer(null));
    if (!mounted) return;
    setState(() {
      _accessResolutionGeneration++;
      _businessAccess = const BusinessAccess.none();
      _isBusinessAccount = false;
      _businessWorkspaceResolution = null;
      _businessRegistrationDetails = null;
      _startedBusinessRegistration = false;
      _googleMobileSetupPending = false;
      _loginIntent = returnToBusinessLogin ? _LoginIntent.business : null;
      _isGuestSession = false;
      _guestName = null;
      _guestEmail = null;
      _searchCategory = null;
      _recordCustomerTab(0);
      _stage = returnToBusinessLogin
          ? _AppStage.businessLogin
          : _AppStage.loginSelection;
    });
  }

  void _clearAppSnackBars() {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..clearSnackBars()
      ..removeCurrentSnackBar();
  }

  void _showAuthError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    unawaited(_authSubscription?.cancel());
    super.dispose();
  }

  void _openSearch([String? category]) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _searchCategory = category;
      _searchRequest++;
      _recordCustomerTab(1);
    });
  }

  void _openCart([Business? business]) {
    final repository = _customerRepository;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => CartScreen(
          business: business,
          onOpenBusinessBag: _openCart,
          onOpenBusinessDiscounts: (business) =>
              _openDiscounts(business: business),
          planRecordsStreamBuilder: _watchCustomerBusinessPlans,
          customerId: _isGuestSession ? null : widget.authService.userId,
          customerSubscriptionsStreamBuilder:
              repository.watchCustomerSubscriptions,
          watchLoyaltyMember: repository is FirestoreRepository
              ? repository.watchLoyaltyMember
              : null,
          onViewMyMembership: _openMyMembership,
          onViewBusinessPlans: (business) =>
              _openBusiness(business, showMembershipPlans: true),
        ),
      ),
    );
  }

  void _openMyMembership() {
    final repository = _customerRepository;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => CustomerSubscriptionsScreen(
          activeOnly: false,
          customerId: _isGuestSession ? null : widget.authService.userId,
          repository: repository,
          onBusinessTap: _openBusiness,
        ),
      ),
    );
  }

  void _openNotifications() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => NotificationsScreen(
          customerId: _isGuestSession ? null : widget.authService.userId,
          repository: _customerRepository,
        ),
      ),
    );
  }

  void _openBusiness(Business business, {bool showMembershipPlans = false}) {
    final repository = _customerRepository;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => BusinessDetailsScreen(
          business: business,
          planRecordsStreamBuilder: _watchCustomerBusinessPlans,
          scrollToMembershipPlans: showMembershipPlans,
          customerId: _isGuestSession ? null : widget.authService.userId,
          customerSubscriptionsStreamBuilder:
              repository.watchCustomerSubscriptions,
          onViewMyMembership: _openMyMembership,
          onOpenCart: _openCart,
          onProceedToCheckout: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (checkoutContext) => MembershipCheckoutScreen(
                  items: CustomerCartService.instance.items
                      .where((item) => item.businessId == business.id)
                      .toList(growable: false),
                  planRecordsStreamBuilder: _watchCustomerBusinessPlans,
                  onPayRealItem: (item, selection) => startCartPayment(
                    checkoutContext,
                    item,
                    selection,
                    onContinueShopping: () =>
                        Navigator.of(checkoutContext).pop(),
                  ),
                  customerId: _isGuestSession
                      ? null
                      : widget.authService.userId,
                  customerSubscriptionsStreamBuilder:
                      repository.watchCustomerSubscriptions,
                  onViewMyMembership: _openMyMembership,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Stream<List<FirestoreDocument>> _watchCustomerBusinessPlans(
    String businessId,
  ) {
    final repository = _customerRepository;
    if (repository is! FirestoreRepository) {
      return Stream.value(const []);
    }
    return repository.watchBusinessPlans(businessId);
  }

  Future<void> _openEditProfile() async {
    String? initialMobile;
    final customerId = widget.authService.userId;
    if (!_isGuestSession) initialMobile = widget.authService.phoneNumber;
    if (!_isGuestSession &&
        widget.authService is FirebaseAuthService &&
        customerId != null) {
      try {
        final customerProfile = await _customerRepository
            .watchCustomerProfile(customerId)
            .first;
        final savedMobile = customerProfile?.data['mobile'];
        if (savedMobile is String && savedMobile.trim().isNotEmpty) {
          initialMobile = savedMobile;
        }
      } on Object catch (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'Subberry customer mobile prefill',
          ),
        );
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => EditProfileScreen(
          authService: widget.authService,
          isGuest: _isGuestSession,
          initialName: _isGuestSession
              ? _guestName
              : widget.authService.displayName,
          initialEmail: _isGuestSession
              ? _guestEmail
              : widget.authService.email,
          initialMobile: initialMobile,
          onGuestProfileSaved: (name, email) {
            setState(() {
              _guestName = name;
              _guestEmail = email;
            });
          },
        ),
      ),
    );
    if (mounted) {
      setState(() {});
      unawaited(_syncCustomerProfile());
    }
  }

  void _openProfileDestination(ProfileDestination destination) {
    switch (destination) {
      case ProfileDestination.subscriptions:
        _openSubscriptions(activeOnly: false);
      case ProfileDestination.activeSubscriptions:
        _openSubscriptions(activeOnly: true);
      case ProfileDestination.transactions:
        setState(() => _recordCustomerTab(3));
      case ProfileDestination.membership:
        _openMembership();
      case ProfileDestination.discounts:
        _openDiscounts();
      case ProfileDestination.notifications:
        _openNotifications();
      case ProfileDestination.neighbourhood:
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (context) => const NeighbourhoodScreen(),
          ),
        );
      case ProfileDestination.settings:
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (context) => SettingsScreen(
              onEditProfile: () => unawaited(_openEditProfile()),
              onNotifications: _openNotifications,
              onPrivacy: () => _openLegalDocument(LegalDocument.privacy),
              onTerms: () => _openLegalDocument(LegalDocument.terms),
            ),
          ),
        );
      case ProfileDestination.help:
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (context) => const HelpSupportScreen(),
          ),
        );
      case ProfileDestination.privacy:
        _openLegalDocument(LegalDocument.privacy);
      case ProfileDestination.terms:
        _openLegalDocument(LegalDocument.terms);
    }
  }

  void _openSubscriptions({required bool activeOnly}) {
    setState(() {
      _showActiveSubscriptionsOnly = activeOnly;
      _recordCustomerTab(2);
    });
  }

  void _openCustomerQuickLink(CustomerQuickLink destination) {
    switch (destination) {
      case CustomerQuickLink.subscriptions:
        _openSubscriptions(activeOnly: false);
      case CustomerQuickLink.activeSubscriptions:
        _openSubscriptions(activeOnly: true);
      case CustomerQuickLink.transactions:
        setState(() => _recordCustomerTab(3));
      case CustomerQuickLink.membership:
        _openMembership();
      case CustomerQuickLink.discounts:
        _openDiscounts();
    }
  }

  void _openMembership() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CustomerMembershipScreen(
          customerName: _isGuestSession
              ? _guestName
              : widget.authService.displayName,
        ),
      ),
    );
  }

  void _openDiscounts({Business? business}) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CustomerDiscountsScreen(
          business: business,
          customerName: _isGuestSession
              ? _guestName
              : widget.authService.displayName,
          customerId: _isGuestSession ? null : widget.authService.userId,
          customerEmail: _isGuestSession ? null : widget.authService.email,
          customerPhone: _isGuestSession
              ? null
              : widget.authService.phoneNumber,
          isBusinessAccount: _isBusinessAccount,
          onSignInRequired: () {
            Navigator.of(context).pop();
            _startLogin(_LoginIntent.customer);
          },
        ),
      ),
    );
  }

  void _openLegalDocument(LegalDocument document) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => LegalDocumentScreen(document: document),
      ),
    );
  }

  Widget _customerPage(int index, _CustomerTabsState tabs) {
    return switch (index) {
      0 => HomeScreen(
        key: const ValueKey('discover'),
        userName: _isGuestSession ? _guestName : widget.authService.displayName,
        onSearch: _openSearch,
        onCategorySelected: (category) => _openSearch(category),
        onCart: _openCart,
        onBusinessBag: (business) =>
            _openBusiness(business, showMembershipPlans: true),
        onBusinessDiscounts: (business) => _openDiscounts(business: business),
        onNotifications: _openNotifications,
        onProfile: () => setState(() => _recordCustomerTab(4)),
        businessesStream: tabs.businesses,
        trendingBusinessesStream: tabs.trending,
        onRetryBusinesses: widget.authService is FirebaseAuthService
            ? tabs.retryBusinesses
            : null,
        onRetryTrendingBusinesses: widget.authService is FirebaseAuthService
            ? tabs.retryTrending
            : null,
        customerId: _isGuestSession ? null : widget.authService.userId,
        customerSubscriptionsStream: tabs.memberships,
        customerUsageLoader: _customerRepository.loadCustomerBusinessUsage,
        customerBusinessesLoader:
            _customerRepository.loadPublishedBusinessesByIds,
        isBusinessAccount: _isBusinessAccount,
        onCustomerQuickLink: _openCustomerQuickLink,
      ),
      1 => SearchScreen(
        initialCategory: _searchCategory,
        requestRevision: _searchRequest,
        businessesStream: tabs.search,
      ),
      2 => CustomerSubscriptionsScreen(
        key: ValueKey('customer-subscriptions-$_showActiveSubscriptionsOnly'),
        activeOnly: _showActiveSubscriptionsOnly,
        customerId: _isGuestSession ? null : widget.authService.userId,
        repository: _customerRepository,
        onBusinessTap: _openBusiness,
      ),
      3 => TransactionsScreen(
        key: const ValueKey('transactions'),
        userName: _isGuestSession ? _guestName : widget.authService.displayName,
        customerId: _isGuestSession ? null : widget.authService.userId,
        repository: _customerRepository,
      ),
      _ => ProfileScreen(
        key: const ValueKey('profile'),
        userName: _isGuestSession ? _guestName : widget.authService.displayName,
        email: _isGuestSession ? _guestEmail : widget.authService.email,
        authenticationMethod: widget.authService.authenticationMethod,
        isGuest: _isGuestSession,
        onEditProfile: () => unawaited(_openEditProfile()),
        onNavigate: _openProfileDestination,
        onSignOut: _signOut,
        onSwitchToBusiness:
            !_isGuestSession && _businessAccess.canAccessBusiness
            ? _switchToBusiness
            : null,
      ),
    };
  }

  void _recordCustomerTab(int index) {
    if (index == _selectedTab) return;
    if (index == 0) _customerTabHistory.clear();
    _customerTabHistory.add(index);
  }

  bool get _canExitRoot => switch (_stage) {
    _AppStage.customer => _selectedTab == 0,
    _AppStage.business => true,
    _ => false,
  };

  void _handleRootBack() {
    FocusManager.instance.primaryFocus?.unfocus();
    switch (_stage) {
      case _AppStage.customer:
        if (_selectedTab != 0) setState(_customerTabHistory.removeLast);
      case _AppStage.customerLogin || _AppStage.businessLogin:
        _backToLoginSelection();
      case _AppStage.customerMobileNumber:
        unawaited(_leaveSetupOnBack(returnToBusinessLogin: false));
      case _AppStage.businessOnboarding || _AppStage.businessVerificationAdmin:
        unawaited(_leaveSetupOnBack(returnToBusinessLogin: true));
      default:
        break;
    }
  }

  Future<void> _leaveSetupOnBack({required bool returnToBusinessLogin}) async {
    if (_leavingSetup) return;
    _leavingSetup = true;
    try {
      await _signOut(
        unregisterCustomerNotifications: false,
        returnToBusinessLogin: returnToBusinessLogin,
      );
      if (mounted &&
          !returnToBusinessLogin &&
          _stage == _AppStage.loginSelection) {
        _startLogin(_LoginIntent.customer);
      }
    } finally {
      _leavingSetup = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: _canExitRoot,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _handleRootBack();
    },
    child: _buildStage(context),
  );

  Widget _buildStage(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: SubberryColors.paper,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.center,
          children: [
            for (final child in [...previous, ?current])
              IgnorePointer(
                key: child.key,
                ignoring: child != current,
                child: ExcludeFocus(
                  excluding: child != current,
                  child: ExcludeSemantics(
                    excluding: child != current,
                    child: child,
                  ),
                ),
              ),
          ],
        ),
        child: switch (_stage) {
          _AppStage.splash => SplashScreen(
            key: const ValueKey('splash'),
            onFinished: () {
              if (_stage == _AppStage.splash) {
                setState(() => _stage = _AppStage.loginSelection);
              }
            },
          ),
          _AppStage.loginSelection => LoginSelectionScreen(
            key: const ValueKey('login-selection'),
            onCustomerLogin: () => _startLogin(_LoginIntent.customer),
            onBusinessLogin: () => _startLogin(_LoginIntent.business),
            onContinueAsGuest: () {
              setState(() {
                _accessResolutionGeneration++;
                _businessAccess = const BusinessAccess.none();
                _isBusinessAccount = false;
                _loginIntent = _LoginIntent.customer;
                _isGuestSession = true;
                _guestName = null;
                _guestEmail = null;
                _stage = _AppStage.customer;
                _recordCustomerTab(0);
              });
            },
          ),
          _AppStage.customerLogin => AuthScreen(
            key: const ValueKey('customer-login'),
            authService: widget.authService,
            authenticationSetupError: _authSetupError,
            onAuthenticated: _onAuthenticated,
            onGoogleSignInStarted: _onGoogleSignInStarted,
            onGoogleSignInFinished: _onGoogleSignInFinished,
            onGoogleAuthenticated: _onGoogleAuthenticated,
            onCustomerRegistrationStateChanged:
                _onCustomerRegistrationStateChanged,
            onContinueAsGuest: () => setState(() {
              _accessResolutionGeneration++;
              _businessAccess = const BusinessAccess.none();
              _isBusinessAccount = false;
              _loginIntent = _LoginIntent.customer;
              _isGuestSession = true;
              _guestName = null;
              _guestEmail = null;
              _stage = _AppStage.customer;
              _recordCustomerTab(0);
            }),
            onBack: _backToLoginSelection,
          ),
          _AppStage.customerMobileNumber => CustomerMobileNumberScreen(
            key: const ValueKey('customer-mobile-number'),
            authService: widget.authService,
            initialPhoneNumber: widget.authService.phoneNumber,
            onContinue: _onGoogleMobileNumberSaved,
          ),
          _AppStage.businessLogin => BusinessLoginScreen(
            key: ValueKey('business-login-$_authSetupError'),
            authService: widget.authService,
            authenticationSetupError: _authSetupError,
            onAuthenticated: _onAuthenticated,
            onBack: _backToLoginSelection,
            onRegistrationDetails: (details) {
              _businessRegistrationDetails = details;
              _startedBusinessRegistration = details != null;
            },
          ),
          _AppStage.businessOnboarding => BusinessOnboardingScreen(
            key: const ValueKey('business-onboarding'),
            resolution:
                _businessWorkspaceResolution ??
                const BusinessWorkspaceResolution(
                  status: BusinessWorkspaceStatus.registrationRequired,
                ),
            onSubmit: _submitBusinessRegistration,
            onSaveDetails: switch (widget.authService) {
              FirebaseAuthService auth => auth.saveBusinessDetailsDraft,
              _ => null,
            },
            username: widget.authService.displayName,
            openRegistrationForm: _startedBusinessRegistration,
            initialBusinessName: _businessRegistrationDetails?.name,
            initialBusinessPhone: _businessRegistrationDetails?.mobile,
            onRefresh: _refreshBusinessWorkspace,
            onApproved: _openApprovedBusinessWorkspace,
            watchApproval: widget.authService is FirebaseAuthService,
            onSignOut: () => unawaited(_signOut()),
          ),
          _AppStage.businessVerificationAdmin =>
            BusinessVerificationAdminScreen(
              key: const ValueKey('business-verification-admin'),
              loadApplications: _loadPendingBusinessApplications,
              reviewApplication: _reviewBusinessApplication,
              onSignOut: () => unawaited(_signOut()),
            ),
          _AppStage.resolvingAccess => const Scaffold(
            key: ValueKey('resolving-access'),
            body: Center(
              child: CircularProgressIndicator(color: SubberryColors.action),
            ),
          ),
          _AppStage.customer => Scaffold(
            key: const ValueKey('customer'),
            extendBody: true,
            body: Padding(
              padding: const EdgeInsets.only(
                bottom: SubberryStyles.floatingNavigationClearance,
              ),
              child: _CustomerTabs(
                key: ValueKey(
                  _isGuestSession ? null : widget.authService.userId,
                ),
                index: _selectedTab,
                customerId: _isGuestSession ? null : widget.authService.userId,
                repository: _customerRepository,
                buildTab: _customerPage,
                onTabChanged: (index) {
                  if (index == _selectedTab) return;
                  FocusManager.instance.primaryFocus?.unfocus();
                  setState(() => _recordCustomerTab(index));
                },
              ),
            ),
            bottomNavigationBar: SubberryNavigationBar(
              selectedIndex: _selectedTab,
              onSelected: (index) {
                if (index == _selectedTab) return;
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() => _recordCustomerTab(index));
              },
            ),
          ),
          _AppStage.business => BusinessDashboardScreen(
            key: const ValueKey('business'),
            access: _businessAccess,
            userName: widget.authService.displayName,
            userEmail: widget.authService.email,
            userPhoneNumber: widget.authService.phoneNumber,
            onSwitchToCustomer: _switchToCustomer,
            onSignOut: _signOutBusiness,
            repository: widget.customerRepository is FirestoreRepository
                ? widget.customerRepository as FirestoreRepository
                : null,
            onEditRegistration: widget.authService is BusinessWorkspaceGateway
                ? (profile) =>
                      unawaited(_editBusinessRegistration(context, profile))
                : null,
          ),
        },
      ),
    );
  }
}

class _CustomerTabs extends StatefulWidget {
  const _CustomerTabs({
    super.key,
    required this.index,
    required this.customerId,
    required this.repository,
    required this.buildTab,
    required this.onTabChanged,
  });

  final int index;
  final String? customerId;
  final CustomerDataRepository repository;
  final Widget Function(int, _CustomerTabsState) buildTab;
  final ValueChanged<int> onTabChanged;

  @override
  State<_CustomerTabs> createState() => _CustomerTabsState();
}

class _CustomerTabsState extends State<_CustomerTabs> {
  static const _tabCount = 5;
  final _scrollControllers = <int, ScrollController>{};
  late final PageController _pageController;
  late Stream<List<Business>> businesses;
  late Stream<List<Business>> trending;
  late Stream<List<Business>> search;
  Stream<List<FirestoreDocument>>? memberships;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.index);
    for (var index = 0; index < _tabCount; index++) {
      _scrollControllers[index] = ScrollController();
    }
    _loadStreams();
  }

  @override
  void didUpdateWidget(covariant _CustomerTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.customerId != widget.customerId) {
      _loadStreams();
    }
    if (oldWidget.index != widget.index && _pageController.hasClients) {
      final currentPage = _pageController.page?.round();
      if (currentPage != widget.index) {
        _pageController.animateToPage(
          widget.index,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  void _loadStreams() {
    businesses = widget.repository.watchPublishedBusinesses().asBroadcastStream();
    trending = widget.repository.watchTrendingBusinesses().asBroadcastStream();
    search = widget.repository.watchPublishedBusinesses().asBroadcastStream();
    final uid = widget.customerId;
    memberships = uid == null
        ? null
        : widget.repository.watchCustomerSubscriptions(uid).asBroadcastStream();
  }

  void retryBusinesses() => setState(() {
    businesses = widget.repository.watchPublishedBusinesses().asBroadcastStream();
  });

  void retryTrending() => setState(() {
    trending = widget.repository.watchTrendingBusinesses().asBroadcastStream();
  });

  @override
  void dispose() {
    _pageController.dispose();
    for (final controller in _scrollControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      controller: _pageController,
      itemCount: _tabCount,
      onPageChanged: widget.onTabChanged,
      physics: const BouncingScrollPhysics(),
      itemBuilder: (context, index) {
        final controller = _scrollControllers[index];
        if (controller == null) return const SizedBox.shrink();
        final active = index == widget.index;
        return TickerMode(
          enabled: active,
          child: ExcludeFocus(
            excluding: !active,
            child: PrimaryScrollController(
              controller: controller,
              child: widget.buildTab(index, this),
            ),
          ),
        );
      },
    );
  }
}
