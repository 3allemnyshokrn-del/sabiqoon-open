import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores the user's optional provider key on this device only.
///
/// The key is sent to the authenticated AI gateway only while making a
/// request. It is never written to Firestore or AI telemetry.
class PersonalAiConfigService {
  PersonalAiConfigService._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _keyPrefix = 'personal_ai_config_v1_';

  static String? _currentStorageKey() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return null;
    return '$_keyPrefix$uid';
  }

  static Future<Map<String, dynamic>?> readSettings() async {
    final storageKey = _currentStorageKey();
    if (storageKey == null) return null;

    final raw = await _storage.read(key: storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> loadForRequest() async {
    final settings = await readSettings();
    if (settings?['enabled'] != true) return null;

    final provider = settings?['provider'];
    final apiKey = settings?['apiKey'];
    final model = settings?['model'];
    if (provider is! String || apiKey is! String || model is! String ||
        provider.isEmpty || apiKey.trim().isEmpty || model.trim().isEmpty) {
      return null;
    }

    return {
      'enabled': true,
      'provider': provider,
      'apiKey': apiKey.trim(),
      'model': model.trim(),
      'priority': settings?['priority'] == 'personal_first'
          ? 'personal_first'
          : 'app_first',
    };
  }

  static Future<void> save({
    required bool enabled,
    required String provider,
    required String apiKey,
    required String model,
    required String priority,
  }) async {
    final storageKey = _currentStorageKey();
    if (storageKey == null) {
      throw StateError('يجب تسجيل الدخول لحفظ إعدادات مفتاح API.');
    }
    await _storage.write(
      key: storageKey,
      value: jsonEncode({
        'enabled': enabled,
        'provider': provider,
        'apiKey': apiKey.trim(),
        'model': model.trim(),
        'priority': priority == 'personal_first'
            ? 'personal_first'
            : 'app_first',
      }),
    );
  }

  static Future<void> clear() async {
    final storageKey = _currentStorageKey();
    if (storageKey != null) await _storage.delete(key: storageKey);
  }
}
