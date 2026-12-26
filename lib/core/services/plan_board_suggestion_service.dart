import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/models.dart';
import '../utils/plan_calendar.dart';

/// نتيجة اقتراح الألواح لموضع معين في خطة الدراسة
class ScheduledBoardsResult {
  final List<Board> newBoards;
  final List<Board> reviewBoards;
  final List<Board> nearReviewBoards;
  final List<Board> reinforcementBoards;
  final Set<int> reviewUnavailablePartIds;
  final Map<int, List<Board>> allBoardsByPart;
  final Map<int, Set<int>> completedReadingBoardIdsByPart;
  final Map<int, Set<int>> completedReadingBoardIdsTodayByPart;
  final Map<int, Set<int>> approvedMemorizationBoardIdsByPart;

  ScheduledBoardsResult({
    required this.newBoards,
    required this.reviewBoards,
    this.nearReviewBoards = const [],
    this.reinforcementBoards = const [],
    this.reviewUnavailablePartIds = const {},
    this.allBoardsByPart = const {},
    this.completedReadingBoardIdsByPart = const {},
    this.completedReadingBoardIdsTodayByPart = const {},
    this.approvedMemorizationBoardIdsByPart = const {},
  });

  List<Board> get allSortedBoards => buildDeduplicatedNavigableBoards(
    newBoards: newBoards,
    reviewBoards: reviewBoards,
    nearReviewBoards: nearReviewBoards,
    reinforcementBoards: reinforcementBoards,
  );

  bool get isEmpty => allSortedBoards.isEmpty;
}

/// خدمة اقتراح الألواح للتسميع والمراجعة حسب خطة الدراسة
/// تستخدمها StudyPlanProvider و RecitationRequestDialog بمصدر واحد
class PlanBoardSuggestionService {
  /// A pending or failed first recitation has not approved a new page.
  /// A completed old page stays approved even if it later needs review.
  static bool hasApprovedMemorization(Map<String, dynamic> evaluation) {
    if (evaluation['newMemorizationPending'] == true) return false;
    final firstMemorizedAt = evaluation['firstMemorizedAt'];
    return evaluation['status'] == 'perfect' ||
        firstMemorizedAt is Timestamp ||
        firstMemorizedAt is DateTime;
  }

  /// Resolves one date for the whole plan. On an off-day this is the first
  /// upcoming date on which at least one position is enabled. Using one shared
  /// date prevents mixing (for example) Monday work from one position with
  /// Tuesday work from another in the same request.
  static DateTime? effectivePlanScheduleDate(
    StudyPlan plan, {
    DateTime? referenceDate,
  }) {
    final rawReference = referenceDate ?? DateTime.now();
    var reference = PlanCalendar.today(
      plan.calendarTimeZoneId,
      instant: rawReference,
    );
    if (plan.startDate != null) {
      final start = PlanCalendar.dateOnly(plan.startDate!);
      if (reference.isBefore(start)) reference = start;
    }
    final candidates = <DateTime>[];
    for (final position in plan.positions) {
      final newDate = _trackDate(position, reference, forNewMemorization: true);
      final reviewDate = _trackDate(
        position,
        reference,
        forNewMemorization: false,
      );
      if (newDate != null) candidates.add(newDate);
      if (reviewDate != null) candidates.add(reviewDate);
      final nearReviewDate = _pendingDate(
        position.pendingNearReviewBoardIds,
        position.nextNearReviewScheduleDate,
        reference,
      );
      final reinforcementDate = _pendingDate(
        position.pendingReinforcementBoardIds,
        position.nextReinforcementScheduleDate,
        reference,
      );
      if (nearReviewDate != null) candidates.add(nearReviewDate);
      if (reinforcementDate != null) candidates.add(reinforcementDate);
    }
    if (candidates.isEmpty) return reference;
    candidates.sort();
    return candidates.first;
  }

  static DateTime? _trackDate(
    MemorizationPosition position,
    DateTime reference, {
    required bool forNewMemorization,
  }) {
    final pending = forNewMemorization
        ? position.pendingNewBoardIds
        : position.pendingReviewBoardIds;
    final stored = forNewMemorization
        ? position.nextNewScheduleDate
        : position.nextReviewScheduleDate;
    if (pending.isNotEmpty) {
      if (stored == null || !_dateOnly(stored).isAfter(reference)) {
        return reference;
      }
      return _dateOnly(stored);
    }
    if (stored != null) {
      return _dateOnly(stored).isBefore(reference)
          ? reference
          : _dateOnly(stored);
    }
    return position.nextEnabledTrackDate(
      reference,
      forNewMemorization: forNewMemorization,
      includeDate: true,
    );
  }

  static bool _trackIsDue(
    MemorizationPosition position,
    DateTime target, {
    required bool forNewMemorization,
  }) {
    final date = _trackDate(
      position,
      target,
      forNewMemorization: forNewMemorization,
    );
    return date != null && !_dateOnly(date).isAfter(_dateOnly(target));
  }

  static DateTime? _pendingDate(
    List<int> pending,
    DateTime? stored,
    DateTime reference,
  ) {
    if (pending.isEmpty) return null;
    if (stored == null || !_dateOnly(stored).isAfter(reference)) {
      return reference;
    }
    return _dateOnly(stored);
  }

  static bool _pendingIsDue(
    List<int> pending,
    DateTime? stored,
    DateTime target,
  ) {
    final date = _pendingDate(pending, stored, _dateOnly(target));
    return date != null && !date.isAfter(_dateOnly(target));
  }

  static DateTime _dateOnly(DateTime value) => PlanCalendar.dateOnly(value);

  static DateTime? _asDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  static bool _isOnOrAfterReadingStart(StudyPlan plan, DateTime? activityAt) {
    if (activityAt == null) return false;
    if (plan.startDate != null) {
      final activityDate = PlanCalendar.dayForInstant(
        activityAt,
        plan.calendarTimeZoneId,
      );
      return !activityDate.isBefore(_dateOnly(plan.startDate!));
    }
    return activityAt.isAfter(plan.createdAt);
  }

  /// Pages read in a position since its reading plan began. Session pages are
  /// matched by part as board numbers repeat between parts.
  static Set<int> completedReadingBoardIdsForPosition({
    required StudyPlan plan,
    required MemorizationPosition position,
    required Map<String, int> boardIdByDocId,
    required Iterable<QueryDocumentSnapshot> evalDocs,
    Iterable<QueryDocumentSnapshot> sessionDocs = const [],
    Iterable<Map<String, dynamic>>? sessionData,
  }) {
    final completed = <int>{};
    for (final doc in evalDocs) {
      final boardId = boardIdByDocId[doc.id];
      if (boardId == null || boardId < position.startBoardId) continue;
      final data = doc.data() as Map<String, dynamic>;
      final readCount = (data['readCount'] as num?)?.toInt() ?? 0;
      final tilaawahCount =
          ((data['tilaawahReadCount'] as num?)?.toInt() ?? 0) +
          ((data['tilaawahVoiceCount'] as num?)?.toInt() ?? 0);
      final lastReadAt =
          _asDate(data['lastTilaawahReadAt']) ?? _asDate(data['lastReadAt']);
      if ((readCount > 0 || tilaawahCount > 0) &&
          _isOnOrAfterReadingStart(plan, lastReadAt)) {
        completed.add(boardId);
      }
    }

    for (final data
        in sessionData ??
            sessionDocs.map((doc) => doc.data() as Map<String, dynamic>)) {
      if (data['status'] != null && data['status'] != 'completed') continue;
      final completedAt =
          _asDate(data['endedAt']) ??
          _asDate(data['completedAt']) ??
          _asDate(data['requestedAt']);
      if (!_isOnOrAfterReadingStart(plan, completedAt)) continue;

      final completedDocIds = data['completedBoardDocIds'] as List?;
      if (completedDocIds != null) {
        for (final rawId in completedDocIds) {
          final boardId = boardIdByDocId[rawId.toString()];
          if (boardId != null && boardId >= position.startBoardId) {
            completed.add(boardId);
          }
        }
        continue;
      }
    }
    return completed;
  }

  /// Pages read on the given plan calendar date. This is used when starting
  /// playback so a page read yesterday can still be included in today's
  /// assignment when the plan schedules it again.
  static Set<int> completedReadingBoardIdsForDate({
    required StudyPlan plan,
    required MemorizationPosition position,
    required Map<String, int> boardIdByDocId,
    required Iterable<QueryDocumentSnapshot> evalDocs,
    Iterable<QueryDocumentSnapshot> sessionDocs = const [],
    Iterable<Map<String, dynamic>>? sessionData,
    required DateTime referenceDate,
  }) {
    final completed = <int>{};
    final targetDate = PlanCalendar.today(
      plan.calendarTimeZoneId,
      instant: referenceDate,
    );
    bool occurredOnTargetDate(DateTime? instant) {
      return instant != null &&
          PlanCalendar.dayForInstant(instant, plan.calendarTimeZoneId) ==
              targetDate;
    }

    for (final doc in evalDocs) {
      final boardId = boardIdByDocId[doc.id];
      if (boardId == null || boardId < position.startBoardId) continue;
      final data = doc.data() as Map<String, dynamic>;
      final readCount = (data['readCount'] as num?)?.toInt() ?? 0;
      final tilaawahCount =
          ((data['tilaawahReadCount'] as num?)?.toInt() ?? 0) +
          ((data['tilaawahVoiceCount'] as num?)?.toInt() ?? 0);
      if (readCount <= 0 && tilaawahCount <= 0) continue;

      if (occurredOnTargetDate(_asDate(data['lastReadAt'])) ||
          occurredOnTargetDate(_asDate(data['lastTilaawahReadAt']))) {
        completed.add(boardId);
      }
    }

    for (final data
        in sessionData ??
            sessionDocs.map((doc) => doc.data() as Map<String, dynamic>)) {
      if (data['status'] != null && data['status'] != 'completed') continue;
      final completedAt =
          _asDate(data['endedAt']) ??
          _asDate(data['completedAt']) ??
          _asDate(data['requestedAt']);
      if (!occurredOnTargetDate(completedAt)) continue;

      final completedDocIds = data['completedBoardDocIds'] as List?;
      if (completedDocIds == null) continue;
      for (final rawId in completedDocIds) {
        final boardId = boardIdByDocId[rawId.toString()];
        if (boardId != null && boardId >= position.startBoardId) {
          completed.add(boardId);
        }
      }
    }
    return completed;
  }

  /// Finds the next unread page from board/activity data already loaded for
  /// the daily schedule, without another set of Firestore reads.
  static Board? nextUnreadReadingBoard({
    required List<MemorizationPosition> positions,
    required Map<int, List<Board>> boardsByPart,
    required Map<int, Set<int>> completedBoardIdsByPart,
  }) {
    for (final position in positions) {
      final completed =
          completedBoardIdsByPart[position.partId] ?? const <int>{};
      final candidates = List<Board>.from(
        boardsByPart[position.partId] ?? const <Board>[],
      )..sort((a, b) => a.boardId.compareTo(b.boardId));
      for (final board in candidates) {
        if (board.boardId >= position.startBoardId &&
            !completed.contains(board.boardId)) {
          return board;
        }
      }
    }
    return null;
  }

  /// Releases a completed reading assignment when a later scheduled day is
  /// reached. The assignment stays stable during its scheduled day, even when
  /// all of its pages are read, so extra pages cannot silently become part of
  /// that day's official quota.
  static MemorizationPosition positionForReadingSchedule({
    required MemorizationPosition position,
    required Set<int> completedBoardIds,
    required DateTime? effectiveScheduleDate,
  }) {
    if (effectiveScheduleDate == null || position.pendingNewBoardIds.isEmpty) {
      return position;
    }

    final assignmentDate = position.nextNewScheduleDate;
    final isLaterSchedule =
        assignmentDate == null ||
        _dateOnly(assignmentDate).isBefore(_dateOnly(effectiveScheduleDate));
    final assignmentIsComplete = position.pendingNewBoardIds.every(
      completedBoardIds.contains,
    );
    if (!isLaterSchedule || !assignmentIsComplete) return position;

    return position.copyWith(
      pendingNewBoardIds: const [],
      clearNextNewScheduleDate: true,
    );
  }

  /// ألواح المراجعة الدورية لليوم المحدد؛ إذا كان اليوم معطلاً عن الموضع
  /// (daySchedule == null) فلا تُقترح أي مراجعة. يُستخدم عدد مراجعات اليوم
  /// المحدد صراحةً (وليس ساعة النظام) ليبقى المسار قابلاً للاختبار عبر
  /// بؤرة اليوم.
  static List<int> rotationReviewForDay({
    required MemorizationPosition position,
    required DaySchedule? daySchedule,
    required List<int> memorizedIds,
  }) {
    if (daySchedule == null) return const [];
    return position.suggestedReviewBoardIds(
      memorizedIds,
      overrideCount: daySchedule.reviewBoardsCount,
    );
  }

  /// جدول يوم محدد لموضع معين (بدون الاعتماد على اليوم الفعلي)،
  /// بؤرة اختبار مصفوفة الأيام الأسبوعية الخاصة بالمالك.
  static DaySchedule? scheduleForDay(
    MemorizationPosition position,
    DayOfWeek day,
  ) {
    for (final d in position.enabledDays) {
      if (d.dayOfWeek == day) return d;
    }
    return null;
  }

  /// ألواح الحفظ الجديدة تبدأ من مؤشر الموضع (currentBoardId الذي يبدأ من
  /// startBoardId) داخل حدود الجزء نفسه، متجاوزةً ما سبق حفظه. يُختار أول
  /// لوح عند المؤشر أو بعده؛ وإذا كان المؤشر غير موجود بين الألواح أو بعد
  /// آخر لوح فلا نعود إلى اللوح الأول (الموضع مستنفد ألواحه فيُرجَع
  /// فارغ). يفترض أن allIds مرتبة تصاعدياً.
  static List<int> suggestedNewBoardIds({
    required MemorizationPosition position,
    required List<int> allIds,
    required Set<int> recitedBoardIds,
    required int count,
  }) {
    if (count <= 0) return const [];
    final result = <int>[];
    final cursor = position.currentBoardId;
    final cursorIdx = allIds.indexWhere((id) => id >= cursor);
    if (cursorIdx < 0) return const [];
    int added = 0;
    for (int i = cursorIdx; i < allIds.length && added < count; i++) {
      if (!recitedBoardIds.contains(allIds[i])) {
        result.add(allIds[i]);
        added++;
      }
    }
    return result;
  }

  /// أول N ألواح غير مقروءة لخطة القراءة (المنطق القديم دون مؤشر موضع).
  static List<int> suggestedReadingBoardIds({
    required List<int> allIds,
    required Set<int> recitedBoardIds,
    required int count,
    int startBoardId = 1,
  }) {
    if (count <= 0) return const [];
    final result = <int>[];
    int added = 0;
    for (final id in allIds) {
      if (id < startBoardId) continue;
      if (!recitedBoardIds.contains(id)) {
        result.add(id);
        added++;
        if (added >= count) break;
      }
    }
    return result;
  }

  /// الجديد والمراجعة لموضع في يوم محدد صراحةً (بؤرة اختبار المصفوفة
  /// الأسبوعية). اليوم المعطّل (daySchedule == null) لا يساهم بأي شيء؛ وهذا
  /// هو السلوك الذي يستهلكه أيضاً طلب التسميع المشتق من الخطة عبر
  /// suggestForPosition.
  static ScheduledBoardsResult suggestionsForSchedule({
    required MemorizationPosition position,
    required DaySchedule? daySchedule,
    required List<int> allIds,
    required Map<int, Board> allBoards,
    required Set<int> recitedBoardIds,
    required List<int> memorizedIds,
    bool isMemorization = true,
    bool includeNewTrack = true,
    bool includeReviewTrack = true,
    int? newBoardCountOverride,
    int? reviewBoardCountOverride,
  }) {
    if (daySchedule == null &&
        position.pendingNewBoardIds.isEmpty &&
        position.pendingReviewBoardIds.isEmpty &&
        (newBoardCountOverride ?? 0) <= 0 &&
        (reviewBoardCountOverride ?? 0) <= 0) {
      return ScheduledBoardsResult(newBoards: const [], reviewBoards: const []);
    }

    final newIds = !includeNewTrack
        ? const <int>[]
        : position.pendingNewBoardIds.isNotEmpty
        ? position.pendingNewBoardIds
        : isMemorization
        ? suggestedNewBoardIds(
            position: position,
            allIds: allIds,
            recitedBoardIds: recitedBoardIds,
            count: newBoardCountOverride ?? daySchedule?.newBoardsCount ?? 0,
          )
        : suggestedReadingBoardIds(
            allIds: allIds,
            recitedBoardIds: recitedBoardIds,
            count: newBoardCountOverride ?? daySchedule?.newBoardsCount ?? 0,
            startBoardId: position.startBoardId,
          );

    final reviewIds = !includeReviewTrack
        ? const <int>[]
        : position.pendingReviewBoardIds.isNotEmpty
        ? position.pendingReviewBoardIds
        : position.suggestedReviewBoardIds(
            memorizedIds,
            overrideCount:
                reviewBoardCountOverride ?? daySchedule?.reviewBoardsCount ?? 0,
          );

    // المراجعة القريبة إضافة إلى المراجعة الدورية وليست بديلاً عنها.
    // تعتمد على nextReviewAt الموجود أصلاً في التقييمات، وتُحسب لاحقاً في
    // suggestForPosition لأن هذه الدالة تُستخدم أيضاً في اختبارات المصفوفة.

    final newBoards = <Board>[];
    final reviewBoards = <Board>[];
    for (final id in newIds) {
      if (allBoards.containsKey(id)) newBoards.add(allBoards[id]!);
    }
    for (final id in reviewIds) {
      if (allBoards.containsKey(id)) reviewBoards.add(allBoards[id]!);
    }

    return ScheduledBoardsResult(
      newBoards: newBoards,
      reviewBoards: reviewBoards,
    );
  }

  /// Returns only explicitly requested extra boards. Pending plan snapshots are
  /// intentionally ignored here: extras must follow the same board order as
  /// the official assignment without changing that assignment.
  static ScheduledBoardsResult additionalSuggestionsForSchedule({
    required MemorizationPosition position,
    required DaySchedule? daySchedule,
    required List<int> allIds,
    required Map<int, Board> allBoards,
    required Set<int> recitedBoardIds,
    required List<int> memorizedIds,
    required Set<int> baseNewBoardIds,
    required Set<int> baseReviewBoardIds,
    int extraNewCount = 0,
    int extraReviewCount = 0,
    bool isMemorization = true,
  }) {
    if (extraNewCount <= 0 && extraReviewCount <= 0) {
      return ScheduledBoardsResult(newBoards: const [], reviewBoards: const []);
    }

    final assignmentFreePosition = position.copyWith(
      pendingNewBoardIds: const [],
      pendingReviewBoardIds: const [],
      pendingNearReviewBoardIds: const [],
      pendingReinforcementBoardIds: const [],
      clearNextNewScheduleDate: true,
      clearNextReviewScheduleDate: true,
      clearNextNearReviewScheduleDate: true,
      clearNextReinforcementScheduleDate: true,
      clearPendingReviewRotationEndBoardId: true,
    );
    final expanded = suggestionsForSchedule(
      position: assignmentFreePosition,
      daySchedule: daySchedule,
      allIds: allIds,
      allBoards: allBoards,
      recitedBoardIds: recitedBoardIds,
      memorizedIds: memorizedIds,
      isMemorization: isMemorization,
      newBoardCountOverride:
          baseNewBoardIds.length + (extraNewCount > 0 ? extraNewCount : 0),
      reviewBoardCountOverride:
          baseReviewBoardIds.length +
          (extraReviewCount > 0 ? extraReviewCount : 0),
    );

    return ScheduledBoardsResult(
      newBoards: expanded.newBoards
          .where((board) => !baseNewBoardIds.contains(board.boardId))
          .take(extraNewCount > 0 ? extraNewCount : 0)
          .toList(),
      reviewBoards: expanded.reviewBoards
          .where((board) => !baseReviewBoardIds.contains(board.boardId))
          .take(extraReviewCount > 0 ? extraReviewCount : 0)
          .toList(),
    );
  }

  /// يحسب الألواح الجديدة والمراجعة لموضع معين
  static Future<ScheduledBoardsResult> suggestForPosition({
    required String studentUid,
    required StudyPlan plan,
    required MemorizationPosition position,
    required Map<int, Board> allBoards,
    required List<int> allIds,
    required Map<String, int> boardIdByDocId,
    required QuerySnapshot evalsSnapshot,
    Iterable<QueryDocumentSnapshot> sessionDocs = const [],
    Iterable<Map<String, dynamic>>? sessionData,
    DateTime? referenceDate,
    DateTime? effectiveScheduleDate,
    int? newBoardCountOverride,
    int? reviewBoardCountOverride,
  }) async {
    final recitedBoardIds = <int>{};
    final isMemorization = plan.planType == 'memorization';
    if (!isMemorization) {
      recitedBoardIds.addAll(
        completedReadingBoardIdsForPosition(
          plan: plan,
          position: position,
          boardIdByDocId: boardIdByDocId,
          evalDocs: evalsSnapshot.docs,
          sessionDocs: sessionDocs,
          sessionData: sessionData,
        ),
      );
    }
    for (final doc in evalsSnapshot.docs) {
      final boardId = boardIdByDocId[doc.id];
      if (boardId == null) continue;
      final evalData = doc.data() as Map<String, dynamic>;

      if (isMemorization) {
        // للحفظ: نعترف بأي تقييم له status حفظ (متجاوزين تاريخ الخطة)
        final status = evalData['status'] as String?;
        if (status != null && status != 'unread') {
          recitedBoardIds.add(boardId);
        }
      }
    }

    final newSuggested = <int>{};
    final reviewSuggested = <int>{};
    final nearReviewSuggested = <int>{};
    final oldReviewEligibleIds = <int>{};
    final now = PlanCalendar.today(plan.calendarTimeZoneId);
    final scheduleDate =
        effectiveScheduleDate ??
        effectivePlanScheduleDate(plan, referenceDate: referenceDate);
    final daySchedule = scheduleDate == null
        ? null
        : position.getScheduleForDate(scheduleDate);
    DaySchedule? storedNewSchedule;
    DaySchedule? storedReviewSchedule;
    if (scheduleDate != null && position.nextNewScheduleDate != null) {
      final storedDate = _dateOnly(position.nextNewScheduleDate!);
      if (!storedDate.isAfter(_dateOnly(scheduleDate))) {
        storedNewSchedule = position.getScheduleForDate(storedDate);
      }
    }
    if (scheduleDate != null && position.nextReviewScheduleDate != null) {
      final storedDate = _dateOnly(position.nextReviewScheduleDate!);
      if (!storedDate.isAfter(_dateOnly(scheduleDate))) {
        storedReviewSchedule = position.getScheduleForDate(storedDate);
      }
    }

    // 3+4. الجديد والمراجعة عبر بؤرة اليوم الصريحة: الجديد يبدأ من مؤشر
    // الموضع (currentBoardId الذي يبدأ من startBoardId) داخل حدود جزئه،
    // والمراجعة الدورية تُحسب من محفوظات الموضع نفسه.
    if (isMemorization) {
      for (final doc in evalsSnapshot.docs) {
        final boardId = boardIdByDocId[doc.id];
        if (boardId == null) continue;
        final data = doc.data() as Map<String, dynamic>;
        final lifecycle = MemorizationLifecycle.fromMap(
          data,
          calendarTimeZoneId: plan.calendarTimeZoneId,
        );
        final hasLifecycle =
            data['memorizationLifecycleVersion'] != null ||
            data.containsKey('nearReviewActive') ||
            data.containsKey('oldReviewEligible');
        final legacyPerfect = !hasLifecycle && data['status'] == 'perfect';
        if (!lifecycle.nearReviewActive &&
            (lifecycle.oldReviewEligible || legacyPerfect)) {
          oldReviewEligibleIds.add(boardId);
        }
      }
    }
    final memorizedIds = allIds.where((id) {
      return isMemorization
          ? oldReviewEligibleIds.contains(id)
          : recitedBoardIds.contains(id);
    }).toList();
    final scheduled = suggestionsForSchedule(
      position: position,
      daySchedule: daySchedule,
      allIds: allIds,
      allBoards: allBoards,
      recitedBoardIds: recitedBoardIds,
      memorizedIds: memorizedIds,
      isMemorization: isMemorization,
      includeNewTrack:
          scheduleDate != null &&
          _trackIsDue(position, scheduleDate, forNewMemorization: true),
      includeReviewTrack:
          scheduleDate != null &&
          _trackIsDue(position, scheduleDate, forNewMemorization: false),
      newBoardCountOverride:
          newBoardCountOverride ??
          storedNewSchedule?.newBoardsCount ??
          daySchedule?.newBoardsCount,
      reviewBoardCountOverride:
          reviewBoardCountOverride ??
          storedReviewSchedule?.reviewBoardsCount ??
          daySchedule?.reviewBoardsCount,
    );
    newSuggested.addAll(scheduled.newBoards.map((b) => b.boardId));
    reviewSuggested.addAll(scheduled.reviewBoards.map((b) => b.boardId));

    // مراجعة القريب لها دورة صريحة مستقلة. لا يجوز استخدام nextReviewAt
    // القديم هنا؛ فهو موعد عام كان يُكتب لكل تقييم، وقد كان سبب إدخال عدد
    // كبير من الصفحات القديمة في المراجعة القريبة.
    if (isMemorization) {
      if (_pendingIsDue(
        position.pendingNearReviewBoardIds,
        position.nextNearReviewScheduleDate,
        scheduleDate ?? now,
      )) {
        nearReviewSuggested.addAll(position.pendingNearReviewBoardIds);
      }
      final dueThrough = PlanCalendar.endOfDay(
        scheduleDate ?? now,
        plan.calendarTimeZoneId,
      );
      for (final doc in evalsSnapshot.docs) {
        final boardId = boardIdByDocId[doc.id];
        if (boardId == null) continue;
        if (!recitedBoardIds.contains(boardId)) continue;
        final data = doc.data() as Map<String, dynamic>;
        final lifecycle = MemorizationLifecycle.fromMap(
          data,
          calendarTimeZoneId: plan.calendarTimeZoneId,
        );
        if (lifecycle.isNearReviewDue(
          dueThrough,
          calendarTimeZoneId: plan.calendarTimeZoneId,
        )) {
          nearReviewSuggested.add(boardId);
        }
      }
    }

    // المراجعة القديمة لا تدور إلا على صفحات مؤهلة: صفحات أنهت القريب، أو
    // صفحات خضراء قديمة سبقت إضافة دورة الحياة. الصفحة النشطة في القريب لا
    // تدخل الدور القديم في الوقت نفسه.
    if (isMemorization) reviewSuggested.retainAll(oldReviewEligibleIds);

    // 5. colored recovery
    final coloredRecovery = <int>{};
    if (isMemorization &&
        _pendingIsDue(
          position.pendingReinforcementBoardIds,
          position.nextReinforcementScheduleDate,
          scheduleDate ?? now,
        )) {
      coloredRecovery.addAll(position.pendingReinforcementBoardIds);
    }
    for (final doc in evalsSnapshot.docs) {
      final boardId = boardIdByDocId[doc.id];
      if (boardId == null) continue;

      final evalData = doc.data() as Map<String, dynamic>;

      if (!isMemorization && !recitedBoardIds.contains(boardId)) continue;

      final status = evalData['status'] as String?;
      final readCount = (evalData['readCount'] as num?)?.toInt() ?? 0;
      final totalMistakes = (evalData['totalMistakes'] as num?)?.toInt() ?? 0;

      String color = 'grey';
      if (status != null) {
        color = status;
      } else if (readCount > 0) {
        color = totalMistakes == 0 ? 'perfect' : 'yellow';
      }

      if (color == 'perfect' || color == 'grey') continue;

      DateTime? lastSession;
      if (evalData['lastSessionAt'] != null && evalData['lastReadAt'] != null) {
        final sTime = (evalData['lastSessionAt'] as Timestamp).toDate();
        final rTime = (evalData['lastReadAt'] as Timestamp).toDate();
        lastSession = sTime.isAfter(rTime) ? sTime : rTime;
      } else {
        final stamp = evalData['lastSessionAt'] ?? evalData['lastReadAt'];
        if (stamp is Timestamp) {
          lastSession = stamp.toDate();
        }
      }

      bool shouldReview = false;
      final lifecycle = MemorizationLifecycle.fromMap(
        evalData,
        calendarTimeZoneId: plan.calendarTimeZoneId,
      );
      final lifecycleRetryAt = lifecycle.nextNearReviewAt;
      final reviewReference = scheduleDate ?? now;
      final reviewDate = PlanCalendar.dateOnly(reviewReference);
      if ((lifecycle.newMemorizationPending || lifecycle.nearReviewActive) &&
          lifecycleRetryAt != null &&
          !PlanCalendar.dateOnly(lifecycleRetryAt).isAfter(reviewDate)) {
        shouldReview = true;
      }
      if (lastSession == null) {
        shouldReview = true;
      } else if (!shouldReview) {
        final nowDate = _dateOnly(reviewReference);
        final lastSessionDate = PlanCalendar.dayForInstant(
          lastSession,
          plan.calendarTimeZoneId,
        );
        final daysSince = nowDate.difference(lastSessionDate).inDays;

        if (color == 'red' && daysSince >= 1) {
          shouldReview = true;
        } else if (color == 'brown' && daysSince >= 2) {
          shouldReview = true;
        } else if (color == 'blue' && daysSince >= 3) {
          shouldReview = true;
        } else if (color == 'yellow' && daysSince >= 4) {
          shouldReview = true;
        }
      }

      if (shouldReview) coloredRecovery.add(boardId);
    }

    // لا نحذف الالتزامات المتداخلة. واجهة العرض تزيل التكرار وتُظهر أولوية
    // التعزيز > القريب > القديم > الجديد، بينما بقاء الصفحة في القوائم
    // الأصلية يسمح لنتيجة واحدة ناجحة بإتمام كل التزاماتها الفعلية.

    final newBoardsList = <Board>[];
    final reviewBoardsList = <Board>[];
    final nearReviewBoardsList = <Board>[];
    final reinforcementBoardsList = <Board>[];
    for (final id in newSuggested) {
      if (allBoards.containsKey(id)) newBoardsList.add(allBoards[id]!);
    }
    for (final id in reviewSuggested) {
      if (allBoards.containsKey(id)) reviewBoardsList.add(allBoards[id]!);
    }
    for (final id in nearReviewSuggested) {
      if (allBoards.containsKey(id)) nearReviewBoardsList.add(allBoards[id]!);
    }
    for (final id in coloredRecovery) {
      if (allBoards.containsKey(id)) {
        reinforcementBoardsList.add(allBoards[id]!);
      }
    }

    return ScheduledBoardsResult(
      newBoards: newBoardsList,
      reviewBoards: reviewBoardsList,
      nearReviewBoards: nearReviewBoardsList,
      reinforcementBoards: reinforcementBoardsList,
      reviewUnavailablePartIds:
          isMemorization &&
              (storedReviewSchedule?.reviewBoardsCount ??
                      daySchedule?.reviewBoardsCount ??
                      0) >
                  0 &&
              oldReviewEligibleIds.isEmpty
          ? {position.partId}
          : const {},
    );
  }
}
