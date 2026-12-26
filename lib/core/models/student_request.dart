import 'package:cloud_firestore/cloud_firestore.dart';

class StudentRequest {
  final String id;
  final String studentUid;
  final String assistantUid;
  final String studentName;
  final String assistantName;
  final String status;
  final String type; // 'recitation' or 'relationship'
  final String? initiatorUid;
  final DateTime createdAt;

  StudentRequest({
    required this.id,
    required this.studentUid,
    required this.assistantUid,
    required this.studentName,
    this.assistantName = '',
    this.status = 'pending',
    this.type = 'recitation',
    this.initiatorUid,
    required this.createdAt,
  });

  bool get isPending => status == 'pending';

  factory StudentRequest.fromFirestore(String docId, Map<String, dynamic> data) {
    return StudentRequest(
      id: docId,
      studentUid: data['studentUid'] ?? '',
      assistantUid: data['assistantUid'] ?? '',
      studentName: data['studentName'] ?? '',
      assistantName: data['assistantName'] ?? '',
      status: data['status'] ?? 'pending',
      type: data['type'] ?? 'recitation',
      initiatorUid: data['initiatorUid'],
      createdAt: _parseTimestamp(data['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'studentUid': studentUid,
      'assistantUid': assistantUid,
      'studentName': studentName,
      'assistantName': assistantName,
      'status': status,
      'type': type,
      'initiatorUid': initiatorUid,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  static DateTime _parseTimestamp(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    return DateTime.now();
  }
}
