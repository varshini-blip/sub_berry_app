import 'package:flutter_test/flutter_test.dart';
import 'package:sub_berry_app/data/mock_data.dart';
import 'package:sub_berry_app/models/business_access.dart';
import 'package:sub_berry_app/models/business_management.dart';
import 'package:sub_berry_app/services/firestore_repository.dart';

void main() {
  test(
    'level-up requires four distinct qualifying payments within one window',
    () {
      Map<String, dynamic> payment(
        String customer,
        String day, [
        Map<String, Object> overrides = const {},
      ]) => {
        'customerId': customer,
        'businessId': 'business-1',
        'status': 'captured',
        'paymentVerificationStatus': 'verified',
        'amountPaise': 50000,
        'createdAt': '2025-${day}T12:00:00Z',
        ...overrides,
      };

      final counts = membershipLevelUpPurchaseCounts(
        businessId: 'business-1',
        terms: (
          basePricePaise: 29950,
          validity: (value: 1, unit: MembershipDurationUnit.years),
          minimumPurchases: 4,
          levelUpPeriod: (value: 1, unit: MembershipDurationUnit.months),
          minimumBillPaise: 50000,
          expiryRule: null,
          failureRule: null,
        ),
        transactions: {
          'a0': payment('alice', '01-01'),
          'a1': payment('alice', '01-31'),
          'a2': payment('alice', '02-10'),
          'a3': payment('alice', '02-20'),
          'a4': payment('alice', '02-28'),
          'b1': payment('bob', '01-31', {'paymentId': 'bob-payment-1'}),
          'b1-duplicate': payment('bob', '01-31', {
            'paymentId': 'bob-payment-1',
          }),
          'b2': payment('bob', '02-10'),
          'b3': payment('bob', '02-20'),
          'b4-late': payment('bob', '02-28', {
            'createdAt': '2025-02-28T12:00:01Z',
          }),
          'b5-small': payment('bob', '02-26', {'amountPaise': 49999}),
          'b6-refunded': payment('bob', '02-26', {'amountRefundedPaise': 1}),
          'b7-pending': payment('bob', '02-26', {
            'paymentVerificationStatus': 'pending',
          }),
          'b8-subscription': payment('bob', '02-26', {
            'type': 'merchant_subscription',
          }),
          'b9-other-business': payment('bob', '02-26', {
            'businessId': 'another',
          }),
        },
      );

      expect(counts, {'alice': 4, 'bob': 3});
    },
  );

  test(
    'existing membership validity and level-up periods keep their units',
    () {
      const data = {
        'planType': purchaseMembershipPlanType,
        'basePricePaise': 29950,
        'validityYears': 1,
        'minimumPurchases': 2,
        'levelUpPeriodDays': 90,
        'minimumBillPaise': 50000,
      };
      final plan = BusinessMembershipPlan.fromFirestore(
        id: 'existing-membership',
        data: data,
      );

      expect(plan.isPurchaseMembership, isTrue);
      expect(plan.levelUpTerms?.validity, (
        value: 1,
        unit: MembershipDurationUnit.years,
      ));
      expect(plan.levelUpTerms?.levelUpPeriod, (
        value: 90,
        unit: MembershipDurationUnit.days,
      ));
      expect(plan.levelUpTerms?.expiryRule, isNull);
      expect(plan.levelUpTerms?.failureRule, isNull);

      final previousReset = BusinessMembershipPlan.fromFirestore(
        id: plan.id,
        data: {...data, 'failureRule': 'resetProgress'},
      );
      expect(
        previousReset.levelUpTerms?.failureRule,
        LevelUpFailureRule.returnToPreviousLevel,
      );
      expect(
        previousReset.toFirestore()['failureRule'],
        'returnToPreviousLevel',
      );
    },
  );

  test('membership discount rules round-trip through Firestore', () {
    final plan = BusinessMembershipPlan.purchaseMembership(
      name: 'Membership',
      enabled: true,
      branches: const ['Hyderabad'],
      discountTerms: (
        basePricePaise: 19900,
        validity: (value: 1, unit: MembershipDurationUnit.years),
        minimumBillPaise: 50000,
        startingDiscountPercent: 5,
        maximumDiscountPercent: 20,
        discountIncreasePercent: 2,
        qualifyingPurchasesPerIncrease: 1,
        inactivityPeriodDays: 30,
        discountDecreasePercent: 2,
      ),
    );

    final saved = plan.toFirestore();
    final restored = BusinessMembershipPlan.fromFirestore(
      id: 'membership',
      data: saved,
    );

    expect(restored.isPurchaseMembership, isTrue);
    expect(restored.discountTerms, plan.discountTerms);
    expect(saved.containsKey('maximumDiscountAmountPaise'), isFalse);
  });

  test('Business Firestore mapping keeps shared fields and UI defaults', () {
    final business = Business.fromFirestore(
      id: 'oro-coffee',
      data: {
        'name': 'Oro Coffee House',
        'category': 'SPECIALTY COFFEE',
        'rating': 4.9,
        'offer': '2× points this week',
        'monthlyPriceInr': 299,
        'yearlyPriceInr': 2690,
        'published': true,
        'trending': true,
        'openingHours': {'Monday': '8:00 am – 8:00 pm'},
        'memberBenefits': ['A complimentary birthday pastry'],
      },
    );

    expect(business.id, 'oro-coffee');
    expect(business.name, 'Oro Coffee House');
    expect(business.rating, '4.9');
    expect(business.monthlyPrice, 299);
    expect(business.published, isTrue);
    expect(business.trending, isTrue);
    expect(business.openingHours['Monday'], '8:00 am – 8:00 pm');

    final data = business.toFirestore();
    expect(data['rating'], 4.9);
    expect(data['monthlyPriceInr'], 299);
    expect(data.containsKey('tint'), isFalse);
    expect(data.containsKey('icon'), isFalse);
  });

  test('Business Firestore mapping does not invent missing public data', () {
    final business = Business.fromFirestore(id: 'draft', data: const {});

    expect(business.published, isFalse);
    expect(business.name, isEmpty);
    expect(business.category, isEmpty);
    expect(business.rating, isEmpty);
    expect(business.offer, isEmpty);
    expect(business.address, isEmpty);
    expect(business.startingMembershipPriceLabel, isNull);
  });

  test('Business cards use the lowest configured membership price', () {
    final business = Business.fromFirestore(
      id: 'priced',
      data: const {'monthlyPriceInr': 399, 'yearlyPriceInr': 3590},
    );
    final yearlyOnly = Business.fromFirestore(
      id: 'yearly-only',
      data: const {'yearlyPriceInr': 3590},
    );

    expect(business.startingMembershipPriceLabel, '₹399/month');
    expect(yearlyOnly.startingMembershipPriceLabel, '₹3590/year');
  });

  test('Business cards use the lowest enabled INR plan and its benefit', () {
    final business = Business.fromFirestore(
      id: 'nested-plans',
      data: const {'monthlyPriceInr': 399, 'yearlyPriceInr': 3590},
      plans: const [
        {
          'id': 'standard-monthly',
          'enabled': true,
          'currency': 'INR',
          'pricePaise': 25900,
          'name': 'Standard monthly',
          'billingPeriod': 'Monthly',
          'duration': '30 days',
          'description': 'Monthly local benefits',
          'benefits': ['10% off eligible services'],
        },
        {
          'id': 'premium-yearly',
          'enabled': true,
          'currency': 'INR',
          'pricePaise': 49900,
          'name': 'Premium yearly',
          'billingPeriod': 'yearly',
          'duration': '365 days',
          'description': 'Year-round local benefits',
          'benefits': ['Priority booking'],
        },
        {
          'enabled': false,
          'currency': 'INR',
          'pricePaise': 10000,
          'benefits': ['Unpublished offer'],
        },
        {
          'enabled': true,
          'currency': 'USD',
          'pricePaise': 500,
          'benefits': ['Unsupported currency'],
        },
        {
          'id': 'quarterly',
          'enabled': true,
          'currency': 'INR',
          'pricePaise': 10000,
          'name': 'Unsupported quarterly',
          'billingPeriod': 'quarterly',
          'benefits': ['Unsupported period'],
        },
        {
          'id': 'fractional-price',
          'enabled': true,
          'currency': 'INR',
          'pricePaise': 29950,
          'name': 'Fractional price',
          'billingPeriod': 'monthly',
          'benefits': ['Unsupported price'],
        },
        {
          'id': 'missing-name',
          'enabled': true,
          'currency': 'INR',
          'pricePaise': 10000,
          'billingPeriod': 'monthly',
          'benefits': ['Missing name'],
        },
      ],
    );

    expect(business.startingMembershipPriceLabel, '₹259');
    expect(business.planBenefits, [
      '10% off eligible services',
      'Priority booking',
    ]);
    expect(
      business.membershipPlans.map(
        (plan) => (
          plan.id,
          plan.name,
          plan.period,
          plan.duration,
          plan.price,
          plan.note,
          plan.benefits.join(','),
        ),
      ),
      [
        (
          'standard-monthly',
          'Standard monthly',
          'Monthly',
          '30 days',
          259,
          'Monthly local benefits',
          '10% off eligible services',
        ),
        (
          'premium-yearly',
          'Premium yearly',
          'Yearly',
          '365 days',
          499,
          'Year-round local benefits',
          'Priority booking',
        ),
      ],
    );
    expect(plansFor(business), business.membershipPlans);
  });

  test('Disabled nested plans do not expose legacy price summaries', () {
    final business = Business.fromFirestore(
      id: 'disabled-plans',
      data: const {'monthlyPriceInr': 399, 'yearlyPriceInr': 3590},
      plans: const [
        {'enabled': false, 'currency': 'INR', 'pricePaise': 25900},
      ],
    );

    expect(business.startingMembershipPriceLabel, isNull);
    expect(plansFor(business), isEmpty);
  });

  test('Business transaction parser uses verified record values', () {
    final transaction = BusinessTransaction.fromFirestore(
      id: 'txn-1',
      data: {
        'customerId': 'customer-1',
        'businessId': 'business-1',
        'paymentStatus': 'captured',
        'finalAmountPaise': 12500,
        'billAmountPaise': 15000,
        'discountPaise': 2500,
        'qualifyingSpendPaise': 10000,
      },
    );

    expect(transaction.id, 'txn-1');
    expect(transaction.status, TransactionStatus.successful);
    expect(transaction.amount, 125);
    expect(transaction.billAmount, 150);
    expect(transaction.discount, 25);
    expect(transaction.qualifyingSpend, 100);
  });

  test('Unknown business transaction status is not treated as successful', () {
    final transaction = BusinessTransaction.fromFirestore(
      id: 'txn-unknown',
      data: const {'paymentStatus': 'awaiting-review'},
    );

    expect(transaction.status, TransactionStatus.unknown);
    expect(transaction.netRevenue, 0);
  });

  test('Business revenue subtracts recorded refunds and excludes failures', () {
    final partiallyRefunded = BusinessTransaction.fromFirestore(
      id: 'txn-refund',
      data: {
        'paymentStatus': 'partially_refunded',
        'finalAmountPaise': 10000,
        'refunds': [
          {'amountPaise': 2500, 'status': 'completed'},
        ],
      },
    );
    final refundWithoutDetails = BusinessTransaction.fromFirestore(
      id: 'txn-refund-unknown',
      data: const {'paymentStatus': 'refunded', 'finalAmountPaise': 10000},
    );
    final pending = BusinessTransaction.fromFirestore(
      id: 'txn-pending',
      data: const {'paymentStatus': 'pending', 'finalAmountPaise': 10000},
    );

    expect(partiallyRefunded.status, TransactionStatus.partiallyRefunded);
    expect(partiallyRefunded.netRevenue, 75);
    expect(refundWithoutDetails.netRevenue, 0);
    expect(pending.netRevenue, 0);
  });

  test(
    'Business revenue periods date refunds when the refund is completed',
    () {
      final transaction = BusinessTransaction.fromFirestore(
        id: 'txn-period',
        data: {
          'paymentStatus': 'refunded',
          'finalAmountPaise': 10000,
          'createdAt': DateTime(2026, 3, 5),
          'refunds': [
            {
              'amountPaise': 10000,
              'status': 'completed',
              'createdAt': DateTime(2026, 3, 6),
            },
          ],
        },
      );

      expect(
        transaction.revenueDuring(DateTime(2026, 3, 5), DateTime(2026, 3, 6)),
        100,
      );
      expect(
        transaction.revenueDuring(DateTime(2026, 3, 6), DateTime(2026, 3, 7)),
        -100,
      );
      expect(transaction.netRevenue, 0);
    },
  );

  test('Business discount parser keeps its Firestore document ID', () {
    final discount = BusinessDiscount.fromFirestore(
      id: 'discount-1',
      data: {
        'name': 'Hyderabad member offer',
        'status': 'active',
        'branches': ['Hyderabad'],
        'tiers': ['Silver'],
      },
    );

    expect(discount.id, 'discount-1');
    expect(discount.status, DiscountStatus.active);
    expect(discount.branches, ['Hyderabad']);
  });

  test('Business access requires supported claims', () {
    final claimedAccess = BusinessAccess.fromClaims({
      'businessId': ' business-1 ',
      'businessRole': 'manager',
    });

    expect(claimedAccess.businessId, 'business-1');
    expect(claimedAccess.canAccessBusiness, isTrue);
    expect(
      BusinessAccess.fromClaims({
        'businessId': 'business-1',
        'businessRole': 'customer',
      }).canAccessBusiness,
      isFalse,
    );
  });

  test('business exemption requires a trusted workspace resolution', () {
    final approved = BusinessWorkspaceResolution.fromCallableResponse({
      'status': 'approved',
      'businessId': 'business-1',
    });
    final pending = BusinessWorkspaceResolution.fromCallableResponse({
      'status': 'pending',
      'businessId': 'business-1',
    });
    final unverifiedClaim = BusinessWorkspaceResolution.fromCallableResponse({
      'status': 'authorization_repair_required',
      'businessId': 'business-1',
    });
    final customer = BusinessWorkspaceResolution.fromCallableResponse({
      'status': 'registration_required',
    });

    expect(approved.isTrustedBusinessAccount, isTrue);
    expect(pending.isTrustedBusinessAccount, isTrue);
    expect(unverifiedClaim.isTrustedBusinessAccount, isFalse);
    expect(customer.isTrustedBusinessAccount, isFalse);
  });

  test(
    'customer business usage excludes failed, cancelled and duplicate activity',
    () {
      final usage = customerBusinessUsageScores(
        customerId: 'customer-1',
        subscriptions: [
          FirestoreDocument(
            id: 'subscription-active',
            data: const {
              'customerId': 'customer-1',
              'businessId': 'pet-care',
              'subscriptionStatus': 'active',
              'paymentStatus': 'captured',
              'paymentVerificationStatus': 'verified',
              'startedAt': '2026-11-10T00:00:00.000',
            },
          ),
          FirestoreDocument(
            id: 'subscription-cancelled',
            data: const {
              'customerId': 'customer-1',
              'businessId': 'cancelled-business',
              'subscriptionStatus': 'cancelled',
              'paymentStatus': 'captured',
              'paymentVerificationStatus': 'verified',
            },
          ),
          FirestoreDocument(
            id: 'subscription-unverified',
            data: const {
              'customerId': 'customer-1',
              'businessId': 'unverified-business',
              'subscriptionStatus': 'active',
              'paymentStatus': 'pending',
              'paymentVerificationStatus': 'pending',
            },
          ),
        ],
        transactions: [
          FirestoreDocument(
            id: 'transaction-captured',
            data: const {
              'customerId': 'customer-1',
              'businessId': 'pet-care',
              'status': 'captured',
              'paymentVerificationStatus': 'verified',
              'razorpayPaymentId': 'payment-1',
              'createdAt': '2026-11-20T00:00:00.000',
            },
          ),
          FirestoreDocument(
            id: 'transaction-duplicate',
            data: const {
              'customerId': 'customer-1',
              'businessId': 'pet-care',
              'paymentStatus': 'captured',
              'paymentVerificationStatus': 'verified',
              'razorpayPaymentId': 'payment-1',
              'createdAt': '2026-11-20T00:00:00.000',
            },
          ),
          FirestoreDocument(
            id: 'transaction-partially-refunded',
            data: const {
              'customerId': 'customer-1',
              'businessId': 'refund-business',
              'status': 'captured',
              'paymentVerificationStatus': 'verified',
              'refunds': [
                {'amountPaise': 100, 'status': 'completed'},
              ],
            },
          ),
          FirestoreDocument(
            id: 'transaction-failed',
            data: const {
              'customerId': 'customer-1',
              'businessId': 'failed-business',
              'paymentStatus': 'failed',
              'paymentVerificationStatus': 'verified',
            },
          ),
          FirestoreDocument(
            id: 'transaction-other-customer',
            data: const {
              'customerId': 'another-customer',
              'businessId': 'other-business',
              'status': 'captured',
              'paymentVerificationStatus': 'verified',
            },
          ),
        ],
        redemptions: [
          FirestoreDocument(
            id: 'redemption-complete',
            data: const {
              'customerId': 'customer-1',
              'businessId': 'pet-care',
              'discountId': 'discount-1',
              'status': 'redeemed',
              'redeemedAt': '2026-11-21T00:00:00.000',
            },
          ),
          FirestoreDocument(
            id: 'redemption-duplicate',
            data: const {
              'customerId': 'customer-1',
              'businessId': 'pet-care',
              'discountId': 'discount-1',
              'status': 'redeemed',
            },
          ),
          FirestoreDocument(
            id: 'redemption-pending',
            data: const {
              'customerId': 'customer-1',
              'businessId': 'pending-business',
              'status': 'pending',
            },
          ),
        ],
      );

      expect(usage['pet-care']?.count, 3);
      expect(usage['pet-care']?.lastActivityAt, DateTime(2026, 11, 21));
      expect(usage.containsKey('cancelled-business'), isFalse);
      expect(usage.containsKey('unverified-business'), isFalse);
      expect(usage.containsKey('refund-business'), isFalse);
      expect(usage.containsKey('other-business'), isFalse);
    },
  );

  test('trending businesses require and rank confirmed redemption totals', () {
    final mostRedeemed = Business.fromFirestore(
      id: 'most-redeemed',
      data: const {
        'name': 'Most Redeemed',
        'category': 'Dining',
        'published': true,
        'trending': false,
      },
    );
    final fewerRedemptions = Business.fromFirestore(
      id: 'fewer-redemptions',
      data: const {
        'name': 'Fewer Redemptions',
        'category': 'Fitness',
        'published': true,
        'trending': false,
      },
    );
    final petCare = Business.fromFirestore(
      id: 'pet-care',
      data: const {
        'name': 'Pet Care',
        'category': 'Pet Care',
        'published': true,
        'trending': false,
      },
    );
    final noRedemptions = Business.fromFirestore(
      id: 'no-redemptions',
      data: const {
        'name': 'No Redemptions',
        'category': 'Pet Care',
        'published': true,
        'trending': true,
      },
    );
    final unpublished = Business.fromFirestore(
      id: 'unpublished',
      data: const {
        'name': 'Unpublished',
        'category': 'Pet Care',
        'published': false,
      },
    );

    expect(
      rankTrendingBusinesses(
        [fewerRedemptions, mostRedeemed, noRedemptions, unpublished, petCare],
        const {'most-redeemed': 8, 'pet-care': 5, 'fewer-redemptions': 2},
      ).map((business) => business.id),
      ['most-redeemed', 'pet-care', 'fewer-redemptions'],
    );
  });
}
