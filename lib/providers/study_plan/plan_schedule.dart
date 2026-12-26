// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../study_plan_provider.dart';

/// Works out the pages scheduled for a day.
extension _PlanSchedule on StudyPlanProvider {
  Future<
    (
      Iterable<Board>,
      QuerySnapshot<Map<String, dynamic>>,
      List<Map<String, dynamic>>,
    )
  >
  _scheduleData(
    String uid,
    StudyPlan plan,
    List<int> parts,
    bool serverFresh,
  ) async {
    final db = _firestoreService.db;
    final current = plan.planType == 'reading' ? _readingPlan : _currentPlan;
    final subscription = _initialEvaluations;
    final matches =
        plan.studentUid == uid &&
        current?.studentUid == uid &&
        current?.id == plan.id &&
        _subscribedStudentUid == uid &&
        _loadToken == null;
    final reuse = !serverFresh && matches;
    final options = serverFresh
        ? const GetOptions(source: Source.server)
        : null;

    Future<Iterable<Board>> boards() async {
      if (!serverFresh) {
        final result = await _firestoreService.loadBoardsForParts(
          parts.toSet(),
        );
        return result.boardsByPart.values.expand((part) => part);
      }
      final snapshot = await db
          .collection('boards')
          .where('partId', whereIn: parts)
          .get(options);
      return snapshot.docs.map(
        (doc) => Board.fromFirestore(doc.id, doc.data()),
      );
    }

    Future<List<Map<String, dynamic>>> sessions() async {
      if (plan.planType != 'reading') return const [];
      final snapshot = await db
          .collection('sessions')
          .where('studentUid', isEqualTo: uid)
          .where('status', isEqualTo: 'completed')
          .get(options);
      return snapshot.docs.map(FirestoreService.studyPlanSessionData).toList();
    }

    Future<QuerySnapshot<Map<String, dynamic>>> evaluations() async {
      final live = reuse ? liveEvaluationsFor(uid) : null;
      if (live != null) return live;
      final revision = FirestoreService.evaluationRevision;
      final previous = _evaluationSnapshot;
      final snapshot = await db
          .collection('students')
          .doc(uid)
          .collection('evaluations')
          .get(options);
      if (matches &&
          identical(subscription, _initialEvaluations) &&
          identical(previous, _evaluationSnapshot) &&
          previous != null &&
          !snapshot.metadata.isFromCache) {
        _evaluationSnapshot = snapshot;
        _evaluationRevision = revision;
        _latestEvaluations = FirestoreService.studyPlanEvaluationData(snapshot);
      }
      return snapshot;
    }

    final revision = FirestoreService.evaluationRevision;
    final (catalog, activity, completed) = await (
      boards(),
      evaluations(),
      sessions(),
    ).wait;
    // Board/session loading may outlast a save or a newer listener event.
    final latest = reuse ? liveEvaluationsFor(uid) : null;
    final result =
        latest ??
        (revision == FirestoreService.evaluationRevision
            ? activity
            : await evaluations());
    return (catalog, result, completed);
  }

  Future<ScheduledBoardsResult> _getTodayScheduledBoardsForRoute({
    required String studentUid,
    required StudyPlan plan,
    int? partId,
    DateTime? referenceDate,
    required bool serverFresh,
  }) async {
    final routePositions = plan.routeOrderedPositions;
    final routeParts = plan.orderedRouteParts.toSet().toList();
    if (routePositions.isEmpty || routeParts.isEmpty) {
      return ScheduledBoardsResult(newBoards: [], reviewBoards: []);
    }

    final effectiveScheduleDate =
        PlanBoardSuggestionService.effectivePlanScheduleDate(
          plan,
          referenceDate: referenceDate,
        );
    final (boards, evalsSnapshot, sessionData) = await _scheduleData(
      studentUid,
      plan,
      routeParts,
      serverFresh,
    );

    final boardsByPart = <int, Map<int, Board>>{};
    final allIdsByPart = <int, List<int>>{};
    final boardIdByDocIdByPart = <int, Map<String, int>>{};
    for (final board in boards) {
      boardsByPart.putIfAbsent(
        board.partId,
        () => <int, Board>{},
      )[board.boardId] = board;
      allIdsByPart.putIfAbsent(board.partId, () => <int>[]).add(board.boardId);
      boardIdByDocIdByPart.putIfAbsent(
        board.partId,
        () => <String, int>{},
      )[board.id!] = board.boardId;
    }
    for (final ids in allIdsByPart.values) {
      ids.sort();
    }

    final results = <ScheduledBoardsResult>[];
    final assignmentUpdates = <String, MemorizationPosition>{};
    for (final position in routePositions) {
      final ownedParts = plan.partsForPosition(position);
      final completedReadingByPart = <int, Set<int>>{};
      final completedReadingTodayByPart = <int, Set<int>>{};
      if (plan.planType == 'reading') {
        for (final partId in ownedParts) {
          final ids = allIdsByPart[partId] ?? const <int>[];
          final localPosition = StudyPlanProvider._positionForRoutePart(
            position: position,
            partId: partId,
            firstBoardId: ids.isEmpty ? 1 : ids.first,
            newKeys: position.pendingNewBoardKeys,
            reviewKeys: position.pendingReviewBoardKeys,
            nearReviewKeys: position.pendingNearReviewBoardKeys,
            reinforcementKeys: position.pendingReinforcementBoardKeys,
          );
          completedReadingByPart[partId] =
              PlanBoardSuggestionService.completedReadingBoardIdsForPosition(
                plan: plan,
                position: localPosition,
                boardIdByDocId:
                    boardIdByDocIdByPart[partId] ?? const <String, int>{},
                evalDocs: evalsSnapshot.docs,
                sessionData: sessionData,
              );
          completedReadingTodayByPart[partId] =
              PlanBoardSuggestionService.completedReadingBoardIdsForDate(
                plan: plan,
                position: localPosition,
                boardIdByDocId:
                    boardIdByDocIdByPart[partId] ?? const <String, int>{},
                evalDocs: evalsSnapshot.docs,
                sessionData: sessionData,
                referenceDate: referenceDate ?? DateTime.now(),
              );
        }
      }

      var newKeys = position.pendingNewBoardKeys;
      if (newKeys.isEmpty && position.pendingNewBoardIds.isNotEmpty) {
        newKeys = position.pendingNewBoardIds
            .map((id) => StudyPlanProvider._planBoardKey(position.partId, id))
            .toList();
      }
      var reviewKeys = position.pendingReviewBoardKeys;
      if (reviewKeys.isEmpty && position.pendingReviewBoardIds.isNotEmpty) {
        reviewKeys = position.pendingReviewBoardIds
            .map((id) => StudyPlanProvider._planBoardKey(position.partId, id))
            .toList();
      }
      var nearReviewKeys = position.pendingNearReviewBoardKeys;
      if (nearReviewKeys.isEmpty &&
          position.pendingNearReviewBoardIds.isNotEmpty) {
        nearReviewKeys = position.pendingNearReviewBoardIds
            .map((id) => StudyPlanProvider._planBoardKey(position.partId, id))
            .toList();
      }
      var reinforcementKeys = position.pendingReinforcementBoardKeys;
      if (reinforcementKeys.isEmpty &&
          position.pendingReinforcementBoardIds.isNotEmpty) {
        reinforcementKeys = position.pendingReinforcementBoardIds
            .map((id) => StudyPlanProvider._planBoardKey(position.partId, id))
            .toList();
      }

      var updatedPosition = position;
      var changed = false;
      if (plan.planType == 'reading' &&
          newKeys.isNotEmpty &&
          effectiveScheduleDate != null) {
        final assignmentDate = position.nextNewScheduleDate;
        final isLaterSchedule =
            assignmentDate == null ||
            DateTime(
              assignmentDate.year,
              assignmentDate.month,
              assignmentDate.day,
            ).isBefore(
              DateTime(
                effectiveScheduleDate.year,
                effectiveScheduleDate.month,
                effectiveScheduleDate.day,
              ),
            );
        final assignmentComplete = newKeys.every((key) {
          final parsed = StudyPlanProvider._parsePlanBoardKey(key);
          return parsed != null &&
              (completedReadingByPart[parsed.$1] ?? const <int>{}).contains(
                parsed.$2,
              );
        });
        if (isLaterSchedule && assignmentComplete) {
          newKeys = const [];
          updatedPosition = updatedPosition.copyWith(
            pendingNewBoardIds: const [],
            pendingNewBoardKeys: const [],
            clearNextNewScheduleDate: true,
          );
          changed = true;
        }
      }

      final daySchedule = effectiveScheduleDate == null
          ? null
          : position.getScheduleForDate(effectiveScheduleDate);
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
        final localPosition = StudyPlanProvider._positionForRoutePart(
          position: updatedPosition,
          partId: partId,
          firstBoardId: allIds.isEmpty ? 1 : allIds.first,
          newKeys: newKeys,
          reviewKeys: reviewKeys,
          nearReviewKeys: nearReviewKeys,
          reinforcementKeys: reinforcementKeys,
        );
        final completedReadingIds =
            completedReadingByPart[partId] ?? const <int>{};
        final positionForSuggestion = plan.planType == 'reading'
            ? PlanBoardSuggestionService.positionForReadingSchedule(
                position: localPosition,
                completedBoardIds: completedReadingIds,
                effectiveScheduleDate: effectiveScheduleDate,
              )
            : localPosition;
        final suggestion = await PlanBoardSuggestionService.suggestForPosition(
          studentUid: studentUid,
          plan: plan,
          position: positionForSuggestion,
          allBoards: allBoards,
          allIds: allIds,
          boardIdByDocId: boardIdByDocIdByPart[partId] ?? const <String, int>{},
          evalsSnapshot: evalsSnapshot,
          sessionData: sessionData,
          referenceDate: referenceDate,
          effectiveScheduleDate: effectiveScheduleDate,
          newBoardCountOverride: newKeys.isEmpty ? remainingNew : 0,
          reviewBoardCountOverride: reviewKeys.isEmpty ? remainingReview : 0,
        );
        if (newKeys.isEmpty) remainingNew -= suggestion.newBoards.length;
        if (reviewKeys.isEmpty) {
          remainingReview -= suggestion.reviewBoards.length;
        }
        routeResults.add(
          ScheduledBoardsResult(
            newBoards: suggestion.newBoards,
            reviewBoards: suggestion.reviewBoards,
            nearReviewBoards: suggestion.nearReviewBoards,
            reinforcementBoards: suggestion.reinforcementBoards,
            reviewUnavailablePartIds: suggestion.reviewUnavailablePartIds,
            allBoardsByPart: {
              partId: allBoards.values.toList()
                ..sort((a, b) => a.boardId.compareTo(b.boardId)),
            },
            completedReadingBoardIdsByPart: plan.planType == 'reading'
                ? {partId: completedReadingIds}
                : const {},
            completedReadingBoardIdsTodayByPart: plan.planType == 'reading'
                ? {partId: completedReadingTodayByPart[partId] ?? const <int>{}}
                : const {},
            approvedMemorizationBoardIdsByPart: plan.planType == 'memorization'
                ? {
                    partId: StudyPlanProvider._approvedMemorizationBoards(
                      boardIdByDocIdByPart[partId] ?? const {},
                      evalsSnapshot.docs,
                    ),
                  }
                : const {},
          ),
        );
      }

      final positionResult = StudyPlanProvider.aggregatePositionResults(
        routeResults,
      );
      results.add(positionResult);
      if (effectiveScheduleDate == null) continue;

      if (newKeys.isEmpty && positionResult.newBoards.isNotEmpty) {
        newKeys = positionResult.newBoards
            .map(
              (board) =>
                  StudyPlanProvider._planBoardKey(board.partId, board.boardId),
            )
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingNewBoardIds: const [],
          pendingNewBoardKeys: newKeys,
          nextNewScheduleDate: effectiveScheduleDate,
        );
        changed = true;
      }
      if (plan.planType == 'memorization' &&
          reviewKeys.isEmpty &&
          positionResult.reviewBoards.isNotEmpty) {
        final last = positionResult.reviewBoards.last;
        reviewKeys = positionResult.reviewBoards
            .map(
              (board) =>
                  StudyPlanProvider._planBoardKey(board.partId, board.boardId),
            )
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingReviewBoardIds: const [],
          pendingReviewBoardKeys: reviewKeys,
          nextReviewScheduleDate: effectiveScheduleDate,
          pendingReviewRotationEndBoardId: last.boardId,
          pendingReviewRotationEndBoardKey: StudyPlanProvider._planBoardKey(
            last.partId,
            last.boardId,
          ),
        );
        changed = true;
      }
      if (plan.planType == 'memorization' &&
          nearReviewKeys.isEmpty &&
          positionResult.nearReviewBoards.isNotEmpty) {
        nearReviewKeys = positionResult.nearReviewBoards
            .map(
              (board) =>
                  StudyPlanProvider._planBoardKey(board.partId, board.boardId),
            )
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingNearReviewBoardIds: const [],
          pendingNearReviewBoardKeys: nearReviewKeys,
          nextNearReviewScheduleDate: effectiveScheduleDate,
        );
        changed = true;
      }
      if (plan.planType == 'memorization' &&
          reinforcementKeys.isEmpty &&
          positionResult.reinforcementBoards.isNotEmpty) {
        reinforcementKeys = positionResult.reinforcementBoards
            .map(
              (board) =>
                  StudyPlanProvider._planBoardKey(board.partId, board.boardId),
            )
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingReinforcementBoardIds: const [],
          pendingReinforcementBoardKeys: reinforcementKeys,
          nextReinforcementScheduleDate: effectiveScheduleDate,
        );
        changed = true;
      }
      if (changed) assignmentUpdates[position.id] = updatedPosition;
    }

    if (assignmentUpdates.isNotEmpty) {
      await _firestoreService.commitPendingStudyPlanAssignments(
        planId: plan.id,
        assignments: assignmentUpdates,
      );
      final freshPlan = await _firestoreService.getStudyPlan(
        studentUid,
        planType: plan.planType,
        recalculateProgress: false,
      );
      if (freshPlan != null) {
        if (_currentPlan?.id == plan.id) _currentPlan = freshPlan;
        if (_readingPlan?.id == plan.id) _setReadingPlan(freshPlan);
        notifyListeners();
      }
    }
    final combined = StudyPlanProvider.aggregatePositionResults(results);
    if (partId == null) return combined;
    final partBoards = combined.allBoardsByPart[partId];
    final completedReading = combined.completedReadingBoardIdsByPart[partId];
    final completedReadingToday =
        combined.completedReadingBoardIdsTodayByPart[partId];
    return ScheduledBoardsResult(
      newBoards: combined.newBoards
          .where((board) => board.partId == partId)
          .toList(),
      reviewBoards: combined.reviewBoards
          .where((board) => board.partId == partId)
          .toList(),
      nearReviewBoards: combined.nearReviewBoards
          .where((board) => board.partId == partId)
          .toList(),
      reinforcementBoards: combined.reinforcementBoards
          .where((board) => board.partId == partId)
          .toList(),
      reviewUnavailablePartIds: combined.reviewUnavailablePartIds,
      allBoardsByPart: partBoards == null ? {} : {partId: partBoards},
      completedReadingBoardIdsByPart: completedReading == null
          ? {}
          : {partId: completedReading},
      completedReadingBoardIdsTodayByPart: completedReadingToday == null
          ? {}
          : {partId: completedReadingToday},
      approvedMemorizationBoardIdsByPart:
          combined.approvedMemorizationBoardIdsByPart.containsKey(partId)
          ? {partId: combined.approvedMemorizationBoardIdsByPart[partId]!}
          : const {},
    );
  }

  Future<Board?> _getNextBoardForSelectedPartsRoute({
    required String studentUid,
    required StudyPlan plan,
    required bool serverFresh,
  }) async {
    final routePositions = plan.routeOrderedPositions;
    final routeParts = plan.orderedRouteParts.toSet().toList();
    if (routePositions.isEmpty || routeParts.isEmpty) return null;

    final (boards, evalsSnapshot, sessionData) = await _scheduleData(
      studentUid,
      plan,
      routeParts,
      serverFresh,
    );

    final boardsByPart = <int, List<Board>>{};
    final boardIdByDocIdByPart = <int, Map<String, int>>{};
    final recitedByPart = <int, Set<int>>{};
    for (final board in boards) {
      boardsByPart.putIfAbsent(board.partId, () => <Board>[]).add(board);
      boardIdByDocIdByPart.putIfAbsent(
        board.partId,
        () => <String, int>{},
      )[board.id!] = board.boardId;
    }
    for (final partBoards in boardsByPart.values) {
      partBoards.sort((a, b) => a.boardId.compareTo(b.boardId));
    }

    if (plan.planType == 'memorization') {
      final partIdByDocId = <String, int>{
        for (final entry in boardIdByDocIdByPart.entries)
          for (final docId in entry.value.keys) docId: entry.key,
      };
      final boardIdByDocId = <String, int>{
        for (final entry in boardIdByDocIdByPart.entries) ...entry.value,
      };
      for (final doc in evalsSnapshot.docs) {
        if (!PlanBoardSuggestionService.hasApprovedMemorization(doc.data())) {
          continue;
        }
        final partId = partIdByDocId[doc.id];
        final boardId = boardIdByDocId[doc.id];
        if (partId != null && boardId != null) {
          recitedByPart.putIfAbsent(partId, () => <int>{}).add(boardId);
        }
      }

      for (final position in routePositions) {
        for (final partId in plan.partsForPosition(position)) {
          final candidates = boardsByPart[partId] ?? const <Board>[];
          final firstBoardId = candidates.isEmpty
              ? 1
              : candidates.first.boardId;
          final startBoardId = partId == position.partId
              ? position.startBoardId
              : firstBoardId;
          for (final board in candidates) {
            if (board.boardId < startBoardId) continue;
            if (!(recitedByPart[partId] ?? const <int>{}).contains(
              board.boardId,
            )) {
              return board;
            }
          }
        }
      }
      return null;
    }

    for (final position in routePositions) {
      for (final partId in plan.partsForPosition(position)) {
        final candidates = boardsByPart[partId] ?? const <Board>[];
        final firstBoardId = candidates.isEmpty ? 1 : candidates.first.boardId;
        final localPosition = StudyPlanProvider._positionForRoutePart(
          position: position,
          partId: partId,
          firstBoardId: firstBoardId,
          newKeys: position.pendingNewBoardKeys,
          reviewKeys: position.pendingReviewBoardKeys,
          nearReviewKeys: position.pendingNearReviewBoardKeys,
          reinforcementKeys: position.pendingReinforcementBoardKeys,
        );
        final completed =
            PlanBoardSuggestionService.completedReadingBoardIdsForPosition(
              plan: plan,
              position: localPosition,
              boardIdByDocId:
                  boardIdByDocIdByPart[partId] ?? const <String, int>{},
              evalDocs: evalsSnapshot.docs,
              sessionData: sessionData,
            );
        for (final board in candidates) {
          if (board.boardId >= localPosition.startBoardId &&
              !completed.contains(board.boardId)) {
            return board;
          }
        }
      }
    }
    return null;
  }
}
