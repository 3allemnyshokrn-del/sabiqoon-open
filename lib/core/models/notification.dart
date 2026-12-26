import 'package:cloud_firestore/cloud_firestore.dart';

enum NotificationType {
  sessionRequest,
  sessionAccepted,
  sessionRejected,
  sessionRescheduled,
  rescheduleAccepted,
  sessionEnded,
  directSessionRequest,
  relationshipRequest,
  publicRequest,
  competitionSessionRequest,
  relationshipAccepted,
  system,
}

enum NotificationStatus { unread, read }

class AppNotification {
  final String id;
  final String recipientUid;
  final String senderUid;
  final String senderName;
  final NotificationType type;
  final String title;
  final String body;
  final String? referenceId;
  final NotificationStatus status;
  final DateTime createdAt;

  AppNotification({
    required this.id,
    required this.recipientUid,
    required this.senderUid,
    required this.senderName,
    required this.type,
    required this.title,
    required this.body,
    this.referenceId,
    this.status = NotificationStatus.unread,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'recipientUid': recipientUid,
      'senderUid': senderUid,
      'senderName': senderName,
      'type': type.name,
      'title': title,
      'body': body,
      if (referenceId != null) 'referenceId': referenceId,
      'status': status.name,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  static AppNotification fromFirestore(String id, Map<String, dynamic> data) {
    return AppNotification(
      id: id,
      recipientUid: data['recipientUid'] ?? '',
      senderUid: data['senderUid'] ?? '',
      senderName: data['senderName'] ?? '',
      type: NotificationType.values.firstWhere(
        (e) => e.name == data['type'],
        orElse: () => NotificationType.sessionRequest,
      ),
      title: data['title'] ?? '',
      body: data['body'] ?? '',
      referenceId: data['referenceId'],
      status: NotificationStatus.values.firstWhere(
        (e) => e.name == data['status'],
        orElse: () => NotificationStatus.unread,
      ),
      createdAt: _parseTimestamp(data['createdAt']),
    );
  }

  static DateTime _parseTimestamp(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.now();
  }
}
