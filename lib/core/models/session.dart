import 'package:cloud_firestore/cloud_firestore.dart';
import 'recitation_request.dart';

enum SessionStatus { pending, active, completed, rejected, cancelled }

enum AssistantResponse { none, accepted, rejected, rescheduled }

class Session {
  final String id;
  final String studentUid;
  final String assistantUid;
  final SessionStatus status;
  final String? boardDocId;
  final int? partId;
  final DateTime requestedAt;
  final DateTime? proposedTime;
  final String? message;
  final AssistantResponse assistantResponse;
  final DateTime? assistantProposedTime;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final String? notes;
  final int totalMistakes;
  final int criticalMistakes;
  final int currentBoardIndex;
  final List<RequestSegment> segments;
  final List<String> completedBoardDocIds;
  final String? planId;
  final String planType;

  /// none, scheduled, mixed, extra_only, or manual.
  final String planSelectionMode;

  Session({
    required this.id,
    required this.studentUid,
    required this.assistantUid,
    required this.status,
    this.boardDocId,
    this.partId,
    required this.requestedAt,
    this.proposedTime,
    this.message,
    this.assistantResponse = AssistantResponse.none,
    this.assistantProposedTime,
    this.startedAt,
    this.endedAt,
    this.notes,
    this.totalMistakes = 0,
    this.criticalMistakes = 0,
    this.currentBoardIndex = 0,
    this.segments = const [],
    this.completedBoardDocIds = const [],
    this.planId,
    this.planType = 'memorization',
    this.planSelectionMode = 'none',
  });

  factory Session.fromFirestore(String docId, Map<String, dynamic> data) {
    String statusStr = data['status'] ?? 'pending';
    SessionStatus status;
    switch (statusStr) {
      case 'active':
      case 'finalizing':
        status = SessionStatus.active;
        break;
      case 'completed':
        status = SessionStatus.completed;
        break;
      case 'rejected':
        status = SessionStatus.rejected;
        break;
      case 'cancelled':
        status = SessionStatus.cancelled;
        break;
      default:
        status = SessionStatus.pending;
    }

    String responseStr = data['assistantResponse'] ?? 'none';
    AssistantResponse response;
    switch (responseStr) {
      case 'accepted':
        response = AssistantResponse.accepted;
        break;
      case 'rejected':
        response = AssistantResponse.rejected;
        break;
      case 'rescheduled':
        response = AssistantResponse.rescheduled;
        break;
      default:
        response = AssistantResponse.none;
    }

    return Session(
      id: docId,
      studentUid: data['studentUid'] ?? '',
      assistantUid: data['assistantUid'] ?? '',
      status: status,
      boardDocId: data['boardDocId'],
      partId: data['partId'],
      requestedAt: _parseTimestamp(data['requestedAt']),
      proposedTime: _parseNullableTimestamp(data['proposedTime']),
      message: data['message'],
      assistantResponse: response,
      assistantProposedTime: _parseNullableTimestamp(
        data['assistantProposedTime'],
      ),
      startedAt: _parseNullableTimestamp(data['startedAt']),
      endedAt: _parseNullableTimestamp(data['endedAt']),
      notes: data['notes'],
      totalMistakes: data['totalMistakes'] ?? 0,
      criticalMistakes: data['criticalMistakes'] ?? 0,
      currentBoardIndex: data['currentBoardIndex'] ?? 0,
      segments:
          (data['segments'] as List<dynamic>?)
              ?.map((s) => RequestSegment.fromMap(s as Map<String, dynamic>))
              .toList() ??
          [],
      completedBoardDocIds: List<String>.from(
        data['completedBoardDocIds'] as List? ?? const [],
      ),
      planId: data['planId'] as String?,
      planType: data['planType'] as String? ?? 'memorization',
      planSelectionMode: data['planSelectionMode'] as String? ?? 'none',
    );
  }

  static DateTime _parseTimestamp(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    return DateTime.now();
  }

  static DateTime? _parseNullableTimestamp(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    return null;
  }

  Map<String, dynamic> toMap() {
    return {
      'studentUid': studentUid,
      'assistantUid': assistantUid,
      'status': status.name,
      'boardDocId': boardDocId,
      'partId': partId,
      'requestedAt': requestedAt,
      'proposedTime': proposedTime,
      'message': message,
      'assistantResponse': assistantResponse.name,
      'assistantProposedTime': assistantProposedTime,
      'startedAt': startedAt,
      'endedAt': endedAt,
      'notes': notes,
      'totalMistakes': totalMistakes,
      'criticalMistakes': criticalMistakes,
      'currentBoardIndex': currentBoardIndex,
      'segments': segments.map((s) => s.toMap()).toList(),
      'completedBoardDocIds': completedBoardDocIds,
      if (planId != null) 'planId': planId,
      'planType': planType,
      'planSelectionMode': planSelectionMode,
    };
  }

  Session copyWith({
    SessionStatus? status,
    String? boardDocId,
    int? partId,
    DateTime? proposedTime,
    String? message,
    AssistantResponse? assistantResponse,
    DateTime? assistantProposedTime,
    DateTime? startedAt,
    DateTime? endedAt,
    String? notes,
    int? totalMistakes,
    int? criticalMistakes,
    int? currentBoardIndex,
    List<RequestSegment>? segments,
    List<String>? completedBoardDocIds,
    String? planType,
    String? planSelectionMode,
  }) {
    return Session(
      id: id,
      studentUid: studentUid,
      assistantUid: assistantUid,
      status: status ?? this.status,
      boardDocId: boardDocId ?? this.boardDocId,
      partId: partId ?? this.partId,
      requestedAt: requestedAt,
      proposedTime: proposedTime ?? this.proposedTime,
      message: message ?? this.message,
      assistantResponse: assistantResponse ?? this.assistantResponse,
      assistantProposedTime:
          assistantProposedTime ?? this.assistantProposedTime,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      notes: notes ?? this.notes,
      totalMistakes: totalMistakes ?? this.totalMistakes,
      criticalMistakes: criticalMistakes ?? this.criticalMistakes,
      currentBoardIndex: currentBoardIndex ?? this.currentBoardIndex,
      segments: segments ?? this.segments,
      completedBoardDocIds: completedBoardDocIds ?? this.completedBoardDocIds,
      planId: planId,
      planType: planType ?? this.planType,
      planSelectionMode: planSelectionMode ?? this.planSelectionMode,
    );
  }

  String get statusLabel {
    switch (status) {
      case SessionStatus.pending:
        switch (assistantResponse) {
          case AssistantResponse.accepted:
            return 'مقبول - بانتظار الموعد';
          case AssistantResponse.rescheduled:
            return 'اقترح المساعد موعداً آخر';
          case AssistantResponse.rejected:
            return 'مرفوض';
          case AssistantResponse.none:
            return 'في الانتظار';
        }
      case SessionStatus.active:
        return 'نشط';
      case SessionStatus.completed:
        return 'مكتمل';
      case SessionStatus.rejected:
        return 'مرفوض';
      case SessionStatus.cancelled:
        return 'ملغي';
    }
  }
}
