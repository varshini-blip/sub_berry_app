import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../data/cart_test_membership_plans.dart';
import 'firestore_repository.dart';

typedef CustomerSubscriptionsStreamBuilder =
    Stream<List<FirestoreDocument>> Function(String customerId);

enum MembershipEligibilityStatus {
  eligible,
  activeMembership,
  paymentPending,
  checking,
  unavailable,
}

enum DemoMembershipEligibilityFixture {
  noExistingMembership,
  activeMonthlyMembership,
  activeYearlyMembership,
  expiredMembership,
  paymentAwaitingVerification,
  cancelledWithRemainingValidity,
}

extension DemoMembershipEligibilityFixtureLabel
    on DemoMembershipEligibilityFixture {
  String get label => switch (this) {
    DemoMembershipEligibilityFixture.noExistingMembership =>
      'No existing membership',
    DemoMembershipEligibilityFixture.activeMonthlyMembership =>
      'Active monthly membership',
    DemoMembershipEligibilityFixture.activeYearlyMembership =>
      'Active yearly membership',
    DemoMembershipEligibilityFixture.expiredMembership => 'Expired membership',
    DemoMembershipEligibilityFixture.paymentAwaitingVerification =>
      'Payment awaiting verification',
    DemoMembershipEligibilityFixture.cancelledWithRemainingValidity =>
      'Cancelled with paid validity remaining',
  };
}

class DemoMembershipEligibilityFixtures extends ChangeNotifier {
  DemoMembershipEligibilityFixtures({bool? debugBuild, bool? testModeEnabled})
    : _debugBuild = debugBuild ?? kDebugMode,
      _testModeEnabled = testModeEnabled ?? isCartTestModeEnabled;

  static final instance = DemoMembershipEligibilityFixtures();

  final bool _debugBuild;
  final bool _testModeEnabled;
  final Map<String, DemoMembershipEligibilityFixture> _fixtures = {};

  bool get enabled => _debugBuild && _testModeEnabled;

  DemoMembershipEligibilityFixture fixtureFor(String businessId) =>
      _fixtures[businessId] ??
      DemoMembershipEligibilityFixture.noExistingMembership;

  void setFixture(String businessId, DemoMembershipEligibilityFixture fixture) {
    if (!enabled || !isCartTestBusiness(businessId)) return;
    if (fixture == DemoMembershipEligibilityFixture.noExistingMembership) {
      _fixtures.remove(businessId);
    } else {
      _fixtures[businessId] = fixture;
    }
    notifyListeners();
  }

  void clearFixture(String businessId) {
    if (_fixtures.remove(businessId) != null) notifyListeners();
  }

  MembershipEligibilityResult resultFor(String businessId, {DateTime? now}) {
    if (!enabled || !isCartTestBusiness(businessId)) {
      return MembershipEligibilityResult.eligible();
    }
    final fixture = fixtureFor(businessId);
    final currentTime = now ?? DateTime.now();
    final period = switch (fixture) {
      DemoMembershipEligibilityFixture.activeMonthlyMembership ||
      DemoMembershipEligibilityFixture.cancelledWithRemainingValidity =>
        'monthly',
      DemoMembershipEligibilityFixture.activeYearlyMembership => 'yearly',
      _ => null,
    };
    final plan = period == null
        ? null
        : cartTestPlanRecordsFor(businessId).where((record) {
            return record['billingPeriod'] == period;
          }).firstOrNull;
    final expiresAt = period == null
        ? null
        : currentTime.add(Duration(days: period == 'monthly' ? 30 : 365));
    final membership = period == null
        ? null
        : ExistingBusinessMembership(
            businessId: businessId,
            businessName: 'Demo business',
            planName: plan?['name']?.toString() ?? 'Demo membership',
            billingPeriod: period,
            priceInr: plan?['pricePaise'] is num
                ? ((plan!['pricePaise'] as num) / 100).round()
                : null,
            statusLabel:
                fixture ==
                    DemoMembershipEligibilityFixture
                        .cancelledWithRemainingValidity
                ? 'Cancelled · valid through ${_formatDate(expiresAt!)}'
                : 'Active',
            expiresAt: expiresAt,
          );

    return switch (fixture) {
      DemoMembershipEligibilityFixture.noExistingMembership ||
      DemoMembershipEligibilityFixture.expiredMembership =>
        MembershipEligibilityResult.eligible(),
      DemoMembershipEligibilityFixture.paymentAwaitingVerification =>
        MembershipEligibilityResult.paymentPending(
          businessId: businessId,
          message: 'A membership payment for this business is awaiting verification. Resolve it before trying again.',
        ),
      DemoMembershipEligibilityFixture.activeMonthlyMembership ||
      DemoMembershipEligibilityFixture.activeYearlyMembership ||
      DemoMembershipEligibilityFixture.cancelledWithRemainingValidity =>
        MembershipEligibilityResult.active(
          membership: membership!,
          businessId: businessId,
        ),
    };
  }
}

class ExistingBusinessMembership {
  const ExistingBusinessMembership({
    required this.businessId,
    required this.businessName,
    required this.planName,
    required this.billingPeriod,
    required this.priceInr,
    required this.statusLabel,
    required this.expiresAt,
  });

  final String businessId;
  final String businessName;
  final String planName;
  final String billingPeriod;
  final int? priceInr;
  final String statusLabel;
  final DateTime? expiresAt;

  static ExistingBusinessMembership? fromDocument(
    FirestoreDocument document, {
    DateTime? now,
  }) {
    final data = document.data;
    final businessId = data['businessId'];
    if (businessId is! String || businessId.trim().isEmpty) return null;
    final period = data['billingPeriod']?.toString() ?? '';
    final expiry = _membershipDate(data['expiresAt']);
    final priceInr = data['amountInr'];
    final amountPaise = data['amountPaise'];
    return ExistingBusinessMembership(
      businessId: businessId,
      businessName: data['businessName']?.toString() ?? 'Business',
      planName: data['planName']?.toString() ?? 'Business membership',
      billingPeriod: period,
      priceInr: priceInr is num
          ? priceInr.round()
          : amountPaise is num
          ? (amountPaise / 100).round()
          : null,
      statusLabel: _membershipStatusLabel(data, expiry, now ?? DateTime.now()),
      expiresAt: expiry,
    );
  }
}

class MembershipEligibilityResult {
  const MembershipEligibilityResult._({
    required this.status,
    required this.businessId,
    this.membership,
    this.message,
  });

  factory MembershipEligibilityResult.eligible() =>
      const MembershipEligibilityResult._(
        status: MembershipEligibilityStatus.eligible,
        businessId: '',
      );

  factory MembershipEligibilityResult.checking(String businessId) =>
      MembershipEligibilityResult._(
        status: MembershipEligibilityStatus.checking,
        businessId: businessId,
        message: 'Checking membership eligibility...',
      );

  factory MembershipEligibilityResult.unavailable(
    String businessId, {
    String? message,
  }) => MembershipEligibilityResult._(
    status: MembershipEligibilityStatus.unavailable,
    businessId: businessId,
    message: message ?? 'Membership status could not be verified. Check your connection and retry.',
  );

  factory MembershipEligibilityResult.active({
    required ExistingBusinessMembership membership,
    required String businessId,
  }) => MembershipEligibilityResult._(
    status: MembershipEligibilityStatus.activeMembership,
    businessId: businessId,
    membership: membership,
    message: 'You already have an active membership with this business. You can select a new plan after your current membership expires.',
  );

  factory MembershipEligibilityResult.paymentPending({
    required String businessId,
    String? message,
    ExistingBusinessMembership? membership,
  }) => MembershipEligibilityResult._(
    status: MembershipEligibilityStatus.paymentPending,
    businessId: businessId,
    membership: membership,
    message: message ?? 'A payment or membership update for this business is awaiting verification. Resolve it before trying again.',
  );

  final MembershipEligibilityStatus status;
  final String businessId;
  final ExistingBusinessMembership? membership;
  final String? message;

  bool get canPurchase => status == MembershipEligibilityStatus.eligible;
}

class MembershipEligibilityController extends ChangeNotifier {
  MembershipEligibilityController({
    required this.customerId,
    required this.streamBuilder,
    DemoMembershipEligibilityFixtures? demoFixtures,
  }) : _demoFixtures =
           demoFixtures ?? DemoMembershipEligibilityFixtures.instance {
    _demoFixtures.addListener(_onFixturesChanged);
    _listen();
  }

  final String? customerId;
  final CustomerSubscriptionsStreamBuilder? streamBuilder;
  final DemoMembershipEligibilityFixtures _demoFixtures;
  StreamSubscription<List<FirestoreDocument>>? _subscription;
  List<FirestoreDocument> _documents = const [];
  Object? _error;
  bool _isLoading = false;
  bool _disposed = false;

  bool get isConfigured => streamBuilder != null;
  bool get isLoading => _isLoading;
  Object? get error => _error;

  void _listen() {
    final builder = streamBuilder;
    if (builder == null) return;
    final uid = customerId?.trim();
    if (uid == null || uid.isEmpty) {
      _error = StateError('Sign in to verify membership eligibility.');
      return;
    }
    _isLoading = true;
    try {
      _subscription = builder(uid)
          .timeout(const Duration(seconds: 15), onTimeout: (sink) {
            if (_isLoading) sink.addError(TimeoutException('Loading membership status'));
          })
          .listen(
            (documents) {
              if (_disposed) return;
              _documents = List.unmodifiable(documents);
              _error = null;
              _isLoading = false;
              notifyListeners();
            },
            onError: (Object error, StackTrace stackTrace) {
              if (_disposed) return;
              _error = error;
              _isLoading = false;
              notifyListeners();
            },
            onDone: () {
              if (_disposed || !_isLoading) return;
              _error = StateError(
                'The membership status stream ended before returning data.',
              );
              _isLoading = false;
              notifyListeners();
            },
          );
    } on Object catch (error) {
      _error = error;
      _isLoading = false;
    }
  }

  void retry() {
    if (streamBuilder == null || _disposed) return;
    unawaited(_subscription?.cancel());
    _documents = const [];
    _error = null;
    _isLoading = false;
    _listen();
    notifyListeners();
  }

  MembershipEligibilityResult resultFor(
    String businessId, {
    bool isDemoBusiness = false,
    String? selectedPlanId,
    String? selectedBillingPeriod,
    int? selectedAmountPaise,
    DateTime? now,
  }) {
    if (isConfigured) {
      if (customerId == null || customerId!.trim().isEmpty) {
        return MembershipEligibilityResult.unavailable(
          businessId,
          message: 'Sign in to verify membership eligibility.',
        );
      }
      if (_isLoading) return MembershipEligibilityResult.checking(businessId);
      if (_error != null) {
        return MembershipEligibilityResult.unavailable(businessId);
      }
      final backendResult = evaluateMembershipEligibility(
        documents: _documents,
        customerId: customerId!,
        businessId: businessId,
        selectedPlanId: selectedPlanId,
        selectedBillingPeriod: selectedBillingPeriod,
        selectedAmountPaise: selectedAmountPaise,
        now: now,
      );
      if (!backendResult.canPurchase) return backendResult;
    }
    if (isDemoBusiness && _demoFixtures.enabled) {
      final fixtureResult = _demoFixtures.resultFor(businessId, now: now);
      if (!fixtureResult.canPurchase) return fixtureResult;
    }
    return MembershipEligibilityResult.eligible();
  }

  void _onFixturesChanged() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _demoFixtures.removeListener(_onFixturesChanged);
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

MembershipEligibilityResult evaluateMembershipEligibility({
  required List<FirestoreDocument> documents,
  required String customerId,
  required String businessId,
  String? selectedPlanId,
  String? selectedBillingPeriod,
  int? selectedAmountPaise,
  DateTime? now,
}) {
  final currentTime = now ?? DateTime.now();
  final matching = documents.where((document) {
    final data = document.data;
    return data['businessId'] == businessId;
  });

  for (final document in matching) {
    final data = document.data;
    final recordCustomerId = data['customerId'];
    if (recordCustomerId is String && recordCustomerId != customerId) {
      return MembershipEligibilityResult.unavailable(
        businessId,
        message: 'Membership data could not be verified for this account. Retry before continuing.',
      );
    }

    final expiry = _membershipDate(data['expiresAt']);
    final rawStatus = data['subscriptionStatus']?.toString().toLowerCase();
    final paymentStatus = data['paymentStatus']?.toString().toLowerCase();
    final verificationStatus = data['paymentVerificationStatus']
        ?.toString()
        .toLowerCase();
    final razorpayStatus = data['razorpaySubscriptionStatus']
        ?.toString()
        .toLowerCase();
    final membership = ExistingBusinessMembership.fromDocument(
      document,
      now: currentTime,
    );
    if (membership != null &&
        hasActiveBusinessMembership(data, businessId, currentTime)) {
      return MembershipEligibilityResult.active(
        membership: membership,
        businessId: businessId,
      );
    }
    final resumableCreatedSubscription =
        _isResumableCreatedSubscription(
          data,
          selectedPlanId: selectedPlanId,
          selectedBillingPeriod: selectedBillingPeriod,
          selectedAmountPaise: selectedAmountPaise,
        );

    if (paymentStatus == 'pending' ||
        verificationStatus == 'pending' ||
        verificationStatus == 'authorization_verified' ||
        ['created', 'authenticated', 'pending'].contains(razorpayStatus)) {
      if (resumableCreatedSubscription) continue;
      return MembershipEligibilityResult.paymentPending(
        businessId: businessId,
        membership: membership,
      );
    }

    switch (rawStatus) {
      case 'active':
      case 'past_due':
        final verified =
            verificationStatus == 'verified' &&
            data['razorpayPaymentId'] is String &&
            (data['razorpayPaymentId'] as String).isNotEmpty;
        if (!verified || expiry == null) {
          return MembershipEligibilityResult.paymentPending(
            businessId: businessId,
            membership: membership,
          );
        }
        if (expiry.isAfter(currentTime)) {
          return MembershipEligibilityResult.active(
            membership: membership!,
            businessId: businessId,
          );
        }
        if (rawStatus == 'past_due' || razorpayStatus == 'active') {
          return MembershipEligibilityResult.paymentPending(
            businessId: businessId,
            membership: membership,
            message: 'The previous membership has expired, but its renewal status is still unresolved. Retry after the status is updated.',
          );
        }
        break;
      case 'cancelled':
        if (expiry == null) {
          final confirmedUnpaidCancellation =
              razorpayStatus == 'cancelled' &&
              paymentStatus == 'failed' &&
              verificationStatus == 'failed' &&
              data['razorpayPaymentId'] == null;
          if (!confirmedUnpaidCancellation) {
            return MembershipEligibilityResult.paymentPending(
              businessId: businessId,
              membership: membership,
            );
          }
          break;
        }
        if (expiry.isAfter(currentTime)) {
          final verified =
              verificationStatus == 'verified' &&
              data['razorpayPaymentId'] is String &&
              (data['razorpayPaymentId'] as String).isNotEmpty;
          if (!verified) {
            return MembershipEligibilityResult.paymentPending(
              businessId: businessId,
              membership: membership,
            );
          }
          return MembershipEligibilityResult.active(
            membership: membership!,
            businessId: businessId,
          );
        }
        if (razorpayStatus == 'active') {
          return MembershipEligibilityResult.paymentPending(
            businessId: businessId,
            membership: membership,
          );
        }
        break;
      case 'expired':
      case 'completed':
      case 'payment_failed':
        if (razorpayStatus == 'active' || razorpayStatus == 'pending') {
          return MembershipEligibilityResult.paymentPending(
            businessId: businessId,
            membership: membership,
          );
        }
        break;
      case 'payment_pending':
      case 'pending':
      case 'creating':
      case 'authorized':
      case null:
      default:
        if (resumableCreatedSubscription) break;
        return MembershipEligibilityResult.paymentPending(
          businessId: businessId,
          membership: membership,
        );
    }
  }

  return MembershipEligibilityResult.eligible();
}

bool _isResumableCreatedSubscription(
  Map<String, dynamic> data, {
  required String? selectedPlanId,
  required String? selectedBillingPeriod,
  required int? selectedAmountPaise,
}) {
  bool hasReference(Object? value) =>
      value is String && value.trim().isNotEmpty;

  return selectedPlanId != null &&
      selectedBillingPeriod != null &&
      selectedAmountPaise != null &&
      data['subscriptionStatus'] == 'payment_pending' &&
      data['paymentStatus'] == 'pending' &&
      data['paymentVerificationStatus'] == 'pending' &&
      data['razorpaySubscriptionStatus'] == 'created' &&
      hasReference(data['razorpaySubscriptionId']) &&
      !hasReference(data['razorpayPaymentId']) &&
      !hasReference(data['authorizationPaymentId']) &&
      data['creationId'] == null &&
      data['planId'] == selectedPlanId &&
      data['billingPeriod']?.toString().toLowerCase() ==
          selectedBillingPeriod.toLowerCase() &&
      data['amountPaise'] == selectedAmountPaise;
}

DateTime? _membershipDate(Object? value) => switch (value) {
  Timestamp timestamp => timestamp.toDate(),
  DateTime date => date,
  String text => DateTime.tryParse(text),
  _ => null,
};

String _membershipStatusLabel(
  Map<String, dynamic> data,
  DateTime? expiresAt,
  DateTime now,
) {
  final status = data['subscriptionStatus']?.toString().toLowerCase();
  if (status == 'active' || status == 'past_due') {
    return status == 'past_due' ? 'Payment issue' : 'Active';
  }
  if (status == 'payment_pending' ||
      data['paymentVerificationStatus'] == 'pending' ||
      data['paymentVerificationStatus'] == 'authorization_verified') {
    return 'Awaiting verification';
  }
  if (status == 'cancelled') {
    return expiresAt?.isAfter(now) == true
        ? 'Cancelled · validity remains'
        : 'Cancelled';
  }
  if (status == 'expired' || status == 'completed') return 'Expired';
  return status ?? 'Status unavailable';
}

String _formatDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';
