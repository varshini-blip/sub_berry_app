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
  int _selectedTab = 0;
  String? _searchCategory;
  String? _searchQuery;
  String? _authSetupError;
  bool _isGuestSession = false;
  bool _googleMobileSetupPending = false;
  bool _showActiveSubscriptionsOnly = false;
  bool _isBusinessAccount = false;
  BusinessAccess _businessAccess = const BusinessAccess.none();
  BusinessWorkspaceResolution? _businessWorkspaceResolution;
  _LoginIntent? _loginIntent;
  int _accessResolutionGeneration = 0;
  bool _returnToBusinessLoginAfterSignOut = false;
  String? _guestName;
  String? _guestEmail;
  Stream<List<Business>>? _businessesStream;
  Stream<List<Business>>? _trendingBusinessesStream;
  final Set<String> _customerProfileSyncs = {};

  StreamSubscription<bool>? _authSubscription;

  CustomerDataRepository get _customerRepository =>
      widget.customerRepository ?? FirestoreRepository.instance;

  @override
  void initState() {
    super.initState();
    _businessesStream = _createBusinessesStream();
    _trendingBusinessesStream = _createTrendingBusinessesStream();
    _restoreAuthSession();
  }

  Stream<List<Business>> _createBusinessesStream() =>
      _customerRepository.watchPublishedBusinesses().asBroadcastStream();

  Stream<List<Business>> _createTrendingBusinessesStream() =>
      _customerRepository.watchTrendingBusinesses().asBroadcastStream();

  void _retryBusinessFeed() {
    setState(() => _businessesStream = _createBusinessesStream());
  }

  void _retryTrendingBusinessFeed() {
    setState(
      () => _trendingBusinessesStream = _createTrendingBusinessesStream(),
    );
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

    if (isAuthenticated) {
      if (_googleMobileSetupPending) return;
      setState(() {
        _isGuestSession = false;
        _guestName = null;
        _guestEmail = null;
        _stage = _AppStage.resolvingAccess;
        _selectedTab = 0;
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
    setState(() {
      _isGuestSession = false;
      _guestName = null;
      _guestEmail = null;
      _stage = _AppStage.resolvingAccess;
    });
    unawaited(_resolveAuthenticatedExperience());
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
      description: values['description'] ?? '',
      businessEmail: values['businessEmail'] ?? '',
      businessPhone: values['businessPhone'] ?? '',
      ownerName: values['ownerName'] ?? '',
      registeredAddress: values['registeredAddress'] ?? '',
      operatingAddress: values['operatingAddress'] ?? '',
      gstin: values['gstin'],
    );
    if (mounted) {
      setState(() => _businessWorkspaceResolution = resolution);
    }
    return resolution;
  }

  Future<BusinessWorkspaceResolution> _refreshBusinessWorkspace() async {
    final gateway = switch (widget.authService) {
      BusinessWorkspaceGateway value => value,
      _ => throw const AuthServiceException(
        'Business access is not connected to the secure backend.',
      ),
    };
    final resolution = await gateway.resolveBusinessWorkspace();
    if (mounted) {
      setState(() => _businessWorkspaceResolution = resolution);
    }
    return resolution;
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
      _selectedTab = 0;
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
      if (loginIntent == _LoginIntent.business && reviewGateway != null) {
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
            _selectedTab = 0;
          });
        } else {
          setState(() {
            _businessAccess = const BusinessAccess.none();
            _isBusinessAccount = false;
            _businessWorkspaceResolution = resolution;
            _authSetupError = null;
            _stage = _AppStage.businessOnboarding;
            _selectedTab = 0;
          });
        }
        return;
      }

      var access = loginIntent == _LoginIntent.customer
          ? const BusinessAccess.none()
          : await widget.authService.loadBusinessAccess();
      if (!mounted || generation != _accessResolutionGeneration) return;
      var isBusinessAccount = false;
      if (businessGateway != null && loginIntent != _LoginIntent.customer) {
        final resolution = await businessGateway.resolveBusinessWorkspace();
        if (!mounted || generation != _accessResolutionGeneration) return;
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
        _selectedTab = 0;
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
        _selectedTab = 0;
      });
    }
  }

  Future<void> _syncCustomerProfile({bool recordLastLogin = false}) async {
    if (widget.authService is! FirebaseAuthService) return;
    final customerId = widget.authService.userId;
    if (customerId == null || !_customerProfileSyncs.add(customerId)) return;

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
      _selectedTab = 0;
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
      _loginIntent = returnToBusinessLogin ? _LoginIntent.business : null;
      _isGuestSession = false;
      _guestName = null;
      _guestEmail = null;
      _searchCategory = null;
      _searchQuery = null;
      _selectedTab = 0;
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
    setState(() {
      _businessesStream = _createBusinessesStream();
      _searchCategory = category;
      _searchQuery = null;
      _selectedTab = 1;
    });
  }

  void _openCart() {
    final repository = _customerRepository;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => CartScreen(
          planRecordsStreamBuilder: _watchCustomerBusinessPlans,
          customerId: _isGuestSession ? null : widget.authService.userId,
          customerSubscriptionsStreamBuilder:
              repository.watchCustomerSubscriptions,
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
          showBusinessBasicSubscription: true,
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
                      .where((item) => item.businessId == business.id &&
                          item.planId == businessBasicPlanRecord.id)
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
      return Stream.value(const [businessBasicPlanRecord]);
    }
    return repository
        .watchBusinessPlans(businessId)
        .map(
          (records) => [
            businessBasicPlanRecord,
            ...records.where(
              (record) => record.id != businessBasicPlanRecord.id,
            ),
          ],
        );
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
        setState(() => _selectedTab = 3);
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
      _selectedTab = 2;
    });
  }

  void _openCustomerQuickLink(CustomerQuickLink destination) {
    switch (destination) {
      case CustomerQuickLink.subscriptions:
        _openSubscriptions(activeOnly: false);
      case CustomerQuickLink.activeSubscriptions:
        _openSubscriptions(activeOnly: true);
      case CustomerQuickLink.transactions:
        setState(() => _selectedTab = 3);
      case CustomerQuickLink.membership:
        _openMembership();
      case CustomerQuickLink.discounts:
        _openDiscounts();
      case CustomerQuickLink.basicSubscription:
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

  void _openDiscounts({bool autoStartSubscription = false}) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CustomerDiscountsScreen(
          customerName: _isGuestSession
              ? _guestName
              : widget.authService.displayName,
          customerId: _isGuestSession ? null : widget.authService.userId,
          customerEmail: _isGuestSession ? null : widget.authService.email,
          customerPhone: _isGuestSession
              ? null
              : widget.authService.phoneNumber,
          autoStartSubscription: autoStartSubscription,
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

  Widget _customerPage() {
    return switch (_selectedTab) {
      0 => HomeScreen(
        key: const ValueKey('discover'),
        userName: _isGuestSession ? _guestName : widget.authService.displayName,
        onSearch: _openSearch,
        onCategorySelected: (category) => _openSearch(category),
        onCart: _openCart,
        onNotifications: _openNotifications,
        onProfile: () => setState(() => _selectedTab = 4),
        onBusinessTap: _openBusiness,
        businessesStream: _businessesStream,
        trendingBusinessesStream: _trendingBusinessesStream,
        onRetryBusinesses: widget.authService is FirebaseAuthService
            ? _retryBusinessFeed
            : null,
        onRetryTrendingBusinesses: widget.authService is FirebaseAuthService
            ? _retryTrendingBusinessFeed
            : null,
        customerId: _isGuestSession ? null : widget.authService.userId,
        customerSubscriptionsStream:
            !_isGuestSession && widget.authService.userId != null
            ? _customerRepository.watchCustomerSubscriptions(
                widget.authService.userId!,
              )
            : null,
        customerTransactionsStream:
            !_isGuestSession && widget.authService.userId != null
            ? _customerRepository.watchCustomerTransactions(
                widget.authService.userId!,
              )
            : null,
        customerUsageLoader: _customerRepository.loadCustomerBusinessUsage,
        customerBusinessesLoader:
            _customerRepository.loadPublishedBusinessesByIds,
        isBusinessAccount: _isBusinessAccount,
        onCustomerQuickLink: _openCustomerQuickLink,
      ),
      1 => SearchScreen(
        key: ValueKey('search-$_searchCategory-$_searchQuery'),
        initialCategory: _searchCategory,
        initialQuery: _searchQuery,
        onBusinessTap: _openBusiness,
        businessesStream: _businessesStream,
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

  @override
  Widget build(BuildContext context) {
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
                _selectedTab = 0;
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
            onContinueAsGuest: () => setState(() {
              _accessResolutionGeneration++;
              _businessAccess = const BusinessAccess.none();
              _isBusinessAccount = false;
              _loginIntent = _LoginIntent.customer;
              _isGuestSession = true;
              _guestName = null;
              _guestEmail = null;
              _stage = _AppStage.customer;
              _selectedTab = 0;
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
          ),
          _AppStage.businessOnboarding => BusinessOnboardingScreen(
            key: const ValueKey('business-onboarding'),
            resolution:
                _businessWorkspaceResolution ??
                const BusinessWorkspaceResolution(
                  status: BusinessWorkspaceStatus.registrationRequired,
                ),
            onSubmit: _submitBusinessRegistration,
            onRefresh: _refreshBusinessWorkspace,
            onApproved: _openApprovedBusinessWorkspace,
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
              child: CircularProgressIndicator(color: SubberryColors.berry),
            ),
          ),
          _AppStage.customer => Scaffold(
            key: const ValueKey('customer'),
            body: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: _customerPage(),
            ),
            bottomNavigationBar: SubberryNavigationBar(
              selectedIndex: _selectedTab,
              onSelected: (index) {
                setState(() {
                  _selectedTab = index;
                  if (index == 0 || index == 1) {
                    _businessesStream = _createBusinessesStream();
                  }
                  if (index == 0) {
                    _trendingBusinessesStream =
                        _createTrendingBusinessesStream();
                  }
                  if (index == 1) {
                    _searchCategory = null;
                    _searchQuery = null;
                  }
                });
              },
            ),
          ),
          _AppStage.business => BusinessDashboardScreen(
            key: const ValueKey('business'),
            access: _businessAccess,
            onSwitchToCustomer: _switchToCustomer,
            onSignOut: _signOutBusiness,
          ),
        },
      ),
    );
  }
}
