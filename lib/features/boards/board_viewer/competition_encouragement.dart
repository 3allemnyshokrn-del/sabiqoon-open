// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Competition progress messages and the completion celebration.
extension _CompetitionEncouragement on _BoardViewerScreenState {
  Future<void> _loadCompetitionEncouragementContext() async {
    final tadabburContext = widget.tadabburCompetitionContext;
    if (tadabburContext != null) {
      _competitionEncouragementTotalPages = tadabburContext.totalEligiblePages;
      _competitionEncouragementDurationDays = tadabburContext.durationDays;
      _competitionEncouragementStartDate = tadabburContext.startDate;
      _competitionEncouragementCycleId = tadabburContext.cycleId;
      _lastCompetitionEncouragementPageCount = tadabburContext.completedCount;
      _competitionProgressPercent = tadabburContext.totalEligiblePages > 0
          ? tadabburContext.completedCount *
                100 /
                tadabburContext.totalEligiblePages
          : 0;
      _competitionEncouragementReady = true;
      _initializePlanProgressBadge();
      return;
    }

    final competitionId = widget.competitionId;
    final studentUid =
        widget.studentUid ?? FirebaseAuth.instance.currentUser?.uid ?? '';
    if (competitionId == null ||
        competitionId.isEmpty ||
        studentUid.isEmpty ||
        widget.isAssistantMode) {
      _competitionEncouragementReady = true;
      return;
    }

    try {
      final competitionRef = FirebaseFirestore.instance
          .collection('competitions')
          .doc(competitionId);
      final progressRef = competitionRef.collection('progress').doc(studentUid);
      final snapshots = await Future.wait([
        competitionRef.get(),
        progressRef.get(),
      ]);
      final competitionSnapshot = snapshots[0];
      final progressSnapshot = snapshots[1];
      if (!competitionSnapshot.exists) return;

      final competition =
          competitionSnapshot.data() ?? const <String, dynamic>{};
      final startPage = (competition['startPage'] as num?)?.toInt() ?? 1;
      final endPage = (competition['endPage'] as num?)?.toInt() ?? 604;
      final totalPages = endPage - startPage + 1;
      if (totalPages <= 0) return;

      final rawStartDate = competition['startDate'];
      DateTime? startDate;
      if (rawStartDate is Timestamp) {
        startDate = rawStartDate.toDate();
      } else if (rawStartDate is DateTime) {
        startDate = rawStartDate;
      }
      if (startDate == null) return;

      final progress = progressSnapshot.data() ?? const <String, dynamic>{};
      final rawCompleted = progress['completedPages'];
      final completedPages = rawCompleted is List
          ? rawCompleted
                .whereType<num>()
                .map((page) => page.toInt())
                .where((page) => page >= startPage && page <= endPage)
                .toSet()
          : <int>{};

      _competitionEncouragementStartPage = startPage;
      _competitionEncouragementEndPage = endPage;
      _competitionEncouragementTotalPages = totalPages;
      _competitionEncouragementDurationDays =
          (competition['durationDays'] as num?)?.toInt() ?? 1;
      _competitionEncouragementStartDate = startDate;
      _competitionEncouragementCycleId = competition['cycleId'] as String?;
      final belongsToCycle = _progressBelongsToCurrentCompetitionCycle(
        progress,
        _competitionEncouragementCycleId,
      );
      final verifiedCompletedPages = belongsToCycle ? completedPages.length : 0;
      _lastCompetitionEncouragementPageCount = verifiedCompletedPages;
      _setCompetitionProgressPercent(verifiedCompletedPages * 100 / totalPages);
      if (mounted) setState(_initializePlanProgressBadge);
    } catch (error) {
      // Encouragement is optional. A read failure must never interrupt Quran
      // reading or session completion.
      debugPrint('Competition encouragement context unavailable: $error');
    } finally {
      _competitionEncouragementReady = true;
    }
  }

  Future<void> _startCompetitionProgressTicker(Future<void> bootstrap) async {
    try {
      await bootstrap;
    } catch (_) {
      // The progress ticker is optional and must not affect reading.
      return;
    }
    if (!mounted ||
        widget.isAssistantMode ||
        !_hasCompetitionProgressContext ||
        !_competitionEncouragementReady ||
        _competitionEncouragementTotalPages == null) {
      return;
    }
    _ensureCompetitionProgressTickerOverlay();
    _showCompetitionProgressTicker();
  }

  void _setCompetitionProgressPercent(double percent) {
    if (!mounted) return;
    final safePercent = percent.isFinite
        ? percent.clamp(0.0, 100.0).toDouble()
        : 0.0;
    _competitionProgressPercent = safePercent;
    final current = _competitionProgressTicker.value;
    _competitionProgressTicker.value = CompetitionProgressTickerSnapshot(
      percent: safePercent,
      isVisible: current.isVisible,
    );
    _competitionProgressTickerOverlayEntry?.markNeedsBuild();
  }

  void _showCompetitionProgressTicker() {
    if (!mounted) return;
    // A covered page must not show the ticker. Retry later, when it may be current.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      _competitionProgressTickerTimer?.cancel();
      _competitionProgressTickerTimer = Timer(
        const Duration(seconds: 20),
        _showCompetitionProgressTicker,
      );
      return;
    }
    if (!mounted ||
        !_competitionEncouragementReady ||
        _competitionEncouragementTotalPages == null) {
      return;
    }
    _ensureCompetitionProgressTickerOverlay();
    _competitionProgressTicker.value = CompetitionProgressTickerSnapshot(
      percent: _competitionProgressPercent,
      isVisible: true,
    );
    _competitionProgressTickerTimer?.cancel();
    _competitionProgressTickerTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      _competitionProgressTicker.value = CompetitionProgressTickerSnapshot(
        percent: _competitionProgressPercent,
        isVisible: false,
      );
      _competitionProgressTickerTimer = Timer(
        const Duration(seconds: 18),
        _showCompetitionProgressTicker,
      );
    });
  }

  void _stopCompetitionProgressTicker() {
    _competitionProgressTickerTimer?.cancel();
    _competitionProgressTicker.value = CompetitionProgressTickerSnapshot(
      percent: _competitionProgressPercent,
      isVisible: false,
    );
  }

  void _ensureCompetitionProgressTickerOverlay() {
    if (_competitionProgressTickerOverlayEntry != null || !mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final route = ModalRoute.of(context);
    _competitionProgressTickerOverlayEntry = OverlayEntry(
      builder: (overlayContext) {
        if (route != null && !route.isCurrent) {
          return const SizedBox.shrink();
        }
        if (widget.tadabburCompetitionContext != null && !_isToolsPanelOpen) {
          return const SizedBox.shrink();
        }
        final mediaQuery = MediaQuery.of(overlayContext);
        return Positioned(
          top:
              mediaQuery.padding.top +
              (widget.showCompetitionProgressTickerAboveMushafControls ||
                      widget.tadabburCompetitionContext != null
                  ? 4
                  : 54),
          left: 0,
          right: 0,
          child: Center(
            child: SizedBox(
              width: math.min(mediaQuery.size.width - 40, 300),
              child: ValueListenableBuilder<CompetitionProgressTickerSnapshot>(
                valueListenable: _competitionProgressTicker,
                builder: (context, snapshot, _) =>
                    CompetitionProgressTicker(snapshot: snapshot),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_competitionProgressTickerOverlayEntry!);
  }

  bool _progressBelongsToCurrentCompetitionCycle(
    Map<String, dynamic> progress,
    String? activeCycleId,
  ) {
    final cleanActiveCycleId = activeCycleId?.trim() ?? '';
    final progressCycleId = (progress['cycleId'] as String?)?.trim() ?? '';
    return cleanActiveCycleId.isEmpty ||
        progressCycleId.isEmpty ||
        cleanActiveCycleId == progressCycleId;
  }

  CompetitionEncouragementEvent? _takeCompetitionEncouragementEvent(
    int currentCompletedPages,
  ) {
    final totalPages = _competitionEncouragementTotalPages;
    final startDate = _competitionEncouragementStartDate;
    final previousCompletedPages = _lastCompetitionEncouragementPageCount;
    if (!_competitionEncouragementReady ||
        totalPages == null ||
        startDate == null ||
        previousCompletedPages == null) {
      return null;
    }

    final boundedCurrent = currentCompletedPages.clamp(0, totalPages);
    final event = CompetitionEncouragementPolicy.selectEvent(
      previousCompletedPages: previousCompletedPages,
      currentCompletedPages: boundedCurrent,
      totalPages: totalPages,
      durationDays: _competitionEncouragementDurationDays ?? 1,
      startDate: startDate,
      today: DateTime.now(),
    );
    _lastCompetitionEncouragementPageCount = boundedCurrent;
    if (mounted) setState(_initializePlanProgressBadge);
    return event;
  }

  void _showCompetitionEncouragement(
    CompetitionEncouragementEvent event, {
    bool navigateToMushafAfterDismiss = false,
  }) {
    _competitionEncouragementTimer?.cancel();
    if (!mounted) return;
    _uncoverCelebration();
    _competitionProgressTicker.value = CompetitionProgressTickerSnapshot(
      percent: _competitionProgressPercent,
      isVisible: false,
    );
    _activeCompetitionEncouragementEvent = event;
    _competitionCelebrationSequence++;
    _confettiController.play();
    setState(() {
      _competitionEncouragementMessage = 'celebrating';
      _isCompetitionEncouragementVisible = true;
      _navigateAfterCompetitionEncouragement = navigateToMushafAfterDismiss;
    });
    _competitionEncouragementTimer = Timer(
      const Duration(milliseconds: 2600),
      _dismissCompetitionEncouragement,
    );
  }

  /// A video left open would cover the celebration, so it closes first.
  void _uncoverCelebration() {
    if (_isVideoPanelOpen) _closeExplanationPanel();
  }

  void _clearCompetitionEncouragement() {
    _competitionEncouragementTimer?.cancel();
    _isCompetitionEncouragementVisible = false;
    _navigateAfterCompetitionEncouragement = false;
    _competitionEncouragementMessage = null;
    _activeCompetitionEncouragementEvent = null;
  }

  void _dismissCompetitionEncouragement() {
    _competitionEncouragementTimer?.cancel();
    if (!mounted) return;
    final navigate = _navigateAfterCompetitionEncouragement;
    setState(() {
      _isCompetitionEncouragementVisible = false;
      _navigateAfterCompetitionEncouragement = false;
      _competitionEncouragementMessage = null;
      _activeCompetitionEncouragementEvent = null;
    });
    if (navigate) {
      Future<void>.delayed(const Duration(milliseconds: 320), () {
        if (mounted) MushafScreen.navigateToMushaf(context);
      });
    }
  }

  // ===========================================================================
  // Read authoritative competition progress for the existing 100% celebration.
  // ===========================================================================
  Future<({double percent, int completedPages})>
  _getCompetitionProgressSnapshot() async {
    final competitionId = widget.competitionId;
    final studentUid =
        widget.studentUid ??
        context.read<app_auth.AuthProvider>().user?.uid ??
        '';
    if (competitionId == null || studentUid.isEmpty) {
      return (percent: 0.0, completedPages: 0);
    }

    try {
      final progressRef = FirebaseFirestore.instance
          .collection('competitions')
          .doc(competitionId)
          .collection('progress')
          .doc(studentUid);

      final progressDoc = await progressRef.get();
      if (progressDoc.exists) {
        final progress = progressDoc.data() ?? const <String, dynamic>{};
        final startPage = _competitionEncouragementStartPage;
        final endPage = _competitionEncouragementEndPage;
        final rawCompleted = progress['completedPages'];
        final completedPages = rawCompleted is List
            ? rawCompleted
                  .whereType<num>()
                  .map((page) => page.toInt())
                  .where(
                    (page) =>
                        startPage == null ||
                        endPage == null ||
                        (page >= startPage && page <= endPage),
                  )
                  .toSet()
                  .length
            : 0;
        final belongsToCycle = _progressBelongsToCurrentCompetitionCycle(
          progress,
          _competitionEncouragementCycleId,
        );
        return (
          percent: belongsToCycle
              ? (progress['progressPercent'] as num?)?.toDouble() ?? 0.0
              : 0.0,
          completedPages: belongsToCycle ? completedPages : 0,
        );
      }
    } catch (e) {
      debugPrint('COMPETITION_PROGRESS: Error reading progress: $e');
    }

    return (percent: 0.0, completedPages: 0);
  }

  Widget _buildCompetitionEncouragementBanner() {
    final event = _activeCompetitionEncouragementEvent;
    if (event == null || !_isCompetitionEncouragementVisible) {
      return const SizedBox.shrink();
    }
    return Positioned.fill(
      child: CompetitionCelebrationMotion(
        key: ValueKey(_competitionCelebrationSequence),
        isFinal: false,
        completedPages: event.completedPages,
        totalPages: event.totalPages,
        milestonePercent: event.milestonePercent,
        actualPercent: event.actualPercent,
        reachedDailyGoal: event.reachedDailyGoal,
        dayNumber: event.dayNumber,
        dailyTargetPages: event.dailyTargetPages,
      ),
    );
  }

  Widget _buildCompletionCelebration() {
    return Positioned.fill(
      child: Stack(
        children: [
          const AbsorbPointer(
            child: DecoratedBox(
              decoration: BoxDecoration(color: Colors.black54),
            ),
          ),
          Positioned.fill(
            child: ConfettiWidget(
              confettiController: _completionConfettiController,
              blastDirectionality: BlastDirectionality.explosive,
              maxBlastForce: 20,
              minBlastForce: 5,
              emissionFrequency: 0.04,
              colors: const [
                Colors.amber,
                Colors.green,
                Colors.blue,
                Colors.tealAccent,
              ],
              shouldLoop: false,
            ),
          ),
          Positioned.fill(
            child: CompetitionCelebrationMotion(
              key: ValueKey('final-$_competitionCelebrationSequence'),
              isFinal: true,
              completedPages:
                  _lastCompetitionEncouragementPageCount ??
                  _competitionEncouragementTotalPages ??
                  0,
              totalPages: _competitionEncouragementTotalPages ?? 0,
              actualPercent: 100,
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GiftBox(onOpened: () => _completionConfettiController.play()),
                const SizedBox(height: 16),
                const Text(
                  'مبارك! لقد أتممت المسابقة',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    fontFamily: 'Cairo',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'الحمد لله الذي بنعمته تتم الصالحات',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.white70,
                    fontFamily: 'Cairo',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _onDismissCelebration,
                  icon: const Icon(Icons.check_circle),
                  label: const Text(
                    'الحمد لله',
                    style: TextStyle(fontFamily: 'Cairo'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
