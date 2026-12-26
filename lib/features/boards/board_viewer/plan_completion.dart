part of '../board_viewer_screen.dart';

/// Moves the study plan forward after a completed session.
extension _PlanCompletion on _BoardViewerScreenState {
  Future<List<ExtraAchievementRecord>> _recordVerifiedExtraAchievements({
    required String studentUid,
    required Session session,
    required List<String> completedBoardDocIds,
    required bool isRushed,
    required bool sessionWasPerfect,
  }) async {
    final planId = session.planId;
    final planSelectionMode = session.planSelectionMode;
    if (!widget.isAssistantMode ||
        isRushed ||
        !sessionWasPerfect ||
        planId == null ||
        (planSelectionMode != 'mixed' && planSelectionMode != 'extra_only') ||
        session.startedAt == null) {
      return const <ExtraAchievementRecord>[];
    }

    final extraKindByKey = <String, String>{};
    for (final segment in session.segments) {
      for (final boardId in segment.extraNewBoardIds) {
        extraKindByKey['${segment.partId}:$boardId'] = 'new';
      }
      for (final boardId in segment.extraReviewBoardIds) {
        extraKindByKey['${segment.partId}:$boardId'] = 'review';
      }
    }
    if (extraKindByKey.isEmpty) return const <ExtraAchievementRecord>[];

    final completed = completedBoardDocIds.toSet();
    final boardByDocId = <String, Board>{
      for (final board in widget.requiredBoards ?? _allBoards)
        if (board.id != null) board.id!: board,
    };
    final evaluations = await _fetchEvaluationsByIds(studentUid, completed);
    final records = <ExtraAchievementRecord>[];

    DateTime? parseTimestamp(dynamic value) {
      if (value is Timestamp) return value.toDate();
      if (value is DateTime) return value;
      return null;
    }

    for (final board in boardByDocId.values) {
      final docId = board.id;
      if (docId == null) continue;
      final kind = extraKindByKey['${board.partId}:${board.boardId}'];
      final hasRecitationEvidence =
          completed.contains(docId) &&
          _visitedSessionBoardDocIds.contains(docId);
      if (kind == null || !hasRecitationEvidence) {
        continue;
      }

      final data = evaluations[docId];
      if (data == null) continue;
      final lastSessionAt = parseTimestamp(data['lastSessionAt']);
      final totalMistakes = (data['totalMistakes'] as num?)?.toInt() ?? 0;
      final recitationCount = (data['recitationCount'] as num?)?.toInt() ?? 0;
      final sessionCount = (data['sessionCount'] as num?)?.toInt() ?? 0;
      final hasSuccessfulEvaluation =
          sessionWasPerfect &&
          data['status'] == 'perfect' &&
          totalMistakes == 0 &&
          (recitationCount > 0 || sessionCount > 0) &&
          lastSessionAt != null &&
          !lastSessionAt.isBefore(session.startedAt!);

      final eligible = ExtraAchievementPolicy.isEligible(
        isExtraAssignment: true,
        hasRecitationEvidence: hasRecitationEvidence,
        hasSuccessfulEvaluation: hasSuccessfulEvaluation,
        assistantApproved: widget.isAssistantMode,
        isRushed: isRushed,
      );
      if (!eligible) continue;

      records.add(
        ExtraAchievementRecord(
          sessionId: session.id,
          planId: planId,
          boardDocId: docId,
          partId: board.partId,
          boardId: board.boardId,
          kind: kind,
          assistantUid: session.assistantUid,
        ),
      );
    }

    if (records.isEmpty) return const <ExtraAchievementRecord>[];
    return FirestoreService().recordVerifiedExtraAchievements(
      studentUid: studentUid,
      sessionId: session.id,
      planId: planId,
      assistantUid: session.assistantUid,
      records: records,
    );
  }

  Future<void> _advancePendingPlanAssignments({
    required List<String> completedBoardDocIds,
    required Session session,
  }) async {
    final studentUid = widget.studentUid ?? '';
    if (studentUid.isEmpty) return;

    try {
      final firestoreService = FirestoreService();
      final reading = session.planType == 'reading';
      if (!reading && completedBoardDocIds.isEmpty) return;
      final type = reading ? 'reading' : 'memorization';
      final plan = widget.isAssistantMode
          ? await firestoreService.getSessionStudyPlan(
              studentUid,
              planType: type,
            )
          : await firestoreService.getStudyPlan(studentUid, planType: type);
      if (plan == null) return;
      if (reading) {
        _applyRefreshedPlanProgress(plan);
        return;
      }
      if (plan.positions.isEmpty) return;

      final completed = completedBoardDocIds.toSet();
      final boardByDocId = <String, Board>{
        for (final board in widget.requiredBoards ?? _allBoards)
          if (board.id != null) board.id!: board,
      };
      final scheduledBoardKeys = <String>{};
      final extraBoardKeys = <String>{};
      final extraNewBoardKeys = <String>{};
      void addBoardKeys(
        Set<String> target,
        int partId,
        Iterable<int> boardIds,
      ) {
        for (final boardId in boardIds) {
          target.add('$partId:$boardId');
        }
      }

      for (final segment in session.segments) {
        addBoardKeys(scheduledBoardKeys, segment.partId, segment.boardIds);
        addBoardKeys(
          scheduledBoardKeys,
          segment.partId,
          segment.reviewBoardIds,
        );
        addBoardKeys(
          scheduledBoardKeys,
          segment.partId,
          segment.nearReviewBoardIds,
        );
        addBoardKeys(
          scheduledBoardKeys,
          segment.partId,
          segment.reinforcementBoardIds,
        );
        addBoardKeys(extraBoardKeys, segment.partId, segment.extraNewBoardIds);
        addBoardKeys(
          extraNewBoardKeys,
          segment.partId,
          segment.extraNewBoardIds,
        );
        addBoardKeys(
          extraBoardKeys,
          segment.partId,
          segment.extraReviewBoardIds,
        );
        addBoardKeys(
          extraBoardKeys,
          segment.partId,
          segment.extraReadingBoardIds,
        );
      }
      final evaluations = await _fetchEvaluationsByIds(studentUid, completed);
      final perfectDocIds = evaluations.entries
          .where((entry) => entry.value['status'] == 'perfect')
          .map((entry) => entry.key)
          .toSet();
      final completedBoardIdsByPart = <int, Set<int>>{};
      final perfectBoardIdsByPart = <int, Set<int>>{};
      for (final docId in completed) {
        final board = boardByDocId[docId];
        if (board == null) continue;
        final key = '${board.partId}:${board.boardId}';
        final isExtraOnly = !ExtraAchievementPolicy.countsTowardPlanProgress(
          isExtraAssignment: extraBoardKeys.contains(key),
          isAlsoOfficialAssignment: scheduledBoardKeys.contains(key),
          isExtraNewAssignment: extraNewBoardKeys.contains(key),
        );
        if (isExtraOnly) continue;
        completedBoardIdsByPart
            .putIfAbsent(board.partId, () => <int>{})
            .add(board.boardId);
        if (perfectDocIds.contains(docId)) {
          perfectBoardIdsByPart
              .putIfAbsent(board.partId, () => <int>{})
              .add(board.boardId);
        }
      }
      await firestoreService.advancePendingStudyPlanAssignments(
        planId: plan.id,
        completedBoardIdsByPart: completedBoardIdsByPart,
        perfectBoardIdsByPart: perfectBoardIdsByPart,
      );
      await _refreshPlanProgressFromStore(expectedPlanId: plan.id);
    } catch (e) {
      debugPrint('Error advancing pending study-plan assignments: $e');
    }
  }

  Future<void> _updateStudentStudyPlanProgress(
    Session session, {
    List<String>? completedBoardDocIds,
  }) async {
    final studentUid = widget.studentUid ?? '';
    if (studentUid.isEmpty || widget.partId == null) return;

    if (session.planType == 'reading') {
      final readingPlan = await FirestoreService().getStudyPlan(
        studentUid,
        planType: 'reading',
      );
      if (readingPlan != null) _applyRefreshedPlanProgress(readingPlan);
      return;
    }

    try {
      debugPrint(
        'STUDY_PLAN_DEBUG: studentUid=$studentUid, partId=${widget.partId}',
      );
      final firestoreService = FirestoreService();
      final studentPlan = await firestoreService.getStudyPlan(studentUid);
      debugPrint(
        'STUDY_PLAN_DEBUG: studentPlan found=${studentPlan != null}, positions=${studentPlan?.positions.length}',
      );

      if (studentPlan != null && studentPlan.positions.isNotEmpty) {
        // A route position can own several selected parts.
        final position = studentPlan.positionForPart(widget.partId!);
        final hasPosition = position != null;
        debugPrint(
          'STUDY_PLAN_DEBUG: hasPosition=$hasPosition for partId=${widget.partId}',
        );
        debugPrint(
          'STUDY_PLAN_DEBUG: plan positions: ${studentPlan.positions.map((p) => 'partId=${p.partId}').join(', ')}',
        );
        if (position != null) {
          // Query boards from Firestore directly (don't rely on widget.allBoards)
          final boardsSnapshot = await FirebaseFirestore.instance
              .collection('boards')
              .where('partId', isEqualTo: widget.partId)
              .get();

          final boardIdByDocId = <String, int>{};
          for (final doc in boardsSnapshot.docs) {
            final boardData = doc.data();
            final boardId = boardData['boardId'] as int? ?? 0;
            boardIdByDocId[doc.id] = boardId;
          }
          debugPrint(
            'STUDY_PLAN_DEBUG: Found ${boardIdByDocId.length} boards in Firestore for partId=${widget.partId}',
          );

          // Fetch all evaluations for this student
          final evalsSnapshot = await FirebaseFirestore.instance
              .collection('students')
              .doc(studentUid)
              .collection('evaluations')
              .get();
          debugPrint(
            'STUDY_PLAN_DEBUG: Found ${evalsSnapshot.docs.length} evaluation docs',
          );

          // Fetch all completed sessions for this student to find recited boards
          final sessionsSnapshot = await FirebaseFirestore.instance
              .collection('sessions')
              .where('studentUid', isEqualTo: studentUid)
              .where('status', isEqualTo: 'completed')
              .get();

          final recitedBoardDocIds = <String>{};
          final recitedBoardIds = <int>{};
          final officialBoardKeys = <String>{};
          final extraNewBoardKeys = <String>{};
          final extraReviewBoardKeys = <String>{};
          for (final doc in sessionsSnapshot.docs) {
            final data = doc.data();
            final singleBoardDocId = data['boardDocId']?.toString();
            if (singleBoardDocId != null) {
              recitedBoardDocIds.add(singleBoardDocId);
              final bidVal = int.tryParse(singleBoardDocId);
              if (bidVal != null) {
                recitedBoardIds.add(bidVal);
              }
            }
            final segmentsList = data['segments'] as List?;
            if (segmentsList != null) {
              for (final segVal in segmentsList) {
                if (segVal is Map) {
                  final partId = (segVal['partId'] as num?)?.toInt();
                  if (partId == null) continue;

                  void addBoardIdsTo(dynamic rawIds, Set<String> target) {
                    if (rawIds is! List) return;
                    for (final bid in rawIds) {
                      final bidVal =
                          int.tryParse(bid.toString()) ??
                          (bid is num ? bid.toInt() : null);
                      if (bidVal == null) continue;
                      target.add('$partId:$bidVal');
                      if (partId == widget.partId) {
                        recitedBoardIds.add(bidVal);
                      }
                    }
                  }

                  addBoardIdsTo(segVal['boardIds'], officialBoardKeys);
                  addBoardIdsTo(segVal['reviewBoardIds'], officialBoardKeys);
                  addBoardIdsTo(
                    segVal['nearReviewBoardIds'],
                    officialBoardKeys,
                  );
                  addBoardIdsTo(
                    segVal['reinforcementBoardIds'],
                    officialBoardKeys,
                  );
                  addBoardIdsTo(segVal['extraNewBoardIds'], extraNewBoardKeys);
                  addBoardIdsTo(
                    segVal['extraReviewBoardIds'],
                    extraReviewBoardKeys,
                  );
                }
              }
            }
          }
          final extraReviewOnlyBoardKeys = extraReviewBoardKeys.difference(
            officialBoardKeys,
          );

          // Count all boards in this part with 'perfect' status
          final perfectBoardIds = <int>{};
          for (final doc in evalsSnapshot.docs) {
            final evalData = doc.data();
            final status = evalData['status'] as String?;
            final totalMistakes =
                (evalData['totalMistakes'] as num?)?.toInt() ?? 0;
            final sessionCount =
                (evalData['sessionCount'] as num?)?.toInt() ?? 0;
            final lastSessionAt = evalData['lastSessionAt'];
            final boardId = boardIdByDocId[doc.id];
            final boardKey = boardId == null
                ? null
                : '${widget.partId}:$boardId';
            final isInPart = boardId != null;
            final isExtraReviewOnly =
                boardKey != null &&
                extraReviewOnlyBoardKeys.contains(boardKey) &&
                !extraNewBoardKeys.contains(boardKey);
            if (isExtraReviewOnly) {
              continue;
            }

            bool wasRecited =
                sessionCount > 0 ||
                lastSessionAt != null ||
                evalData['lastReadAt'] != null ||
                (status != null && status != 'unread') ||
                totalMistakes > 0 ||
                recitedBoardDocIds.contains(doc.id) ||
                (boardId != null && recitedBoardIds.contains(boardId));

            bool isPerfect = false;
            if (wasRecited) {
              if (status != null) {
                isPerfect = status == 'perfect';
              } else {
                isPerfect = totalMistakes == 0;
              }
            }

            debugPrint(
              'STUDY_PLAN_DEBUG: eval doc.id=${doc.id}, status=$status, isPerfect=$isPerfect, isInPart=$isInPart',
            );
            if (isPerfect && isInPart) {
              perfectBoardIds.add(boardIdByDocId[doc.id]!);
            }
          }

          final allPerfectCount = perfectBoardIds.length;
          debugPrint(
            'STUDY_PLAN_DEBUG: perfectBoardIds=$perfectBoardIds, count=$allPerfectCount, current perfectBoardsCount=${position.perfectBoardsCount}',
          );

          final storedRotationParts =
              position.lastRotatedBoardKey?.split(':') ?? const <String>[];
          int? currentPartLastRotatedBoardId =
              storedRotationParts.length == 2 &&
                  int.tryParse(storedRotationParts[0]) == widget.partId
              ? int.tryParse(storedRotationParts[1])
              : (position.partId == widget.partId
                    ? position.lastRotatedBoardId
                    : null);
          int? newLastRotatedBoardId = currentPartLastRotatedBoardId;

          final sessionReviewBoardIds = session.segments
              .where((s) => s.partId == widget.partId)
              .expand((s) => s.reviewBoardIds)
              .toList();

          final effectiveReviewBoardIds = sessionReviewBoardIds.isNotEmpty
              ? sessionReviewBoardIds
              : (widget.reviewBoardIds ?? []);

          if (effectiveReviewBoardIds.isNotEmpty) {
            final reviewIdsInPart = effectiveReviewBoardIds
                .where((id) => boardIdByDocId.containsValue(id))
                .toList();
            if (reviewIdsInPart.isNotEmpty) {
              final allBoardIdsList = _allBoards.map((b) => b.boardId).toList()
                ..sort();
              final memorizedIds = allBoardIdsList
                  .where((id) => recitedBoardIds.contains(id))
                  .toList();

              if (memorizedIds.isNotEmpty) {
                int startIdx = 0;
                if (currentPartLastRotatedBoardId != null) {
                  final lastIdx = memorizedIds.indexOf(
                    currentPartLastRotatedBoardId,
                  );
                  if (lastIdx >= 0) {
                    startIdx = (lastIdx + 1) % memorizedIds.length;
                  }
                }

                int? trackedRotatedId;
                for (int i = 0; i < memorizedIds.length; i++) {
                  final nextIdInRotation =
                      memorizedIds[(startIdx + i) % memorizedIds.length];
                  if (reviewIdsInPart.contains(nextIdInRotation)) {
                    trackedRotatedId = nextIdInRotation;
                  } else {
                    break; // Stop advancing if there is a gap (e.g., colored board or skipped board)
                  }
                }

                if (trackedRotatedId != null) {
                  newLastRotatedBoardId = trackedRotatedId;
                }
              } else {
                // Fallback
                reviewIdsInPart.sort();
                newLastRotatedBoardId = reviewIdsInPart.last;
              }
            }
          }

          final newLastRotatedBoardKey = newLastRotatedBoardId == null
              ? null
              : '${widget.partId}:$newLastRotatedBoardId';
          if (newLastRotatedBoardKey != null &&
              newLastRotatedBoardKey != position.lastRotatedBoardKey) {
            final updatedPositions = studentPlan.positions.map((p) {
              if (p.id == position.id) {
                return p.copyWith(
                  lastRotatedBoardId: p.partId == widget.partId
                      ? newLastRotatedBoardId
                      : null,
                  lastRotatedBoardKey: newLastRotatedBoardKey,
                );
              }
              return p;
            }).toList();

            await firestoreService.updateStudyPlan(
              planId: studentPlan.id,
              positions: updatedPositions,
            );
            debugPrint(
              'STUDY_PLAN_DEBUG: Updated study plan review cursor=$newLastRotatedBoardKey',
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Error updating student study plan progress: $e');
    }
    await _refreshPlanProgressFromStore();
  }
}
