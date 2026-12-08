import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../data/mock_data.dart';
import '../models/business_management.dart';
import 'auth_service.dart';

const _hiddenDiscoveryBusinessIds = {
  '7spiHppT5TAF9aCe27t0', // exceloe
  'ntMEJUhbke6OKqeUhVdo', // tatagroups
};

const businessBasicPlanRecord = FirestoreDocument(
  id: 'subberry-business-basic',
  data: {
    'name': 'Basic Subscription',
    'pricePaise': 10000,
    'currency': 'INR',
    'billingPeriod': 'monthly',
    'duration': '1 month',
    'description': 'Access membership benefits at this business.',
    'enabled': true,
  },
);

bool hasActiveBusinessMembership(
  Map<String, dynamic> data,
  Object? businessId,
  DateTime now,
) {
  final status = data['subscriptionStatus'];
  final expiry = switch (data['expiresAt']) {
    Timestamp value => value.toDate(),
    DateTime value => value,
    String value => DateTime.tryParse(value),
    _ => null,
  };
  final subscriptionId = data['razorpaySubscriptionId'];
  final paymentId = data['razorpayPaymentId'];
  return businessId is String &&
      data['businessId'] == businessId &&
      (status == 'active' ||
          status == 'past_due' ||
          (status == 'cancelled' && data['cancelAtCycleEnd'] == true)) &&
      data['paymentVerificationStatus'] == 'verified' &&
      subscriptionId is String &&
      subscriptionId.isNotEmpty &&
      paymentId is String &&
      paymentId.isNotEmpty &&
      expiry != null &&
      expiry.isAfter(now);
}

bool isActiveBasicMembership(Map<String, dynamic>? membership) {
  if (membership == null) return false;
  final orderId = membership['razorpayOrderId'];
  final qrCodeId = membership['razorpayQrCodeId'];
  final paymentId = membership['razorpayPaymentId'];
  final hasVerifiedRazorpayPayment =
      membership['paymentMethod'] == 'razorpay' &&
      membership['paymentVerificationStatus'] == 'verified' &&
      ((orderId is String && orderId.isNotEmpty) ||
          (qrCodeId is String && qrCodeId.isNotEmpty)) &&
      paymentId is String &&
      paymentId.isNotEmpty;
  final expiresAt = switch (membership['expiresAt']) {
    Timestamp timestamp => timestamp.toDate(),
    DateTime date => date,
    String value => DateTime.tryParse(value),
    _ => null,
  };
  return membership['planId'] == 'basic' &&
      membership['subscriptionStatus'] == 'active' &&
      membership['everActivated'] == true &&
      hasVerifiedRazorpayPayment &&
      expiresAt != null &&
      expiresAt.isAfter(DateTime.now());
}

class FirestoreDocument {
  const FirestoreDocument({required this.id, required this.data});

  final String id;
  final Map<String, dynamic> data;
}

class CustomerBusinessUsage {
  const CustomerBusinessUsage({
    required this.count,
    required this.lastActivityAt,
  });

  final int count;
  final DateTime lastActivityAt;
}

abstract interface class CustomerDataRepository {
  Stream<List<Business>> watchPublishedBusinesses();

  Stream<List<Business>> watchTrendingBusinesses();

  Future<List<Business>> loadPublishedBusinessesByIds(List<String> businessIds);

  Future<Map<String, CustomerBusinessUsage>> loadCustomerBusinessUsage(
    String customerId,
  );

  Stream<FirestoreDocument?> watchCustomerProfile(String customerId);

  Stream<FirestoreDocument?> watchCustomerBasicSubscription(String customerId);

  Stream<List<FirestoreDocument>> watchCustomerSubscriptions(String customerId);

  Stream<List<FirestoreDocument>> watchCustomerNotifications(String customerId);

  Stream<List<FirestoreDocument>> watchCustomerTransactions(String customerId);
}

class FirestoreRepository implements CustomerDataRepository {
  FirestoreRepository({FirebaseAuthService? authService})
    : _authService = authService ?? FirebaseAuthService.instance;

  static final instance = FirestoreRepository();

  final FirebaseAuthService _authService;

  @override
  Stream<List<Business>> watchPublishedBusinesses() async* {
    final database = await _authService.firestore;
    yield* database
        .collection('businesses')
        .where('published', isEqualTo: true)
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .asyncExpand(_businessesForSnapshot);
  }

  @override
  Stream<List<Business>> watchTrendingBusinesses() async* {
    final database = await _authService.firestore;
    yield* database
        .collection('businesses')
        .where('published', isEqualTo: true)
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .asyncExpand(_trendingForSnapshot);
  }

  Stream<List<Business>> _trendingForSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) async* {
    final documents = snapshot.docs
        .where(
          (document) =>
              !_hiddenDiscoveryBusinessIds.contains(document.id) &&
              document.data()['name'] is String &&
              (document.data()['name'] as String).trim().isNotEmpty &&
              document.data()['category'] is String &&
              (document.data()['category'] as String).trim().isNotEmpty,
        )
        .toList(growable: false);
    if (documents.isEmpty) {
      yield const [];
      return;
    }

    final redemptionCounts = <String, int>{};
    final businessesById = <String, Business>{};
    for (var offset = 0; offset < documents.length; offset += 10) {
      final page = documents.skip(offset).take(10).toList(growable: false);
      final discountSnapshots = await Future.wait(
        page.map((document) async {
          return document.reference
              .collection('discounts')
              .where('redemptions', isGreaterThan: 0)
              .get();
        }),
      );
      final popularDocuments = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
      for (var index = 0; index < discountSnapshots.length; index++) {
        final document = page[index];
        final count = discountSnapshots[index].docs.fold<int>(0, (
          total,
          discount,
        ) {
          final redemptions = discount.data()['redemptions'];
          if (redemptions is! num ||
              !redemptions.isFinite ||
              redemptions <= 0) {
            return total;
          }
          return total + redemptions.toInt();
        });
        if (count == 0) continue;
        redemptionCounts[document.id] = count;
        popularDocuments.add(document);
      }

      final planSnapshots = await Future.wait(
        popularDocuments.map(
          (document) => document.reference.collection('plans').get(),
        ),
      );
      for (var index = 0; index < popularDocuments.length; index++) {
        final document = popularDocuments[index];
        businessesById[document.id] = Business.fromFirestore(
          id: document.id,
          data: document.data(),
          plans: planSnapshots[index].docs.map((plan) => plan.data()),
        );
      }
    }

    yield rankTrendingBusinesses(businessesById.values, redemptionCounts);
  }

  @override
  Future<List<Business>> loadPublishedBusinessesByIds(
    List<String> businessIds,
  ) async {
    final ids = businessIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .take(30)
        .toList(growable: false);
    if (ids.isEmpty) return const [];

    final database = await _authService.firestore;
    final documents = <DocumentSnapshot<Map<String, dynamic>>>[];
    for (var offset = 0; offset < ids.length; offset += 10) {
      final page = ids.skip(offset).take(10);
      final snapshots = await Future.wait(
        page.map((id) async {
          try {
            return await database.collection('businesses').doc(id).get();
          } on FirebaseException catch (error) {
            if (error.code == 'permission-denied') return null;
            rethrow;
          }
        }),
      );
      documents.addAll(
        snapshots.whereType<DocumentSnapshot<Map<String, dynamic>>>(),
      );
    }

    final published = documents
        .where(
          (document) =>
              !_hiddenDiscoveryBusinessIds.contains(document.id) &&
              document.exists &&
              document.data()?['published'] == true &&
              document.data()?['name'] is String &&
              (document.data()?['name'] as String).trim().isNotEmpty &&
              document.data()?['category'] is String &&
              (document.data()?['category'] as String).trim().isNotEmpty,
        )
        .toList(growable: false);
    final businesses = <String, Business>{
      for (final document in published)
        document.id: Business.fromFirestore(
          id: document.id,
          data: document.data()!,
        ),
    };
    for (var offset = 0; offset < published.length; offset += 10) {
      final page = published.skip(offset).take(10);
      final pageDocuments = page.toList(growable: false);
      try {
        final planSnapshots = await Future.wait(
          pageDocuments.map(
            (document) => document.reference.collection('plans').get(),
          ),
        );
        for (var index = 0; index < pageDocuments.length; index++) {
          final document = pageDocuments[index];
          businesses[document.id] = Business.fromFirestore(
            id: document.id,
            data: document.data()!,
            plans: planSnapshots[index].docs.map((plan) => plan.data()),
          );
        }
      } catch (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'Subberry customer business plan loading',
          ),
        );
      }
    }
    return published.map((document) => businesses[document.id]!).toList();
  }

  Stream<List<Business>> _businessesForSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) async* {
    final documents = snapshot.docs.toList()
      ..sort((left, right) {
        final leftDate = _businessDate(left.data());
        final rightDate = _businessDate(right.data());
        return rightDate.compareTo(leftDate);
      });
    final publishedDocuments = documents
        .where(
          (document) =>
              !_hiddenDiscoveryBusinessIds.contains(document.id) &&
              document.data()['name'] is String &&
              (document.data()['name'] as String).trim().isNotEmpty &&
              document.data()['category'] is String &&
              (document.data()['category'] as String).trim().isNotEmpty,
        )
        .toList(growable: false);
    final businesses = publishedDocuments
        .map(
          (document) =>
              Business.fromFirestore(id: document.id, data: document.data()),
        )
        .toList(growable: false);

    yield businesses;
    if (publishedDocuments.isEmpty) return;

    try {
      final planSnapshots = <QuerySnapshot<Map<String, dynamic>>>[];
      for (var offset = 0; offset < publishedDocuments.length; offset += 10) {
        final page = publishedDocuments.skip(offset).take(10);
        planSnapshots.addAll(
          await Future.wait(
            page.map(
              (document) => document.reference.collection('plans').get(),
            ),
          ),
        );
      }
      yield List.generate(publishedDocuments.length, (index) {
        final document = publishedDocuments[index];
        return Business.fromFirestore(
          id: document.id,
          data: document.data(),
          plans: planSnapshots[index].docs.map(
            (plan) => {...plan.data(), 'id': plan.id},
          ),
        );
      }, growable: false);
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry published business plan loading',
        ),
      );
    }
  }

  DateTime _businessDate(Map<String, dynamic> data) {
    final value = data['createdAt'] ?? data['updatedAt'];
    return switch (value) {
      Timestamp timestamp => timestamp.toDate(),
      DateTime date => date,
      String string =>
        DateTime.tryParse(string) ?? DateTime.fromMillisecondsSinceEpoch(0),
      _ => DateTime.fromMillisecondsSinceEpoch(0),
    };
  }

  Stream<Business?> watchBusiness(String businessId) async* {
    final database = await _authService.firestore;
    yield* database
        .collection('businesses')
        .doc(businessId)
        .snapshots()
        .map(
          (document) => document.exists
              ? Business.fromFirestore(id: document.id, data: document.data()!)
              : null,
        );
  }

  Stream<FirestoreDocument?> watchBusinessRecord(String businessId) async* {
    final database = await _authService.firestore;
    yield* database
        .collection('businesses')
        .doc(businessId)
        .snapshots()
        .map(
          (document) => document.exists
              ? FirestoreDocument(id: document.id, data: document.data()!)
              : null,
        );
  }

  Future<void> updateBusinessProfile({
    required String businessId,
    required String name,
    required String category,
    required String about,
    required String address,
    String? imageUrl,
    String? phone,
    String? contactEmail,
    Map<String, String>? openingHours,
  }) async {
    if (businessId.trim().isEmpty) {
      throw ArgumentError.value(businessId, 'businessId', 'Must not be empty.');
    }
    await (await _authService.firestore)
        .collection('businesses')
        .doc(businessId)
        .update({
          'name': name.trim(),
          'category': category.trim(),
          'about': about.trim(),
          'address': address.trim(),
          'imageUrl': ?imageUrl?.trim(),
          'phone': ?phone?.trim(),
          'contactEmail': ?contactEmail?.trim(),
          'openingHours': ?openingHours,
          'updatedAt': FieldValue.serverTimestamp(),
        });
  }

  Future<void> saveBusiness({
    required String businessId,
    required Business business,
  }) async {
    if (businessId.trim().isEmpty) {
      throw ArgumentError.value(businessId, 'businessId', 'Must not be empty.');
    }
    if (business.id.isNotEmpty && business.id != businessId) {
      throw ArgumentError.value(
        business.id,
        'business.id',
        'Must match businessId.',
      );
    }

    final database = await _authService.firestore;
    final reference = database.collection('businesses').doc(businessId);
    final existing = await reference.get();
    await reference.set({
      ...business.toFirestore(),
      if (!existing.exists) 'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Stream<FirestoreDocument?> watchCustomerProfile(String customerId) async* {
    final database = await _authService.firestore;
    yield* database
        .collection('customers')
        .doc(customerId)
        .snapshots()
        .map(
          (document) => document.exists
              ? FirestoreDocument(id: document.id, data: document.data()!)
              : null,
        );
  }

  Future<void> saveCustomerProfile({
    required String customerId,
    required String? displayName,
    required String? email,
    String? photoUrl,
    String? mobile,
  }) async {
    if (customerId.trim().isEmpty) {
      throw ArgumentError.value(customerId, 'customerId', 'Must not be empty.');
    }

    final database = await _authService.firestore;
    final reference = database.collection('customers').doc(customerId);
    await database.runTransaction((transaction) async {
      final existing = await transaction.get(reference);
      transaction.set(reference, {
        'displayName': ?displayName,
        'email': ?email,
        'photoUrl': ?photoUrl,
        'mobile': ?mobile,
        if (!existing.exists) 'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }

  Future<void> recordCustomerLastLogin({required String customerId}) async {
    if (customerId.trim().isEmpty) {
      throw ArgumentError.value(customerId, 'customerId', 'Must not be empty.');
    }

    final database = await _authService.firestore;
    await database.collection('customers').doc(customerId).set({
      'lastLoginAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Stream<List<FirestoreDocument>> watchCustomerSubscriptions(
    String customerId,
  ) async* {
    final database = await _authService.firestore;
    yield* _watchRecords(
      database
          .collection('subscriptions')
          .where('customerId', isEqualTo: customerId),
    );
  }

  Future<List<FirestoreDocument>> fetchCustomerSubscriptions(
    String customerId,
  ) async {
    final database = await _authService.firestore;
    final snapshot = await database
        .collection('subscriptions')
        .where('customerId', isEqualTo: customerId)
        .get(const GetOptions(source: Source.server));
    return snapshot.docs
        .map(
          (document) =>
              FirestoreDocument(id: document.id, data: document.data()),
        )
        .toList();
  }

  Stream<Map<String, dynamic>> watchServerCheckoutSubscription(
    String customerId,
    String checkoutId,
  ) async* {
    final database = await _authService.firestore;
    final snapshots = database
        .collection('subscriptions')
        .where('customerId', isEqualTo: customerId)
        .where('razorpaySubscriptionId', isEqualTo: checkoutId)
        .snapshots(includeMetadataChanges: true);
    await for (final snapshot in snapshots) {
      if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
        continue;
      }
      for (final document in snapshot.docs) {
        yield document.data();
      }
    }
  }

  @override
  Stream<List<FirestoreDocument>> watchCustomerNotifications(
    String customerId,
  ) async* {
    final database = await _authService.firestore;
    yield* _watchRecords(
      database
          .collection('customers')
          .doc(customerId)
          .collection('notifications')
          .orderBy('createdAt', descending: true)
          .limit(100),
    );
  }

  @override
  Future<Map<String, CustomerBusinessUsage>> loadCustomerBusinessUsage(
    String customerId,
  ) async {
    final normalizedCustomerId = customerId.trim();
    if (normalizedCustomerId.isEmpty) {
      throw ArgumentError.value(customerId, 'customerId', 'Must not be empty.');
    }

    final database = await _authService.firestore;
    final results = await Future.wait([
      _getCustomerUsageSnapshot(
        'MOST USED subscriptions: customerId == signed-in UID, '
        'subscriptionStatus == active, orderBy createdAt DESC, limit 100',
        database
            .collection('subscriptions')
            .where('customerId', isEqualTo: normalizedCustomerId)
            .where('subscriptionStatus', isEqualTo: 'active')
            .orderBy('createdAt', descending: true)
            .limit(100),
      ),
      _getCustomerUsageSnapshot(
        'MOST USED transactions: customerId == signed-in UID, '
        'status == captured, orderBy createdAt DESC, limit 100',
        database
            .collection('transactions')
            .where('customerId', isEqualTo: normalizedCustomerId)
            .where('status', isEqualTo: 'captured')
            .orderBy('createdAt', descending: true)
            .limit(100),
      ),
      _getCustomerUsageSnapshot(
        'MOST USED transactions: customerId == signed-in UID, '
        'paymentStatus == captured, orderBy createdAt DESC, limit 100',
        database
            .collection('transactions')
            .where('customerId', isEqualTo: normalizedCustomerId)
            .where('paymentStatus', isEqualTo: 'captured')
            .orderBy('createdAt', descending: true)
            .limit(100),
      ),
      _getCustomerUsageSnapshot(
        'MOST USED redemptions: customers/$normalizedCustomerId/redemptions, '
        'status == redeemed, orderBy redeemedAt DESC, limit 100',
        database
            .collection('customers')
            .doc(normalizedCustomerId)
            .collection('redemptions')
            .where('status', isEqualTo: 'redeemed')
            .orderBy('redeemedAt', descending: true)
            .limit(100),
      ),
    ]);

    return customerBusinessUsageScores(
      customerId: normalizedCustomerId,
      subscriptions: results[0].docs.map(
        (record) => FirestoreDocument(id: record.id, data: record.data()),
      ),
      transactions: [
        ...results[1].docs.map(
          (record) => FirestoreDocument(id: record.id, data: record.data()),
        ),
        ...results[2].docs.map(
          (record) => FirestoreDocument(id: record.id, data: record.data()),
        ),
      ],
      redemptions: results[3].docs.map(
        (record) => FirestoreDocument(id: record.id, data: record.data()),
      ),
    );
  }

  Future<QuerySnapshot<Map<String, dynamic>>> _getCustomerUsageSnapshot(
    String queryDescription,
    Query<Map<String, dynamic>> query,
  ) async {
    try {
      return await query.get();
    } catch (error, stackTrace) {
      debugPrint('Firestore query failed: $queryDescription');
      debugPrint('Complete exception: $error');
      if (error is FirebaseException && error.message != null) {
        debugPrint('FirebaseException.message: ${error.message}');
      }
      debugPrintStack(
        stackTrace: stackTrace,
        label: 'Firestore query stack: $queryDescription',
      );
      rethrow;
    }
  }

  @override
  Stream<FirestoreDocument?> watchCustomerBasicSubscription(
    String customerId,
  ) async* {
    final database = await _authService.firestore;
    yield* database
        .collection('subscriptions')
        .doc(customerId)
        .snapshots()
        .map(
          (document) => document.exists
              ? FirestoreDocument(id: document.id, data: document.data()!)
              : null,
        );
  }

  Stream<List<FirestoreDocument>> watchCustomerDiscountRedemptions(
    String customerId,
  ) async* {
    final database = await _authService.firestore;
    yield* _watchRecords(
      database
          .collection('customers')
          .doc(customerId)
          .collection('redemptions'),
    );
  }

  Future<List<FirestoreDocument>> loadPublishedDiscounts({
    String? customerId,
    String? businessId,
  }) async {
    final database = await _authService.firestore;
    var query = database
        .collection('businesses')
        .where('published', isEqualTo: true);
    if (businessId != null) {
      query = query.where(FieldPath.documentId, isEqualTo: businessId);
    }
    final businesses = await query.limit(100).get();
    final snapshots = await Future.wait(
      businesses.docs.map(
        (business) =>
            business.reference.collection('discounts').limit(100).get(),
      ),
    );
    final loyaltyMembers = customerId == null
        ? const <DocumentSnapshot<Map<String, dynamic>>>[]
        : await Future.wait(
            businesses.docs.map(
              (business) => business.reference
                  .collection('loyaltyMembers')
                  .doc(customerId)
                  .get(),
            ),
          );
    return [
      for (var index = 0; index < businesses.docs.length; index++)
        for (final discount in snapshots[index].docs)
          FirestoreDocument(
            id: discount.id,
            data: {
              ...discount.data(),
              'businessId': businesses.docs[index].id,
              'businessName': businesses.docs[index].data()['name'] ?? '',
              if (customerId != null)
                'customerTier':
                    loyaltyMembers[index].data()?['currentTier'] ??
                    loyaltyMembers[index].data()?['tier'],
            },
          ),
    ];
  }

  Future<List<FirestoreDocument>> loadBusinessDiscountRedemptions(
    String businessId,
  ) async {
    final database = await _authService.firestore;
    final discounts = await database
        .collection('businesses')
        .doc(businessId)
        .collection('discounts')
        .get();
    final redemptions = await Future.wait(
      discounts.docs.map(
        (discount) => discount.reference
            .collection('redemptions')
            .where('status', isEqualTo: 'redeemed')
            .limit(20)
            .get(),
      ),
    );
    return [
      for (var index = 0; index < discounts.docs.length; index++)
        for (final redemption in redemptions[index].docs)
          FirestoreDocument(
            id: redemption.id,
            data: {
              ...redemption.data(),
              'discountName': discounts.docs[index].data()['name'] ?? '',
            },
          ),
    ];
  }

  Stream<List<FirestoreDocument>> watchBusinessSubscriptions(
    String businessId,
  ) async* {
    final database = await _authService.firestore;
    yield* _watchRecords(
      database
          .collection('subscriptions')
          .where('businessId', isEqualTo: businessId),
    );
  }

  @override
  Stream<List<FirestoreDocument>> watchCustomerTransactions(
    String customerId,
  ) async* {
    final database = await _authService.firestore;
    yield* _watchRecords(
      database
          .collection('transactions')
          .where('customerId', isEqualTo: customerId),
    );
  }

  Stream<List<FirestoreDocument>> watchBusinessTransactions(
    String businessId,
  ) async* {
    final database = await _authService.firestore;
    yield* _watchRecords(
      database
          .collection('transactions')
          .where('businessId', isEqualTo: businessId),
    );
  }

  Stream<List<FirestoreDocument>> watchBusinessCustomers(
    String businessId,
  ) async* {
    final database = await _authService.firestore;
    yield* _watchRecords(
      database.collection('businesses').doc(businessId).collection('customers'),
    );
  }

  Stream<List<FirestoreDocument>> watchBusinessPlans(
    String businessId, {
    bool includePurchaseMemberships = false,
  }) async* {
    final database = await _authService.firestore;
    yield* _watchRecords(
      database.collection('businesses').doc(businessId).collection('plans'),
    ).map(
      (records) => includePurchaseMemberships
          ? records
          : records
                .where(
                  (record) => record.data['planType'] != purchaseMembershipPlanType,
                )
                .toList(growable: false),
    );
  }

  Future<void> saveBusinessPlan({
    required String businessId,
    required String planId,
    required BusinessMembershipPlan plan,
  }) async {
    final database = await _authService.firestore;
    await database
        .collection('businesses')
        .doc(businessId)
        .collection('plans')
        .doc(planId)
        .set({
          ...plan.toFirestore(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }

  Stream<List<FirestoreDocument>> watchBusinessDiscounts(
    String businessId,
  ) async* {
    final database = await _authService.firestore;
    yield* _watchRecords(
      database.collection('businesses').doc(businessId).collection('discounts'),
    );
  }

  Future<void> saveBusinessDiscount({
    required String businessId,
    required String discountId,
    required BusinessDiscount discount,
  }) async {
    final database = await _authService.firestore;
    await database
        .collection('businesses')
        .doc(businessId)
        .collection('discounts')
        .doc(discountId)
        .set({
          'name': discount.name,
          'description': discount.description,
          'isPercentage': discount.isPercentage,
          'value': discount.value,
          'tiers': discount.tiers,
          'products': discount.products,
          'branches': discount.branches,
          'startsAt': Timestamp.fromDate(discount.startsOn),
          'endsAt': Timestamp.fromDate(discount.endsOn),
          'usageLimit': discount.usageLimit,
          'minimumPurchaseInr': discount.minimumPurchase,
          'status': discount.status.name,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }

  Stream<FirestoreDocument?> watchLoyaltyMember({
    required String businessId,
    required String customerId,
  }) async* {
    final database = await _authService.firestore;
    yield* database
        .collection('businesses')
        .doc(businessId)
        .collection('loyaltyMembers')
        .doc(customerId)
        .snapshots()
        .map(
          (document) => document.exists
              ? FirestoreDocument(id: document.id, data: document.data()!)
              : null,
        );
  }

  Stream<Map<String, dynamic>?> watchStandardMembershipLevels() async* {
    final database = await _authService.firestore;
    yield* database
        .collection('membershipLevels')
        .doc('standard')
        .snapshots()
        .map((snapshot) => snapshot.data());
  }

  Stream<List<FirestoreDocument>> watchBusinessLoyaltyMembers(
    String businessId,
  ) async* {
    final database = await _authService.firestore;
    yield* _watchRecords(
      database
          .collection('businesses')
          .doc(businessId)
          .collection('loyaltyMembers'),
    );
  }

  Stream<List<FirestoreDocument>> _watchRecords(
    Query<Map<String, dynamic>> query,
  ) => query.snapshots().map(
    (snapshot) => snapshot.docs
        .map(
          (document) =>
              FirestoreDocument(id: document.id, data: document.data()),
        )
        .toList(growable: false),
  );
}

Map<String, CustomerBusinessUsage> customerBusinessUsageScores({
  required String customerId,
  required Iterable<FirestoreDocument> subscriptions,
  required Iterable<FirestoreDocument> transactions,
  required Iterable<FirestoreDocument> redemptions,
}) {
  final usage = <String, CustomerBusinessUsage>{};
  final seenEvents = <String>{};

  void recordUsage({
    required Object? businessValue,
    required String eventId,
    required DateTime activityAt,
  }) {
    if (businessValue is! String || businessValue.trim().isEmpty) return;
    if (!seenEvents.add(eventId)) return;
    final businessId = businessValue.trim();
    final previous = usage[businessId];
    usage[businessId] = CustomerBusinessUsage(
      count: (previous?.count ?? 0) + 1,
      lastActivityAt:
          previous == null || activityAt.isAfter(previous.lastActivityAt)
          ? activityAt
          : previous.lastActivityAt,
    );
  }

  for (final record in subscriptions) {
    final data = record.data;
    if (data['customerId'] != customerId ||
        data['subscriptionStatus'] != 'active' ||
        data['paymentStatus'] != 'captured' ||
        data['paymentVerificationStatus'] != 'verified') {
      continue;
    }
    final subscription = BusinessSubscription.fromFirestore(
      id: record.id,
      data: data,
    );
    if (subscription.status != SubscriptionStatus.active) continue;
    recordUsage(
      businessValue: data['businessId'],
      eventId: 'subscription:${record.id}',
      activityAt: _activityDate(data['startedAt'] ?? data['createdAt']),
    );
  }

  for (final record in transactions) {
    final data = record.data;
    if (data['customerId'] != customerId ||
        data['paymentVerificationStatus'] != 'verified') {
      continue;
    }
    final transaction = BusinessTransaction.fromFirestore(
      id: record.id,
      data: data,
    );
    final hasCompletedRefund = transaction.refunds.any(
      (refund) =>
          refund.amount > 0 &&
          const {
            'complete',
            'completed',
            'refunded',
            'success',
            'successful',
            'succeeded',
          }.contains(refund.status.toLowerCase()),
    );
    if (transaction.status != TransactionStatus.successful ||
        hasCompletedRefund) {
      continue;
    }
    final paymentId =
        data['razorpayPaymentId'] ?? data['paymentId'] ?? record.id;
    recordUsage(
      businessValue: data['businessId'],
      eventId: 'transaction:$paymentId',
      activityAt: transaction.date,
    );
  }

  for (final record in redemptions) {
    final data = record.data;
    if (data['customerId'] != customerId || data['status'] != 'redeemed') {
      continue;
    }
    recordUsage(
      businessValue: data['businessId'],
      eventId:
          'redemption:${data['businessId']}:${data['discountId'] ?? record.id}',
      activityAt: _activityDate(data['redeemedAt'] ?? data['updatedAt']),
    );
  }

  return usage;
}

DateTime _activityDate(Object? value) => switch (value) {
  Timestamp timestamp => timestamp.toDate(),
  DateTime date => date,
  String string =>
    DateTime.tryParse(string) ?? DateTime.fromMillisecondsSinceEpoch(0),
  _ => DateTime.fromMillisecondsSinceEpoch(0),
};

List<Business> rankTrendingBusinesses(
  Iterable<Business> businesses,
  Map<String, int> redemptionCounts,
) {
  final indexed = businesses
      .where(
        (business) =>
            business.published && (redemptionCounts[business.id] ?? 0) > 0,
      )
      .indexed
      .toList();
  indexed.sort((left, right) {
    final count = (redemptionCounts[right.$2.id] ?? 0).compareTo(
      redemptionCounts[left.$2.id] ?? 0,
    );
    return count == 0 ? left.$1.compareTo(right.$1) : count;
  });
  return indexed.map((entry) => entry.$2).toList(growable: false);
}
