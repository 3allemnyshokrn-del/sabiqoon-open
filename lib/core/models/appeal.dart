import 'package:cloud_firestore/cloud_firestore.dart';

class Appeal {
  final String id;
  final String studentUid;
  final String studentName;
  final String reason;
  final String status; // 'pending', 'approved', 'rejected'
  final DateTime createdAt;
  final DateTime? resolvedAt;
  final String? resolvedBy;

  Appeal({
    required this.id,
    required this.studentUid,
    required this.studentName,
    required this.reason,
    required this.status,
    required this.createdAt,
    this.resolvedAt,
    this.resolvedBy,
  });

  factory Appeal.fromFirestore(String id, Map<String, dynamic> data) {
    String? text(Object? value) => value is String ? value : null;
    DateTime? date(Object? value) => value is Timestamp ? value.toDate() : null;

    return Appeal(
      id: id,
      studentUid: text(data['studentUid']) ?? '',
      studentName: text(data['studentName']) ?? '',
      reason: text(data['reason']) ?? '',
      status: text(data['status']) ?? '',
      createdAt: date(data['createdAt']) ?? DateTime.now(),
      resolvedAt: date(data['resolvedAt']),
      resolvedBy: text(data['resolvedBy']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'studentUid': studentUid,
      'studentName': studentName,
      'reason': reason,
      'status': status,
      'createdAt': Timestamp.fromDate(createdAt),
      if (resolvedAt != null) 'resolvedAt': Timestamp.fromDate(resolvedAt!),
      if (resolvedBy != null) 'resolvedBy': resolvedBy,
    };
  }
}
