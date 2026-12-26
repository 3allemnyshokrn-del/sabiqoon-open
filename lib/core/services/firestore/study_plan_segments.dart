part of '../firestore_service.dart';

/// Builds the current plan segments of a recitation session.
extension _StudyPlanSegments on FirestoreService {
  Future<List<RequestSegment>?> _buildCurrentPlanSegments(
    String studentUid, {
    String planType = 'memorization',
  }) async {
    final plan = await getStudyPlan(
      studentUid,
      planType: planType,
      recalculateProgress: false,
    );
    if (plan == null || plan.positions.isEmpty) return null;

    final partIds = plan.orderedRouteParts.toSet().toList();
    if (partIds.isEmpty) return null;
    final boardsFuture = _db
        .collection('boards')
        .where('partId', whereIn: partIds)
        .get();
    final evalsFuture = _db
        .collection('students')
        .doc(studentUid)
        .collection('evaluations')
        .get();
    final sessionsFuture = planType == 'reading'
        ? _db
              .collection('sessions')
              .where('studentUid', isEqualTo: studentUid)
              .where('status', isEqualTo: 'completed')
              .get()
        : null;
    final snapshots = await Future.wait([
      boardsFuture,
      evalsFuture,
      ?sessionsFuture,
    ]);
    final boardsSnapshot = snapshots[0];
    final evals = snapshots[1];
    final sessions = sessionsFuture == null ? null : snapshots[2];
    final sessionDocs = sessions?.docs ?? <QueryDocumentSnapshot>[];
    final boardsByPart = <int, Map<int, Board>>{};
    final allIdsByPart = <int, List<int>>{};
    final boardIdByDocIdByPart = <int, Map<String, int>>{};
    for (final doc in boardsSnapshot.docs) {
      final board = Board.fromFirestore(doc.id, doc.data());
      boardsByPart.putIfAbsent(
        board.partId,
        () => <int, Board>{},
      )[board.boardId] = board;
      allIdsByPart.putIfAbsent(board.partId, () => <int>[]).add(board.boardId);
      boardIdByDocIdByPart.putIfAbsent(
        board.partId,
        () => <String, int>{},
      )[doc.id] = board.boardId;
    }
    for (final ids in allIdsByPart.values) {
      ids.sort();
    }
    final effectiveDate = PlanBoardSuggestionService.effectivePlanScheduleDate(
      plan,
    );
    final segments = <RequestSegment>[];
    final assignmentUpdates = <String, MemorizationPosition>{};

    String keyFor(int partId, int boardId) => '$partId:$boardId';
    (int, int)? parseKey(String key) {
      final parts = key.split(':');
      if (parts.length != 2) return null;
      final part = int.tryParse(parts[0]);
      final board = int.tryParse(parts[1]);
      return part == null || board == null ? null : (part, board);
    }

    List<int> idsForPart(Iterable<String> keys, int partId) {
      final ids = <int>[];
      for (final key in keys) {
        final parsed = parseKey(key);
        if (parsed != null && parsed.$1 == partId) ids.add(parsed.$2);
      }
      return ids;
    }

    for (final position in plan.routeOrderedPositions) {
      final ownedParts = plan.partsForPosition(position);
      final completedReadingByPart = <int, Set<int>>{};
      if (planType == 'reading') {
        for (final partId in ownedParts) {
          final partIdsForBoard = allIdsByPart[partId] ?? const <int>[];
          final firstId = partIdsForBoard.isEmpty ? 1 : partIdsForBoard.first;
          final localPosition = MemorizationPosition(
            id: position.id,
            partId: partId,
            startBoardId: partId == position.partId
                ? position.startBoardId
                : firstId,
            schedule: position.schedule,
          );
          completedReadingByPart[partId] =
              PlanBoardSuggestionService.completedReadingBoardIdsForPosition(
                plan: plan,
                position: localPosition,
                boardIdByDocId:
                    boardIdByDocIdByPart[partId] ?? const <String, int>{},
                evalDocs: evals.docs,
                sessionDocs: sessionDocs,
              );
        }
      }

      var newKeys = position.pendingNewBoardKeys;
      if (newKeys.isEmpty && position.pendingNewBoardIds.isNotEmpty) {
        newKeys = position.pendingNewBoardIds
            .map((id) => keyFor(position.partId, id))
            .toList();
      }
      var reviewKeys = position.pendingReviewBoardKeys;
      if (reviewKeys.isEmpty && position.pendingReviewBoardIds.isNotEmpty) {
        reviewKeys = position.pendingReviewBoardIds
            .map((id) => keyFor(position.partId, id))
            .toList();
      }
      var nearKeys = position.pendingNearReviewBoardKeys;
      if (nearKeys.isEmpty && position.pendingNearReviewBoardIds.isNotEmpty) {
        nearKeys = position.pendingNearReviewBoardIds
            .map((id) => keyFor(position.partId, id))
            .toList();
      }
      var reinforcementKeys = position.pendingReinforcementBoardKeys;
      if (reinforcementKeys.isEmpty &&
          position.pendingReinforcementBoardIds.isNotEmpty) {
        reinforcementKeys = position.pendingReinforcementBoardIds
            .map((id) => keyFor(position.partId, id))
            .toList();
      }

      var updatedPosition = position;
      var assignmentChanged = false;
      if (planType == 'reading' &&
          effectiveDate != null &&
          newKeys.isNotEmpty) {
        final stored = position.nextNewScheduleDate;
        final later =
            stored == null ||
            DateTime(stored.year, stored.month, stored.day).isBefore(
              DateTime(
                effectiveDate.year,
                effectiveDate.month,
                effectiveDate.day,
              ),
            );
        final complete = newKeys.every((key) {
          final parsed = parseKey(key);
          return parsed != null &&
              (completedReadingByPart[parsed.$1] ?? const <int>{}).contains(
                parsed.$2,
              );
        });
        if (later && complete) {
          newKeys = const [];
          updatedPosition = updatedPosition.copyWith(
            pendingNewBoardIds: const [],
            pendingNewBoardKeys: const [],
            clearNextNewScheduleDate: true,
          );
          assignmentChanged = true;
        }
      }

      final daySchedule = effectiveDate == null
          ? null
          : position.getScheduleForDate(effectiveDate);
      var remainingNew = newKeys.isEmpty
          ? (daySchedule?.newBoardsCount ?? 0)
          : 0;
      var remainingReview = reviewKeys.isEmpty
          ? (daySchedule?.reviewBoardsCount ?? 0)
          : 0;
      final routeResults = <ScheduledBoardsResult>[];
      for (final partId in ownedParts) {
        final allIds = allIdsByPart[partId] ?? <int>[];
        final allBoards = boardsByPart[partId] ?? <int, Board>{};
        final firstId = allIds.isEmpty ? 1 : allIds.first;
        final newPartIds = idsForPart(newKeys, partId);
        final reviewPartIds = idsForPart(reviewKeys, partId);
        final nearPartIds = idsForPart(nearKeys, partId);
        final reinforcementPartIds = idsForPart(reinforcementKeys, partId);
        final lastRotation = parseKey(position.lastRotatedBoardKey ?? '');
        final localPosition = MemorizationPosition(
          id: position.id,
          partId: partId,
          startBoardId: partId == position.partId
              ? position.startBoardId
              : firstId,
          currentBoardId: partId == position.partId
              ? position.currentBoardId
              : firstId,
          perfectBoardsCount: position.perfectBoardsCount,
          readBoardsCount: position.readBoardsCount,
          schedule: position.schedule,
          lastRotatedBoardId: partId == position.partId
              ? (position.lastRotatedBoardId ??
                    (lastRotation != null && lastRotation.$1 == partId
                        ? lastRotation.$2
                        : null))
              : (lastRotation != null && lastRotation.$1 == partId
                    ? lastRotation.$2
                    : null),
          pendingNewBoardIds: newPartIds.isNotEmpty
              ? newPartIds
              : (partId == position.partId && newKeys.isEmpty
                    ? position.pendingNewBoardIds
                    : const []),
          pendingReviewBoardIds: reviewPartIds.isNotEmpty
              ? reviewPartIds
              : (partId == position.partId && reviewKeys.isEmpty
                    ? position.pendingReviewBoardIds
                    : const []),
          pendingNearReviewBoardIds: nearPartIds.isNotEmpty
              ? nearPartIds
              : (partId == position.partId && nearKeys.isEmpty
                    ? position.pendingNearReviewBoardIds
                    : const []),
          pendingReinforcementBoardIds: reinforcementPartIds.isNotEmpty
              ? reinforcementPartIds
              : (partId == position.partId && reinforcementKeys.isEmpty
                    ? position.pendingReinforcementBoardIds
                    : const []),
          nextNewScheduleDate: position.nextNewScheduleDate,
          nextReviewScheduleDate: position.nextReviewScheduleDate,
          nextNearReviewScheduleDate: position.nextNearReviewScheduleDate,
          nextReinforcementScheduleDate: position.nextReinforcementScheduleDate,
        );
        final completedReadingIds =
            completedReadingByPart[partId] ?? const <int>{};
        final positionForSuggestion = planType == 'reading'
            ? PlanBoardSuggestionService.positionForReadingSchedule(
                position: localPosition,
                completedBoardIds: completedReadingIds,
                effectiveScheduleDate: effectiveDate,
              )
            : localPosition;
        final result = await PlanBoardSuggestionService.suggestForPosition(
          studentUid: studentUid,
          plan: plan,
          position: positionForSuggestion,
          allBoards: allBoards,
          allIds: allIds,
          boardIdByDocId: boardIdByDocIdByPart[partId] ?? const <String, int>{},
          evalsSnapshot: evals,
          sessionDocs: sessionDocs,
          effectiveScheduleDate: effectiveDate,
          newBoardCountOverride: newKeys.isEmpty ? remainingNew : 0,
          reviewBoardCountOverride: reviewKeys.isEmpty ? remainingReview : 0,
        );
        if (newKeys.isEmpty) remainingNew -= result.newBoards.length;
        if (reviewKeys.isEmpty) remainingReview -= result.reviewBoards.length;
        routeResults.add(
          ScheduledBoardsResult(
            newBoards: result.newBoards,
            reviewBoards: result.reviewBoards,
            nearReviewBoards: result.nearReviewBoards,
            reinforcementBoards: result.reinforcementBoards,
          ),
        );
        final requestNewBoards = planType == 'reading'
            ? result.newBoards
                  .where(
                    (board) => !completedReadingIds.contains(board.boardId),
                  )
                  .toList()
            : result.newBoards;
        final hasRequestableBoards =
            requestNewBoards.isNotEmpty ||
            (planType == 'memorization' &&
                (result.reviewBoards.isNotEmpty ||
                    result.nearReviewBoards.isNotEmpty ||
                    result.reinforcementBoards.isNotEmpty));
        if (hasRequestableBoards) {
          segments.add(
            RequestSegment(
              partId: partId,
              boardIds: requestNewBoards.map((board) => board.boardId).toList(),
              reviewBoardIds: planType == 'memorization'
                  ? result.reviewBoards.map((board) => board.boardId).toList()
                  : const [],
              nearReviewBoardIds: planType == 'memorization'
                  ? result.nearReviewBoards
                        .map((board) => board.boardId)
                        .toList()
                  : const [],
              reinforcementBoardIds: planType == 'memorization'
                  ? result.reinforcementBoards
                        .map((board) => board.boardId)
                        .toList()
                  : const [],
            ),
          );
        }
      }

      final combined = ScheduledBoardsResult(
        newBoards: routeResults.expand((result) => result.newBoards).toList(),
        reviewBoards: routeResults
            .expand((result) => result.reviewBoards)
            .toList(),
        nearReviewBoards: routeResults
            .expand((result) => result.nearReviewBoards)
            .toList(),
        reinforcementBoards: routeResults
            .expand((result) => result.reinforcementBoards)
            .toList(),
      );
      if (effectiveDate != null &&
          newKeys.isEmpty &&
          combined.newBoards.isNotEmpty) {
        newKeys = combined.newBoards
            .map((board) => keyFor(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingNewBoardIds: const [],
          pendingNewBoardKeys: newKeys,
          nextNewScheduleDate: effectiveDate,
        );
        assignmentChanged = true;
      }
      if (planType == 'memorization' &&
          effectiveDate != null &&
          reviewKeys.isEmpty &&
          combined.reviewBoards.isNotEmpty) {
        final last = combined.reviewBoards.last;
        reviewKeys = combined.reviewBoards
            .map((board) => keyFor(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingReviewBoardIds: const [],
          pendingReviewBoardKeys: reviewKeys,
          nextReviewScheduleDate: effectiveDate,
          pendingReviewRotationEndBoardId: last.boardId,
          pendingReviewRotationEndBoardKey: keyFor(last.partId, last.boardId),
        );
        assignmentChanged = true;
      }
      if (planType == 'memorization' &&
          effectiveDate != null &&
          nearKeys.isEmpty &&
          combined.nearReviewBoards.isNotEmpty) {
        nearKeys = combined.nearReviewBoards
            .map((board) => keyFor(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingNearReviewBoardIds: const [],
          pendingNearReviewBoardKeys: nearKeys,
          nextNearReviewScheduleDate: effectiveDate,
        );
        assignmentChanged = true;
      }
      if (planType == 'memorization' &&
          effectiveDate != null &&
          reinforcementKeys.isEmpty &&
          combined.reinforcementBoards.isNotEmpty) {
        reinforcementKeys = combined.reinforcementBoards
            .map((board) => keyFor(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingReinforcementBoardIds: const [],
          pendingReinforcementBoardKeys: reinforcementKeys,
          nextReinforcementScheduleDate: effectiveDate,
        );
        assignmentChanged = true;
      }
      if (assignmentChanged) {
        assignmentUpdates[position.id] = updatedPosition;
      }
    }
    if (assignmentUpdates.isNotEmpty) {
      await commitPendingStudyPlanAssignments(
        planId: plan.id,
        assignments: assignmentUpdates,
      );
    }
    return segments;
  }
}
