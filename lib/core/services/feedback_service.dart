
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import '../models/feedback_model.dart';

class FeedbackService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;

  Stream<List<FeedbackModel>> get feedbacksStream {
    return _firestore
        .collection('feedbacks')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) =>
            snapshot.docs.map((doc) => FeedbackModel.fromFirestore(doc)).toList());
  }

  Future<void> submitFeedback({
    required String text,
    Uint8List? imageBytes,
  }) async {
    final normalizedText = text.trim();
    if (normalizedText.isEmpty || normalizedText.length > 3000) {
      throw const FormatException('اكتب ملاحظة من 1 إلى 3000 محرف.');
    }
    if (imageBytes != null && imageBytes.length > 2 * 1024 * 1024) {
      throw const FormatException('يجب ألا يتجاوز حجم صورة الملاحظة 2 ميجابايت.');
    }

    final payload = <String, dynamic>{'text': normalizedText};
    if (imageBytes != null) payload['imageBase64'] = base64Encode(imageBytes);
    final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable(
          'submitFeedback',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
        )
        .call(payload);
    if (result.data is! Map || result.data['feedbackId'] is! String) {
      throw StateError('استجابة إرسال الملاحظة غير صالحة.');
    }
  }

  Future<void> deleteFeedback(String feedbackId, String? imageUrl) async {
    // Delete from Firestore
    await _firestore.collection('feedbacks').doc(feedbackId).delete();

    // Delete image from Storage if exists
    if (imageUrl != null && imageUrl.isNotEmpty) {
      try {
        final ref = _storage.refFromURL(imageUrl);
        await ref.delete();
      } catch (e) {
        debugPrint('Error deleting feedback image: $e');
      }
    }
  }
}
