import 'package:cloud_firestore/cloud_firestore.dart';

class FeedbackModel {
  final String id;
  final String text;
  final String? imageUrl;
  final String userId;
  final String username;
  final DateTime createdAt;

  FeedbackModel({
    required this.id,
    required this.text,
    this.imageUrl,
    required this.userId,
    required this.username,
    required this.createdAt,
  });

  factory FeedbackModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return FeedbackModel(
      id: doc.id,
      text: data['text'] ?? '',
      imageUrl: data['imageUrl'],
      userId: data['userId'] ?? '',
      username: data['username'] ?? 'مجهول',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'text': text,
      'imageUrl': imageUrl,
      'userId': userId,
      'username': username,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }
}
