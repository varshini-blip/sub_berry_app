import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../services/firestore_repository.dart';
import '../widgets/brand_components.dart';
import 'payment_result_screen.dart';

typedef CreateMembershipSubscription = Future<Map<String, dynamic>> Function({
  required String businessId,
  required String billingPeriod,
  String? planId,
});

typedef OpenRazorpayCheckout = void Function(Map<String, dynamic> options);

typedef LaunchRazorpayCheckout = void Function(
  Map<String, dynamic> options, {
  required Future<void> Function(Map<String, dynamic> response) onSuccess,
  required Future<void> Function({required bool cancelled}) onFailure,
});

typedef VerifyMembershipSubscription = Future<Map<String, dynamic>> Function({
  required String businessId,
  required String subscriptionId,
  required String paymentId,
  required String signature,
});

typedef LoadMembershipSubscriptionStatus =
    Future<Map<String, dynamic>?> Function({
      required String businessId,
      String? subscriptionId,
    });

typedef RefreshMembershipSubscriptionStatus =
    Future<Map<String, dynamic>> Function({
      required String businessId,
      required String subscriptionId,
    });

class PlanSelectionScreen extends StatefulWidget {
  const PlanSelectionScreen({
    super.key,
    required this.business,
    this.plan,
    this.onPaymentVerified,
    this.razorpayMethod,
    this.launchImmediately = false,
    this.createSubscription,
    this.openRazorpayCheckout,
    this.launchRazorpayCheckout,
    this.verifySubscription,
    this.loadSubscriptionStatus,
    this.refreshSubscriptionStatus,
    this.onViewMySubscriptions,
    this.onContinueShopping,
  });

  final Business business;
  final MembershipPlan? plan;
  final VoidCallback? onPaymentVerified;
  final String? razorpayMethod;
  final bool launchImmediately;
  final CreateMembershipSubscription? createSubscription;
  final OpenRazorpayCheckout? openRazorpayCheckout;
  final LaunchRazorpayCheckout? launchRazorpayCheckout;
  final VerifyMembershipSubscription? verifySubscription;
  final LoadMembershipSubscriptionStatus? loadSubscriptionStatus;
  final RefreshMembershipSubscriptionStatus? refreshSubscriptionStatus;
  final VoidCallback? onViewMySubscriptions;
  final VoidCallback? onContinueShopping;

  @override
  State<PlanSelectionScreen> createState() => _PlanSelectionScreenState();
}

class _PlanSelectionScreenState extends State<PlanSelectionScreen>
    with WidgetsBindingObserver {
  final Razorpay _razorpay = Razorpay();
  String? _pendingSubscriptionId;
  String? _pendingPaymentId;
  String? _pendingPaymentSignature;
  String? _paymentReference;
  String? _resultMessage;
  MembershipPaymentResult? _paymentResult;
  bool _isStarting = false;
  bool _isVerifying = false;
  bool _isCheckingStatus = false;
  bool _canRetryPayment = false;
  bool _hasEmailPrefill = false;
  bool _hasContactPrefill = false;
  Timer? _checkoutReturnCheck;
  StreamSubscription<Map<String, dynamic>>? _nativeCheckoutStatus;
  static const _nativeCheckout = MethodChannel('subberry/razorpay_checkout');
  Map<String, dynamic>? _successDuringStatusCheck;

  Business get business => widget.business;
  MembershipPlan? get plan => widget.plan;
  bool get _isBusinessCartCheckout =>
      widget.launchImmediately && widget.razorpayMethod != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _razorpay.on(
      Razorpay.EVENT_PAYMENT_SUCCESS,
      _handlePaymentSuccess,
      rawMap: true,
    );
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentFailure);
    if (widget.launchImmediately) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_startSubscription());
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _checkoutReturnCheck?.cancel();
    _stopWatchingNativeCheckout();
    _razorpay.clear();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _checkoutReturnCheck?.cancel();
    if (state != AppLifecycleState.resumed ||
        plan?.id != businessBasicPlanRecord.id ||
        _pendingSubscriptionId == null ||
        _paymentResult != null) {
      return;
    }
    _checkoutReturnCheck = Timer(const Duration(seconds: 2), () {
      if (mounted && !_isStarting && ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_handleCheckoutFailure(cancelled: true));
      }
    });
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _startSubscription() async {
    if (_isStarting) return;
    final selectedPlan = widget.plan;
    if (selectedPlan == null) {
      _showMessage('Plan unavailable. Select an active membership plan.');
      return;
    }
    final user = widget.createSubscription == null
        ? FirebaseAuth.instance.currentUser
        : null;
    if (widget.createSubscription == null && user == null) {
      _showMessage('Sign in to your Subberry customer account to subscribe.');
      _returnToCartCheckout();
      return;
    }
    if (selectedPlan.price <= 0 || widget.business.id.trim().isEmpty) {
      _showMessage('This business plan is not configured for checkout.');
      return;
    }
    if (mounted) {
      setState(() {
        _paymentResult = null;
        _resultMessage = null;
        _canRetryPayment = false;
        _pendingPaymentId = null;
        _pendingPaymentSignature = null;
        _successDuringStatusCheck = null;
        _paymentReference = null;
      });
    }
    setState(() => _isStarting = true);
    try {
      // The callable checks the current subscription before creating a charge.
      // A separate client read is only needed by injected checkout providers.
      if (widget.createSubscription != null &&
          widget.loadSubscriptionStatus != null) {
        final existing = await _loadSubscriptionStatus();
        if (existing != null) {
          if (_isVerifiedActive(existing)) {
            _showSuccessfulResult(existing['razorpayPaymentId'] as String);
            return;
          }
          final canResume = _canResumeCreatedSubscription(
            existing,
            selectedPlan,
          );
          if (_isUnresolved(existing) && !canResume) {
            _pendingSubscriptionId =
                existing['razorpaySubscriptionId'] is String
                ? existing['razorpaySubscriptionId'] as String
                : null;
            _showPendingResult(
              'An existing membership payment is still being verified. Check its status before trying again.',
            );
            return;
          }
          if (!_isSafeToRetry(existing) && !canResume) {
            _showPendingResult(
              'The existing membership status could not be confirmed as safe to retry. Check its status before starting another payment.',
            );
            return;
          }
        }
      }
      final createSubscription = widget.createSubscription;
      final Map<String, dynamic> data;
      if (createSubscription != null) {
        data = await createSubscription(
          businessId: widget.business.id,
          billingPeriod: selectedPlan.period.toLowerCase(),
          planId: widget.business.hasNestedPlans ? selectedPlan.id : null,
        );
      } else {
        final result = await FirebaseFunctions.instance
            .httpsCallable('createSubscription')
            .call({
              'businessId': widget.business.id,
              'billingPeriod': selectedPlan.period.toLowerCase(),
              if (widget.business.hasNestedPlans) 'planId': selectedPlan.id,
            });
        data = Map<String, dynamic>.from(result.data as Map);
      }
      if (data['active'] == true) {
        final current = await _loadSubscriptionStatus();
        if (current != null && _isVerifiedActive(current)) {
          _showSuccessfulResult(current['razorpayPaymentId'] as String);
        } else {
          _showPendingResult(
            'The backend reports an active membership, but its verified payment reference could not be loaded yet.',
          );
        }
        return;
      }
      final subscriptionId = data['subscriptionId'];
      final keyId = data['keyId'];
      final amount = data['amount'];
      if (subscriptionId is! String ||
          subscriptionId.isEmpty ||
          keyId is! String ||
          amount is! int ||
          amount != selectedPlan.price * 100) {
        throw StateError(
          'The configured business price changed. Reopen the plan and try again.',
        );
      }
      _pendingSubscriptionId = subscriptionId;
      final prefill = <String, dynamic>{
        if (user != null && user.email != null) 'email': user.email,
        if (user != null && user.phoneNumber != null)
          'contact': user.phoneNumber,
        if (widget.razorpayMethod != null) 'method': widget.razorpayMethod,
      };
      _hasEmailPrefill =
          prefill['email'] is String && (prefill['email'] as String).isNotEmpty;
      _hasContactPrefill =
          prefill['contact'] is String &&
          (prefill['contact'] as String).isNotEmpty;
      final options = <String, dynamic>{
        'key': keyId,
        if (subscriptionId.startsWith('order_')) ...{
          'order_id': subscriptionId,
          'amount': amount,
          'currency': 'INR',
        } else
          'subscription_id': subscriptionId,
        'name': widget.business.name,
        'description':
            '${selectedPlan.period} membership · ₹${selectedPlan.price}',
        'prefill': prefill,
        'retry': {'enabled': false},
        'theme': {'color': '#642A70'},
      };
      final launchCheckout = widget.launchRazorpayCheckout;
      if (launchCheckout != null) {
        launchCheckout(
          options,
          onSuccess: _handlePaymentSuccess,
          onFailure: _handleCheckoutFailure,
        );
      } else if (widget.openRazorpayCheckout != null) {
        final openCheckout = widget.openRazorpayCheckout!;
        openCheckout(options);
      } else {
        _razorpay.open(options);
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          _watchNativeCheckout(subscriptionId);
        }
      }
    } on FirebaseFunctionsException catch (error) {
      if (widget.launchImmediately) {
        final message = error.message ?? 'Checkout could not start.';
        final details = error.details;
        final subscriptionBlocked =
            details is Map && details['reason'] == 'existing-subscription';
        if (subscriptionBlocked ||
            [
              'aborted',
              'deadline-exceeded',
              'unavailable',
              'internal',
              'unknown',
            ].contains(error.code)) {
          _showPendingResult(message);
        } else {
          _showCheckoutStartFailure(message);
        }
      } else {
        _showMessage(error.message ?? 'Could not start recurring checkout.');
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry recurring membership checkout',
        ),
      );
      if (widget.launchImmediately) {
        _showCheckoutStartFailure(
          'Checkout could not open. Try again to reconnect to Razorpay.',
        );
      } else {
        _showMessage('Could not start checkout. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _isStarting = false);
    }
  }

  Future<void> _handlePaymentSuccess(dynamic response) async {
    _checkoutReturnCheck?.cancel();
    _stopWatchingNativeCheckout();
    if (!mounted || _paymentResult == MembershipPaymentResult.successful) {
      return;
    }
    if (response is! Map) {
      if (_isVerifying || _isCheckingStatus) return;
      _showPendingResult(
        'Razorpay returned incomplete payment details. The membership is not active until the backend verifies it.',
      );
      return;
    }
    final checkout = Map<String, dynamic>.from(response);
    final paymentId = checkout['razorpay_payment_id'];
    final signature = checkout['razorpay_signature'];
    final subscriptionId = _pendingSubscriptionId;
    if (paymentId is! String ||
        signature is! String ||
        subscriptionId == null) {
      if (_isVerifying || _isCheckingStatus) return;
      _showPendingResult(
        'Razorpay returned incomplete verification data. The membership is not active until the backend verifies it.',
      );
      return;
    }
    if (_isVerifying || _isCheckingStatus) {
      if (paymentId == _pendingPaymentId &&
          signature == _pendingPaymentSignature) {
        return;
      }
      _successDuringStatusCheck ??= checkout;
      return;
    }
    _pendingPaymentId = paymentId;
    _pendingPaymentSignature = signature;
    if (!mounted) return;
    setState(() => _isVerifying = true);
    try {
      final result = await _verifyPayment(
        subscriptionId: subscriptionId,
        paymentId: paymentId,
        signature: signature,
      );
      if (result['active'] == true) {
        _showSuccessfulResult(result['paymentId'] as String? ?? paymentId);
      } else {
        for (
          var attempt = 0;
          mounted && plan?.id == businessBasicPlanRecord.id && attempt < 3;
          attempt++
        ) {
          if (attempt > 0) {
            await Future<void>.delayed(const Duration(seconds: 2));
            if (!mounted) return;
          }
          final refreshed = await _refreshSubscriptionStatus(subscriptionId);
          final confirmedPaymentId = refreshed['paymentId'];
          if (refreshed['active'] == true &&
              confirmedPaymentId is String &&
              confirmedPaymentId.isNotEmpty) {
            _showSuccessfulResult(confirmedPaymentId);
            return;
          }
          if (refreshed['retryable'] == true && refreshed['status'] == 'failed') {
            _showConfirmedPaymentFailure();
            return;
          }
        }
        _showPendingResult(
          'Razorpay authorization was received, but the backend has not confirmed an active membership yet.',
        );
      }
    } on FirebaseFunctionsException catch (error) {
      _showPendingResult(
        error.message ?? 'Payment verification is pending. Your membership remains inactive until the backend confirms it.',
      );
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry recurring payment verification',
        ),
      );
      _showPendingResult(
        'Payment verification is pending. Your membership remains inactive until the backend confirms it.',
      );
    } finally {
      _successDuringStatusCheck = null;
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  Future<void> _handleCheckoutFailure({required bool cancelled}) async {
    if (_isVerifying ||
        _isCheckingStatus ||
        _paymentResult == MembershipPaymentResult.successful) {
      return;
    }
    if (!mounted) return;
    setState(() => _isVerifying = true);
    try {
      final subscriptionId = _pendingSubscriptionId;
      if (subscriptionId != null) {
        final refreshed = await _refreshSubscriptionStatus(subscriptionId);
        if (_paymentResult == MembershipPaymentResult.successful) return;
        _logCartSubscriptionStatus(
          refreshed,
          source: 'razorpay_status_refresh',
        );
        if (refreshed['active'] == true) {
          final paymentId = refreshed['paymentId'];
          if (paymentId is String && paymentId.isNotEmpty) {
            _showSuccessfulResult(paymentId);
            return;
          }
        }
        if (_successDuringStatusCheck != null) return;
        if (refreshed['retryable'] == true && refreshed['status'] == 'failed') {
          _showConfirmedPaymentFailure();
          return;
        }
      }
      final status = await _loadSubscriptionStatus();
      if (_paymentResult == MembershipPaymentResult.successful) return;
      if (_successDuringStatusCheck != null) return;
      _logCartSubscriptionStatus(
        status,
        source: 'firebase_subscription_record',
      );
      _applySubscriptionStatus(
        status,
        unknownMessage: cancelled
            ? 'Checkout was cancelled, but the backend has not confirmed that the subscription is safe to retry.'
            : 'Payment confirmation is still pending. Check the status before trying again.',
      );
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry recurring payment status',
        ),
      );
      _logCartSubscriptionStatus(null, source: 'status_check_unavailable');
      if (_successDuringStatusCheck != null ||
          _paymentResult == MembershipPaymentResult.successful) {
        return;
      }
      _showPendingResult(
        'Payment status could not be confirmed. No retry is available until the backend resolves the existing subscription.',
      );
    } finally {
      if (mounted) setState(() => _isVerifying = false);
      await _verifyDeferredCheckoutSuccess();
    }
  }

  Future<void> _verifyDeferredCheckoutSuccess() async {
    final checkout = _successDuringStatusCheck;
    _successDuringStatusCheck = null;
    if (checkout != null) await _handlePaymentSuccess(checkout);
  }

  void _handlePaymentFailure(PaymentFailureResponse response) {
    _checkoutReturnCheck?.cancel();
    _stopWatchingNativeCheckout();
    if (_paymentResult == MembershipPaymentResult.successful) return;
    if (_isBusinessCartCheckout) {
      _logCartRazorpayFailure(response);
    }
    unawaited(
      _handleCheckoutFailure(
        cancelled: response.code == Razorpay.PAYMENT_CANCELLED,
      ),
    );
  }

  void _watchNativeCheckout(String checkoutId) {
    if (Firebase.apps.isEmpty) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    _nativeCheckoutStatus = FirestoreRepository.instance
        .watchServerCheckoutSubscription(user.uid, checkoutId)
        .listen(
          (status) {
            if (!mounted ||
                _pendingSubscriptionId != checkoutId ||
                status['razorpaySubscriptionId'] != checkoutId ||
                status['paymentStatus'] != 'captured' ||
                !_isVerifiedActive(status)) {
              return;
            }
            _stopWatchingNativeCheckout();
            _showSuccessfulResult(status['razorpayPaymentId'] as String);
            unawaited(_finishVerifiedNativeCheckout());
          },
          onError: (Object error) {
            _stopWatchingNativeCheckout();
            debugPrint('Razorpay checkout status listener unavailable.');
          },
        );
  }

  void _stopWatchingNativeCheckout() {
    final status = _nativeCheckoutStatus;
    _nativeCheckoutStatus = null;
    unawaited(status?.cancel());
  }

  Future<void> _finishVerifiedNativeCheckout() async {
    try {
      await _nativeCheckout.invokeMethod<void>('finishVerifiedCheckout');
    } on PlatformException {
      debugPrint('Could not finish the verified Razorpay checkout.');
    } on MissingPluginException {
      debugPrint('Verified Razorpay checkout handoff is unavailable.');
    }
  }

  void _logCartRazorpayFailure(PaymentFailureResponse response) {
    final rawError = response.error;
    final nestedError = rawError?['error'];
    final Map<dynamic, dynamic> details = nestedError is Map
        ? Map<dynamic, dynamic>.from(nestedError)
        : rawError ?? const <dynamic, dynamic>{};
    final message = response.message ?? details['description'];
    final diagnostic = <String, Object?>{
      'event': 'razorpay_cart_checkout_failure',
      'method': _safePaymentMethod(widget.razorpayMethod),
      'sdkCode': response.code,
      'razorpayCode': _safeDiagnosticCode(details['code']),
      'message': _safeDiagnosticText(message),
      'description': _safeDiagnosticText(details['description']),
      'reason': _safeDiagnosticText(details['reason']),
      'source': _safeDiagnosticText(details['source']),
      'step': _safeDiagnosticText(details['step']),
      'subscriptionStatus': 'status_check_pending',
      'emailPrefilled': _hasEmailPrefill,
      'contactPrefilled': _hasContactPrefill,
    };
    debugPrint('SUBBERRY_CART_RAZORPAY ${jsonEncode(diagnostic)}');
  }

  void _logCartSubscriptionStatus(
    Map<String, dynamic>? status, {
    required String source,
  }) {
    if (!_isBusinessCartCheckout) return;
    final diagnostic = <String, Object?>{
      'event': 'razorpay_cart_subscription_status',
      'method': _safePaymentMethod(widget.razorpayMethod),
      'statusSource': source,
      'subscriptionStatus': _safeSubscriptionStatus(
        status?['subscriptionStatus'] ?? status?['status'],
      ),
      'razorpaySubscriptionStatus': _safeSubscriptionStatus(
        status?['razorpaySubscriptionStatus'],
      ),
      'paymentStatus': _safeSubscriptionStatus(status?['paymentStatus']),
      'paymentVerificationStatus': _safeSubscriptionStatus(
        status?['paymentVerificationStatus'],
      ),
      'active': status?['active'] is bool ? status!['active'] : null,
      'retryable': status?['retryable'] is bool ? status!['retryable'] : null,
      'emailPrefilled': _hasEmailPrefill,
      'contactPrefilled': _hasContactPrefill,
    };
    debugPrint('SUBBERRY_CART_RAZORPAY ${jsonEncode(diagnostic)}');
  }

  String? _safePaymentMethod(String? method) =>
      method == 'upi' || method == 'card' ? method : null;

  Object? _safeDiagnosticCode(Object? value) {
    if (value is int) return value;
    return _safeDiagnosticText(value);
  }

  String? _safeSubscriptionStatus(Object? value) {
    if (value is! String) return null;
    const allowed = {
      'active',
      'authenticated',
      'authorization_verified',
      'cancelled',
      'captured',
      'completed',
      'created',
      'expired',
      'failed',
      'halted',
      'inactive',
      'paid',
      'past_due',
      'payment_failed',
      'payment_pending',
      'pending',
      'verified',
    };
    final normalized = value.trim().toLowerCase();
    return allowed.contains(normalized) ? normalized : null;
  }

  String? _safeDiagnosticText(Object? value) {
    if (value is! String) return null;
    var sanitized = value
        .replaceAll(
          RegExp(
            r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}',
            caseSensitive: false,
          ),
          '[redacted-email]',
        )
        .replaceAll(
          RegExp(
            r'\b(?:cvv|cvc|otp|upi[\s_-]*pin|pin)\b\s*(?:is\s+|[:=]\s*)?\S+',
            caseSensitive: false,
          ),
          '[redacted-sensitive-value]',
        )
        .replaceAll(
          RegExp(r'(?<![A-Za-z0-9])\+?\d[\d\s().-]{5,}\d(?![A-Za-z0-9])'),
          '[redacted-number]',
        )
        .replaceAll(
          RegExp(r'\brzp_(?:test|live)_[A-Za-z0-9]+\b', caseSensitive: false),
          '[redacted-key]',
        )
        .replaceAll(
          RegExp(r'\bBearer\s+\S+', caseSensitive: false),
          'Bearer [redacted]',
        )
        .replaceAll(
          RegExp(
            r'\b(?:api[_ -]?secret|key[_ -]?secret|secret|password|access[_ -]?token)\b\s*[:=]\s*[^,\s;]+',
            caseSensitive: false,
          ),
          '[redacted-credential]',
        );
    if (sanitized.length > 240) {
      sanitized = '${sanitized.substring(0, 240)}…';
    }
    return sanitized;
  }

  Future<Map<String, dynamic>> _verifyPayment({
    required String subscriptionId,
    required String paymentId,
    required String signature,
  }) async {
    final verifier = widget.verifySubscription;
    if (verifier != null) {
      return verifier(
        businessId: widget.business.id,
        subscriptionId: subscriptionId,
        paymentId: paymentId,
        signature: signature,
      );
    }
    final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('verifySubscription')
        .call({
          'businessId': widget.business.id,
          'subscriptionId': subscriptionId,
          'paymentId': paymentId,
          'signature': signature,
        });
    if (result.data is! Map) {
      throw StateError('The payment verification response was invalid.');
    }
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<Map<String, dynamic>> _refreshSubscriptionStatus(
    String subscriptionId,
  ) async {
    final refresher = widget.refreshSubscriptionStatus;
    if (refresher != null) {
      return refresher(
        businessId: widget.business.id,
        subscriptionId: subscriptionId,
      );
    }
    if (widget.createSubscription != null ||
        widget.loadSubscriptionStatus != null ||
        widget.verifySubscription != null) {
      return const {'active': false, 'retryable': false};
    }
    final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('refreshSubscriptionStatus')
        .call({
          'businessId': widget.business.id,
          'subscriptionId': subscriptionId,
        });
    if (result.data is! Map) {
      throw StateError('The subscription status response was invalid.');
    }
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<Map<String, dynamic>?> _loadSubscriptionStatus() async {
    final loader = widget.loadSubscriptionStatus;
    if (loader != null) {
      return loader(
        businessId: widget.business.id,
        subscriptionId: _pendingSubscriptionId,
      );
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    final subscriptions = await FirestoreRepository.instance
        .fetchCustomerSubscriptions(user.uid);
    for (final document in subscriptions) {
      final data = document.data;
      if (data['businessId'] == widget.business.id &&
          (_pendingSubscriptionId == null ||
              data['razorpaySubscriptionId'] == _pendingSubscriptionId)) {
        return data;
      }
    }
    return null;
  }

  bool _isVerifiedActive(Map<String, dynamic> status) {
    final paymentId = status['razorpayPaymentId'];
    final subscriptionId = status['razorpaySubscriptionId'];
    final expiry = _dateValue(status['expiresAt']);
    final membershipStatus = status['subscriptionStatus'];
    return status['businessId'] == widget.business.id &&
        status['paymentVerificationStatus'] == 'verified' &&
        paymentId is String &&
        paymentId.isNotEmpty &&
        subscriptionId is String &&
        subscriptionId.isNotEmpty &&
        (membershipStatus == 'active' ||
            membershipStatus == 'past_due' ||
            (membershipStatus == 'cancelled' &&
                status['cancelAtCycleEnd'] == true)) &&
        expiry != null &&
        expiry.isAfter(DateTime.now());
  }

  bool _isUnresolved(Map<String, dynamic> status) {
    if (status['creationId'] is String &&
        (status['creationId'] as String).isNotEmpty) {
      return true;
    }
    return status['subscriptionStatus'] == 'payment_pending' ||
        status['paymentStatus'] == 'pending' ||
        const [
          'pending',
          'authorization_verified',
        ].contains(status['paymentVerificationStatus']) ||
        const [
          'creating',
          'created',
          'authenticated',
          'pending',
          'active',
          'halted',
          'paused',
        ].contains(status['razorpaySubscriptionStatus']);
  }

  bool _canResumeCreatedSubscription(
    Map<String, dynamic> status,
    MembershipPlan selectedPlan,
  ) {
    bool hasReference(Object? value) =>
        value is String && value.trim().isNotEmpty;
    final expectedPlanId = widget.business.hasNestedPlans
        ? selectedPlan.id
        : selectedPlan.period.toLowerCase();
    return status['businessId'] == widget.business.id &&
        status['subscriptionStatus'] == 'payment_pending' &&
        status['paymentStatus'] == 'pending' &&
        status['paymentVerificationStatus'] == 'pending' &&
        status['razorpaySubscriptionStatus'] == 'created' &&
        hasReference(status['razorpaySubscriptionId']) &&
        !hasReference(status['razorpayPaymentId']) &&
        !hasReference(status['authorizationPaymentId']) &&
        status['creationId'] == null &&
        status['planId'] == expectedPlanId &&
        status['billingPeriod']?.toString().toLowerCase() ==
            selectedPlan.period.toLowerCase() &&
        status['amountPaise'] == selectedPlan.price * 100;
  }

  bool _isSafeToRetry(Map<String, dynamic> status) {
    if (status['paymentVerificationStatus'] == 'verified' ||
        status['paymentStatus'] == 'captured') {
      return false;
    }
    if (!const [
      'payment_failed',
      'expired',
      'cancelled',
    ].contains(status['subscriptionStatus'])) {
      return false;
    }
    if (status['paymentStatus'] == 'pending' ||
        const [
          'pending',
          'authorization_verified',
        ].contains(status['paymentVerificationStatus'])) {
      return false;
    }
    final subscriptionId = status['razorpaySubscriptionId'];
    if (subscriptionId is String &&
        subscriptionId.isNotEmpty &&
        !const [
          'failed',
          'cancelled',
          'completed',
        ].contains(status['razorpaySubscriptionStatus'])) {
      return false;
    }
    final nextRenewal = _dateValue(status['nextRenewalAt']);
    if (nextRenewal != null && nextRenewal.isAfter(DateTime.now())) {
      return false;
    }
    return status['creationId'] == null;
  }

  DateTime? _dateValue(Object? value) => switch (value) {
    Timestamp timestamp => timestamp.toDate(),
    DateTime date => date,
    String date => DateTime.tryParse(date),
    _ => null,
  };

  void _applySubscriptionStatus(
    Map<String, dynamic>? status, {
    required String unknownMessage,
  }) {
    if (status != null && _isVerifiedActive(status)) {
      _showSuccessfulResult(status['razorpayPaymentId'] as String);
      return;
    }
    if (status != null && _isSafeToRetry(status)) {
      if (status['subscriptionStatus'] == 'payment_failed' &&
          status['paymentStatus'] == 'failed' &&
          status['razorpaySubscriptionId'] == _pendingSubscriptionId &&
          _pendingSubscriptionId != null) {
        _showConfirmedPaymentFailure();
        return;
      }
      if (mounted) {
        setState(() {
          _paymentResult = MembershipPaymentResult.failed;
          _resultMessage = 'The backend confirmed that this payment failed and no subscription payment is still pending.';
          _paymentReference = null;
          _canRetryPayment = true;
        });
      }
      return;
    }
    _showPendingResult(unknownMessage);
  }

  Future<void> _checkPaymentStatus() async {
    if (_isCheckingStatus || _isVerifying) return;
    setState(() => _isCheckingStatus = true);
    try {
      final previousStatus = _pendingSubscriptionId == null
          ? await _loadSubscriptionStatus()
          : null;
      final previousSubscriptionId = previousStatus?['razorpaySubscriptionId'];
      final subscriptionId =
          _pendingSubscriptionId ??
          (previousSubscriptionId is String && previousSubscriptionId.isNotEmpty
              ? previousSubscriptionId
              : null);
      if (previousStatus != null && _isVerifiedActive(previousStatus)) {
        _showSuccessfulResult(previousStatus['razorpayPaymentId'] as String);
        return;
      }
      final paymentId = _pendingPaymentId;
      final signature = _pendingPaymentSignature;
      if (subscriptionId != null && paymentId != null && signature != null) {
        final result = await _verifyPayment(
          subscriptionId: subscriptionId,
          paymentId: paymentId,
          signature: signature,
        );
        if (result['active'] == true) {
          _showSuccessfulResult(paymentId);
          return;
        }
      }
      if (subscriptionId != null) {
        final refreshed = await _refreshSubscriptionStatus(subscriptionId);
        if (refreshed['active'] == true) {
          final refreshedPaymentId = refreshed['paymentId'];
          if (refreshedPaymentId is String && refreshedPaymentId.isNotEmpty) {
            _showSuccessfulResult(refreshedPaymentId);
            return;
          }
        }
        if (refreshed['retryable'] == true && refreshed['status'] != 'created') {
          if (_successDuringStatusCheck != null) return;
          if (refreshed['status'] == 'failed') {
            _showConfirmedPaymentFailure();
            return;
          }
          if (mounted) {
            setState(() {
              _paymentResult = MembershipPaymentResult.failed;
              _resultMessage = 'Razorpay confirmed that this attempt did not activate a membership. You can safely retry.';
              _canRetryPayment = true;
            });
          }
          return;
        }
      }
      final status = await _loadSubscriptionStatus();
      if (_successDuringStatusCheck != null) return;
      _applySubscriptionStatus(
        status,
        unknownMessage: 'The backend has not confirmed an active or safely retryable membership yet. Your Cart item is unchanged.',
      );
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry recurring payment status',
        ),
      );
      if (mounted && _successDuringStatusCheck == null) {
        setState(() {
          _paymentResult = MembershipPaymentResult.pending;
          _resultMessage = 'Payment status could not be confirmed. Your membership remains inactive; check again before retrying.';
          _canRetryPayment = false;
        });
      }
    } finally {
      if (mounted) setState(() => _isCheckingStatus = false);
      await _verifyDeferredCheckoutSuccess();
    }
  }

  void _showSuccessfulResult(String paymentId) {
    if (!mounted || _paymentResult == MembershipPaymentResult.successful) return;
    widget.onPaymentVerified?.call();
    setState(() {
      _paymentResult = MembershipPaymentResult.successful;
      _resultMessage = plan?.id == businessBasicPlanRecord.id
          ? 'Your subscription to ${business.name} is active.'
          : 'Your membership is active. The payment was confirmed by Subberry’s backend.';
      _paymentReference = paymentId;
      _canRetryPayment = false;
    });
  }

  void _showPendingResult(String message) {
    if (!mounted) return;
    setState(() {
      _paymentResult = MembershipPaymentResult.pending;
      _resultMessage = message;
      _canRetryPayment = false;
    });
  }

  void _showCheckoutStartFailure(String message) {
    if (!mounted) return;
    setState(() {
      _paymentResult = MembershipPaymentResult.failed;
      _resultMessage = message;
      _canRetryPayment = true;
    });
  }

  void _showConfirmedPaymentFailure() {
    if (!mounted || _paymentResult == MembershipPaymentResult.failed) return;
    const message = 'Your payment failed. You can safely try again.';
    setState(() {
      _paymentResult = MembershipPaymentResult.failed;
      _resultMessage = message;
      _paymentReference = null;
      _canRetryPayment = true;
    });
    if (ModalRoute.of(context)?.isCurrent != true) return;
    unawaited(_showPaymentFailureDialog(message));
  }

  Future<void> _showPaymentFailureDialog(String message) async {
    final retry = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Payment failed'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Go back'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
    if (mounted && retry == true) await _retryPayment();
  }

  Future<void> _retryPayment() async {
    if (!_canRetryPayment || _isStarting || _isCheckingStatus || _isVerifying ||
        _paymentResult == MembershipPaymentResult.successful) {
      return;
    }
    if (_pendingSubscriptionId != null && widget.createSubscription == null) {
      await _checkPaymentStatus();
      if (!mounted || !_canRetryPayment ||
          _paymentResult != MembershipPaymentResult.failed) {
        return;
      }
    }
    await _startSubscription();
  }

  void _returnToCartCheckout() {
    if (!widget.launchImmediately || !mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final selectedPlan = plan;
    final paymentResult = _paymentResult;
    if ((_isVerifying || _isCheckingStatus) &&
        paymentResult != MembershipPaymentResult.successful) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 18),
              Text('Verifying your payment…'),
            ],
          ),
        ),
      );
    }
    if (paymentResult != null && selectedPlan != null) {
      return MembershipPaymentResultScreen(
        isBasicSubscription: selectedPlan.id == businessBasicPlanRecord.id,
        result: paymentResult,
        businessName: business.name,
        planName: selectedPlan.name,
        amountInr: selectedPlan.price,
        message: _resultMessage ?? '',
        paymentReference: _paymentReference,
        checkingStatus: _isCheckingStatus,
        canRetry: _canRetryPayment,
        onViewSubscriptions: widget.onViewMySubscriptions,
        onContinueShopping: selectedPlan.id == businessBasicPlanRecord.id
            ? () => Navigator.of(context).popUntil((route) => route.isFirst)
            : widget.onContinueShopping ??
                  () =>
                      Navigator.of(context).popUntil((route) => route.isFirst),
        onRetry: _retryPayment,
        onCheckStatus: _checkPaymentStatus,
        onBackToCheckout: () => Navigator.of(context).maybePop(),
      );
    }
    if (widget.launchImmediately) {
      return Scaffold(
        backgroundColor: const Color(0xFFF4F5FA),
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 18),
                Text(
                  'Opening secure Razorpay checkout…',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 7),
                const Text(
                  'Your membership activates only after payment verification.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(17, 8, 22, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back to plans',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                    style: IconButton.styleFrom(
                      foregroundColor: SubberryColors.aubergine,
                      backgroundColor: SubberryColors.paper,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const BrandLockup(compact: true),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'PAYMENT OPTIONS',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: SubberryColors.muted,
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.05,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
                children: [
                  Text(
                    'SECURE CHECKOUT',
                    style: TextStyle(
                      color: SubberryColors.berry,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Choose how\nyou’d like to pay.',
                    style: Theme.of(context).textTheme.headlineLarge
                        ?.copyWith(fontSize: 30, height: 1.08),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your payment is processed securely by Razorpay. Available methods depend on your account, device and test-mode support.',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontSize: 11),
                  ),
                  const SizedBox(height: 19),
                  if (selectedPlan == null)
                    _UnavailablePlanCard(business: business)
                  else ...[
                    _SelectedPlanCard(business: business, plan: selectedPlan),
                    const SizedBox(height: 14),
                    _OrderSummary(plan: selectedPlan),
                  ],
                  const SizedBox(height: 22),
                  const _PaymentMethodsHeading(
                    title: 'Recommended UPI payments',
                    subtitle: 'Use any supported UPI app for AutoPay',
                  ),
                  const SizedBox(height: 10),
                  const _PaymentMethodCard(
                    icon: Icons.qr_code_2_rounded,
                    title: 'UPI apps',
                    subtitle: 'Supported apps appear in Razorpay Checkout.',
                    child: _UpiProviderBadges(),
                  ),
                  const SizedBox(height: 12),
                  const _PaymentMethodCard(
                    icon: Icons.credit_card_rounded,
                    title: 'Credit and debit cards',
                    subtitle:
                        'Card availability is confirmed in Razorpay Checkout.',
                  ),
                  const SizedBox(height: 12),
                  const _PaymentMethodCard(
                    icon: Icons.account_balance_rounded,
                    title: 'Bank payment methods',
                    subtitle: 'Netbanking mandate, where supported for subscriptions.',
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: SubberryColors.lavender,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 16,
                          color: SubberryColors.berry,
                        ),
                        SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'Payment details are entered only in Razorpay’s secure checkout. Your membership activates after payment verification.',
                            style: TextStyle(
                              color: SubberryColors.aubergine,
                              fontSize: 10,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (selectedPlan != null)
                    Text(
                      selectedPlan.id == businessBasicPlanRecord.id
                          ? 'Pay ₹100 for one month. Renew manually after your subscription expires.'
                          : selectedPlan.period.toLowerCase() == 'monthly' &&
                                selectedPlan.price == 299
                          ? 'Pay ₹299 for one month. Renew manually after your membership expires.'
                          : 'This plan renews automatically every ${selectedPlan.period.toLowerCase()}. Membership activates after payment verification. Cancel before the next renewal to stop future charges.',
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontSize: 10),
                    ),
                ],
              ),
            ),
            _ConfirmBar(
              amount: selectedPlan?.price,
              onTap: selectedPlan == null || _isStarting
                  ? null
                  : _startSubscription,
            ),
          ],
        ),
      ),
    );
  }
}

class _UnavailablePlanCard extends StatelessWidget {
  const _UnavailablePlanCard({required this.business});

  final Business business;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: SubberryColors.lavender,
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.info_outline_rounded,
              color: SubberryColors.berry,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Plan unavailable',
                  style: TextStyle(
                    color: SubberryColors.aubergine,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'There is no eligible active plan for ${business.name}. Payment is disabled until a valid plan is available.',
                  style: const TextStyle(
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

class _SelectedPlanCard extends StatelessWidget {
  const _SelectedPlanCard({required this.business, required this.plan});

  final Business business;
  final MembershipPlan plan;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF55315D), Color(0xFF2D1938), Color(0xFF28142F)],
        ),
        boxShadow: [
          BoxShadow(
            color: SubberryColors.berry.withValues(alpha: .16),
            blurRadius: 20,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -2,
            top: -20,
            child: Container(
              width: 85,
              height: 85,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: .09),
                  width: 15,
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const BerryMark(size: 28, light: true),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      business.name.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .74),
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: SubberryColors.gold.withValues(alpha: .16),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      plan.period.toUpperCase(),
                      style: const TextStyle(
                        color: SubberryColors.gold,
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        letterSpacing: .8,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              Text(
                plan.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.55,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${plan.duration} of good things, starting today.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: .72),
                  fontSize: 10,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(
                    Icons.star_rounded,
                    color: SubberryColors.gold,
                    size: 16,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Member at ${business.name}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '₹${plan.price}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.3,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PaymentMethodsHeading extends StatelessWidget {
  const _PaymentMethodsHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(color: SubberryColors.aubergine, fontSize: 14),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 10),
        ),
      ],
    );
  }
}

class _PaymentMethodCard extends StatelessWidget {
  const _PaymentMethodCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: SubberryColors.lavender,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: SubberryColors.berry, size: 19),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: SubberryColors.aubergine,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: SubberryColors.muted,
                        fontSize: 9,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (child != null) ...[const SizedBox(height: 13), child!],
        ],
      ),
    );
  }
}

class _UpiProviderBadges extends StatelessWidget {
  const _UpiProviderBadges();

  @override
  Widget build(BuildContext context) {
    return const Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        _UpiProviderBadge(
          name: 'Google Pay',
          color: Color(0xFF4285F4),
          icon: Icons.circle,
          useGoogleMark: true,
        ),
        _UpiProviderBadge(
          name: 'PhonePe',
          color: Color(0xFF5F259F),
          icon: Icons.phone_android_rounded,
        ),
        _UpiProviderBadge(
          name: 'Paytm UPI',
          color: Color(0xFF00A9E0),
          icon: Icons.account_balance_rounded,
        ),
        _UpiProviderBadge(
          name: 'BHIM UPI',
          color: Color(0xFFF28C28),
          icon: Icons.currency_rupee_rounded,
        ),
      ],
    );
  }
}

class _UpiProviderBadge extends StatelessWidget {
  const _UpiProviderBadge({
    required this.name,
    required this.color,
    required this.icon,
    this.useGoogleMark = false,
  });

  final String name;
  final Color color;
  final IconData icon;
  final bool useGoogleMark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: SubberryColors.canvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (useGoogleMark)
            Image.asset('assets/brand/google_g.png', width: 15, height: 15)
          else
            Icon(icon, color: color, size: 15),
          const SizedBox(width: 5),
          Text(
            name,
            style: const TextStyle(
              color: SubberryColors.ink,
              fontSize: 9,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderSummary extends StatelessWidget {
  const _OrderSummary({required this.plan});

  final MembershipPlan plan;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 13),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Column(
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'ORDER SUMMARY',
              style: TextStyle(
                color: SubberryColors.muted,
                fontSize: 8,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
          const SizedBox(height: 13),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${plan.name} · ${plan.duration}',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              Text(
                '₹${plan.price}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 11),
            child: Divider(height: 1, color: SubberryColors.line),
          ),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Due today',
                  style: TextStyle(
                    color: SubberryColors.aubergine,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '₹${plan.price}',
                style: const TextStyle(
                  color: SubberryColors.aubergine,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConfirmBar extends StatelessWidget {
  const _ConfirmBar({required this.amount, required this.onTap});

  final int? amount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 11, 22, 9),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        boxShadow: [
          BoxShadow(
            color: SubberryColors.aubergine.withValues(alpha: .07),
            blurRadius: 18,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 50,
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: onTap,
            style: FilledButton.styleFrom(
              backgroundColor: SubberryColors.aubergine,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.lock_rounded, size: 16),
            label: Text(
              amount == null
                  ? 'Plan unavailable'
                  : 'Continue securely · ₹$amount',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }
}

class DemoPurchaseSuccessScreen extends StatefulWidget {
  const DemoPurchaseSuccessScreen({
    super.key,
    required this.business,
    required this.plan,
  });

  final Business business;
  final MembershipPlan plan;

  @override
  State<DemoPurchaseSuccessScreen> createState() =>
      _DemoPurchaseSuccessScreenState();
}

class _DemoPurchaseSuccessScreenState extends State<DemoPurchaseSuccessScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _scale = CurvedAnimation(parent: _controller, curve: Curves.easeOutBack);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _returnToApp() {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 22, 26, 20),
          child: Column(
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: BrandLockup(compact: true),
              ),
              const Spacer(),
              ScaleTransition(
                scale: _scale,
                child: Container(
                  width: 118,
                  height: 118,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFFF0E8F2),
                        Color(0xFFD8C2DF),
                        Color(0xFFB88CBE),
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: SubberryColors.berry.withValues(alpha: .16),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: const Center(child: BerryMark(size: 68)),
                ),
              ),
              const SizedBox(height: 27),
              Text(
                'You’re on\nthe list.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineLarge
                    ?.copyWith(fontSize: 37, height: 1.08),
              ),
              const SizedBox(height: 12),
              Text(
                'Your ${widget.plan.period.toLowerCase()} ${widget.plan.name} membership at ${widget.business.name} is ready for its first lovely visit.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontSize: 13, height: 1.55),
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F0E9),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      size: 15,
                      color: Color(0xFF628C73),
                    ),
                    SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Demo success · no payment was made',
                        style: TextStyle(
                          color: Color(0xFF446C53),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              SizedBox(
                height: 52,
                width: double.infinity,
                child: FilledButton(
                  onPressed: _returnToApp,
                  style: FilledButton.styleFrom(
                    backgroundColor: SubberryColors.aubergine,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(17),
                    ),
                  ),
                  child: const Text(
                    'Back to Subberry',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
