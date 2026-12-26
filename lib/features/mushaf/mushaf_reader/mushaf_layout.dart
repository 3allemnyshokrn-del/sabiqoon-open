part of '../mushaf_screen.dart';

/// The layout of the Mushaf screen.
extension _MushafLayout on _MushafScreenState {
  Widget _buildMushafStack() {
    if (_isInitializing) {
      return const SizedBox.expand(
        child: ColoredBox(
          color: Color(0xFF0F171A),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(color: Colors.tealAccent),
                SizedBox(height: 16),
                Text(
                  'جاري التحميل...',
                  style: TextStyle(color: Colors.white54, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      );
    }

    ReadingPreferencesProvider? readPrefs;
    try {
      readPrefs = context.watch<ReadingPreferencesProvider>();
    } catch (_) {}
    final width = MediaQuery.sizeOf(context).width;
    bool visible(MushafTool tool) =>
        readPrefs?.showsTool(tool, width) ?? (tool.essential || width >= 600);
    final hijri = readPrefs?.hijriBannerMode ?? HijriBannerMode.cycle;
    return ValueListenableBuilder<bool>(
      valueListenable: _toolsPanelNotifier,
      builder: (context, isPanelOpen, _) {
        final fixed = !isPanelOpen && hijri == HijriBannerMode.fixed;
        final insets = MediaQuery.paddingOf(context);
        final padding = fixed ? insets.copyWith(top: 0) : insets;
        final reader = Stack(
          children: [
            BoardViewerScreen(
              key: ValueKey(
                '${_mode.name}_${_activeRoutineTitle ?? ""}_$_sessionCounter',
              ),
              mode: _mode,
              routineTitle: _activeRoutineTitle,
              partId: _partId,
              studentUid: context.read<app_auth.AuthProvider>().user?.uid,
              board: _jumpToBoard,
              requiredBoards: _mode.isCompetition
                  ? _compBoards
                  : (_activeRoutineTitle != null ? _routineBoards : null),
              currentBoardIndex: _mode.isCompetition
                  ? _compBoardIndex
                  : (_activeRoutineTitle != null ? _routineBoardIndex : null),
              categoryMap: _planCategoryMap,
              extraBoardKeys: {
                for (final entry in _extraNewPlanBoardIdsByPart.entries)
                  for (final boardId in entry.value)
                    boardCompositeKey(entry.key, boardId),
              },
              onBoardChangedWithBoard: _onFreeReadingPageChanged,
              onRefreshRequested: _refreshSelectedModePosition,
              readingPlan: _mode == AppMode.planReading
                  ? context.read<StudyPlanProvider>().readingPlan
                  : null,
              contextualPlanBoards:
                  _mode == AppMode.planReading ||
                      _mode == AppMode.planMemorization
                  ? _planBoards
                  : null,
              contextualPlanExtraBoards: _mode == AppMode.planMemorization
                  ? _extraPlanPlaybackBoards
                  : const <Board>[],
              competitionId: _mode.isCompetition
                  ? (_compCompetitionId ??
                        context.read<AppModeProvider>().lastCompId)
                  : null,
              defaultTilaawahMode:
                  _mode == AppMode.compReading ||
                  _mode == AppMode.planReading ||
                  _mode == AppMode.freeReading,
              activePlan: _mode == AppMode.planMemorization
                  ? context.read<StudyPlanProvider>().currentPlan
                  : (_mode == AppMode.planReading
                        ? context.read<StudyPlanProvider>().readingPlan
                        : null),
              hideFloatingBackButton: true,
              onToolsPanelChanged: (val) => _toolsPanelNotifier.value = val,
              mushafLayout: true,
              showCompetitionProgressTickerAboveMushafControls: true,
            ),
            if (!isPanelOpen)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                top: padding.top + 4,
                left: visible(MushafTool.notifications) ? 64 : 8,
                right: visible(MushafTool.share) ? 104 : 56,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: TopControls(
                    mode: _mode,
                    activeRoutineTitle: _activeRoutineTitle,
                    onModeTap: _showModeSelector,
                    onQuickJumpTap: visible(MushafTool.jump)
                        ? _showQuickJumpDialog
                        : null,
                    pageJumpController: visible(MushafTool.jump)
                        ? _pageJumpController
                        : null,
                    onPageJump: _onPageJump,
                    showAddExtraPage:
                        visible(MushafTool.addPage) &&
                        _canAddCurrentPageAsExtra,
                    isCurrentPageExtra: _isCurrentPageAddedAsExtra,
                    onAddExtraPage: _addCurrentPageAsExtra,
                  ),
                ),
              ),
            // Drawn after the controls so the Hijri line covers the "انتقال"
            // button while it shows. It ignores pointers, so taps still reach it.
            if (!isPanelOpen && hijri == HijriBannerMode.cycle)
              const HijriDateBannerOverlay(),
            if (!isPanelOpen &&
                visible(MushafTool.recitation) &&
                _mode.hasRecitationButton)
              Positioned(
                bottom: padding.bottom + 4,
                left: 90,
                right: 90,
                height: 40,
                child: BottomControls(
                  onRecitationTap: _isPreparingRecitation
                      ? null
                      : _onRecitationTap,
                  isRecitationLoading:
                      _isPreparingRecitation &&
                      (ModalRoute.isCurrentOf(context) ?? true),
                ),
              ),
            if (visible(MushafTool.share))
              AnimatedPositioned(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                top: padding.top + 4,
                right: 56,
                child: AppShareIconButton(color: Colors.teal.shade200),
              ),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              top: padding.top + 4,
              right: 8,
              child: _HamburgerButton(onPressed: _openHamburger),
            ),
            if (visible(MushafTool.counter) &&
                _totalVerifiedSwipePageReads != null)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                top: padding.top + 48,
                right: 8,
                child: _VerifiedSwipePageReadsBadge(
                  count: _totalVerifiedSwipePageReads!,
                ),
              ),
            if (!isPanelOpen && visible(MushafTool.notifications)) ...[
              AnimatedPositioned(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                top: padding.top + 4,
                left: 8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<int>(
                      valueListenable: NotificationService().unreadCount,
                      builder: (context, unreadCount, child) {
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            SizedBox.square(
                              dimension: 52,
                              child: IconButton(
                                tooltip: 'الإشعارات',
                                icon: const Icon(
                                  Icons.notifications,
                                  color: Colors.white,
                                  size: 22,
                                ),
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const NotificationsScreen(),
                                  ),
                                ),
                                padding: EdgeInsets.zero,
                                alignment: Alignment.center,
                                constraints: const BoxConstraints.tightFor(
                                  width: 52,
                                  height: 52,
                                ),
                              ),
                            ),
                            if (unreadCount > 0)
                              Positioned(
                                right: 6,
                                top: 6,
                                child: IgnorePointer(
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: Colors.red,
                                      shape: BoxShape.circle,
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 14,
                                      minHeight: 14,
                                    ),
                                    child: Text(
                                      unreadCount > 99 ? '99+' : '$unreadCount',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
            if (context.select(
                      (app_auth.AuthProvider auth) => auth.user?.uid,
                    ) !=
                    null &&
                context.read<SessionProvider?>() != null &&
                // False while another full screen covers this one, so stacked
                // readers never keep duplicate listeners.
                TickerMode.valuesOf(context).enabled)
              Positioned(
                // Below the Hijri line, the ticker, the page counter and the
                // open tools bar.
                top: padding.top + 88,
                // Level with the request button, which the waiting pill replaces.
                bottom: padding.bottom + 4,
                left: 0,
                right: 0,
                child: ReaderSessionAlerts(panelOpen: isPanelOpen),
              ),
          ],
        );
        return HijriReaderLayout(fixed: fixed, child: reader);
      },
    );
  }
}
