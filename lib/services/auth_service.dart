import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../models/business_application.dart';
import '../models/business_access.dart';
import '../models/business_kyc.dart';
import '../models/business_logo.dart';

enum AuthenticationMethod { email, google, apple, other }

abstract interface class AuthGateway {
  bool get isAuthenticated;

  AuthenticationMethod? get authenticationMethod;

  String? get displayName;

  String? get photoUrl;

  String? get email;

  String? get phoneNumber;

  String? get userId;

  Future<BusinessAccess> loadBusinessAccess();

  Stream<bool> get authStateChanges;

  Future<void> initialize();

  Future<void> signInWithEmail({
    required String email,
    required String password,
  });

  Future<void> createAccount({
    required String name,
    required String email,
    required String password,
  });

  Future<bool> updateProfile({required String name, required String email});

  Future<bool> signInWithGoogle();

  Future<bool> signInWithApple();

  Future<void> sendPasswordResetEmail(String email);

  Future<void> signOut();
}

abstract interface class BusinessWorkspaceGateway {
  Future<BusinessWorkspaceResolution> resolveBusinessWorkspace();

  Future<BusinessWorkspaceResolution> submitBusinessRegistration({
    required String businessName,
    required String category,
    required String businessRegistrationId,
    required String pan,
    required String businessEmail,
    required String businessPhone,
    required String ownerName,
    required String registeredAddress,
    required String operatingAddress,
    required Map<BusinessKycKind, BusinessKycDocument> documents,
    required Map<String, String> kycDetails,
    BusinessLogo? logo,
    String? gstin,
    bool profileUpdate = false,
  });
}

abstract interface class BusinessReviewGateway {
  Future<bool> canReviewBusinessApplications();

  Future<List<BusinessApplication>> loadPendingBusinessApplications();

  Future<void> reviewBusinessApplication({
    required String businessId,
    required String decision,
    String? reason,
    String? registrationRevision,
  });
}

class AuthServiceException implements Exception {
  const AuthServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class FirebaseAuthService
    implements AuthGateway, BusinessWorkspaceGateway, BusinessReviewGateway {
  FirebaseAuthService._();

  static final instance = FirebaseAuthService._();
  static const _googleServerClientId =
      '601300665126-ij7efbv03o1jic9tl7bhkgs7b3cb3km4.apps.googleusercontent.com';

  FirebaseAuth? _auth;
  Future<void>? _initialization;
  Future<void>? _googleInitialization;

  @override
  bool get isAuthenticated => _auth?.currentUser != null;

  @override
  AuthenticationMethod? get authenticationMethod {
    final providerIds = _auth?.currentUser?.providerData
        .map((provider) => provider.providerId)
        .toSet();
    if (providerIds == null || providerIds.isEmpty) return null;
    if (providerIds.contains('google.com')) return AuthenticationMethod.google;
    if (providerIds.contains('apple.com')) return AuthenticationMethod.apple;
    if (providerIds.contains('password')) return AuthenticationMethod.email;
    return AuthenticationMethod.other;
  }

  @override
  String? get displayName {
    final name = _auth?.currentUser?.displayName?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  @override
  String? get photoUrl => _auth?.currentUser?.photoURL;

  @override
  String? get email => _auth?.currentUser?.email;

  @override
  String? get phoneNumber => _auth?.currentUser?.phoneNumber;

  @override
  String? get userId => _auth?.currentUser?.uid;

  @override
  Future<BusinessAccess> loadBusinessAccess() async {
    final user = _requireAuth.currentUser;
    if (user == null) return const BusinessAccess.none();
    final token = await user.getIdTokenResult(true);
    return BusinessAccess.fromClaims(token.claims ?? const {});
  }

  @override
  Future<BusinessWorkspaceResolution> resolveBusinessWorkspace() async {
    final auth = await _initializedAuth;
    final user = auth.currentUser;
    if (user == null) {
      throw const AuthServiceException(
        'Sign in before checking business access.',
      );
    }

    final response = await _callBusinessFunction('resolveBusinessWorkspace');
    if (response.businessId != null &&
        response.status !=
            BusinessWorkspaceStatus.authorizationRepairRequired) {
      await user.getIdToken(true);
    }
    if (response.status == BusinessWorkspaceStatus.approved) {
      final access = await loadBusinessAccess();
      if (!access.canAccessBusiness ||
          access.businessId != response.businessId) {
        throw const AuthServiceException(
          'Business access could not be refreshed. Sign out and sign in again.',
        );
      }
    }
    return response;
  }

  @override
  Future<BusinessWorkspaceResolution> submitBusinessRegistration({
    required String businessName,
    required String category,
    required String businessRegistrationId,
    required String pan,
    required String businessEmail,
    required String businessPhone,
    required String ownerName,
    required String registeredAddress,
    required String operatingAddress,
    required Map<BusinessKycKind, BusinessKycDocument> documents,
    required Map<String, String> kycDetails,
    BusinessLogo? logo,
    String? gstin,
    bool profileUpdate = false,
  }) async {
    final auth = await _initializedAuth;
    if (auth.currentUser == null) {
      throw const AuthServiceException(
        'Sign in before submitting a business registration.',
      );
    }
    return _callBusinessFunction(
      'registerBusinessApplication',
      data: {
        'businessName': businessName.trim(),
        'category': category.trim(),
        'businessRegistrationId': businessRegistrationId.trim(),
        'pan': pan.trim().toUpperCase(),
        'businessEmail': businessEmail.trim(),
        'businessPhone': businessPhone.trim(),
        'ownerName': ownerName.trim(),
        'registeredAddress': registeredAddress.trim(),
        'operatingAddress': operatingAddress.trim(),
        'gstin': gstin?.trim() ?? '',
        if (logo != null)
          'logo': {
            'name': logo.name,
            'bytes': base64Encode(logo.bytes),
          },
        if (profileUpdate) 'profileUpdate': true,
        'kycDetails': kycDetails,
        'kycDocuments': {
          for (final entry in documents.entries)
            entry.key.key: base64Encode(entry.value.bytes),
        },
      },
    );
  }

  Future<void> saveBusinessDetailsDraft(Map<String, String> values) async {
    final response = await _callBusinessFunctionData(
      'businessDetails',
      data: values,
    );
    if (response is! Map ||
        response['businessId'] != values['businessRegistrationId']) {
      throw const AuthServiceException(
        'Could not confirm that your business details were saved.',
      );
    }
  }

  Future<Uri> viewBusinessKycDocument({
    required String businessId,
    required BusinessKycKind kind,
  }) async {
    final response = await _callBusinessFunctionData(
      'viewBusinessKycDocument',
      data: {'businessId': businessId, 'kind': kind.key},
    );
    final url = response is Map ? response['url'] : null;
    final uri = url is String ? Uri.tryParse(url) : null;
    if (uri == null || uri.scheme != 'https') {
      throw const AuthServiceException(
        'Could not open the submitted document. Please try again.',
      );
    }
    return uri;
  }

  @override
  Future<bool> canReviewBusinessApplications() async {
    final user = (await _initializedAuth).currentUser;
    if (user == null) return false;
    final token = await user.getIdTokenResult(true);
    final claims = token.claims ?? const <String, dynamic>{};
    return claims['isActive'] == true &&
        const {
          'Super Admin',
          'Business Verification Admin',
        }.contains(claims['role']);
  }

  @override
  Future<List<BusinessApplication>> loadPendingBusinessApplications() async {
    final response = await _callBusinessFunctionData(
      'listBusinessApplications',
    );
    if (response is! Map) {
      throw const FormatException(
        'The business application list response was invalid.',
      );
    }
    final applications = response['applications'];
    if (applications is! List) {
      throw const FormatException('The business application list was missing.');
    }
    return applications
        .map(BusinessApplication.fromCallableData)
        .toList(growable: false);
  }

  @override
  Future<void> reviewBusinessApplication({
    required String businessId,
    required String decision,
    String? reason,
    String? registrationRevision,
  }) async {
    final response = await _callBusinessFunctionData(
      'reviewBusinessApplication',
      data: {
        'businessId': businessId,
        'decision': decision,
        'reason': reason,
        'registrationRevision': ?registrationRevision,
      },
    );
    if (response is! Map ||
        response['businessId'] != businessId ||
        response['status'] != decision) {
      throw const FormatException(
        'The business review response did not confirm the requested decision.',
      );
    }
  }

  Future<BusinessWorkspaceResolution> _callBusinessFunction(
    String name, {
    Map<String, Object?> data = const {},
  }) async {
    final response = await _callBusinessFunctionData(name, data: data);
    return BusinessWorkspaceResolution.fromCallableResponse(response);
  }

  Future<Object?> _callBusinessFunctionData(
    String name, {
    Map<String, Object?> data = const {},
  }) async {
    try {
      final result = await FirebaseFunctions.instanceFor(
        app: _requireAuth.app,
        region: 'us-central1',
      ).httpsCallable(name).call(data);
      return result.data;
    } on FirebaseFunctionsException catch (error) {
      throw AuthServiceException(messageForBusinessFunctionException(error));
    }
  }

  static String messageForBusinessFunctionException(
    FirebaseFunctionsException error,
  ) {
    if (error.code.toLowerCase() == 'not-found') {
      return 'Business sign-in is not available because its Firebase backend '
          'has not been deployed. Ask the project administrator to deploy the '
          'business workspace functions, then try again.';
    }

    final details = error.message?.trim();
    return details == null || details.isEmpty
        ? 'Business access could not be verified (${error.code}). Please retry.'
        : details;
  }

  @override
  Future<void> initialize() => _initialization ??= _initializeFirebase();

  Future<FirebaseFirestore> get firestore async {
    await initialize();
    return FirebaseFirestore.instance;
  }

  Future<({String name, String mobile})?> syncBusinessRegistrationDraft(
    ({String name, String mobile})? draft, {
    required String businessId,
  }) async {
    final auth = await _initializedAuth;
    final user = auth.currentUser;
    if (user == null) return null;
    final registrations = FirebaseFirestore.instanceFor(app: auth.app)
        .collection('business register');
    final reference = registrations.doc(businessId);
    final username = user.displayName?.trim();
    final email = user.email;
    final accountFields = <String, String>{
      'businessId': businessId,
      if (username != null && username.isNotEmpty) 'username': username,
      if (email != null && email.isNotEmpty) 'email': email,
    };
    if (draft != null) {
      await reference.set({
        'businessName': draft.name,
        'mobile': draft.mobile,
        ...accountFields,
      }, SetOptions(merge: true));
      return draft;
    }
    final existing = (await reference.get()).data();
    final data = existing ?? (await registrations.doc(user.uid).get()).data();
    final name = data?['businessName'];
    final mobile = data?['mobile'];
    if (name is! String || mobile is! String) return null;
    if (existing == null) {
      await reference.set({
        'businessName': name,
        'mobile': mobile,
        ...accountFields,
      }, SetOptions(merge: true));
    }
    return (name: name, mobile: mobile);
  }

  Future<void> _initializeFirebase() async {
    if (Firebase.apps.isEmpty) {
      try {
        await Firebase.initializeApp();
      } on FirebaseException catch (error) {
        throw AuthServiceException(
          'Firebase setup failed (${error.code}). Add the correct platform '
                  'configuration for this app and try again. ${error.message ?? ''}'
              .trim(),
        );
      } on PlatformException catch (error) {
        throw AuthServiceException(
          messageForPlatformException(error, provider: 'Firebase setup'),
        );
      }
    }
    final auth = FirebaseAuth.instance;
    if (kIsWeb) {
      await auth.setPersistence(Persistence.LOCAL);
    }
    _auth = auth;
  }

  FirebaseAuth get _requireAuth {
    final auth = _auth;
    if (auth == null) {
      throw const AuthServiceException(
        'Firebase authentication is not ready. Please try again.',
      );
    }
    return auth;
  }

  @override
  Stream<bool> get authStateChanges =>
      _requireAuth.authStateChanges().map((user) => user != null);

  @override
  Future<void> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final auth = await _initializedAuth;
    final credential = await auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    if (credential.user == null) {
      throw const AuthServiceException(
        'Sign in did not return an authenticated user. Please try again.',
      );
    }
  }

  @override
  Future<void> createAccount({
    required String name,
    required String email,
    required String password,
  }) async {
    final auth = await _initializedAuth;
    final normalizedName = name.trim();
    final normalizedEmail = email.trim();
    if (normalizedName.isEmpty) {
      throw const AuthServiceException('Please enter your name.');
    }
    final credential = await auth.createUserWithEmailAndPassword(
      email: normalizedEmail,
      password: password,
    );
    final user = credential.user;
    if (user == null) {
      throw const AuthServiceException(
        'Account creation did not return a user. Please try again.',
      );
    }
    await user.updateDisplayName(normalizedName);
    await user.reload();
    try {
      await FirebaseFirestore.instance
          .collection('customers')
          .doc(user.uid)
          .set({
            'displayName': normalizedName,
            'email': normalizedEmail,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
    } on Object catch (error, stackTrace) {
      debugPrint('Could not immediately create the customer profile: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  @override
  Future<bool> updateProfile({
    required String name,
    required String email,
  }) async {
    final auth = await _initializedAuth;
    final user = auth.currentUser;
    if (user == null) {
      throw const AuthServiceException(
        'Sign in to a registered account before editing your profile.',
      );
    }

    final normalizedName = name.trim();
    if (normalizedName.isEmpty) {
      throw const AuthServiceException('Please enter your name.');
    }
    if (normalizedName != user.displayName) {
      await user.updateDisplayName(normalizedName);
    }

    final normalizedEmail = email.trim();
    final emailChangeRequested =
        normalizedEmail.isNotEmpty && normalizedEmail != user.email;
    if (emailChangeRequested) {
      await user.verifyBeforeUpdateEmail(normalizedEmail);
    }
    await user.reload();
    return emailChangeRequested;
  }

  @override
  Future<bool> signInWithGoogle() async {
    final googleSignIn = GoogleSignIn.instance;

    try {
      final auth = await _initializedAuth;
      await (_googleInitialization ??= googleSignIn.initialize(
        serverClientId: _googleServerClientId,
      ));
      if (kDebugMode) {
        debugPrint('GOOGLE_LOGIN_STEP_2: Google account selection starting.');
      }
      final googleUser = await googleSignIn.authenticate();
      if (kDebugMode) {
        debugPrint('GOOGLE_LOGIN_STEP_3: Google account selection completed.');
      }
      final idToken = googleUser.authentication.idToken;
      if (kDebugMode) {
        debugPrint(
          'GOOGLE_LOGIN_STEP_4: Google authentication tokens obtained '
          '(ID token present: ${idToken != null}).',
        );
      }
      if (idToken == null) {
        throw const AuthServiceException(
          'Google did not return an ID token. Check the Google OAuth setup.',
        );
      }
      final credential = GoogleAuthProvider.credential(idToken: idToken);
      if (kDebugMode) {
        debugPrint(
          'GOOGLE_LOGIN_STEP_5: Calling Firebase signInWithCredential.',
        );
      }
      final UserCredential userCredential;
      try {
        userCredential = await auth.signInWithCredential(credential);
      } on FirebaseException catch (error) {
        if (kDebugMode) {
          debugPrint(
            'GOOGLE_LOGIN_STEP_7: Firebase authentication failed; '
            'code=${error.code}; '
            'message=${_sanitizeAuthLogMessage(error.message)}',
          );
        }
        rethrow;
      }
      if (userCredential.user == null) {
        throw const AuthServiceException(
          'Google sign-in did not return an authenticated user.',
        );
      }
      if (kDebugMode) {
        debugPrint(
          'GOOGLE_LOGIN_STEP_6: Firebase signInWithCredential succeeded.',
        );
      }
      return true;
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return false;
      final details = error.description?.trim();
      if (error.code == GoogleSignInExceptionCode.unknownError &&
          details != null &&
          details.contains('28444')) {
        throw const AuthServiceException(
          'Google sign-in is not configured for this Android app. Add the '
          'package name com.subberry.app and this app\'s SHA-1/SHA-256 '
          'certificate in Firebase, then download a fresh google-services.json.',
        );
      }
      throw AuthServiceException(
        details == null || details.isEmpty
            ? 'Google sign-in failed (${error.code}). Check the Google OAuth '
                  'configuration and try again.'
            : 'Google sign-in failed (${error.code}): $details',
      );
    } on PlatformException catch (error) {
      if (_isCancellation(error.code)) return false;
      throw AuthServiceException(
        messageForPlatformException(error, provider: 'Google sign-in'),
      );
    }
  }

  static String _sanitizeAuthLogMessage(String? message) {
    if (message == null || message.isEmpty) return '<empty>';
    return message
        .replaceAll(
          RegExp(r'\b[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}\b'),
          '[redacted-email]',
        )
        .replaceAll(
          RegExp(r'\bBearer\s+\S+', caseSensitive: false),
          'Bearer [redacted]',
        )
        .replaceAll(
          RegExp(
            r'\b(?:access[\s_-]*token|id[\s_-]*token|token|password|credential)'
            r'\s*[=:]\s*[^,\s;&]+',
            caseSensitive: false,
          ),
          '[redacted-secret]',
        )
        .replaceAll(
          RegExp(r'\beyJ[A-Za-z0-9_-]*\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b'),
          '[redacted-token]',
        )
        .replaceAll(RegExp(r'\bya29\.[A-Za-z0-9._~-]+\b'), '[redacted-token]')
        .replaceAll(RegExp(r'[A-Za-z0-9._~-]{80,}'), '[redacted-long-value]');
  }

  @override
  Future<bool> signInWithApple() async {
    final auth = await _initializedAuth;
    if (!kIsWeb &&
        defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      throw const AuthServiceException(
        'Apple sign-in is available on Android and iOS only.',
      );
    }
    try {
      final credential = await auth.signInWithProvider(AppleAuthProvider());
      if (credential.user == null) {
        throw const AuthServiceException(
          'Apple sign-in did not return an authenticated user.',
        );
      }
      return true;
    } on FirebaseAuthException catch (error) {
      if (_isCancellation(error.code)) return false;
      if (error.code == 'operation-not-allowed') {
        throw const AuthServiceException(
          'Apple sign-in is not enabled in this Firebase project.',
        );
      }
      rethrow;
    } on PlatformException catch (error) {
      if (_isCancellation(error.code)) return false;
      throw AuthServiceException(
        messageForPlatformException(error, provider: 'Apple sign-in'),
      );
    }
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    final auth = await _initializedAuth;
    await auth.sendPasswordResetEmail(email: email.trim());
  }

  @override
  Future<void> signOut() async {
    final auth = await _initializedAuth;
    final isGoogleUser =
        auth.currentUser?.providerData.any(
          (provider) => provider.providerId == 'google.com',
        ) ??
        false;
    var googleSignOutFailed = false;
    if (isGoogleUser) {
      try {
        await (_googleInitialization ??= GoogleSignIn.instance.initialize(
          serverClientId: _googleServerClientId,
        ));
        await GoogleSignIn.instance.signOut();
      } on GoogleSignInException {
        googleSignOutFailed = true;
      }
    }
    await auth.signOut();
    if (googleSignOutFailed) {
      throw const AuthServiceException(
        'You’re signed out of Subberry, but Google sign-out did not complete.',
      );
    }
  }

  Future<FirebaseAuth> get _initializedAuth async {
    await initialize();
    return _requireAuth;
  }

  bool _isCancellation(String code) => const {
    'web-context-canceled',
    'web-context-cancelled',
    'user-cancelled',
    'sign_in_canceled',
    'sign_in_cancelled',
    'canceled',
    'cancelled-popup-request',
  }.contains(code);

  static String messageForFirebaseException(
    FirebaseException error, {
    String? provider,
  }) {
    if (provider == 'google' &&
        error.code == 'unknown' &&
        RegExp(r'Error code:\s*47\b').hasMatch(error.message ?? '')) {
      return 'Google sign-in reached Firebase, but an Authentication '
          'blocking function failed or timed out. Check Cloud Logging for '
          'beforeUserCreated or beforeUserSignedIn, then fix or redeploy the '
          'failing function.';
    }

    return switch (error.code) {
      'invalid-email' => 'That email address doesn’t look right.',
      'user-disabled' => 'This account is currently disabled.',
      'user-not-found' => 'Account not found. Please create an account first',
      'wrong-password' => 'Invalid email or password. Please try again.',
      'invalid-credential' => switch (provider) {
        'google' =>
          'Google rejected the sign-in credential. Check the Firebase Google '
              'provider and OAuth client configuration.',
        'apple' =>
          'Apple rejected the sign-in credential. Check the Firebase Apple '
              'provider and Apple OAuth configuration.',
        'email' =>
          'Check your email and password. If you forgot your password, reset '
              'it. If you’re new, create an account.',
        _ =>
          'The sign-in credential was rejected. Check the credentials and '
              'provider configuration.',
      },
      'email-already-in-use' => 'An account already exists for that email.',
      'weak-password' => 'Choose a stronger password and try again.',
      'network-request-failed' =>
        'Check your internet connection and try again.',
      'too-many-requests' =>
        'There have been too many attempts. Please wait a moment.',
      'operation-not-allowed' =>
        'This sign-in method is not enabled in Firebase yet.',
      'account-exists-with-different-credential' =>
        'An account already exists with another sign-in method.',
      'requires-recent-login' =>
        'Please sign in again before changing your account details.',
      'invalid-api-key' || 'api-key-not-valid' || 'app-not-authorized' =>
        'Firebase is not configured for this app. Check the Firebase app '
            'configuration and registered application ID.',
      'missing-client-identifier' || 'invalid-oauth-client-id' =>
        'The OAuth client is missing or invalid. Check the provider setup in '
            'Firebase and the platform configuration.',
      _ => _firebaseErrorDetails(error),
    };
  }

  static String messageForPlatformException(
    PlatformException error, {
    String provider = 'Authentication',
  }) {
    final details = error.message?.trim();
    return switch (error.code) {
      'network_error' || 'network-request-failed' =>
        'Check your internet connection and try again.',
      'channel-error' =>
        '$provider could not start because its platform plugin is unavailable. '
            'Rebuild the app and check the platform setup.',
      _ when details != null && details.isNotEmpty =>
        '$provider failed (${error.code}): $details',
      _ =>
        '$provider failed (${error.code}). Check the provider configuration '
            'and try again.',
    };
  }

  static String _firebaseErrorDetails(FirebaseException error) {
    final details = error.message?.trim();
    if (details != null && details.isNotEmpty) {
      return 'Firebase error (${error.code}): $details';
    }
    return 'Firebase authentication failed (${error.code}). Check the app '
        'configuration and try again.';
  }
}
