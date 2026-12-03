import 'package:flutter/foundation.dart';

const bool _cartTestModeRequested = bool.fromEnvironment(
  'CART_TEST_MODE',
  defaultValue: true,
);

bool get isCartTestModeEnabled => kDebugMode && _cartTestModeRequested;

const Map<String, List<Map<String, dynamic>>> _testPlanRecordsByBusiness = {
  'NOJ9ZUxtuq3Y7E6ORL9Z': [
    {
      'id': 'cart-test-cream-stone-monthly',
      'name': 'Monthly Membership',
      'pricePaise': 29900,
      'currency': 'INR',
      'billingPeriod': 'monthly',
      'duration': '1 month',
      'description': 'Temporary local Cart testing plan.',
      'benefits': ['10% discount on purchases.'],
      'enabled': true,
      'testOnly': true,
    },
    {
      'id': 'cart-test-cream-stone-yearly',
      'name': 'Yearly Membership',
      'pricePaise': 299900,
      'currency': 'INR',
      'billingPeriod': 'yearly',
      'duration': '1 year',
      'description': 'Temporary local Cart testing plan.',
      'benefits': ['15% discount on purchases.'],
      'enabled': true,
      'testOnly': true,
    },
  ],
  '7spiHppT5TAF9aCe27t0': [
    {
      'id': 'cart-test-exceloe-monthly',
      'name': 'Monthly Membership',
      'pricePaise': 49900,
      'currency': 'INR',
      'billingPeriod': 'monthly',
      'duration': '1 month',
      'description': 'Temporary local Cart testing plan.',
      'benefits': ['Monthly membership benefits.'],
      'enabled': true,
      'testOnly': true,
    },
    {
      'id': 'cart-test-exceloe-yearly',
      'name': 'Yearly Membership',
      'pricePaise': 499900,
      'currency': 'INR',
      'billingPeriod': 'yearly',
      'duration': '1 year',
      'description': 'Temporary local Cart testing plan.',
      'benefits': ['Annual membership benefits.'],
      'enabled': true,
      'testOnly': true,
    },
  ],
  'ntMEJUhbke6OKqeUhVdo': [
    {
      'id': 'cart-test-tatagroups-monthly',
      'name': 'Monthly Membership',
      'pricePaise': 59900,
      'currency': 'INR',
      'billingPeriod': 'monthly',
      'duration': '1 month',
      'description': 'Temporary local Cart testing plan.',
      'benefits': ['Monthly membership benefits.'],
      'enabled': true,
      'testOnly': true,
    },
    {
      'id': 'cart-test-tatagroups-yearly',
      'name': 'Yearly Membership',
      'pricePaise': 599900,
      'currency': 'INR',
      'billingPeriod': 'yearly',
      'duration': '1 year',
      'description': 'Temporary local Cart testing plan.',
      'benefits': ['Annual membership benefits.'],
      'enabled': true,
      'testOnly': true,
    },
  ],
};

List<Map<String, dynamic>> cartTestPlanRecordsFor(String businessId) =>
    _testPlanRecordsByBusiness[businessId] ?? const [];

bool isCartTestBusiness(String businessId) =>
    _testPlanRecordsByBusiness.containsKey(businessId);
