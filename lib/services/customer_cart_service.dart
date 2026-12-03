import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/cart_test_membership_plans.dart';
import '../data/mock_data.dart';

enum CustomerCartAddResult {
  added,
  duplicate,
  replacementRequired,
  replaced,
  invalidItem,
  storageNotReady,
}

class CustomerCartItem {
  const CustomerCartItem({
    required this.businessId,
    required this.businessName,
    required this.imageUrl,
    this.business,
    this.planId,
    this.planName,
    this.billingPeriod,
    this.priceInr,
    this.validity,
    this.benefits = const [],
    this.isTestPlan = false,
  });

  factory CustomerCartItem.forBusiness(Business business) => CustomerCartItem(
    businessId: business.id,
    businessName: business.name,
    imageUrl: business.imageUrl,
    business: business,
  );

  final String businessId;
  final String businessName;
  final String imageUrl;
  final Business? business;
  final String? planId;
  final String? planName;
  final String? billingPeriod;
  final int? priceInr;
  final String? validity;
  final List<String> benefits;
  final bool isTestPlan;

  Map<String, Object?> toStorageMap() => {
    'businessId': businessId,
    'businessName': businessName,
    'businessCategory': business?.category ?? '',
    'imageUrl': imageUrl,
    'planId': planId,
    'planName': planName,
    'billingPeriod': billingPeriod,
    'priceInr': priceInr,
    'validity': validity,
    'benefits': benefits,
  };

  static CustomerCartItem? fromStorageMap(
    Object? value, {
    required bool isTestPlan,
  }) {
    if (value is! Map<String, dynamic>) return null;
    final businessId = value['businessId'];
    final businessName = value['businessName'];
    final imageUrl = value['imageUrl'];
    final category = value['businessCategory'];
    final planId = value['planId'];
    final planName = value['planName'];
    final billingPeriod = value['billingPeriod'];
    final priceInr = value['priceInr'];
    final validity = value['validity'];
    final benefits = value['benefits'];
    if (businessId is! String ||
        businessName is! String ||
        imageUrl is! String ||
        category is! String ||
        planId is! String ||
        planName is! String ||
        priceInr is! int ||
        validity is! String ||
        benefits is! List ||
        benefits.any((benefit) => benefit is! String) ||
        (billingPeriod != null && billingPeriod is! String)) {
      return null;
    }

    final item = CustomerCartItem(
      businessId: businessId,
      businessName: businessName,
      imageUrl: imageUrl,
      business: Business.fromFirestore(
        id: businessId,
        data: {
          'name': businessName,
          'category': category,
          'imageUrl': imageUrl,
        },
      ),
      planId: planId,
      planName: planName,
      billingPeriod: billingPeriod as String?,
      priceInr: priceInr,
      validity: validity,
      benefits: List<String>.unmodifiable(benefits.cast<String>()),
      isTestPlan: isTestPlan,
    );
    if (!item.hasValidPlan) return null;
    return item;
  }

  bool get isBusinessEntry => planId == null;

  String? get billingPeriodLabel {
    final value = (billingPeriod ?? '').trim().toLowerCase();
    if (value.contains('month')) return 'Monthly';
    if (value.contains('year') || value.contains('annual')) return 'Yearly';

    final identifiers = '${planId ?? ''} ${planName ?? ''}'.toLowerCase();
    if (identifiers.contains('month')) return 'Monthly';
    if (identifiers.contains('year') || identifiers.contains('annual')) {
      return 'Yearly';
    }
    return null;
  }

  bool get hasValidPlan =>
      businessId.trim().isNotEmpty &&
      businessName.trim().isNotEmpty &&
      planId?.trim().isNotEmpty == true &&
      planName?.trim().isNotEmpty == true &&
      priceInr != null &&
      priceInr! > 0 &&
      validity?.trim().isNotEmpty == true;
}

class CustomerCartService extends ChangeNotifier {
  CustomerCartService({
    Future<SharedPreferences> Function()? preferencesLoader,
    bool? debugMode,
  }) : _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance,
       _debugMode = debugMode ?? kDebugMode;

  static final instance = CustomerCartService();

  static const _customerStoragePrefix = 'subberry.customerCart.v1.';
  static const _demoStoragePrefix = 'subberry.demoCustomerCart.v1.';

  final Future<SharedPreferences> Function() _preferencesLoader;
  final bool _debugMode;

  final List<CustomerCartItem> _items = [];
  final List<CustomerCartItem> _testItems = [];
  String? _activeCustomerUid;
  Future<void>? _restoreFuture;
  Future<void> _writeQueue = Future<void>.value();
  int _sessionGeneration = 0;
  bool _isRestoring = false;
  bool _restoreFailed = false;
  Object? _storageError;
  bool _hasActivatedCustomer = false;

  List<CustomerCartItem> get items =>
      List.unmodifiable([..._items, ..._testItems]);
  List<CustomerCartItem> get customerItems => List.unmodifiable(_items);
  List<CustomerCartItem> get testItems => _canUseDemoItems
      ? List.unmodifiable(_testItems)
      : const <CustomerCartItem>[];
  String? get activeCustomerUid => _activeCustomerUid;
  bool get isRestoring => _isRestoring;
  Object? get storageError => _storageError;
  bool get _canUseDemoItems => _debugMode && isCartTestModeEnabled;

  Future<void> activateCustomer(String? uid) {
    final customerUid = uid?.trim();
    final normalizedUid = customerUid == null || customerUid.isEmpty
        ? null
        : customerUid;
    if (_hasActivatedCustomer && normalizedUid == _activeCustomerUid) {
      return _restoreFuture ?? Future<void>.value();
    }

    _hasActivatedCustomer = true;
    _activeCustomerUid = normalizedUid;
    final generation = ++_sessionGeneration;
    _restoreFuture = null;
    _isRestoring = normalizedUid != null;
    _restoreFailed = false;
    _storageError = null;
    _items.clear();
    _testItems.clear();
    notifyListeners();
    if (normalizedUid == null) return Future<void>.value();

    final restore = _restoreCustomer(normalizedUid, generation);
    _restoreFuture = restore;
    return restore;
  }

  Future<void> _restoreCustomer(String uid, int generation) async {
    List<CustomerCartItem> customerItems = const [];
    List<CustomerCartItem> demoItems = const [];
    Object? readError;
    try {
      final preferences = await _preferencesLoader();
      if (!_isCurrentSession(uid, generation)) return;
      try {
        customerItems = _decodeItems(
          preferences.getString('$_customerStoragePrefix$uid'),
          isTestPlan: false,
        );
      } on Object catch (error, stackTrace) {
        readError = error;
        _logStorageError(
          'Could not restore the customer Cart',
          error,
          stackTrace,
        );
      }
      if (_canUseDemoItems) {
        try {
          demoItems = _decodeItems(
            preferences.getString('$_demoStoragePrefix$uid'),
            isTestPlan: true,
          );
        } on Object catch (error, stackTrace) {
          readError ??= error;
          _logStorageError(
            'Could not restore the demo Cart',
            error,
            stackTrace,
          );
        }
      }
    } on Object catch (error, stackTrace) {
      readError = error;
      _logStorageError('Could not read the saved Cart', error, stackTrace);
    }

    if (!_isCurrentSession(uid, generation)) return;
    _items
      ..clear()
      ..addAll(customerItems);
    _testItems
      ..clear()
      ..addAll(demoItems);
    _isRestoring = false;
    _restoreFailed = readError != null;
    _storageError = readError;
    notifyListeners();
  }

  bool _isCurrentSession(String uid, int generation) =>
      generation == _sessionGeneration && uid == _activeCustomerUid;

  List<CustomerCartItem> _decodeItems(
    String? encoded, {
    required bool isTestPlan,
  }) {
    if (encoded == null || encoded.isEmpty) return const [];
    final decoded = jsonDecode(encoded);
    if (decoded is! Map<String, dynamic> ||
        decoded['version'] != 1 ||
        decoded['items'] is! List) {
      throw const FormatException('Saved Cart data has an invalid format.');
    }

    final restored = <CustomerCartItem>[];
    final seenBusinesses = <String>{};
    for (final value in decoded['items'] as List) {
      final item = CustomerCartItem.fromStorageMap(
        value,
        isTestPlan: isTestPlan,
      );
      if (item == null ||
          seenBusinesses.contains(item.businessId) ||
          (isTestPlan && !_isKnownDemoPlan(item)) ||
          (!isTestPlan && item.planId!.startsWith('cart-test-'))) {
        throw const FormatException(
          'Saved Cart data contains an invalid or duplicate item.',
        );
      }
      seenBusinesses.add(item.businessId);
      restored.add(item);
    }
    return List.unmodifiable(restored);
  }

  bool _isKnownDemoPlan(CustomerCartItem item) =>
      cartTestPlanRecordsFor(item.businessId)
          .any((plan) => plan['id'] == item.planId);

  void _schedulePersistence() {
    final uid = _activeCustomerUid;
    if (uid == null || _isRestoring || _restoreFailed) return;
    final customerSnapshot = _encodeItems(_items);
    final demoSnapshot = _canUseDemoItems ? _encodeItems(_testItems) : null;
    _writeQueue = _writeQueue.then(
      (_) => _persistSnapshot(uid, customerSnapshot, demoSnapshot),
    );
  }

  String _encodeItems(List<CustomerCartItem> items) => jsonEncode({
    'version': 1,
    'items': items.map((item) => item.toStorageMap()).toList(growable: false),
  });

  Future<void> _persistSnapshot(
    String uid,
    String customerSnapshot,
    String? demoSnapshot,
  ) async {
    try {
      final preferences = await _preferencesLoader();
      final savedCustomerCart = await preferences.setString(
        '$_customerStoragePrefix$uid',
        customerSnapshot,
      );
      if (!savedCustomerCart) {
        throw StateError(
          'The customer Cart could not be saved on this device.',
        );
      }
      if (demoSnapshot != null) {
        final savedDemoCart = await preferences.setString(
          '$_demoStoragePrefix$uid',
          demoSnapshot,
        );
        if (!savedDemoCart) {
          throw StateError('The demo Cart could not be saved on this device.');
        }
      }
      if (uid == _activeCustomerUid) {
        _storageError = null;
        notifyListeners();
      }
    } on Object catch (error, stackTrace) {
      _logStorageError('Could not save the Cart', error, stackTrace);
      if (uid == _activeCustomerUid) {
        _storageError = error;
        notifyListeners();
      }
    }
  }

  Future<void> waitForPendingWrites() => _writeQueue;

  void clear() {
    if (_isRestoring) {
      _storageError = StateError('Wait for Cart restoration to finish.');
      notifyListeners();
      return;
    }
    _items.clear();
    _testItems.clear();
    _restoreFailed = false;
    notifyListeners();
    _schedulePersistence();
  }

  Future<void> clearPersistedDemoCarts() async {
    if (_isRestoring) {
      throw StateError('Wait for Cart restoration to finish.');
    }
    try {
      final preferences = await _preferencesLoader();
      final demoKeys = preferences
          .getKeys()
          .where((key) => key.startsWith(_demoStoragePrefix))
          .toList(growable: false);
      for (final key in demoKeys) {
        if (!await preferences.remove(key)) {
          throw StateError('A saved demo Cart could not be removed.');
        }
      }
      _testItems.clear();
      notifyListeners();
    } on Object catch (error, stackTrace) {
      _storageError = error;
      _logStorageError('Could not clear saved demo Carts', error, stackTrace);
      notifyListeners();
      rethrow;
    }
  }

  void _logStorageError(String message, Object error, StackTrace stackTrace) {
    debugPrint('$message: $error');
    debugPrintStack(stackTrace: stackTrace);
  }

  CustomerCartItem? itemForBusiness(
    String businessId, {
    bool isTestPlan = false,
  }) {
    final items = isTestPlan ? _testItems : _items;
    for (final item in items) {
      if (item.businessId == businessId) return item;
    }
    return null;
  }

  CustomerCartAddResult add(CustomerCartItem item) {
    if (_isRestoring) return CustomerCartAddResult.storageNotReady;
    if (!item.hasValidPlan ||
        (item.isTestPlan && !_canUseDemoItems) ||
        (!item.isTestPlan && item.planId!.startsWith('cart-test-'))) {
      return CustomerCartAddResult.invalidItem;
    }
    final existing = itemForBusiness(
      item.businessId,
      isTestPlan: item.isTestPlan,
    );
    if (existing != null) {
      return existing.planId == item.planId
          ? CustomerCartAddResult.duplicate
          : CustomerCartAddResult.replacementRequired;
    }
    (item.isTestPlan ? _testItems : _items).add(item);
    notifyListeners();
    _schedulePersistence();
    return CustomerCartAddResult.added;
  }

  CustomerCartAddResult replacePlan(CustomerCartItem item) {
    if (_isRestoring) return CustomerCartAddResult.storageNotReady;
    if (!item.hasValidPlan ||
        (item.isTestPlan && !_canUseDemoItems) ||
        (!item.isTestPlan && item.planId!.startsWith('cart-test-'))) {
      return CustomerCartAddResult.invalidItem;
    }
    final items = item.isTestPlan ? _testItems : _items;
    final index = items.indexWhere(
      (existing) => existing.businessId == item.businessId,
    );
    if (index == -1) return add(item);
    if (items[index].planId == item.planId) {
      return CustomerCartAddResult.duplicate;
    }
    items[index] = item;
    notifyListeners();
    _schedulePersistence();
    return CustomerCartAddResult.replaced;
  }

  void remove(CustomerCartItem item) {
    if (_isRestoring) {
      _storageError = StateError('Wait for Cart restoration to finish.');
      notifyListeners();
      return;
    }
    final items = item.isTestPlan ? _testItems : _items;
    final oldLength = items.length;
    items.removeWhere(
      (existing) =>
          existing.businessId == item.businessId &&
          existing.planId == item.planId,
    );
    if (items.length == oldLength) return;
    notifyListeners();
    _schedulePersistence();
  }
}
