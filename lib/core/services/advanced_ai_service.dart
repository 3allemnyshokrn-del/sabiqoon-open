import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Client-side access display only. The callable AI gateway remains the final
/// authority and checks the authenticated user on every generation request.
class AdvancedAiService {
  static Future<bool> hasAiAccess(String uid) async {
    if (uid.isEmpty) return false;

    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      final data = userDoc.data();
      if (data != null) {
        if (data['role'] == 'admin') return true;
        final override = data['aiOverrideStatus'];
        if (override is bool) return override;
      }
    } catch (_) {
      debugPrint('AI access display check failed.');
    }

    try {
      final publicAccess = await FirebaseFirestore.instance
          .doc('settings/ai_access')
          .get();
      final value = publicAccess.data()?['defaultAiAccess'];
      if (value is bool) return value;
    } catch (_) {
      debugPrint('Public AI access setting could not be read.');
    }

    // This only controls whether the screen is shown. The server still denies
    // the actual generation call if account access is disabled.
    return true;
  }

  static Future<void> updateUserAiOverride(String uid, bool? status) async {
    if (uid.isEmpty) throw ArgumentError.value(uid, 'uid');
    final docRef = FirebaseFirestore.instance.collection('users').doc(uid);
    if (status == null) {
      await docRef.update({'aiOverrideStatus': FieldValue.delete()});
    } else {
      await docRef.update({'aiOverrideStatus': status});
    }
  }
}