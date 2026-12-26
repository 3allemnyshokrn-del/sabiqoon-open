import '../models/study_plan.dart';
import '../utils/plan_calendar.dart';

typedef StudyPlanBoard = ({int partId, int boardId});
typedef StudyPlanEvaluations = Map<String, Map<String, dynamic>>;

/// Calculates the stored counts from already-loaded plan and activity data.
({List<MemorizationPosition> positions, bool needsUpdate})
calculateStudyPlanProgress({
  required StudyPlan plan,
  required Map<String, StudyPlanBoard> boards,
  required StudyPlanEvaluations evaluations,
  required Iterable<Map<String, dynamic>> completedSessions,
}) {
  final routeParts = plan.orderedRouteParts.toSet();
  if (routeParts.isEmpty) {
    return (positions: plan.positions, needsUpdate: false);
  }

  final boardsByPart = <int, Map<String, int>>{};
  for (final entry in boards.entries) {
    final board = entry.value;
    if (routeParts.contains(board.partId)) {
      (boardsByPart[board.partId] ??= {})[entry.key] = board.boardId;
    }
  }

  final readBoardsByPosition = <String, int>{};
  if (plan.planType == 'reading') {
    for (final position in plan.positions) {
      var count = 0;
      for (final partId in plan.partsForPosition(position)) {
        final partBoards = boardsByPart[partId] ?? const <String, int>{};
        count += _countReadBoards(
          plan: plan,
          boardIds: partBoards,
          startBoardId: partId == position.partId
              ? position.startBoardId
              : null,
          evaluations: evaluations,
          completedSessions: completedSessions,
        );
      }
      readBoardsByPosition[position.id] = count;
    }
  }

  final perfectBoardIdsByPart = <int, Set<int>>{};
  if (plan.planType == 'memorization') {
    for (final entry in evaluations.entries) {
      final status = entry.value['status'] as String?;
      final board = boards[entry.key];
      if (board != null &&
          routeParts.contains(board.partId) &&
          status == 'perfect') {
        (perfectBoardIdsByPart[board.partId] ??= {}).add(board.boardId);
      }
    }
  }

  var needsUpdate = false;
  final positions = plan.positions.map((position) {
    if (plan.planType == 'reading') {
      final count = readBoardsByPosition[position.id] ?? 0;
      if (position.readBoardsCount != count) {
        needsUpdate = true;
        return position.copyWith(readBoardsCount: count);
      }
    } else {
      var count = 0;
      for (final partId in plan.partsForPosition(position)) {
        final partBoards = perfectBoardIdsByPart[partId] ?? const <int>{};
        count += partId == position.partId
            ? partBoards.where((id) => id >= position.startBoardId).length
            : partBoards.length;
      }
      if (position.perfectBoardsCount != count) {
        needsUpdate = true;
        return position.copyWith(perfectBoardsCount: count);
      }
    }
    return position;
  }).toList();
  return (positions: positions, needsUpdate: needsUpdate);
}

// Uses the same evidence and date precedence as the scheduling path in
// PlanBoardSuggestionService. The caller supplies dates as DateTime values.
int _countReadBoards({
  required StudyPlan plan,
  required Map<String, int> boardIds,
  required int? startBoardId,
  required StudyPlanEvaluations evaluations,
  required Iterable<Map<String, dynamic>> completedSessions,
}) {
  bool isOnOrAfterStart(Object? activityAt) {
    if (activityAt is! DateTime) return false;
    final startDate = plan.startDate;
    if (startDate == null) return activityAt.isAfter(plan.createdAt);
    final activityDate = PlanCalendar.dayForInstant(
      activityAt,
      plan.calendarTimeZoneId,
    );
    return !activityDate.isBefore(PlanCalendar.dateOnly(startDate));
  }

  DateTime? asDate(Object? value) => value is DateTime ? value : null;

  final completed = <int>{};
  for (final entry in evaluations.entries) {
    final boardId = boardIds[entry.key];
    if (boardId == null || (startBoardId != null && boardId < startBoardId)) {
      continue;
    }
    final data = entry.value;
    final readCount = (data['readCount'] as num?)?.toInt() ?? 0;
    final tilaawahCount =
        ((data['tilaawahReadCount'] as num?)?.toInt() ?? 0) +
        ((data['tilaawahVoiceCount'] as num?)?.toInt() ?? 0);
    final lastReadAt =
        asDate(data['lastTilaawahReadAt']) ?? asDate(data['lastReadAt']);
    if ((readCount > 0 || tilaawahCount > 0) && isOnOrAfterStart(lastReadAt)) {
      completed.add(boardId);
    }
  }

  for (final data in completedSessions) {
    if (data['status'] != null && data['status'] != 'completed') continue;
    final completedAt =
        asDate(data['endedAt']) ??
        asDate(data['completedAt']) ??
        asDate(data['requestedAt']);
    if (!isOnOrAfterStart(completedAt)) continue;

    final completedDocIds = data['completedBoardDocIds'] as List?;
    if (completedDocIds == null) continue;
    for (final rawId in completedDocIds) {
      final boardId = boardIds[rawId.toString()];
      if (boardId != null &&
          (startBoardId == null || boardId >= startBoardId)) {
        completed.add(boardId);
      }
    }
  }
  return completed.length;
}
