import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

class CustomerNotificationService {
  CustomerNotificationService._();

  static final instance = CustomerNotificationService._();

  StreamSubscription<String>? _registrationSubscription;
  String? _registeredUid;
  String? _registeredToken;

  Future<void> registerCustomer(String uid) async {
    if (kIsWeb || uid.trim().isEmpty) return;
    if (_registeredUid == uid && _registrationSubscription != null) return;

    try {
      await _registrationSubscription?.cancel();
      _registeredUid = uid;
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (permission.authorizationStatus == AuthorizationStatus.denied) return;

      _registrationSubscription = messaging.onRegistered.listen(
        (registrationId) => unawaited(_saveToken(uid, registrationId)),
        onError: (Object error, StackTrace stackTrace) {
          _reportError(error, stackTrace, 'FCM registration refresh');
        },
      );
      await messaging.register();
    } on Object catch (error, stackTrace) {
      _reportError(error, stackTrace, 'FCM initialization');
    }
  }

  Future<void> unregisterCustomer() async {
    final uid = _registeredUid;
    final token = _registeredToken;
    await _registrationSubscription?.cancel();
    _registrationSubscription = null;
    _registeredUid = null;
    _registeredToken = null;
    if (uid == null) return;
    try {
      await FirebaseMessaging.instance.unregister();
      if (token == null) return;
      await FirebaseFirestore.instance
          .collection('customers')
          .doc(uid)
          .collection('devices')
          .doc(token)
          .delete();
    } on Object catch (error, stackTrace) {
      _reportError(error, stackTrace, 'FCM token removal');
    }
  }

  Future<void> _saveToken(String uid, String token) async {
    try {
      if (token.contains('/') || token.length > 1500) {
        throw StateError(
          'Firebase Messaging returned an invalid device token.',
        );
      }
      await FirebaseFirestore.instance
          .collection('customers')
          .doc(uid)
          .collection('devices')
          .doc(token)
          .set({
            'registrationId': token,
            'platform': defaultTargetPlatform.name,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
      _registeredUid = uid;
      _registeredToken = token;
    } on Object catch (error, stackTrace) {
      _reportError(error, stackTrace, 'FCM token registration');
    }
  }

  void _reportError(Object error, StackTrace stackTrace, String context) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'Subberry $context',
      ),
    );
  }
}
