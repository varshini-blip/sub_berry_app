import 'package:flutter_test/flutter_test.dart';
import 'package:sub_berry_app/services/firestore_repository.dart';

void main() {
  final verifiedMembership = {
    'planId': 'basic',
    'everActivated': true,
    'paymentMethod': 'razorpay',
    'paymentVerificationStatus': 'verified',
    'razorpayOrderId': 'order',
    'razorpayPaymentId': 'payment',
    'subscriptionStatus': 'active',
    'expiresAt': DateTime(2030, 1, 1),
  };

  test('business discounts require a verified membership for that business', () {
    final now = DateTime(2026, 12, 1);
    final membership = {
      ...verifiedMembership,
      'businessId': 'business-a',
      'razorpaySubscriptionId': 'sub_1',
    };
    expect(hasActiveBusinessMembership(membership, 'business-a', now), isTrue);
    expect(hasActiveBusinessMembership(membership, 'business-b', now), isFalse);
    expect(
      hasActiveBusinessMembership(verifiedMembership, 'business-a', now),
      isFalse,
    );
    expect(
      hasActiveBusinessMembership(membership, 'business-a', DateTime(2030)),
      isFalse,
    );
  });

  test('only a verified Basic payment grants access before expiry', () {
    expect(isActiveBasicMembership(verifiedMembership), isTrue);
    expect(
      isActiveBasicMembership({
        ...verifiedMembership,
        'razorpayOrderId': null,
        'razorpayQrCodeId': 'qr_1',
      }),
      isTrue,
    );
    expect(
      isActiveBasicMembership({
        ...verifiedMembership,
        'planId': 'business-monthly',
        'subscriptionStatus': 'active',
      }),
      isFalse,
    );
    expect(
      isActiveBasicMembership({
        ...verifiedMembership,
        'planId': 'basic',
        'subscriptionStatus': 'expired',
        'expiresAt': DateTime(2020, 1, 1),
      }),
      isFalse,
    );
    expect(
      isActiveBasicMembership({
        ...verifiedMembership,
        'expiresAt': DateTime(2020, 1, 1),
      }),
      isFalse,
    );
    expect(
      isActiveBasicMembership({
        'planId': 'basic',
        'subscriptionStatus': 'active',
        'everActivated': true,
        'paymentVerificationStatus': 'pending',
        'razorpayOrderId': 'order',
        'razorpayPaymentId': 'payment',
      }),
      isFalse,
    );
  });

  test('legacy dummy payment records do not grant membership', () {
    expect(
      isActiveBasicMembership({
        'planId': 'basic',
        'subscriptionStatus': 'active',
        'everActivated': true,
        'paymentMethod': 'dummy',
        'paymentStatus': 'succeeded',
        'paymentVerificationStatus': 'dummy_confirmed',
        'dummyOrderId': 'dummy_order_1',
        'dummyPaymentId': 'dummy_payment_1',
        'expiresAt': DateTime(2030, 1, 1),
      }),
      isFalse,
    );
    expect(
      isActiveBasicMembership({
        'planId': 'basic',
        'subscriptionStatus': 'active',
        'everActivated': true,
        'paymentMethod': 'dummy',
        'paymentStatus': 'succeeded',
        'paymentVerificationStatus': 'pending',
        'dummyOrderId': 'dummy_order_1',
        'dummyPaymentId': 'dummy_payment_1',
        'expiresAt': DateTime(2030, 1, 1),
      }),
      isFalse,
    );
  });
}
