// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// The plan progress badge above the page.
extension _PlanProgressBadge on _BoardViewerScreenState {
  bool _recordLocalReadingPlanCompletion() {
    final plan = _planForProgressBadge;
    if (plan == null ||
        plan.planType != 'reading' ||
        !_planContainsBoard(plan, _activeBoard)) {
      return false;
    }

    final now = DateTime.now();
    final today = PlanCalendar.today(plan.calendarTimeZoneId, instant: now);
    final start =
        plan.startDate ??
        PlanCalendar.dayForInstant(plan.createdAt, plan.calendarTimeZoneId);
    if (today.isBefore(PlanCalendar.dateOnly(start))) {
      return false;
    }

    final alreadyCounted = _activePageWasReadDuringPlan(plan);
    _activePageReadDataLoaded = true;
    _activePageHasReadEvidence = true;
    _activePageLastReadAt = now;
    _activePageReadWasAcceptedLocally = true;
    final pageKey = boardCompositeKey(
      _activeBoard.partId,
      _activeBoard.boardId,
    );
    final overdueBeforeRead = _readingPlanOverdueAssignmentBoardKeys
        .intersection(_readingPlanRemainingAssignmentBoardKeys);
    final completesOverdueBacklog =
        _readingPlanOverdueAssignmentBoardKeys.contains(pageKey) &&
        _readingPlanRemainingAssignmentBoardKeys.contains(pageKey) &&
        overdueBeforeRead.length == 1;
    if (_readingPlanLocalCompletionDate != today) {
      _readingPlanLocalCompletionDate = today;
      _readingPlanLocallyNewCompletionBoardKeys.clear();
    }
    _readingPlanLocallyCompletedBoardKeys.add(pageKey);
    if (!alreadyCounted) {
      _readingPlanLocallyNewCompletionBoardKeys.add(pageKey);
    }
    final isOfficialAssignmentPage =
        _readingPlanTodayAssignmentBoardKeys.contains(pageKey) ||
        _readingPlanOverdueAssignmentBoardKeys.contains(pageKey);
    if (_hasCurrentReadingPlanAssignmentSnapshot(plan, today) &&
        !isOfficialAssignmentPage) {
      _readingPlanExtraBoardKeys.add(pageKey);
      _persistReadingPlanExtraBoardKeys();
    }
    if (alreadyCounted) {
      _updateVisibleReadingProgressBadge(
        assignmentRefreshPending: completesOverdueBacklog,
      );
      return completesOverdueBacklog;
    }

    if (_localReadPlanProgressId != plan.id) {
      _localReadPlanProgressId = plan.id;
      _localReadPlanProgressDelta = 0;
    }
    _localReadPlanProgressDelta++;
    final authenticatedUid = context.read<app_auth.AuthProvider>().user?.uid;
    if (authenticatedUid != null &&
        (widget.studentUid == null || widget.studentUid == authenticatedUid)) {
      context.read<StudyPlanProvider>().applyLocalReadingPageCompletion(
        planId: plan.id,
        partId: _activeBoard.partId,
      );
    }
    _updateVisibleReadingProgressBadge(
      assignmentRefreshPending: completesOverdueBacklog,
    );
    return completesOverdueBacklog;
  }

  void _updateVisibleReadingProgressBadge({
    bool assignmentRefreshPending = false,
  }) {
    if (!mounted) return;
    final plan = _planForProgressBadge;
    if (plan != null && plan.planType == 'reading') {
      if (!_hasCurrentReadingPlanAssignmentSnapshot(
        plan,
        PlanCalendar.today(plan.calendarTimeZoneId),
      )) {
        unawaited(
          _loadReadingPlanAssignmentProgress(planOverride: plan, force: true),
        );
        return;
      }
      final key = boardCompositeKey(_activeBoard.partId, _activeBoard.boardId);
      final wasAssignedPage = _readingPlanRemainingAssignmentBoardKeys.remove(
        key,
      );
      if (!wasAssignedPage && !_readingPlanExtraBoardKeys.contains(key)) return;
      if (assignmentRefreshPending) {
        setState(() {
          _planProgressBadge = const _PlanProgressBadgeData(
            label: 'جارٍ تحديث التقدم',
            remainingCount: null,
            textColor: Color(0xFF1565C0),
            backgroundColor: Color(0xFFE3F2FD),
            borderColor: Color(0xFF64B5F6),
          );
        });
        return;
      }
      setState(_initializePlanProgressBadge);
      return;
    }

    final data = _planProgressBadge;
    final remaining = data?.remainingCount;
    if (data == null || (data.label != 'متأخر' && data.label != 'مقرر اليوم')) {
      return;
    }
    if (remaining == null || remaining <= 1) {
      setState(_initializePlanProgressBadge);
      return;
    }

    setState(() {
      _planProgressBadge = _PlanProgressBadgeData(
        label: data.label,
        remainingCount: remaining - 1,
        textColor: data.textColor,
        backgroundColor: data.backgroundColor,
        borderColor: data.borderColor,
      );
    });
  }

  Future<void> _refreshPlanProgressFromStore({String? expectedPlanId}) async {
    final plan = _planForProgressBadge;
    final studentUid =
        widget.studentUid ?? context.read<app_auth.AuthProvider>().user?.uid;
    if (plan == null ||
        studentUid == null ||
        studentUid.isEmpty ||
        (expectedPlanId != null && plan.id != expectedPlanId)) {
      return;
    }

    try {
      final service = FirestoreService();
      final refreshed = widget.isAssistantMode
          ? await service.getSessionStudyPlan(
              studentUid,
              planType: plan.planType,
            )
          : await service.getStudyPlan(studentUid, planType: plan.planType);
      if (!mounted || refreshed == null || refreshed.id != plan.id) return;
      if (plan.planType == 'reading' &&
          context.read<EvaluationProvider>().hasPendingSwipesFor(studentUid)) {
        return;
      }
      _applyRefreshedPlanProgress(refreshed);
      unawaited(_loadVerifiedExtraAchievementCount());
    } catch (error) {
      debugPrint('BoardViewerScreen: plan progress refresh failed: $error');
    }
  }

  void _applyRefreshedPlanProgress(StudyPlan refreshed) {
    if (!mounted || _basePlanForProgressBadge?.id != refreshed.id) return;
    setState(() {
      _planProgressSnapshot = refreshed;
      if (refreshed.planType == 'reading') {
        _readingPlanAssignmentLoadGeneration++;
        _readingPlanAssignmentSnapshotLoaded = false;
        _readingPlanAssignmentSnapshotId = null;
        _readingPlanAssignmentSnapshotDate = null;
        _readingPlanRemainingAssignmentBoardKeys.clear();
        _readingPlanOverdueAssignmentBoardKeys.clear();
        _readingPlanTodayAssignmentBoardKeys.clear();
        _readingPlanAssignmentLoading = false;
        _readingPlanAssignmentLoadingId = null;
        _readingPlanAssignmentLoadingDate = null;
      } else if (refreshed.planType == 'memorization') {
        _memorizationPlanAssignmentLoadGeneration++;
        _memorizationPlanAssignmentSnapshotLoaded = false;
        _memorizationPlanAssignmentSnapshotId = null;
        _memorizationPlanAssignmentSnapshotDate = null;
        _memorizationPlanScheduledBoardCount = null;
        _memorizationPlanScheduledBoardKeys.clear();
        _memorizationPlanAssignmentLoading = false;
        _memorizationPlanAssignmentLoadingId = null;
        _memorizationPlanAssignmentLoadingDate = null;
      }
      if (_localReadPlanProgressId == refreshed.id) {
        _localReadPlanProgressDelta = 0;
      }
      _initializePlanProgressBadge();
    });
    final authenticatedUid = context.read<app_auth.AuthProvider>().user?.uid;
    if (authenticatedUid != null &&
        (widget.studentUid == null || widget.studentUid == authenticatedUid)) {
      context.read<StudyPlanProvider>().applyProgressSnapshot(refreshed);
    }
    if (refreshed.planType == 'reading') {
      unawaited(
        _loadReadingPlanAssignmentProgress(
          planOverride: refreshed,
          force: true,
        ),
      );
    } else if (refreshed.planType == 'memorization') {
      unawaited(
        _loadMemorizationPlanAssignmentProgress(
          planOverride: refreshed,
          force: true,
        ),
      );
    }
  }

  bool get _isTadabburRoutine =>
      widget.routineTitle != null && widget.routineTitle!.contains('التدبر');

  void _initializeTadabburRoutineProgressBadge() {
    try {
      final routinesProv = context.read<UserRoutinesProvider>();
      final tadabbur = routinesProv.getRoutine('daily_tadabbur');
      if (tadabbur == null || !tadabbur.isEnabled) {
        _planProgressBadge = null;
        return;
      }

      final now = DateTime.now();
      final todayWeekday = now.weekday;
      final isTodayActive = tadabbur.activeDays.contains(todayWeekday);

      if (!isTodayActive) {
        _planProgressBadge = const _PlanProgressBadgeData(
          label: 'راحة اليوم 🌿',
          remainingCount: 0,
          textColor: Color(0xFF1565C0),
          backgroundColor: Color(0xFFE3F2FD),
          borderColor: Color(0xFF64B5F6),
        );
        return;
      }

      final last = tadabbur.lastCompletedAt;
      final isCompletedToday =
          last != null &&
          last.year == now.year &&
          last.month == now.month &&
          last.day == now.day;

      if (isCompletedToday) {
        _planProgressBadge = const _PlanProgressBadgeData(
          label: 'منجز اليوم 🎉',
          remainingCount: 0,
          textColor: Color(0xFF1B5E20),
          backgroundColor: Color(0xFFE8F5E9),
          borderColor: Color(0xFF81C784),
        );
        return;
      }

      final dailyPages = tadabbur.dailyPages;
      _planProgressBadge = _PlanProgressBadgeData(
        label: 'المتبقي $dailyPages ص',
        remainingCount: dailyPages,
        textColor: const Color(0xFFE65100),
        backgroundColor: const Color(0xFFFFF3E0),
        borderColor: const Color(0xFFFFB74D),
      );
    } catch (e) {
      debugPrint('Error initializing tadabbur progress badge: $e');
      _planProgressBadge = null;
    }
  }

  /// Shows the competition's pace in the plan badge's place and terms.
  void _initializeCompetitionProgressBadge() {
    _planProgressBadge = null;
    final completed = _lastCompetitionEncouragementPageCount;
    final total = _competitionEncouragementTotalPages;
    final start = _competitionEncouragementStartDate;
    if (widget.sessionMode ||
        widget.isAssistantMode ||
        completed == null ||
        total == null ||
        start == null) {
      return;
    }
    final pace = CompetitionEncouragementPolicy.paceFor(
      completedPages: completed,
      totalPages: total,
      durationDays: _competitionEncouragementDurationDays ?? 1,
      startDate: start,
      today: DateTime.now(),
    );
    if (pace == null) return;
    final (label, text, background, border) = switch (pace.state) {
      CompetitionPaceState.late => (
        'متأخر',
        const Color(0xFFB71C1C),
        const Color(0xFFFFEBEE),
        const Color(0xFFEF5350),
      ),
      CompetitionPaceState.ahead => (
        'متقدم',
        const Color(0xFF00695C),
        const Color(0xFFE0F2F1),
        const Color(0xFF4DB6AC),
      ),
      CompetitionPaceState.done || CompetitionPaceState.finished => (
        pace.state == CompetitionPaceState.done ? 'مقرر اليوم مكتمل' : 'منجز',
        const Color(0xFF1B5E20),
        const Color(0xFFE8F5E9),
        const Color(0xFF66BB6A),
      ),
      CompetitionPaceState.due ||
      CompetitionPaceState.notStarted ||
      CompetitionPaceState.none => (
        switch (pace.state) {
          CompetitionPaceState.due => 'مقرر اليوم',
          CompetitionPaceState.notStarted => 'لم تبدأ',
          _ => 'لا مقرر اليوم',
        },
        const Color(0xFF1565C0),
        const Color(0xFFE3F2FD),
        const Color(0xFF64B5F6),
      ),
    };
    _planProgressBadge = _PlanProgressBadgeData(
      label: label,
      remainingCount: pace.pages,
      textColor: text,
      backgroundColor: background,
      borderColor: border,
    );
  }

  Future<void> _loadVerifiedExtraAchievementCount() async {
    final plan = widget.activePlan ?? widget.readingPlan ?? _assistantPlan;
    final studentUid = widget.studentUid;
    if (plan == null || studentUid == null || studentUid.isEmpty) return;
    final today = PlanCalendar.today(plan.calendarTimeZoneId);

    try {
      final records = await FirestoreService().getVerifiedExtraAchievements(
        studentUid: studentUid,
        planId: plan.id,
      );
      if (!mounted) return;
      final currentPlan =
          widget.activePlan ?? widget.readingPlan ?? _assistantPlan;
      if (currentPlan?.id != plan.id) return;
      final todayKeys = records
          .where((record) {
            final verifiedAt = record.verifiedAt;
            return verifiedAt != null &&
                PlanCalendar.dayForInstant(
                      verifiedAt,
                      plan.calendarTimeZoneId,
                    ) ==
                    today;
          })
          .map((record) => boardCompositeKey(record.partId, record.boardId))
          .toSet();
      setState(() {
        _verifiedExtraAchievementCount = records.length;
        _verifiedExtraAchievementPlanId = plan.id;
        _verifiedExtraAchievementDate = today;
        _verifiedExtraAchievementBoardKeysToday
          ..clear()
          ..addAll(todayKeys);
        _initializePlanProgressBadge();
      });
    } catch (e) {
      debugPrint(
        'BoardViewerScreen: failed to load verified extra achievements: $e',
      );
    }
  }

  Future<void> _loadAssistantPlanForProgress() async {
    if (!widget.sessionMode ||
        !widget.isAssistantMode ||
        widget.competitionId != null ||
        widget.studentUid == null ||
        widget.activePlan != null ||
        widget.readingPlan != null) {
      return;
    }

    try {
      final firestoreService = FirestoreService();
      final activeSessionPlanType = context
          .read<SessionProvider>()
          .activeSession
          ?.planType;
      final preferredPlanType = activeSessionPlanType == 'reading'
          ? 'reading'
          : 'memorization';
      final plan = await firestoreService.getSessionStudyPlan(
        widget.studentUid!,
        planType: preferredPlanType,
        tryOtherType: true,
      );
      if (!mounted || plan == null) return;
      setState(() {
        _assistantPlan = plan;
        _initializePlanProgressBadge();
      });
    } catch (e) {
      debugPrint('BoardViewerScreen: failed to load assistant plan: $e');
    }
  }

  Widget _buildPlanProgressBadge() {
    final data = _planProgressBadge;
    if (data == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: Semantics(
        label: _hasCompetitionProgressContext
            ? 'حالة التقدم في المنافسة: ${data.label}'
            : 'حالة التقدم في الخطة: ${data.label}',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: data.backgroundColor,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: data.borderColor, width: 1),
            boxShadow: const [
              BoxShadow(
                color: Colors.black38,
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Text(
            data.label,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              color: data.textColor,
              fontSize: 9,
              fontWeight: FontWeight.bold,
              height: 1.1,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlanProgressCount() {
    final data = _planProgressBadge;
    final count = data?.remainingCount;
    if (data == null || count == null) return const SizedBox.shrink();
    final isCompleted =
        count == 0 &&
        (data.label.contains('مكتمل') ||
            data.label == 'منجز' ||
            data.label.startsWith('منجز +'));
    return IgnorePointer(
      child: Semantics(
        label: isCompleted
            ? data.label
            : data.label == 'متأخر'
            ? 'عدد الصفحات المتأخرة: $count'
            : data.label == 'متقدم'
            ? _hasCompetitionProgressContext
                  ? 'عدد الصفحات المتقدمة: $count'
                  : 'عدد الصفحات الإضافية المعتمدة بالسحب: $count'
            : 'المتبقي $count صفحة',
        child: isCompleted
            ? const Icon(Icons.check, color: Colors.white, size: 11)
            : Text(
                '$count',
                textDirection: TextDirection.rtl,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  height: 1,
                  shadows: [Shadow(color: Colors.black87, blurRadius: 2)],
                ),
              ),
      ),
    );
  }

  String? _activeBoardPlanLabel() {
    final key = boardCompositeKey(_activeBoard.partId, _activeBoard.boardId);
    final session = widget.sessionMode
        ? context.read<SessionProvider>().activeSession
        : null;
    if (widget.sessionMode && widget.extraBoardKeys.contains(key)) {
      return session?.planType == 'reading'
          ? 'تلاوة إضافية — خارج مقرر اليوم'
          : 'حفظ إضافي — سيُرسل للمساعد';
    }
    if (widget.sessionMode) {
      final isRequestedExtra =
          session?.segments.any(
            (segment) =>
                segment.partId == _activeBoard.partId &&
                segment.allExtraBoardIds.contains(_activeBoard.boardId),
          ) ??
          false;
      if (isRequestedExtra) {
        return session?.planType == 'reading'
            ? 'تلاوة إضافية — خارج مقرر اليوم'
            : 'إضافي في طلب التسميع';
      }
    }
    return null;
  }

  Widget _buildPlanBoardContextBadge(String label) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFF3E5F5),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: const Color(0xFFBA68C8)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: Color(0xFF6A1B9A),
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
