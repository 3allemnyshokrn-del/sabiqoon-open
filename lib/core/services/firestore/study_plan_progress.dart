part of '../firestore_service.dart';

/// Loads plan boards and recalculates plan progress.
extension _StudyPlanProgress on FirestoreService {
  // ===== STUDY PLANS =====

  Future<Map<String, dynamic>> _ensurePlanCalendarMetadata(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) async {
    final original = snapshot.data();
    if (original == null) return const <String, dynamic>{};

    String? timezoneId = original['calendarTimeZoneId'] as String?;
    if (timezoneId == null || timezoneId.isEmpty) {
      try {
        timezoneId = await PlanCalendar.getDeviceTimezoneId(refresh: true);
      } catch (error) {
        debugPrint('Study plan timezone migration skipped: $error');
        return original;
      }
    }

    bool hasDateKey(dynamic key, dynamic legacyDate) =>
        legacyDate == null ||
        (key is String && PlanCalendar.parseDateKey(key) != null);

    final originalPositions = original['positions'] as List?;
    final hasPositionDateKeys =
        originalPositions == null ||
        originalPositions.every((rawPosition) {
          if (rawPosition is! Map) return true;
          return const [
            'nextNewScheduleDate',
            'nextReviewScheduleDate',
            'nextNearReviewScheduleDate',
            'nextReinforcementScheduleDate',
          ].every(
            (field) =>
                hasDateKey(rawPosition['${field}Key'], rawPosition[field]),
          );
        });
    if (original['calendarTimeZoneId'] == timezoneId &&
        hasDateKey(original['startDateKey'], original['startDate']) &&
        hasPositionDateKeys) {
      return original;
    }

    String? legacyDateKey(
      dynamic dateKey,
      dynamic legacyDate, [
      String? calendarZoneId,
    ]) {
      if (dateKey is String && PlanCalendar.parseDateKey(dateKey) != null) {
        return dateKey;
      }
      DateTime? instant;
      if (legacyDate is Timestamp) instant = legacyDate.toDate();
      if (legacyDate is DateTime) instant = legacyDate;
      if (legacyDate is String) {
        instant =
            PlanCalendar.parseDateKey(legacyDate) ??
            DateTime.tryParse(legacyDate);
      }
      return instant == null
          ? null
          : PlanCalendar.dateKey(
              PlanCalendar.dayForInstant(instant, calendarZoneId ?? timezoneId),
            );
    }

    try {
      return await _db.runTransaction<Map<String, dynamic>>((
        transaction,
      ) async {
        final fresh = await transaction.get(snapshot.reference);
        if (!fresh.exists || fresh.data() == null) return original;
        final current = fresh.data()!;
        final savedTimezone = current['calendarTimeZoneId'] as String?;
        final effectiveTimezone = savedTimezone == null || savedTimezone.isEmpty
            ? timezoneId!
            : savedTimezone;
        final updates = <String, dynamic>{};
        if (savedTimezone == null || savedTimezone.isEmpty) {
          updates['calendarTimeZoneId'] = effectiveTimezone;
        }

        final startKey = legacyDateKey(
          current['startDateKey'],
          current['startDate'],
          effectiveTimezone,
        );
        if (startKey != null && current['startDateKey'] != startKey) {
          updates['startDateKey'] = startKey;
        }

        final rawPositions = current['positions'] as List?;
        if (rawPositions != null) {
          var changedPositions = false;
          final positions = rawPositions.map((rawPosition) {
            if (rawPosition is! Map) return rawPosition;
            final position = Map<String, dynamic>.from(rawPosition);
            for (final field in const [
              'nextNewScheduleDate',
              'nextReviewScheduleDate',
              'nextNearReviewScheduleDate',
              'nextReinforcementScheduleDate',
            ]) {
              final keyField = '${field}Key';
              final key = legacyDateKey(
                position[keyField],
                position[field],
                effectiveTimezone,
              );
              if (key != null && position[keyField] != key) {
                position[keyField] = key;
                changedPositions = true;
              }
            }
            return position;
          }).toList();
          if (changedPositions) updates['positions'] = positions;
        }

        if (updates.isNotEmpty) transaction.update(snapshot.reference, updates);
        return <String, dynamic>{...current, ...updates};
      });
    } catch (error) {
      debugPrint('Study plan calendar metadata migration failed: $error');
      return original;
    }
  }

  Future<Map<String, StudyPlanBoard>> _loadStudyPlanBoards(
    Set<int> parts,
  ) async {
    final version = await _boardParts.readVersion();
    final previousCache = FirestoreService._studyPlanBoardCaches[_db];
    final cache =
        previousCache != null &&
            BoardCatalogVersion.same(previousCache.version, version)
        ? previousCache
        : FirestoreService._studyPlanBoardCaches[_db] = _StudyPlanBoardCache(
            version,
          );
    final boards = <String, StudyPlanBoard>{};
    final missing = <int>[];
    final requests = <Future<_StudyPlanBoardsByPart>>{};
    for (final part in parts) {
      final cached = cache.byPart[part];
      final pending = cache.pendingByPart[part];
      if (cached != null) {
        boards.addAll(cached);
      } else if (pending != null) {
        requests.add(pending);
      } else {
        missing.add(part);
      }
    }
    if (missing.isNotEmpty) {
      final request = Future<_StudyPlanBoardsByPart>.microtask(
        () => _readStudyPlanBoards(missing, cache),
      );
      for (final part in missing) {
        cache.pendingByPart[part] = request;
      }
      requests.add(request);
    }
    for (final result in await Future.wait(requests)) {
      for (final part in parts) {
        final partBoards = result[part];
        if (partBoards != null) boards.addAll(partBoards);
      }
    }
    return boards;
  }

  Future<_StudyPlanBoardsByPart> _readStudyPlanBoards(
    List<int> parts,
    _StudyPlanBoardCache cache,
  ) async {
    try {
      final result = await loadBoardsForParts(parts.toSet());
      final boards = {
        for (final entry in result.boardsByPart.entries)
          entry.key: {
            for (final board in entry.value)
              board.id!: (partId: board.partId, boardId: board.boardId),
          },
      };
      if (result.trusted) cache.byPart.addAll(boards);
      return boards;
    } finally {
      for (final part in parts) {
        cache.pendingByPart.remove(part);
      }
    }
  }

  Future<StudyPlan> _recalculateStudyPlanProgress(
    StudyPlan plan, {
    StudyPlanEvaluations? evaluations,
    bool Function()? canWriteProgress,
  }) async {
    try {
      final parts = plan.orderedRouteParts.toSet();
      if (parts.isEmpty) return plan;
      final boards = await _loadStudyPlanBoards(parts);
      final evaluationData =
          evaluations ??
          FirestoreService.studyPlanEvaluationData(
            await _db
                .collection('students')
                .doc(plan.studentUid)
                .collection('evaluations')
                .get(),
          );

      // Only reading plans use evidence from completed sessions.
      final completedSessions = <Map<String, dynamic>>[];
      if (plan.planType != 'memorization') {
        final snapshot = await _db
            .collection('sessions')
            .where('studentUid', isEqualTo: plan.studentUid)
            .where('status', isEqualTo: 'completed')
            .get();
        completedSessions.addAll(
          snapshot.docs.map(FirestoreService.studyPlanSessionData),
        );
      }
      if (canWriteProgress?.call() == false) return plan;
      final updatedPlan = await updateStudyPlanProgressFromData(
        plan,
        boards: boards,
        evaluations: evaluationData,
        completedSessions: completedSessions,
      );
      if (plan.planType == 'reading') {
        FirestoreService._studyPlanCompletedSessions[updatedPlan] =
            completedSessions;
      }
      return updatedPlan;
    } catch (e) {
      debugPrint('Error recalculating study plan progress: $e');
      return plan;
    }
  }
}
