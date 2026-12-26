import 'package:cloud_firestore/cloud_firestore.dart';

class RequestSegment {
  final int partId;
  final List<int> boardIds;
  final List<int> reviewBoardIds;
  final List<int> nearReviewBoardIds;
  final List<int> reinforcementBoardIds;
  final List<int> extraNewBoardIds;
  final List<int> extraReviewBoardIds;
  final List<int> extraReadingBoardIds;

  RequestSegment({
    required this.partId,
    required this.boardIds,
    this.reviewBoardIds = const [],
    this.nearReviewBoardIds = const [],
    this.reinforcementBoardIds = const [],
    this.extraNewBoardIds = const [],
    this.extraReviewBoardIds = const [],
    this.extraReadingBoardIds = const [],
  });

  /// All boards requested by this segment, regardless of category.
  List<int> get allRequestedBoardIds => [
    ...boardIds,
    ...reviewBoardIds,
    ...nearReviewBoardIds,
    ...reinforcementBoardIds,
    ...extraNewBoardIds,
    ...extraReviewBoardIds,
    ...extraReadingBoardIds,
  ];

  List<int> get allExtraBoardIds => [
    ...extraNewBoardIds,
    ...extraReviewBoardIds,
    ...extraReadingBoardIds,
  ];

  factory RequestSegment.fromMap(Map<String, dynamic> data) {
    return RequestSegment(
      partId: data['partId'] ?? 0,
      boardIds: List<int>.from(data['boardIds'] ?? []),
      reviewBoardIds: List<int>.from(data['reviewBoardIds'] ?? []),
      nearReviewBoardIds: List<int>.from(
        (data['nearReviewBoardIds'] as List?) ?? [],
      ),
      reinforcementBoardIds: List<int>.from(
        (data['reinforcementBoardIds'] as List?) ?? [],
      ),
      extraNewBoardIds: List<int>.from(
        (data['extraNewBoardIds'] as List?) ?? [],
      ),
      extraReviewBoardIds: List<int>.from(
        (data['extraReviewBoardIds'] as List?) ?? [],
      ),
      extraReadingBoardIds: List<int>.from(
        (data['extraReadingBoardIds'] as List?) ?? [],
      ),
    );
  }

  Map<String, dynamic> toMap() => {
    'partId': partId,
    'boardIds': boardIds,
    'reviewBoardIds': reviewBoardIds,
    if (nearReviewBoardIds.isNotEmpty) 'nearReviewBoardIds': nearReviewBoardIds,
    if (reinforcementBoardIds.isNotEmpty)
      'reinforcementBoardIds': reinforcementBoardIds,
    if (extraNewBoardIds.isNotEmpty) 'extraNewBoardIds': extraNewBoardIds,
    if (extraReviewBoardIds.isNotEmpty)
      'extraReviewBoardIds': extraReviewBoardIds,
    if (extraReadingBoardIds.isNotEmpty)
      'extraReadingBoardIds': extraReadingBoardIds,
  };
}

class RecitationRequest {
  final String id;
  final String studentUid;
  final String studentName;
  final List<String> assistantUids;
  final String? targetAssistantUid;
  final String? claimedBy;
  final String status;
  final List<RequestSegment> segments;
  final String sessionType;
  final DateTime createdAt;
  final DateTime? scheduledAt;
  final bool isRecurring;
  final List<int>? recurringDays; // 1 = Monday, 7 = Sunday
  final DateTime? availableUntil; // For immediate requests TTL
  final String? planId;
  final String planType;

  /// none, scheduled, mixed, extra_only, or manual.
  final String planSelectionMode;

  final int totalPages;
  final Map<String, dynamic>? pendingAcceptance;
  final List<Map<String, dynamic>> queuedAcceptances;

  RecitationRequest({
    required this.id,
    required this.studentUid,
    required this.studentName,
    required this.assistantUids,
    this.targetAssistantUid,
    this.claimedBy,
    this.status = 'open',
    this.segments = const [],
    this.sessionType = 'new',
    required this.createdAt,
    this.scheduledAt,
    this.isRecurring = false,
    this.recurringDays,
    this.availableUntil,
    this.planId,
    this.planType = 'memorization',
    this.planSelectionMode = 'none',
    this.totalPages = 0,
    this.pendingAcceptance,
    this.queuedAcceptances = const [],
  });

  bool get isOpen => status == 'open';
  bool get isClaimed => status == 'claimed';

  String get segmentsLabel {
    if (segments.isEmpty) return '';
    return segments.map((s) => 'الجزء ${s.partId}').join('، ');
  }

  factory RecitationRequest.fromFirestore(
    String docId,
    Map<String, dynamic> data,
  ) {
    return RecitationRequest(
      id: docId,
      studentUid: data['studentUid'] ?? '',
      studentName: data['studentName'] ?? '',
      assistantUids: List<String>.from(data['assistantUids'] ?? []),
      targetAssistantUid: data['targetAssistantUid'],
      claimedBy: data['claimedBy'],
      status: data['status'] ?? 'open',
      segments:
          (data['segments'] as List<dynamic>?)
              ?.map((s) => RequestSegment.fromMap(s as Map<String, dynamic>))
              .toList() ??
          [],
      sessionType: data['sessionType'] ?? 'new',
      createdAt: _parseTimestamp(data['createdAt']),
      scheduledAt: data['scheduledAt'] != null
          ? (data['scheduledAt'] as Timestamp).toDate()
          : null,
      isRecurring: data['isRecurring'] ?? false,
      recurringDays: data['recurringDays'] != null
          ? List<int>.from(data['recurringDays'])
          : null,
      availableUntil: data['availableUntil'] != null
          ? (data['availableUntil'] as Timestamp).toDate()
          : null,
      planId: data['planId'] as String?,
      planType: data['planType'] as String? ?? 'memorization',
      planSelectionMode: data['planSelectionMode'] as String? ?? 'none',
      totalPages: data['totalPages'] ?? 0,
      pendingAcceptance: data['pendingAcceptance'] as Map<String, dynamic>?,
      queuedAcceptances:
          (data['queuedAcceptances'] as List<dynamic>?)
              ?.map((e) => e as Map<String, dynamic>)
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toMap() => {
    'studentUid': studentUid,
    'studentName': studentName,
    'assistantUids': assistantUids,
    'targetAssistantUid': targetAssistantUid,
    'claimedBy': claimedBy,
    'status': status,
    'segments': segments.map((s) => s.toMap()).toList(),
    'sessionType': sessionType,
    'createdAt': Timestamp.fromDate(createdAt),
    if (scheduledAt != null) 'scheduledAt': Timestamp.fromDate(scheduledAt!),
    'isRecurring': isRecurring,
    if (recurringDays != null) 'recurringDays': recurringDays,
    if (availableUntil != null)
      'availableUntil': Timestamp.fromDate(availableUntil!),
    if (planId != null) 'planId': planId,
    'planType': planType,
    'planSelectionMode': planSelectionMode,
    'totalPages': totalPages,
    'pendingAcceptance': pendingAcceptance,
    'queuedAcceptances': queuedAcceptances,
  };

  static DateTime _parseTimestamp(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    return DateTime.now();
  }
}
