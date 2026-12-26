import 'package:cloud_firestore/cloud_firestore.dart';

class Competition {
  final String id;
  final String title;
  final String creatorId;
  final String creatorRole; // "admin" | "assistant"
  final String type; // "hifz" | "recitation"
  final String verificationType; // "designated" | "peer" — legacy
  final String? designatedAssistantId;
  final String? defaultVerificationRoute; // "assistants" | "peers" — new-route
  final int startPage;
  final int endPage;
  final DateTime startDate;
  final DateTime endDate;
  final int participantsCount;
  final List<String> participants;
  final String status; // 'active' or 'completed'
  final bool isGlobal;
  final bool autoExtend;
  final int durationDays; // original duration in days
  /// Optional server-owned recurrence policy. Currently supported:
  /// `weekly_friday` for the recurring Friday competition, shown in the
  /// participant's local sunset window.
  final String? recurrenceType;
  final String? recurrenceTimeZone;

  /// Identifies the currently active renewal cycle. Legacy documents may omit it.
  final String cycleId;
  final int cycleNumber;
  final bool isRenewing;
  final int? tadabburEligiblePagesCount;

  Competition({
    required this.id,
    required this.title,
    required this.creatorId,
    String? creatorRole,
    required this.type,
    required this.verificationType,
    this.designatedAssistantId,
    this.defaultVerificationRoute,
    required this.startPage,
    required this.endPage,
    required this.startDate,
    required this.endDate,
    this.participantsCount = 0,
    this.participants = const [],
    this.status = 'active',
    this.isGlobal = true,
    this.autoExtend = false,
    this.durationDays = 7,
    this.recurrenceType,
    this.recurrenceTimeZone,
    String? cycleId,
    this.cycleNumber = 1,
    this.isRenewing = false,
    this.tadabburEligiblePagesCount,
  }) : creatorRole = creatorRole ?? (isGlobal ? 'admin' : 'assistant'),
       cycleId = cycleId ?? id;

  /// Normalizes legacy/user-entered wording for display without changing the
  /// competition title persisted in Firestore.
  static String normalizeDisplayTitle(String? value) => (value ?? '')
      .replaceAll('التحديات', 'المنافسات')
      .replaceAll('تحدياتي', 'منافساتي')
      .replaceAll('تحديات', 'منافسات')
      .replaceAll('التحدي', 'المنافسة')
      .replaceAll('تحدي', 'منافسة')
      .replaceAll('تحدٍ', 'منافسة');

  String get displayTitle => normalizeDisplayTitle(title);

  bool get isWeeklyFriday => recurrenceType == 'weekly_friday';

  bool canBeManuallyReactivatedBy({
    required String? actorUid,
    required bool isAdmin,
  }) =>
      !isWeeklyFriday &&
      type != 'tadabbur' &&
      (isAdmin ||
          (isGlobal == false &&
              creatorRole == 'assistant' &&
              actorUid != null &&
              creatorId == actorUid));

  /// Whether an accepted Quran page swipe is eligible to advance this
  /// recitation competition for [studentUid]. Previous-cycle, future, expired,
  /// hifz, and non-member activity is deliberately excluded.
  bool acceptsRecitationSwipe({
    required String studentUid,
    required int page,
    required DateTime at,
  }) =>
      type == 'recitation' &&
      status == 'active' &&
      !isRenewing &&
      !at.isBefore(startDate) &&
      !at.isAfter(endDate) &&
      participants.contains(studentUid) &&
      page >= startPage &&
      page <= endPage;

  factory Competition.fromFirestore(String docId, Map<String, dynamic> data) {
    final rawCycleId = data['cycleId'];
    return Competition(
      id: docId,
      title: data['title'] ?? '',
      creatorId: data['creatorId'] ?? '',
      creatorRole:
          data['creatorRole'] is String &&
              (data['creatorRole'] as String).trim().isNotEmpty
          ? (data['creatorRole'] as String).trim()
          : ((data['isGlobal'] ?? true) ? 'admin' : 'assistant'),
      type: data['type'] ?? 'hifz',
      verificationType: data['verificationType'] ?? 'peer',
      designatedAssistantId: data['designatedAssistantId'],
      defaultVerificationRoute: data['defaultVerificationRoute'],
      startPage: (data['startPage'] as num?)?.toInt() ?? 1,
      endPage: (data['endPage'] as num?)?.toInt() ?? 604,
      startDate: _parseTimestamp(data['startDate']),
      endDate: _parseTimestamp(data['endDate']),
      participantsCount: (data['participantsCount'] as num?)?.toInt() ?? 0,
      participants: _parseStringList(data['participants']),
      status: data['status'] ?? 'active',
      isGlobal: data['isGlobal'] ?? true,
      autoExtend: data['autoExtend'] ?? false,
      durationDays: (data['durationDays'] as num?)?.toInt() ?? 7,
      recurrenceType: data['recurrenceType'] as String?,
      recurrenceTimeZone: data['recurrenceTimeZone'] as String?,
      cycleId: rawCycleId is String && rawCycleId.trim().isNotEmpty
          ? rawCycleId.trim()
          : docId,
      cycleNumber: (data['cycleNumber'] as num?)?.toInt() ?? 1,
      isRenewing: data['renewalState'] is Map,
      tadabburEligiblePagesCount: data['manifestCount'] is num
          ? (data['manifestCount'] as num).toInt()
          : null,
    );
  }

  static List<String> _parseStringList(dynamic data) {
    if (data == null) return [];
    if (data is List) return data.map((e) => e.toString()).toList();
    return [];
  }

  static DateTime _parseTimestamp(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    return DateTime.now();
  }

  Map<String, dynamic> toFirestore() {
    return {
      'title': title,
      'creatorId': creatorId,
      'creatorRole': creatorRole,
      'type': type,
      'verificationType': verificationType,
      'designatedAssistantId': designatedAssistantId,
      'defaultVerificationRoute': defaultVerificationRoute,
      'startPage': startPage,
      'endPage': endPage,
      'startDate': startDate,
      'endDate': endDate,
      'participantsCount': participantsCount,
      'participants': participants,
      'status': status,
      'isGlobal': isGlobal,
      'autoExtend': autoExtend,
      'durationDays': durationDays,
      if (recurrenceType != null) 'recurrenceType': recurrenceType,
      if (recurrenceTimeZone != null) 'recurrenceTimeZone': recurrenceTimeZone,
      'cycleId': cycleId,
      'cycleNumber': cycleNumber,
    };
  }
}

class CompetitionProgress {
  final String studentId;
  final List<int> completedPages;
  final double progressPercent;
  final DateTime lastUpdated;
  final int rank;
  final String? lastReadingType;
  final int vocalPagesCount;
  final int visualPagesCount;

  CompetitionProgress({
    required this.studentId,
    this.completedPages = const [],
    this.progressPercent = 0.0,
    required this.lastUpdated,
    this.rank = 0,
    this.lastReadingType,
    this.vocalPagesCount = 0,
    this.visualPagesCount = 0,
  });

  factory CompetitionProgress.fromFirestore(
    String docId,
    Map<String, dynamic> data,
  ) {
    return CompetitionProgress(
      studentId: docId,
      completedPages: _parseIntList(data['completedPages']),
      progressPercent: (data['progressPercent'] as num?)?.toDouble() ?? 0.0,
      lastUpdated: Competition._parseTimestamp(data['lastUpdated']),
      rank: (data['rank'] as num?)?.toInt() ?? 0,
      lastReadingType: data['lastReadingType'],
      vocalPagesCount: (data['vocalPagesCount'] as num?)?.toInt() ?? 0,
      visualPagesCount: (data['visualPagesCount'] as num?)?.toInt() ?? 0,
    );
  }

  static List<int> _parseIntList(dynamic data) {
    if (data == null) return [];
    if (data is List) {
      return data.map((e) => (e as num).toInt()).toList();
    }
    return [];
  }

  Map<String, dynamic> toFirestore() {
    return {
      'completedPages': completedPages,
      'progressPercent': progressPercent,
      'lastUpdated': lastUpdated,
      'rank': rank,
      'vocalPagesCount': vocalPagesCount,
      'visualPagesCount': visualPagesCount,
    };
  }
}
