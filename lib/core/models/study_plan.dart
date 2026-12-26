import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/plan_calendar.dart';

enum DayOfWeek {
  saturday,
  sunday,
  monday,
  tuesday,
  wednesday,
  thursday,
  friday,
}

extension DayOfWeekExtension on DayOfWeek {
  String get arabicName {
    switch (this) {
      case DayOfWeek.saturday:
        return 'السبت';
      case DayOfWeek.sunday:
        return 'الأحد';
      case DayOfWeek.monday:
        return 'الإثنين';
      case DayOfWeek.tuesday:
        return 'الثلاثاء';
      case DayOfWeek.wednesday:
        return 'الأربعاء';
      case DayOfWeek.thursday:
        return 'الخميس';
      case DayOfWeek.friday:
        return 'الجمعة';
    }
  }

  int get weekdayIndex {
    switch (this) {
      case DayOfWeek.saturday:
        return 6;
      case DayOfWeek.sunday:
        return 7;
      case DayOfWeek.monday:
        return 1;
      case DayOfWeek.tuesday:
        return 2;
      case DayOfWeek.wednesday:
        return 3;
      case DayOfWeek.thursday:
        return 4;
      case DayOfWeek.friday:
        return 5;
    }
  }

  static DayOfWeek fromWeekdayIndex(int weekday) {
    switch (weekday) {
      case 6:
        return DayOfWeek.saturday;
      case 7:
        return DayOfWeek.sunday;
      case 1:
        return DayOfWeek.monday;
      case 2:
        return DayOfWeek.tuesday;
      case 3:
        return DayOfWeek.wednesday;
      case 4:
        return DayOfWeek.thursday;
      case 5:
        return DayOfWeek.friday;
      default:
        return DayOfWeek.sunday;
    }
  }
}

/// جدول يوم واحد داخل موضع معين
class DaySchedule {
  final DayOfWeek dayOfWeek;
  final int newBoardsCount;
  final int reviewBoardsCount;
  final bool isEnabled;

  DaySchedule({
    required this.dayOfWeek,
    required this.newBoardsCount,
    required this.reviewBoardsCount,
    this.isEnabled = true,
  });

  factory DaySchedule.fromMap(Map<String, dynamic> data) {
    final dayIndex = data['dayOfWeek'];
    final dayOfWeek =
        (dayIndex is int && dayIndex >= 0 && dayIndex < DayOfWeek.values.length)
        ? DayOfWeek.values[dayIndex]
        : DayOfWeek.saturday;
    return DaySchedule(
      dayOfWeek: dayOfWeek,
      newBoardsCount: data['newBoardsCount'] ?? 0,
      reviewBoardsCount: data['reviewBoardsCount'] ?? 0,
      isEnabled: data['isEnabled'] ?? true,
    );
  }

  Map<String, dynamic> toMap() => {
    'dayOfWeek': dayOfWeek.index,
    'newBoardsCount': newBoardsCount,
    'reviewBoardsCount': reviewBoardsCount,
    'isEnabled': isEnabled,
  };
}

/// موضع حفظ واحد (جزء + تقدم + جدول خاص به)
class MemorizationPosition {
  final String id;
  final int partId;
  final String? label;
  final int startBoardId;
  int currentBoardId;
  final int perfectBoardsCount; // عدد الألواح الخضراء المتتالية فعلياً
  final int readBoardsCount; // عدد الألواح المقروءة في خطة التلاوة
  final List<DaySchedule> schedule;
  final int? lastRotatedBoardId; // آخر لوح تمت مراجعته دورياً
  final String? lastRotatedBoardKey;
  final List<int> pendingNewBoardIds;
  final List<int> pendingReviewBoardIds;
  final List<int> pendingNearReviewBoardIds;
  final List<int> pendingReinforcementBoardIds;
  // Composite keys disambiguate local board IDs across selected parts.
  final List<String> pendingNewBoardKeys;
  final List<String> pendingReviewBoardKeys;
  final List<String> pendingNearReviewBoardKeys;
  final List<String> pendingReinforcementBoardKeys;
  final DateTime? nextNewScheduleDate;
  final DateTime? nextReviewScheduleDate;
  final DateTime? nextNearReviewScheduleDate;
  final DateTime? nextReinforcementScheduleDate;
  final int? pendingReviewRotationEndBoardId;
  final String? pendingReviewRotationEndBoardKey;

  MemorizationPosition({
    required this.id,
    required this.partId,
    this.label,
    required this.startBoardId,
    int? currentBoardId,
    this.perfectBoardsCount = 0,
    this.readBoardsCount = 0,
    this.schedule = const [],
    this.lastRotatedBoardId,
    this.lastRotatedBoardKey,
    this.pendingNewBoardIds = const [],
    this.pendingReviewBoardIds = const [],
    this.pendingNearReviewBoardIds = const [],
    this.pendingReinforcementBoardIds = const [],
    this.pendingNewBoardKeys = const [],
    this.pendingReviewBoardKeys = const [],
    this.pendingNearReviewBoardKeys = const [],
    this.pendingReinforcementBoardKeys = const [],
    this.nextNewScheduleDate,
    this.nextReviewScheduleDate,
    this.nextNearReviewScheduleDate,
    this.nextReinforcementScheduleDate,
    this.pendingReviewRotationEndBoardId,
    this.pendingReviewRotationEndBoardKey,
  }) : currentBoardId = currentBoardId ?? startBoardId;

  List<DaySchedule> get enabledDays =>
      schedule.where((d) => d.isEnabled).toList();

  /// جدول الموضع في تاريخ محدد، دون الاعتماد على ساعة النظام.
  DaySchedule? getScheduleForDate(DateTime date) {
    final weekday = DayOfWeekExtension.fromWeekdayIndex(
      PlanCalendar.dateOnly(date).weekday,
    );
    for (final day in enabledDays) {
      if (day.dayOfWeek == weekday) return day;
    }
    return null;
  }

  /// يعيد تاريخ اليوم إن كان مفعلاً، وإلا أقرب يوم تالٍ مفعّل.
  /// هذا لا يغيّر حالة الخطة ولا يسجل تقدماً؛ هو اختيار للعرض فقط.
  DateTime? getEffectiveScheduleDate([
    DateTime? referenceDate,
    String? calendarTimeZoneId,
  ]) {
    final start = PlanCalendar.today(
      calendarTimeZoneId,
      instant: referenceDate,
    );
    for (var offset = 0; offset < 7; offset++) {
      final candidate = start.add(Duration(days: offset));
      if (getScheduleForDate(candidate) != null) return candidate;
    }
    return null;
  }

  DateTime? nextEnabledTrackDate(
    DateTime after, {
    required bool forNewMemorization,
    bool includeDate = false,
  }) {
    final start = PlanCalendar.dateOnly(after);
    final firstOffset = includeDate ? 0 : 1;
    for (var offset = firstOffset; offset < firstOffset + 7; offset++) {
      final candidate = start.add(Duration(days: offset));
      final day = getScheduleForDate(candidate);
      if (day == null) continue;
      final count = forNewMemorization
          ? day.newBoardsCount
          : day.reviewBoardsCount;
      if (count > 0) return candidate;
    }
    return null;
  }

  DaySchedule? getTodaySchedule([String? calendarTimeZoneId]) {
    return getScheduleForDate(PlanCalendar.today(calendarTimeZoneId));
  }

  /// حساب الألواح المقترحة للتسميع اليوم (للجديد)
  List<int> suggestedBoardIds(
    List<int> allBoardIds, {
    String? calendarTimeZoneId,
  }) {
    final daySchedule = getTodaySchedule(calendarTimeZoneId);
    if (daySchedule == null) return [];

    final count = daySchedule.newBoardsCount;
    if (count <= 0) return [];

    final startIdx = allBoardIds.indexOf(currentBoardId);
    if (startIdx < 0) return [];

    final result = <int>[];
    for (int i = 0; i < count && startIdx + i < allBoardIds.length; i++) {
      result.add(allBoardIds[startIdx + i]);
    }
    return result;
  }

  /// حساب ألواح المراجعة الدورية المتتالية (للماضي العادي)
  /// إذا كان [overrideCount] موجوداً يستخدمه بدلاً من جدول اليوم
  /// (مفيد للأيام المعطلة حيث ما في جدول)
  List<int> suggestedReviewBoardIds(
    List<int> allBoardIds, {
    int? overrideCount,
    String? calendarTimeZoneId,
  }) {
    int count;
    if (overrideCount != null) {
      count = overrideCount;
    } else {
      final daySchedule = getTodaySchedule(calendarTimeZoneId);
      if (daySchedule == null) return [];
      count = daySchedule.reviewBoardsCount;
    }
    if (count <= 0 || allBoardIds.isEmpty) return [];

    int startIdx = 0;
    if (lastRotatedBoardId != null) {
      final lastIdx = allBoardIds.indexOf(lastRotatedBoardId!);
      if (lastIdx >= 0) {
        startIdx = (lastIdx + 1) % allBoardIds.length;
      }
    }

    final result = <int>[];
    final distinctCount = count < allBoardIds.length
        ? count
        : allBoardIds.length;
    for (int i = 0; i < distinctCount; i++) {
      final idx = (startIdx + i) % allBoardIds.length;
      result.add(allBoardIds[idx]);
    }
    return result;
  }

  factory MemorizationPosition.fromMap(
    Map<String, dynamic> data, {
    String? calendarTimeZoneId,
  }) {
    final scheduleData = data['schedule'] as List? ?? [];
    return MemorizationPosition(
      id: data['id'] ?? '',
      partId: data['partId'] ?? 1,
      label: data['label'],
      startBoardId: data['startBoardId'] ?? 1,
      currentBoardId: data['currentBoardId'],
      perfectBoardsCount: data['perfectBoardsCount'] ?? 0,
      readBoardsCount: (data['readBoardsCount'] as num?)?.toInt() ?? 0,
      schedule: scheduleData
          .map((item) => DaySchedule.fromMap(item as Map<String, dynamic>))
          .toList(),
      lastRotatedBoardId: data['lastRotatedBoardId'] as int?,
      lastRotatedBoardKey: data['lastRotatedBoardKey'] as String?,
      pendingNewBoardIds: List<int>.from(
        data['pendingNewBoardIds'] as List? ?? const [],
      ),
      pendingReviewBoardIds: List<int>.from(
        data['pendingReviewBoardIds'] as List? ?? const [],
      ),
      pendingNearReviewBoardIds: List<int>.from(
        data['pendingNearReviewBoardIds'] as List? ?? const [],
      ),
      pendingReinforcementBoardIds: List<int>.from(
        data['pendingReinforcementBoardIds'] as List? ?? const [],
      ),
      pendingNewBoardKeys: List<String>.from(
        data['pendingNewBoardKeys'] as List? ?? const [],
      ),
      pendingReviewBoardKeys: List<String>.from(
        data['pendingReviewBoardKeys'] as List? ?? const [],
      ),
      pendingNearReviewBoardKeys: List<String>.from(
        data['pendingNearReviewBoardKeys'] as List? ?? const [],
      ),
      pendingReinforcementBoardKeys: List<String>.from(
        data['pendingReinforcementBoardKeys'] as List? ?? const [],
      ),
      nextNewScheduleDate: _parsePlanDate(
        data['nextNewScheduleDateKey'],
        data['nextNewScheduleDate'],
        calendarTimeZoneId,
      ),
      nextReviewScheduleDate: _parsePlanDate(
        data['nextReviewScheduleDateKey'],
        data['nextReviewScheduleDate'],
        calendarTimeZoneId,
      ),
      nextNearReviewScheduleDate: _parsePlanDate(
        data['nextNearReviewScheduleDateKey'],
        data['nextNearReviewScheduleDate'],
        calendarTimeZoneId,
      ),
      nextReinforcementScheduleDate: _parsePlanDate(
        data['nextReinforcementScheduleDateKey'],
        data['nextReinforcementScheduleDate'],
        calendarTimeZoneId,
      ),
      pendingReviewRotationEndBoardId:
          (data['pendingReviewRotationEndBoardId'] as num?)?.toInt(),
      pendingReviewRotationEndBoardKey:
          data['pendingReviewRotationEndBoardKey'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'partId': partId,
    if (label != null) 'label': label,
    'startBoardId': startBoardId,
    'currentBoardId': currentBoardId,
    'perfectBoardsCount': perfectBoardsCount,
    'readBoardsCount': readBoardsCount,
    'schedule': schedule.map((s) => s.toMap()).toList(),
    if (lastRotatedBoardId != null) 'lastRotatedBoardId': lastRotatedBoardId,
    if (lastRotatedBoardKey != null) 'lastRotatedBoardKey': lastRotatedBoardKey,
    'pendingNewBoardIds': pendingNewBoardIds,
    'pendingReviewBoardIds': pendingReviewBoardIds,
    'pendingNearReviewBoardIds': pendingNearReviewBoardIds,
    'pendingReinforcementBoardIds': pendingReinforcementBoardIds,
    'pendingNewBoardKeys': pendingNewBoardKeys,
    'pendingReviewBoardKeys': pendingReviewBoardKeys,
    'pendingNearReviewBoardKeys': pendingNearReviewBoardKeys,
    'pendingReinforcementBoardKeys': pendingReinforcementBoardKeys,
    if (nextNewScheduleDate != null) ...{
      'nextNewScheduleDateKey': PlanCalendar.dateKey(nextNewScheduleDate!),
      'nextNewScheduleDate': Timestamp.fromDate(
        PlanCalendar.legacyTimestamp(nextNewScheduleDate!),
      ),
    },
    if (nextReviewScheduleDate != null) ...{
      'nextReviewScheduleDateKey': PlanCalendar.dateKey(
        nextReviewScheduleDate!,
      ),
      'nextReviewScheduleDate': Timestamp.fromDate(
        PlanCalendar.legacyTimestamp(nextReviewScheduleDate!),
      ),
    },
    if (nextNearReviewScheduleDate != null) ...{
      'nextNearReviewScheduleDateKey': PlanCalendar.dateKey(
        nextNearReviewScheduleDate!,
      ),
      'nextNearReviewScheduleDate': Timestamp.fromDate(
        PlanCalendar.legacyTimestamp(nextNearReviewScheduleDate!),
      ),
    },
    if (nextReinforcementScheduleDate != null) ...{
      'nextReinforcementScheduleDateKey': PlanCalendar.dateKey(
        nextReinforcementScheduleDate!,
      ),
      'nextReinforcementScheduleDate': Timestamp.fromDate(
        PlanCalendar.legacyTimestamp(nextReinforcementScheduleDate!),
      ),
    },
    if (pendingReviewRotationEndBoardId != null)
      'pendingReviewRotationEndBoardId': pendingReviewRotationEndBoardId,
    if (pendingReviewRotationEndBoardKey != null)
      'pendingReviewRotationEndBoardKey': pendingReviewRotationEndBoardKey,
  };

  MemorizationPosition copyWith({
    int? currentBoardId,
    int? perfectBoardsCount,
    int? readBoardsCount,
    List<DaySchedule>? schedule,
    int? lastRotatedBoardId,
    String? lastRotatedBoardKey,
    List<int>? pendingNewBoardIds,
    List<int>? pendingReviewBoardIds,
    List<int>? pendingNearReviewBoardIds,
    List<int>? pendingReinforcementBoardIds,
    List<String>? pendingNewBoardKeys,
    List<String>? pendingReviewBoardKeys,
    List<String>? pendingNearReviewBoardKeys,
    List<String>? pendingReinforcementBoardKeys,
    DateTime? nextNewScheduleDate,
    DateTime? nextReviewScheduleDate,
    DateTime? nextNearReviewScheduleDate,
    DateTime? nextReinforcementScheduleDate,
    bool clearNextNewScheduleDate = false,
    bool clearNextReviewScheduleDate = false,
    bool clearNextNearReviewScheduleDate = false,
    bool clearNextReinforcementScheduleDate = false,
    int? pendingReviewRotationEndBoardId,
    String? pendingReviewRotationEndBoardKey,
    bool clearPendingReviewRotationEndBoardId = false,
  }) {
    return MemorizationPosition(
      id: id,
      partId: partId,
      label: label,
      startBoardId: startBoardId,
      currentBoardId: currentBoardId ?? this.currentBoardId,
      perfectBoardsCount: perfectBoardsCount ?? this.perfectBoardsCount,
      readBoardsCount: readBoardsCount ?? this.readBoardsCount,
      schedule: schedule ?? this.schedule,
      lastRotatedBoardId: lastRotatedBoardId ?? this.lastRotatedBoardId,
      lastRotatedBoardKey: lastRotatedBoardKey ?? this.lastRotatedBoardKey,
      pendingNewBoardIds: pendingNewBoardIds ?? this.pendingNewBoardIds,
      pendingReviewBoardIds:
          pendingReviewBoardIds ?? this.pendingReviewBoardIds,
      pendingNearReviewBoardIds:
          pendingNearReviewBoardIds ?? this.pendingNearReviewBoardIds,
      pendingReinforcementBoardIds:
          pendingReinforcementBoardIds ?? this.pendingReinforcementBoardIds,
      pendingNewBoardKeys: pendingNewBoardKeys ?? this.pendingNewBoardKeys,
      pendingReviewBoardKeys:
          pendingReviewBoardKeys ?? this.pendingReviewBoardKeys,
      pendingNearReviewBoardKeys:
          pendingNearReviewBoardKeys ?? this.pendingNearReviewBoardKeys,
      pendingReinforcementBoardKeys:
          pendingReinforcementBoardKeys ?? this.pendingReinforcementBoardKeys,
      nextNewScheduleDate: clearNextNewScheduleDate
          ? null
          : nextNewScheduleDate ?? this.nextNewScheduleDate,
      nextReviewScheduleDate: clearNextReviewScheduleDate
          ? null
          : nextReviewScheduleDate ?? this.nextReviewScheduleDate,
      nextNearReviewScheduleDate: clearNextNearReviewScheduleDate
          ? null
          : nextNearReviewScheduleDate ?? this.nextNearReviewScheduleDate,
      nextReinforcementScheduleDate: clearNextReinforcementScheduleDate
          ? null
          : nextReinforcementScheduleDate ?? this.nextReinforcementScheduleDate,
      pendingReviewRotationEndBoardId: clearPendingReviewRotationEndBoardId
          ? null
          : pendingReviewRotationEndBoardId ??
                this.pendingReviewRotationEndBoardId,
      pendingReviewRotationEndBoardKey: clearPendingReviewRotationEndBoardId
          ? null
          : pendingReviewRotationEndBoardKey ??
                this.pendingReviewRotationEndBoardKey,
    );
  }

  static DateTime? _parsePlanDate(
    dynamic dateKey,
    dynamic legacyValue,
    String? calendarTimeZoneId,
  ) {
    final parsedKey = dateKey is String
        ? PlanCalendar.parseDateKey(dateKey)
        : null;
    if (parsedKey != null) return parsedKey;
    if (legacyValue is Timestamp) {
      return PlanCalendar.dayForInstant(
        legacyValue.toDate(),
        calendarTimeZoneId,
      );
    }
    if (legacyValue is DateTime) {
      return PlanCalendar.dayForInstant(legacyValue, calendarTimeZoneId);
    }
    if (legacyValue is String) {
      final parsedKey = PlanCalendar.parseDateKey(legacyValue);
      if (parsedKey != null) return parsedKey;
      final parsed = DateTime.tryParse(legacyValue);
      if (parsed != null) {
        return PlanCalendar.dayForInstant(parsed, calendarTimeZoneId);
      }
    }
    return null;
  }
}

/// الخطة الدراسية الكاملة
class StudyPlan {
  final String id;
  final String studentUid;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final List<MemorizationPosition> positions;
  final DateTime? startDate;
  final String? calendarTimeZoneId;
  final List<int> targetParts;
  final bool isActive;
  final String? notes;
  final String planType;

  StudyPlan({
    required this.id,
    required this.studentUid,
    required this.createdAt,
    this.updatedAt,
    this.positions = const [],
    this.isActive = true,
    this.notes,
    this.startDate,
    this.calendarTimeZoneId,
    this.targetParts = const [],
    this.planType = 'memorization',
  });

  factory StudyPlan.fromFirestore(String docId, Map<String, dynamic> data) {
    final positionsData = data['positions'] as List? ?? [];
    final targetPartsData = data['targetParts'] as List? ?? [];
    return StudyPlan(
      id: docId,
      studentUid: data['studentUid'] ?? '',
      createdAt: _parseTimestamp(data['createdAt']),
      updatedAt: _parseNullableTimestamp(data['updatedAt']),
      positions: positionsData
          .map(
            (item) => MemorizationPosition.fromMap(
              item as Map<String, dynamic>,
              calendarTimeZoneId: data['calendarTimeZoneId'] as String?,
            ),
          )
          .toList(),
      isActive: data['isActive'] ?? true,
      notes: data['notes'],
      startDate: _parsePlanDate(
        data['startDateKey'],
        data['startDate'],
        data['calendarTimeZoneId'] as String?,
      ),
      calendarTimeZoneId: data['calendarTimeZoneId'] as String?,
      targetParts: List<int>.from(targetPartsData.map((e) => e as int)),
      planType: data['planType'] ?? 'memorization',
    );
  }

  Map<String, dynamic> toMap() => {
    'studentUid': studentUid,
    'createdAt': Timestamp.fromDate(createdAt),
    if (updatedAt != null) 'updatedAt': Timestamp.fromDate(updatedAt!),
    'positions': positions.map((p) => p.toMap()).toList(),
    'isActive': isActive,
    if (notes != null) 'notes': notes,
    if (calendarTimeZoneId != null) 'calendarTimeZoneId': calendarTimeZoneId,
    if (startDate != null) ...{
      'startDateKey': PlanCalendar.dateKey(startDate!),
      'startDate': Timestamp.fromDate(PlanCalendar.legacyTimestamp(startDate!)),
    },
    'targetParts': targetParts,
    'planType': planType,
  };

  /// Quran-ordered target parts, with one daily track per configured position.
  /// A position owns the selected parts from its anchor through the part before
  /// the next position. With one position, that position owns the whole route.
  List<int> get orderedTargetParts {
    final source = targetParts.isNotEmpty
        ? targetParts
        : positions.map((position) => position.partId).toList();
    return source.toSet().where((part) => part >= 1 && part <= 30).toList()
      ..sort();
  }

  List<MemorizationPosition> get routeOrderedPositions {
    final parts = orderedTargetParts;
    if (parts.isEmpty) return positions;
    final validPositions = positions
        .where((position) => parts.contains(position.partId))
        .toList();
    if (validPositions.isEmpty) return positions;
    return validPositions;
  }

  List<int> partsForPosition(MemorizationPosition position) {
    final parts = orderedTargetParts;
    if (parts.isEmpty || !parts.contains(position.partId)) {
      return [position.partId];
    }
    final routePositions = routeOrderedPositions;
    final anchorIndex = parts.indexOf(position.partId);
    final positionIndex = routePositions.indexWhere(
      (candidate) => candidate.id == position.id,
    );
    if (positionIndex < 0 || routePositions.length == 1) {
      return List<int>.generate(
        parts.length,
        (offset) => parts[(anchorIndex + offset) % parts.length],
      );
    }

    final nextPosition =
        routePositions[(positionIndex + 1) % routePositions.length];
    final nextAnchorIndex = parts.indexOf(nextPosition.partId);
    final ownedParts = <int>[];
    for (var offset = 0; offset < parts.length; offset++) {
      final part = parts[(anchorIndex + offset) % parts.length];
      if (offset > 0 && part == nextPosition.partId) break;
      ownedParts.add(part);
    }
    // Duplicate or malformed legacy anchors must never create an empty route.
    if (ownedParts.isEmpty && nextAnchorIndex != anchorIndex) {
      ownedParts.add(position.partId);
    }
    return ownedParts;
  }

  List<int> get orderedRouteParts => [
    for (final position in routeOrderedPositions) ...partsForPosition(position),
  ];

  MemorizationPosition? positionForPart(int partId) {
    for (final position in routeOrderedPositions) {
      if (partsForPosition(position).contains(partId)) return position;
    }
    return null;
  }

  DateTime? getProjectedTargetDate() {
    final dates = getProjectedTargetDatesByPosition().values.toList();
    if (dates.isEmpty || dates.any((date) => date == null)) return null;
    return dates.cast<DateTime>().reduce(
      (latest, date) => date.isAfter(latest) ? date : latest,
    );
  }

  Map<String, DateTime?> getProjectedTargetDatesByPosition() {
    if (targetParts.isEmpty || positions.isEmpty) return const {};

    final start =
        startDate ?? PlanCalendar.dayForInstant(createdAt, calendarTimeZoneId);
    final projectedDates = <String, DateTime?>{};
    final coveredParts = <int>{};

    for (final position in routeOrderedPositions) {
      final ownedParts = partsForPosition(position);
      coveredParts.addAll(ownedParts);
      final totalPages = ownedParts.fold<int>(
        0,
        (total, partId) =>
            total +
            (partId == position.partId
                ? _remainingPagesForPosition(position)
                : _pagesCountForJuz(partId)),
      );
      projectedDates[position.id] = projectScheduleEndDate(
        totalPages: totalPages,
        schedule: position.schedule,
        startDate: start,
      );
    }

    if (!coveredParts.containsAll(orderedTargetParts)) return const {};
    return projectedDates;
  }

  DateTime? getProjectedTargetDateForPosition(MemorizationPosition position) =>
      getProjectedTargetDatesByPosition()[position.id];

  static DateTime? projectScheduleEndDate({
    required int totalPages,
    required List<DaySchedule> schedule,
    required DateTime startDate,
  }) {
    if (totalPages <= 0) return null;
    if (schedule.any((day) => day.isEnabled && day.newBoardsCount < 0)) {
      return null;
    }
    final quotas = <DayOfWeek, int>{for (final day in DayOfWeek.values) day: 0};
    for (final day in schedule.where((day) => day.isEnabled)) {
      quotas[day.dayOfWeek] = (quotas[day.dayOfWeek] ?? 0) + day.newBoardsCount;
    }
    if (quotas.values.every((quota) => quota <= 0)) return null;

    var date = PlanCalendar.dateOnly(startDate);
    var pages = 0;
    for (var safetyCounter = 0; safetyCounter < 10000; safetyCounter++) {
      final day = DayOfWeekExtension.fromWeekdayIndex(date.weekday);
      pages += quotas[day] ?? 0;
      if (pages >= totalPages) return date;
      date = date.add(const Duration(days: 1));
    }
    return null;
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

  static DateTime? _parsePlanDate(
    dynamic dateKey,
    dynamic legacyValue,
    String? calendarTimeZoneId,
  ) {
    final parsedKey = dateKey is String
        ? PlanCalendar.parseDateKey(dateKey)
        : null;
    if (parsedKey != null) return parsedKey;
    if (legacyValue is Timestamp) {
      return PlanCalendar.dayForInstant(
        legacyValue.toDate(),
        calendarTimeZoneId,
      );
    }
    if (legacyValue is DateTime) {
      return PlanCalendar.dayForInstant(legacyValue, calendarTimeZoneId);
    }
    if (legacyValue is String) {
      final parsedKey = PlanCalendar.parseDateKey(legacyValue);
      if (parsedKey != null) return parsedKey;
      final parsed = DateTime.tryParse(legacyValue);
      if (parsed != null) {
        return PlanCalendar.dayForInstant(parsed, calendarTimeZoneId);
      }
    }
    return null;
  }

  /// عدد الصفحات الجديدة التي كان يفترض إنجازها تراكميًا حتى تاريخ محدد.
  ///
  /// يعتمد الحساب على تاريخ بداية الخطة الذي اختاره المستخدم، ويحتسب يوم
  /// البداية واليوم المحدد إذا كانا يومين مفعّلين في الجدول. لا يعتمد على
  /// تاريخ إنشاء الخطة؛ فقد ينشئ المستخدم الخطة متأخرًا عن تاريخ بدايتها.
  int getScheduledNewPagesThrough(DateTime date) {
    final firstDay = startDate == null
        ? PlanCalendar.dayForInstant(createdAt, calendarTimeZoneId)
        : _dateOnly(startDate!);
    final lastDay = _dateOnly(date);
    if (lastDay.isBefore(firstDay)) return 0;

    var scheduledPages = 0;
    for (
      var day = firstDay;
      !day.isAfter(lastDay);
      day = day.add(const Duration(days: 1))
    ) {
      for (final position in positions) {
        scheduledPages += position.getScheduleForDate(day)?.newBoardsCount ?? 0;
      }
    }

    final totalPages = getTotalPagesCount();
    if (totalPages > 0 && scheduledPages > totalPages) return totalPages;
    return scheduledPages;
  }

  /// Returns the cumulative new-page quota that was due before [date].
  ///
  /// [getScheduledNewPagesThrough] intentionally includes the supplied day
  /// for projections. Progress badges use this helper when they need to decide
  /// whether the current day has actually become late.
  int getScheduledNewPagesBefore(DateTime date) {
    final day = _dateOnly(date).subtract(const Duration(days: 1));
    return getScheduledNewPagesThrough(day);
  }

  /// Returns only the new-page quota assigned to the calendar day [date].
  int getScheduledNewPagesOn(DateTime date) {
    final throughToday = getScheduledNewPagesThrough(date);
    final beforeToday = getScheduledNewPagesBefore(date);
    final today = throughToday - beforeToday;
    return today < 0 ? 0 : today;
  }

  static DateTime _dateOnly(DateTime value) => PlanCalendar.dateOnly(value);

  static int _pagesCountForJuz(int juzId) {
    if (juzId < 1 || juzId > 30) return 0;
    if (juzId == 1) return 21;
    if (juzId == 30) return 23;
    return 20;
  }

  static int _startPageForJuz(int juzId) {
    var startPage = 1;
    for (var part = 1; part < juzId; part++) {
      startPage += _pagesCountForJuz(part);
    }
    return startPage;
  }

  static int _remainingPagesForPosition(MemorizationPosition position) {
    final firstPage = _startPageForJuz(position.partId);
    final lastPage = firstPage + _pagesCountForJuz(position.partId) - 1;
    final effectiveStart = position.startBoardId < firstPage
        ? firstPage
        : position.startBoardId;
    if (effectiveStart > lastPage) return 0;
    return lastPage - effectiveStart + 1;
  }

  /// Completed and total pages on one position's route, from the plan on
  /// the device only.
  ({int done, int total}) getPositionProgress(MemorizationPosition pos) {
    final totalInRoute = partsForPosition(pos).fold<int>(
      0,
      (total, partId) =>
          total +
          (partId == pos.partId
              ? _remainingPagesForPosition(pos)
              : _pagesCountForJuz(partId)),
    );
    // Reading progress must follow pages that were actually read; hifz
    // progress follows pages that received a perfect evaluation.
    int completedInJuz = planType == 'reading'
        ? pos.readBoardsCount
        : pos.perfectBoardsCount;
    if (completedInJuz < 0) completedInJuz = 0;
    if (completedInJuz > totalInRoute) completedInJuz = totalInRoute;
    return (done: completedInJuz, total: totalInRoute);
  }

  int getCompletedPagesCount() {
    if (positions.isEmpty) return 0;
    int completed = 0;
    for (final pos in positions) {
      completed += getPositionProgress(pos).done;
    }
    return completed;
  }

  int getTotalPagesCount() {
    final parts = orderedTargetParts;
    if (parts.isEmpty) return 0;

    int total = 0;
    for (final juz in parts) {
      final position = positions.where((item) => item.partId == juz);
      total += position.isEmpty
          ? _pagesCountForJuz(juz)
          : _remainingPagesForPosition(position.first);
    }
    return total;
  }

  double getProgressPercentage() {
    final total = getTotalPagesCount();
    if (total == 0) return 0.0;
    return getCompletedPagesCount() / total;
  }
}
