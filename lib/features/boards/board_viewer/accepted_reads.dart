// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Counts an accepted page read and applies it to plans and competitions.
extension _AcceptedReads on _BoardViewerScreenState {
  _AcceptedReadSnapshot _captureAcceptedReadSnapshot() {
    final board = _activeBoard;
    final authUid = context.read<app_auth.AuthProvider>().user?.uid;
    final studentUid = widget.studentUid ?? authUid ?? '';
    final competitionProvider = context.read<CompetitionProvider>();
    List<Competition> memberships = const [];
    if (authUid != null && studentUid == authUid) {
      competitionProvider.init(authUid);
      if (competitionProvider.hasUserCompetitionsSnapshot) {
        memberships = List.unmodifiable(competitionProvider.userCompetitions);
      }
    }
    String? selectedCycleId;
    for (final competition in memberships) {
      if (competition.id == widget.competitionId) {
        selectedCycleId = competition.cycleId;
        break;
      }
    }
    return _AcceptedReadSnapshot(
      board: board,
      page: board.pageNumber ?? _currentPage,
      boardDocId: board.id ?? widget.board?.id ?? '',
      studentUid: studentUid,
      signedInUid: authUid,
      competitionId: widget.competitionId,
      competitionStudentId: widget.studentUid,
      competitionCycleId: selectedCycleId,
      mode: widget.mode,
      isTilaawahMode: _isTilaawahMode,
      acceptedAt: DateTime.now(),
      memberships: memberships,
    );
  }

  Future<void> _incrementRead({
    int? elapsedSeconds,
    String? selectedPace,
    int? minRequiredTime,
    bool isVocalRead = false,
    _AcceptedReadSnapshot? acceptedSwipe,
  }) async {
    if (widget.mode == AppMode.freeReading && widget.routineTitle == null)
      return;
    final swipe = acceptedSwipe ?? _captureAcceptedReadSnapshot();
    final boardId = swipe.boardDocId;
    final uid = swipe.studentUid;
    if (!mounted || boardId.isEmpty || uid.isEmpty) return;
    if (!widget.sessionMode &&
        (swipe.signedInUid == null ||
            context.read<app_auth.AuthProvider>().user?.uid !=
                swipe.signedInUid)) {
      return;
    }

    final delta = ReadingCountDelta.compute(
      isTilaawahMode: swipe.isTilaawahMode,
      isVocalRead: isVocalRead,
    );

    setState(() {
      if (!widget.sessionMode) {
        _readCount += delta.readCount;
        _vocalReadCount += delta.vocalReadCount;
        _silentReadCount += delta.silentReadCount;
        _tilaawahReadCount += delta.tilaawahReadCount;
        _tilaawahVoiceCount += delta.tilaawahVoiceCount;
      }
      _showReadFlash = true;
      _isVocalReadFlash = isVocalRead;
    });

    if (!widget.sessionMode) {
      final competitionProvider = context.read<CompetitionProvider>();
      final membershipsAtSwipe = swipe.memberships;

      final plan = _planForProgressBadge;
      final isReadingPlanPage =
          plan?.planType == 'reading' && _planContainsBoard(plan!, swipe.board);
      final isStillOnAcceptedBoard = _activeBoard.id == swipe.boardDocId;
      final mustReconcileReadPlan =
          isReadingPlanPage &&
          (!_activePageReadDataLoaded || !isStillOnAcceptedBoard);
      var refreshPlanOnSuccess = mustReconcileReadPlan;
      if (isReadingPlanPage &&
          !mustReconcileReadPlan &&
          isStillOnAcceptedBoard) {
        // The page has just been accepted. Update the visible count now; the
        // Firestore write below persists the evidence in the background.
        refreshPlanOnSuccess = _recordLocalReadingPlanCompletion();
      }
      final readCountWrite = context
          .read<EvaluationProvider>()
          .incrementReadCount(
            studentUid: uid,
            boardDocId: boardId,
            signedInUid: swipe.signedInUid,
            pageNumber: swipe.page,
            elapsedSeconds: elapsedSeconds,
            selectedPace: selectedPace,
            minRequiredTime: minRequiredTime,
            isVocalRead: isVocalRead,
            isTilaawahMode: swipe.isTilaawahMode,
          );
      if (isReadingPlanPage) {
        // Wait for durable acceptance before checking for queued swipes.
        final barrier = readCountWrite.then<void>(
          (_) {},
          onError: (Object _) {},
        );
        _pendingReadingPlanWrite = Future.wait<void>([
          _pendingReadingPlanWrite,
          barrier,
        ]).then((_) {});
      }
      unawaited(
        _persistAcceptedReadCount(
          readCountWrite,
          swipe: swipe,
          planId: isReadingPlanPage ? plan.id : null,
          refreshPlanOnSuccess: refreshPlanOnSuccess,
        ),
      );
      // Credit an accepted competition reading independently of the
      // evaluation-counter write. Keep the selected competition serialized
      // for refresh; other eligible competitions remain background work.
      _pendingCompetitionProgressWrite = _pendingCompetitionProgressWrite
          .then((_) async {
            await _applyAcceptedReadToCompetitions(
              provider: competitionProvider,
              membershipsAtSwipe: membershipsAtSwipe,
              studentUid: uid,
              signedInUid: swipe.signedInUid,
              page: swipe.page,
              acceptedAt: swipe.acceptedAt,
              isVocalRead: isVocalRead,
              competitionId: swipe.competitionId,
              competitionStudentId: swipe.competitionStudentId,
              competitionCycleId: swipe.competitionCycleId,
              mode: swipe.mode,
              voiceTimingAttempt: kDebugMode
                  ? _BoardViewerScreenState._voiceEndTimingAttempts[swipe]
                  : null,
              includeCurrentCompetition: true,
              includeOtherCompetitions: false,
            );
          })
          .catchError((Object error, StackTrace stackTrace) {
            debugPrint('Competition approval queue failed: $error');
          });
      unawaited(_pendingCompetitionProgressWrite);
      unawaited(
        _applyAcceptedReadToCompetitions(
          provider: competitionProvider,
          membershipsAtSwipe: membershipsAtSwipe,
          studentUid: uid,
          signedInUid: swipe.signedInUid,
          page: swipe.page,
          acceptedAt: swipe.acceptedAt,
          isVocalRead: isVocalRead,
          competitionId: swipe.competitionId,
          competitionStudentId: swipe.competitionStudentId,
          competitionCycleId: swipe.competitionCycleId,
          mode: swipe.mode,
          voiceTimingAttempt: kDebugMode
              ? _BoardViewerScreenState._voiceEndTimingAttempts[swipe]
              : null,
          includeCurrentCompetition: false,
          includeOtherCompetitions: true,
        ),
      );
    }

    _readFlashTimer?.cancel();
    _readFlashTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _showReadFlash = false);
    });
  }

  Future<void> _applyAcceptedReadToCompetitions({
    required CompetitionProvider provider,
    required List<Competition> membershipsAtSwipe,
    required String studentUid,
    required String? signedInUid,
    required int page,
    required DateTime acceptedAt,
    required bool isVocalRead,
    required String? competitionId,
    required String? competitionStudentId,
    required String? competitionCycleId,
    required AppMode? mode,
    bool includeCurrentCompetition = true,
    bool includeOtherCompetitions = true,
    int? voiceTimingAttempt,
  }) async {
    var reviewNoticeShown = false;
    void reportProgressReview(Object error) {
      if (reviewNoticeShown ||
          !mounted ||
          !isCompetitionProgressReviewRequired(error)) {
        return;
      }
      reviewNoticeShown = true;
      AppNotice.show(
        context,
        const SnackBar(
          content: Text('تعذر احتساب تقدم المنافسة حتى مراجعة سجل الدورة.'),
        ),
      );
    }

    if (includeCurrentCompetition &&
        competitionId != null &&
        competitionStudentId != null &&
        mode == AppMode.compReading) {
      try {
        final encouragementBootstrap = _competitionEncouragementBootstrap;
        if (encouragementBootstrap != null) await encouragementBootstrap;
        if (kDebugMode && voiceTimingAttempt != null) {
          _logVoiceEndTiming(voiceTimingAttempt, 'approval call start');
        }
        final result = await provider.updateSelfReadingProgress(
          competitionId: competitionId,
          studentId: competitionStudentId,
          page: page,
          isVocalRead: isVocalRead,
          acceptedAt: acceptedAt,
          expectedCycleId: competitionCycleId,
        );
        if (kDebugMode && voiceTimingAttempt != null) {
          _logVoiceEndTiming(voiceTimingAttempt, 'callable returned');
        }
        if (mounted) _setCompetitionProgressPercent(result.newPercent);
        final totalPages = _competitionEncouragementTotalPages;
        if (mounted && totalPages != null && result.newPercent > 0) {
          final completedPages = (result.newPercent * totalPages / 100).round();
          final encouragement = _takeCompetitionEncouragementEvent(
            completedPages,
          );
          if (encouragement != null) {
            _showCompetitionEncouragement(encouragement);
          }
        }
        if (result.didBecomeComplete &&
            !_hasShownCompletionCelebration &&
            mounted) {
          _uncoverCelebration();
          _clearCompetitionEncouragement();
          _isDismissingCompletionCelebration = false;
          _stopCompetitionProgressTicker();
          _completionConfettiController.play();
          setState(() {
            _showCompletionCelebration = true;
            _hasShownCompletionCelebration = true;
            _isHifzCelebration = false;
          });
          if (kDebugMode && voiceTimingAttempt != null) {
            _logVoiceEndTiming(voiceTimingAttempt, 'celebration shown');
          }
        }
      } catch (error) {
        reportProgressReview(error);
        debugPrint('Could not credit accepted swipe to $competitionId: $error');
      }
    }

    if (kDebugMode) {
      debugPrint(
        'COMP_CREDIT start uid=$studentUid signedIn=$signedInUid page=$page memberships=${membershipsAtSwipe.length} competitionId=$competitionId',
      );
      for (final c in membershipsAtSwipe) {
        debugPrint(
          'COMP_CREDIT candidate ${c.id} type=${c.type} status=${c.status} renewing=${c.isRenewing} '
          'inWindow=${!acceptedAt.isBefore(c.startDate) && !acceptedAt.isAfter(c.endDate)} '
          'member=${c.participants.contains(studentUid)} range=${c.startPage}-${c.endPage} '
          'eligible=${c.acceptsRecitationSwipe(studentUid: studentUid, page: page, at: acceptedAt)}',
        );
      }
    }
    if (!includeOtherCompetitions) return;
    if (studentUid.isEmpty || studentUid != signedInUid) return;
    final eligible = membershipsAtSwipe
        .where(
          (competition) =>
              competition.id != competitionId &&
              competition.acceptsRecitationSwipe(
                studentUid: studentUid,
                page: page,
                at: acceptedAt,
              ),
        )
        .toList(growable: false);

    // Keep writes sequential. Each eligible competition causes one progress
    // read and one bounded self-progress update; we never scan other users
    // or participant rosters here.
    for (final competition in eligible) {
      try {
        if (kDebugMode && voiceTimingAttempt != null) {
          _logVoiceEndTiming(voiceTimingAttempt, 'approval call start');
        }
        final diagResult = await provider.updateSelfReadingProgress(
          competitionId: competition.id,
          studentId: studentUid,
          page: page,
          isVocalRead: isVocalRead,
          acceptedAt: acceptedAt,
          expectedCycleId: competition.cycleId,
        );
        if (kDebugMode) {
          debugPrint(
            'COMP_CREDIT credited ${competition.id} result=$diagResult',
          );
        }
        if (kDebugMode && voiceTimingAttempt != null) {
          _logVoiceEndTiming(voiceTimingAttempt, 'callable returned');
        }
      } catch (error) {
        // A single stale/ended competition must not prevent credit in the
        // remaining active competitions or interrupt the reading flow.
        reportProgressReview(error);
        debugPrint(
          'Could not credit accepted swipe to ${competition.id}: $error',
        );
      }
    }
  }

  Future<void> _persistAcceptedReadCount(
    Future<SwipeWriteResult> write, {
    required _AcceptedReadSnapshot swipe,
    required String? planId,
    required bool refreshPlanOnSuccess,
  }) async {
    final evaluations = context.read<EvaluationProvider>();
    bool samePlan() =>
        mounted &&
        planId != null &&
        _planForProgressBadge?.id == planId &&
        context.read<app_auth.AuthProvider>().user?.uid == swipe.signedInUid &&
        (widget.studentUid ?? swipe.signedInUid) == swipe.studentUid;

    final SwipeWriteResult result;
    try {
      result = await write;
    } catch (error) {
      debugPrint('BoardViewerScreen: failed to save accepted read: $error');
      if (samePlan()) {
        _localReadPlanProgressDelta = 0;
        if (_activeBoard.id == swipe.boardDocId) {
          _activePageLastReadAt = null;
          _activePageHasReadEvidence = false;
          _activePageReadWasAcceptedLocally = false;
        }
        await _refreshPlanProgressFromStore();
      }
      return;
    }
    if (!refreshPlanOnSuccess || !samePlan()) return;
    _cancelPlanSwipeListener?.call();
    if (result == SwipeWriteResult.committed &&
        !evaluations.hasPendingSwipesFor(swipe.studentUid)) {
      await _refreshPlanProgressFromStore(expectedPlanId: planId);
      return;
    }

    // Keep the local badge (including the last overdue page) until all
    // swipes for this student have left the queue, even across retries.
    setState(_initializePlanProgressBadge);
    void reconcile() {
      if (samePlan() && evaluations.hasPendingSwipesFor(swipe.studentUid)) {
        return;
      }
      _cancelPlanSwipeListener?.call();
      if (samePlan()) {
        unawaited(_refreshPlanProgressFromStore(expectedPlanId: planId));
      }
    }

    evaluations.addListener(reconcile);
    _cancelPlanSwipeListener = () {
      evaluations.removeListener(reconcile);
      _cancelPlanSwipeListener = null;
    };
    reconcile();
  }
}
