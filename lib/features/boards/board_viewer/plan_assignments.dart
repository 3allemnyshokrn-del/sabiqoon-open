// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Which plan pages are assigned today, and which one comes next.
extension _PlanAssignments on _BoardViewerScreenState {
  StudyPlan? get _basePlanForProgressBadge =>
      widget.activePlan ?? widget.readingPlan ?? _assistantPlan;

  StudyPlan? get _planForProgressBadge {
    final basePlan = _basePlanForProgressBadge;
    final snapshot = _planProgressSnapshot;
    return snapshot != null && snapshot.id == basePlan?.id
        ? snapshot
        : basePlan;
  }

  String? _calendarTimeZoneIdForSession(Session? session) {
    final isPlanMemorizationMode = widget.mode == AppMode.planMemorization;
    if (!isPlanMemorizationMode &&
        (session == null || session.planType != 'memorization')) {
      return null;
    }

    final plans = <StudyPlan?>[
      widget.activePlan,
      _assistantPlan,
      context.read<StudyPlanProvider>().currentPlan,
    ];
    final sessionPlanId = session?.planId;
    if (sessionPlanId != null) {
      for (final plan in plans) {
        if (plan?.id == sessionPlanId) return plan!.calendarTimeZoneId;
      }
      return null;
    }

    if (isPlanMemorizationMode) return widget.activePlan?.calendarTimeZoneId;
    return _assistantPlan?.calendarTimeZoneId;
  }

  DateTime _planProgressDateOnly(DateTime value) =>
      PlanCalendar.dateOnly(value);

  bool _hasCurrentReadingPlanAssignmentSnapshot(
    StudyPlan plan,
    DateTime today,
  ) {
    return _readingPlanAssignmentSnapshotLoaded &&
        _readingPlanAssignmentSnapshotId == plan.id &&
        _readingPlanAssignmentSnapshotDate == today;
  }

  bool _hasCurrentMemorizationPlanAssignmentSnapshot(
    StudyPlan plan,
    DateTime today,
  ) {
    return _memorizationPlanAssignmentSnapshotLoaded &&
        _memorizationPlanAssignmentSnapshotId == plan.id &&
        _memorizationPlanAssignmentSnapshotDate == today;
  }

  Set<String> _contextualPlanExtraKeys(Iterable<Board> boards) => {
    for (final board in boards) boardCompositeKey(board.partId, board.boardId),
  };

  void _syncContextualPlanExtraBoards() {
    final plan = _planForProgressBadge;
    if (plan == null) {
      _contextualPlanExtraBoardsByKey.clear();
      _lastContextualPlanExtraWidgetKeys = {};
      _contextualPlanExtraPlanId = null;
      _contextualPlanExtraDate = null;
      return;
    }

    final today = PlanCalendar.today(plan.calendarTimeZoneId);
    final planChanged = _contextualPlanExtraPlanId != plan.id;
    final dateChanged = _contextualPlanExtraDate != today;
    if (planChanged || dateChanged) {
      _contextualPlanExtraBoardsByKey.clear();
      _contextualPlanExtraPlanId = plan.id;
      _contextualPlanExtraDate = today;
    }

    final currentWidgetKeys = _contextualPlanExtraKeys(
      widget.contextualPlanExtraBoards,
    );
    for (final board in widget.contextualPlanExtraBoards) {
      final key = boardCompositeKey(board.partId, board.boardId);
      // When the date changes, don't carry yesterday's still-mounted widget
      // selection into today's badge.
      if (dateChanged && _lastContextualPlanExtraWidgetKeys.contains(key)) {
        continue;
      }
      _contextualPlanExtraBoardsByKey[key] = board;
    }
    _lastContextualPlanExtraWidgetKeys = currentWidgetKeys;
  }

  int _pendingContextualPlanExtraCount(StudyPlan plan, DateTime today) {
    final officialKeys = plan.planType == 'reading'
        ? <String>{
            ..._readingPlanTodayAssignmentBoardKeys,
            ..._readingPlanOverdueAssignmentBoardKeys,
          }
        : _memorizationPlanScheduledBoardKeys;
    final completedExtraKeys = plan.planType == 'reading'
        ? _readingPlanExtraBoardKeys
        : (_verifiedExtraAchievementPlanId == plan.id &&
                  _verifiedExtraAchievementDate == today
              ? _verifiedExtraAchievementBoardKeysToday
              : const <String>{});

    return _contextualPlanExtraBoardsByKey.keys
        .where(
          (key) =>
              !officialKeys.contains(key) && !completedExtraKeys.contains(key),
        )
        .length;
  }

  bool _hasContextualPlanExtraAssignment(StudyPlan plan, DateTime today) {
    return _contextualPlanExtraPlanId == plan.id &&
        _contextualPlanExtraDate == today &&
        _contextualPlanExtraBoardsByKey.isNotEmpty;
  }

  String _readingPlanExtraStorageKeyFor(
    String studentUid,
    String planId,
    DateTime today,
  ) {
    final month = today.month.toString().padLeft(2, '0');
    final day = today.day.toString().padLeft(2, '0');
    return 'reading_plan_extra_${studentUid}_${planId}_'
        '${today.year}$month$day';
  }

  String _readingPlanExtraDateKeyFor(DateTime today) {
    final month = today.month.toString().padLeft(2, '0');
    final day = today.day.toString().padLeft(2, '0');
    return '${today.year}-$month-$day';
  }

  void _persistReadingPlanExtraBoardKeys() {
    final storageKey = _readingPlanExtraStorageKey;
    if (storageKey == null) return;
    final studentUid = _readingPlanExtraStudentUid;
    final planId = _readingPlanExtraPlanId;
    final dateKey = _readingPlanExtraDateKey;
    final keys = _readingPlanExtraBoardKeys.toList()..sort();
    _readingPlanExtraPersistenceTail = _readingPlanExtraPersistenceTail.then((
      _,
    ) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(storageKey, keys);
      } catch (error) {
        debugPrint(
          'BoardViewerScreen: failed to save extra reading progress: $error',
        );
      }
      if (studentUid == null || planId == null || dateKey == null) return;
      try {
        await FirestoreService().mergeReadingPlanExtraBoardKeys(
          studentUid: studentUid,
          planId: planId,
          dateKey: dateKey,
          boardKeys: keys,
        );
      } catch (error) {
        debugPrint(
          'BoardViewerScreen: failed to sync extra reading progress: $error',
        );
      }
    });
  }

  Future<void> _loadReadingPlanAssignmentProgress({
    StudyPlan? planOverride,
    bool force = false,
  }) async {
    final plan = planOverride ?? _planForProgressBadge;
    final isAssistantPlanSession =
        widget.sessionMode &&
        widget.isAssistantMode &&
        widget.competitionId == null;
    if (plan == null ||
        plan.planType != 'reading' ||
        (widget.mode?.isPlan != true && !isAssistantPlanSession)) {
      return;
    }

    final studentUid =
        widget.studentUid ?? context.read<app_auth.AuthProvider>().user?.uid;
    if (studentUid == null || studentUid.isEmpty) return;

    final now = DateTime.now();
    final today = PlanCalendar.today(plan.calendarTimeZoneId, instant: now);
    if (!force && _hasCurrentReadingPlanAssignmentSnapshot(plan, today)) {
      return;
    }
    if (_readingPlanAssignmentLoading &&
        _readingPlanAssignmentLoadingId == plan.id &&
        _readingPlanAssignmentLoadingDate == today) {
      return;
    }

    final generation = ++_readingPlanAssignmentLoadGeneration;
    _readingPlanAssignmentLoading = true;
    _readingPlanAssignmentLoadingId = plan.id;
    _readingPlanAssignmentLoadingDate = today;
    final provider = context.read<StudyPlanProvider>();
    try {
      final scheduled = await provider.getTodayScheduledBoards(
        studentUid: studentUid,
        plan: plan,
        referenceDate: now,
      );
      if (!mounted ||
          generation != _readingPlanAssignmentLoadGeneration ||
          _planForProgressBadge?.id != plan.id) {
        return;
      }
      if (PlanCalendar.today(plan.calendarTimeZoneId) != today) {
        unawaited(
          _loadReadingPlanAssignmentProgress(planOverride: plan, force: true),
        );
        return;
      }

      final assignmentPlan = provider.readingPlan?.id == plan.id
          ? provider.readingPlan!
          : (_planProgressSnapshot?.id == plan.id
                ? _planProgressSnapshot!
                : plan);
      final effectiveScheduleDate =
          PlanBoardSuggestionService.effectivePlanScheduleDate(
            assignmentPlan,
            referenceDate: now,
          ) ??
          today;
      final remainingKeys = <String>{};
      final overdueKeys = <String>{};
      final todayKeys = <String>{};

      for (final board in scheduled.newBoards) {
        final position = assignmentPlan.positionForPart(board.partId);
        final assignmentDate =
            position?.nextNewScheduleDate ?? effectiveScheduleDate;
        final normalizedAssignmentDate = _planProgressDateOnly(assignmentDate);
        if (normalizedAssignmentDate.isAfter(today)) continue;

        final key = boardCompositeKey(board.partId, board.boardId);
        if (normalizedAssignmentDate.isBefore(today)) {
          overdueKeys.add(key);
        } else {
          todayKeys.add(key);
        }

        final wasCompleted =
            scheduled.completedReadingBoardIdsByPart[board.partId]?.contains(
              board.boardId,
            ) ??
            false;
        if (!wasCompleted &&
            !_readingPlanLocallyCompletedBoardKeys.contains(key)) {
          remainingKeys.add(key);
        }
      }

      final extraStorageKey = _readingPlanExtraStorageKeyFor(
        studentUid,
        plan.id,
        today,
      );
      final extraKeys = <String>{};
      try {
        final prefs = await SharedPreferences.getInstance();
        extraKeys.addAll(prefs.getStringList(extraStorageKey) ?? const []);
      } catch (error) {
        debugPrint(
          'BoardViewerScreen: failed to load extra reading progress: $error',
        );
      }
      final extraDateKey = _readingPlanExtraDateKeyFor(today);
      try {
        extraKeys.addAll(
          await FirestoreService().getReadingPlanExtraBoardKeys(
            studentUid: studentUid,
            planId: plan.id,
            dateKey: extraDateKey,
          ),
        );
      } catch (error) {
        debugPrint(
          'BoardViewerScreen: failed to sync extra reading progress: $error',
        );
      }
      if (!mounted ||
          generation != _readingPlanAssignmentLoadGeneration ||
          _planForProgressBadge?.id != plan.id) {
        return;
      }
      if (PlanCalendar.today(plan.calendarTimeZoneId) != today) {
        unawaited(
          _loadReadingPlanAssignmentProgress(planOverride: plan, force: true),
        );
        return;
      }
      if (_readingPlanLocalCompletionDate == today) {
        for (final key in _readingPlanLocallyNewCompletionBoardKeys) {
          if (!todayKeys.contains(key) && !overdueKeys.contains(key)) {
            extraKeys.add(key);
          }
        }
      }
      extraKeys.removeAll(todayKeys);
      extraKeys.removeAll(overdueKeys);

      setState(() {
        _readingPlanAssignmentSnapshotId = plan.id;
        _readingPlanAssignmentSnapshotDate = today;
        _cacheReadingPlanNavigationData(plan, scheduled);
        _readingPlanRemainingAssignmentBoardKeys
          ..clear()
          ..addAll(remainingKeys);
        _readingPlanOverdueAssignmentBoardKeys
          ..clear()
          ..addAll(overdueKeys);
        _readingPlanTodayAssignmentBoardKeys
          ..clear()
          ..addAll(todayKeys);
        _readingPlanExtraStorageKey = extraStorageKey;
        _readingPlanExtraStudentUid = studentUid;
        _readingPlanExtraPlanId = plan.id;
        _readingPlanExtraDateKey = extraDateKey;
        _readingPlanExtraBoardKeys
          ..clear()
          ..addAll(extraKeys);
        _readingPlanAssignmentSnapshotLoaded = true;
        _initializePlanProgressBadge();
      });
      if (extraKeys.isNotEmpty) _persistReadingPlanExtraBoardKeys();
    } catch (error) {
      debugPrint(
        'BoardViewerScreen: reading assignment progress refresh failed: $error',
      );
      if (mounted &&
          generation == _readingPlanAssignmentLoadGeneration &&
          _planForProgressBadge?.id == plan.id &&
          PlanCalendar.today(plan.calendarTimeZoneId) == today) {
        setState(() {
          _planProgressBadge = const _PlanProgressBadgeData(
            label: 'تعذر تحديث التقدم',
            remainingCount: null,
            textColor: Color(0xFF1565C0),
            backgroundColor: Color(0xFFE3F2FD),
            borderColor: Color(0xFF64B5F6),
          );
        });
      }
    } finally {
      if (generation == _readingPlanAssignmentLoadGeneration) {
        _readingPlanAssignmentLoading = false;
        _readingPlanAssignmentLoadingId = null;
        _readingPlanAssignmentLoadingDate = null;
      }
    }
  }

  Future<void> _loadMemorizationPlanAssignmentProgress({
    StudyPlan? planOverride,
    bool force = false,
  }) async {
    final plan = planOverride ?? _planForProgressBadge;
    final isAssistantPlanSession =
        widget.sessionMode &&
        widget.isAssistantMode &&
        widget.competitionId == null;
    if (plan == null ||
        plan.planType != 'memorization' ||
        (widget.mode?.isPlan != true && !isAssistantPlanSession)) {
      return;
    }

    final studentUid =
        widget.studentUid ?? context.read<app_auth.AuthProvider>().user?.uid;
    if (studentUid == null || studentUid.isEmpty) return;

    final now = DateTime.now();
    final today = PlanCalendar.today(plan.calendarTimeZoneId, instant: now);
    final planStart = plan.startDate == null
        ? PlanCalendar.dayForInstant(plan.createdAt, plan.calendarTimeZoneId)
        : PlanCalendar.dateOnly(plan.startDate!);
    if (today.isBefore(planStart)) return;
    if (!force && _hasCurrentMemorizationPlanAssignmentSnapshot(plan, today)) {
      return;
    }
    if (_memorizationPlanAssignmentLoading &&
        _memorizationPlanAssignmentLoadingId == plan.id &&
        _memorizationPlanAssignmentLoadingDate == today) {
      return;
    }

    final generation = ++_memorizationPlanAssignmentLoadGeneration;
    _memorizationPlanAssignmentLoading = true;
    _memorizationPlanAssignmentLoadingId = plan.id;
    _memorizationPlanAssignmentLoadingDate = today;
    try {
      final scheduled = await context
          .read<StudyPlanProvider>()
          .getTodayScheduledBoards(
            studentUid: studentUid,
            plan: plan,
            referenceDate: now,
          );
      if (!mounted ||
          generation != _memorizationPlanAssignmentLoadGeneration ||
          _planForProgressBadge?.id != plan.id) {
        return;
      }
      if (PlanCalendar.today(plan.calendarTimeZoneId) != today) {
        unawaited(
          _loadMemorizationPlanAssignmentProgress(
            planOverride: plan,
            force: true,
          ),
        );
        return;
      }

      setState(() {
        _memorizationPlanAssignmentSnapshotId = plan.id;
        _memorizationPlanAssignmentSnapshotDate = today;
        _memorizationPlanScheduledBoardCount = scheduled.allSortedBoards.length;
        _memorizationPlanScheduledBoardKeys
          ..clear()
          ..addAll(
            scheduled.allSortedBoards.map(
              (board) => boardCompositeKey(board.partId, board.boardId),
            ),
          );
        _memorizationPlanAssignmentSnapshotLoaded = true;
        _initializePlanProgressBadge();
      });
    } catch (error) {
      debugPrint(
        'BoardViewerScreen: memorization assignment progress refresh failed: '
        '$error',
      );
      if (mounted &&
          generation == _memorizationPlanAssignmentLoadGeneration &&
          _planForProgressBadge?.id == plan.id) {
        setState(() {
          _memorizationPlanAssignmentSnapshotId = plan.id;
          _memorizationPlanAssignmentSnapshotDate = today;
          _memorizationPlanScheduledBoardCount = null;
          _memorizationPlanScheduledBoardKeys.clear();
          _memorizationPlanAssignmentSnapshotLoaded = true;
          _initializePlanProgressBadge();
        });
      }
    } finally {
      if (generation == _memorizationPlanAssignmentLoadGeneration) {
        _memorizationPlanAssignmentLoading = false;
        _memorizationPlanAssignmentLoadingId = null;
        _memorizationPlanAssignmentLoadingDate = null;
      }
    }
  }

  void _cacheReadingPlanNavigationData(
    StudyPlan plan,
    ScheduledBoardsResult scheduled,
  ) {
    _readingPlanNavigationSnapshotId = plan.id;
    _readingPlanNavigationBoardsByPart
      ..clear()
      ..addEntries(
        scheduled.allBoardsByPart.entries.map((entry) {
          final boards = List<Board>.from(entry.value)
            ..sort((a, b) => a.boardId.compareTo(b.boardId));
          return MapEntry(entry.key, boards);
        }),
      );
    _readingPlanCompletedBoardIdsByPart
      ..clear()
      ..addEntries(
        scheduled.completedReadingBoardIdsByPart.entries.map(
          (entry) => MapEntry(entry.key, Set<int>.from(entry.value)),
        ),
      );
  }

  Future<void> _ensureReadingPlanNavigationData(StudyPlan plan) async {
    if (_readingPlanNavigationSnapshotId == plan.id) return;
    final studentUid =
        widget.studentUid ?? context.read<app_auth.AuthProvider>().user?.uid;
    if (studentUid == null || studentUid.isEmpty) return;

    try {
      final scheduled = await context
          .read<StudyPlanProvider>()
          .getTodayScheduledBoards(
            studentUid: studentUid,
            plan: plan,
            referenceDate: DateTime.now(),
          );
      if (!mounted || _planForProgressBadge?.id != plan.id) return;
      _cacheReadingPlanNavigationData(plan, scheduled);
    } catch (error) {
      debugPrint(
        'BoardViewerScreen: reading-plan navigation refresh failed: $error',
      );
    }
  }

  Iterable<Board> _readingPlanRouteBoards(StudyPlan plan) sync* {
    for (final position in plan.routeOrderedPositions) {
      for (final partId in plan.partsForPosition(position)) {
        final partBoards = _readingPlanNavigationBoardsByPart[partId];
        if (partBoards == null || partBoards.isEmpty) continue;
        final firstBoardId = partId == position.partId
            ? position.startBoardId
            : partBoards.first.boardId;
        yield* partBoards.where((board) => board.boardId >= firstBoardId);
      }
    }
  }

  Board? _firstUnreadReadingPlanBoard(StudyPlan plan, {Board? after}) {
    if (_readingPlanNavigationSnapshotId != plan.id) return null;
    return nextUnreadRouteItem<Board>(
      _readingPlanRouteBoards(plan),
      isUnread: (board) =>
          !(_readingPlanCompletedBoardIdsByPart[board.partId] ?? const <int>{})
              .contains(board.boardId) &&
          !_readingPlanLocallyCompletedBoardKeys.contains(
            boardCompositeKey(board.partId, board.boardId),
          ),
      isCurrent: after == null ? null : (board) => _isSameBoard(board, after),
    );
  }

  Future<Board?> _nextUnreadReadingPlanBoard() async {
    if (widget.mode != AppMode.planReading) return null;
    final plan = _planForProgressBadge;
    if (plan == null || plan.planType != 'reading') return null;

    await _ensureReadingPlanNavigationData(plan);
    if (!mounted) return null;
    return _firstUnreadReadingPlanBoard(plan, after: _activeBoard);
  }

  bool get _hasNextReadingPlanBoard {
    if (widget.mode != AppMode.planReading) return false;
    final plan = _planForProgressBadge;
    if (plan == null || plan.planType != 'reading') return false;

    if (_firstUnreadReadingPlanBoard(plan) != null) return true;

    // Fallback if cache is still loading or checking upcoming parts in the route
    final routeParts = _planRoutePartOrder(plan);
    final currentPartIndex = routeParts.indexOf(_activeBoard.partId);
    if (currentPartIndex >= 0 && currentPartIndex < routeParts.length - 1) {
      return true;
    }

    return false;
  }

  bool get _canShowNextButton {
    if (_allBoards.isEmpty) return false;
    if (_currentIndex < _allBoards.length - 1) return true;
    if (!widget.sessionMode &&
        widget.mode == AppMode.planReading &&
        _hasNextReadingPlanBoard) {
      return true;
    }
    if (_allowsFreeMushafNavigation && _activeBoard.partId < 30) return true;
    return false;
  }

  bool get _usesDuePageNavigation =>
      widget.tadabburCompetitionContext != null ||
      (!widget.sessionMode &&
          widget.onRefreshRequested != null &&
          (widget.mode?.isCompetition == true ||
              widget.mode == AppMode.planReading ||
              widget.mode == AppMode.planMemorization ||
              (widget.mode == AppMode.freeReading &&
                  widget.routineTitle?.contains('التدبر') == true)));

  bool get _canShowPreviousButton {
    if (_currentIndex > 0) return true;
    if (_allowsFreeMushafNavigation && _activeBoard.partId > 1) return true;
    return false;
  }

  bool get _allowsFreeMushafNavigation =>
      !widget.sessionMode &&
      (widget.mode?.isCompetition == true ||
          widget.tadabburCompetitionContext != null);

  bool _isAssignedBoard(Board board) {
    final competition = widget.tadabburCompetitionContext;
    if (competition != null) {
      return (board.pageNumber ?? board.boardId) == competition.pageNumber;
    }
    final assignedBoards = widget.requiredBoards;
    if (assignedBoards == null || assignedBoards.isEmpty) return true;
    return assignedBoardIndex(board, assignedBoards) >= 0;
  }

  bool _planContainsBoard(StudyPlan plan, Board board) {
    return plan.positions.any((position) {
      final routeParts = plan.partsForPosition(position);
      if (!routeParts.contains(board.partId)) return false;
      return board.partId != position.partId ||
          board.boardId >= position.startBoardId;
    });
  }

  bool _activePageWasReadDuringPlan(StudyPlan plan) {
    final lastReadAt = _activePageLastReadAt;
    if (!_activePageHasReadEvidence || lastReadAt == null) return false;
    final start = plan.startDate;
    if (start != null) {
      return !PlanCalendar.dayForInstant(
        lastReadAt,
        plan.calendarTimeZoneId,
      ).isBefore(PlanCalendar.dateOnly(start));
    }
    return lastReadAt.isAfter(plan.createdAt);
  }
}
