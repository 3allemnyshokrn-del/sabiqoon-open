// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// The overall layout of the reader screen.
extension _ReaderLayout on _BoardViewerScreenState {
  Widget _buildBoardViewer(BuildContext context) {
    if (kDebugMode) _voiceDiag?.onRebuild();
    if (_isLoading || _allBoards.isEmpty) {
      const backgroundColor = Color(0xFF0F171A);
      return Scaffold(
        backgroundColor: backgroundColor,
        appBar: AppBar(
          backgroundColor: backgroundColor,
          foregroundColor: Colors.white,
          leading: const BackButton(),
          title: const Text('المصحف'),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isLoading) ...[
                const CircularProgressIndicator(color: Colors.teal),
                const SizedBox(height: 16),
              ],
              Text(
                _isLoading
                    ? 'جاري تجهيز الصفحات...'
                    : widget.sessionMode
                    ? sessionBoardsError
                    : 'تعذر تجهيز صفحات المصحف.',
                style: const TextStyle(
                  color: Colors.white70,
                  fontFamily: 'Cairo',
                ),
              ),
              if (!_isLoading && !widget.sessionMode)
                TextButton(
                  onPressed: () {
                    setState(() => _isLoading = true);
                    _fetchPartData();
                  },
                  child: const Text('حاول مرة أخرى'),
                ),
            ],
          ),
        ),
      );
    }

    // Pre-cache adjacent pages to keep transitions buttery smooth, only when index or boards count changes
    if (_lastCachedIndex != _currentIndex ||
        _lastCachedBoardsCount != _allBoards.length) {
      _lastCachedIndex = _currentIndex;
      _lastCachedBoardsCount = _allBoards.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _precacheAdjacentPages();
      });
    }

    String imageUrl = _activeBoard.pageNumber != null
        ? QuranLibrary.getPageUrl(_activeBoard.pageNumber!, _useMadina)
        : (_useMadina ? _activeBoard.imageMadina : _activeBoard.imageShamrali);
    String directImageUrl = _convertToDirectLink(imageUrl);

    String fallbackImageUrl = _activeBoard.pageNumber != null
        ? QuranLibrary.getFallbackPageUrl(_activeBoard.pageNumber!, _useMadina)
        : imageUrl;
    String directFallbackImageUrl = _convertToDirectLink(fallbackImageUrl);

    final currentMistakes = context.watch<EvaluationProvider>().currentMistakes;
    final statusResult = BoardStatusCalculator.computeStatus(
      mistakes: currentMistakes,
      recitationCount: _recitationCount,
    );

    Color getStatusColor(BoardStatus status) {
      switch (status) {
        case BoardStatus.unread:
          return Colors.grey.shade400;
        case BoardStatus.perfect:
          return const Color(0xFF4CAF50);
        case BoardStatus.yellow:
          return const Color(0xFFFFC107);
        case BoardStatus.blue:
          return const Color(0xFF2196F3);
        case BoardStatus.brown:
          return const Color(0xFF795548);
        case BoardStatus.red:
          return const Color(0xFFF44336);
      }
    }

    final boardStatusColor = getStatusColor(statusResult.status);
    final double practiceToolbarHeight =
        MushafPracticeOverlay.compactToolbarHeight;
    final double practicePageTopInset = _showDrawingTools
        ? 0.0
        : practiceToolbarHeight;

    ReadingPreferencesProvider? readPrefs;
    try {
      readPrefs = context.watch<ReadingPreferencesProvider>();
    } catch (_) {}
    final showDragHandle = readPrefs?.showDragHandle ?? true;
    final handleOpacity = readPrefs?.handleOpacity ?? 0.85;
    final trackingColor =
        readPrefs?.activeTrackingColor ?? const Color(0xFFFFD54F);
    final double trackingLineHeight = readPrefs?.trackingLineHeight ?? 4.1;
    final isFullScreen = widget.mushafLayout;
    final bool shouldExpand =
        isFullScreen && (readPrefs?.expandFullScreenMushaf ?? true);

    final mediaQuery = MediaQuery.of(context);
    final dockLayout = MushafDockLayout(mediaQuery.padding.bottom);
    final reserveDock =
        _isDockReserved &&
        !widget.sessionMode &&
        !_isToolsPanelOpen &&
        !_showDrawingTools;

    final backAction = boardBackAction(
      // The video panel is drawn only while the tools panel is open.
      panelOpen:
          (_isToolsPanelOpen && _showVideo) ||
          _fullscreenAudioMode == _FullscreenAudioMode.explanation,
      sessionMode: widget.sessionMode,
      endingSession: _isEndingSession,
    );
    return PopScope(
      canPop: backAction == BoardBackAction.allow,
      onPopInvokedWithResult: (didPop, result) async {
        // YoutubePlayer's nested PopScope handles this same back event.
        if (didPop ||
            _videoController?.value.fullScreenOption.enabled == true) {
          return;
        }
        if (backAction == BoardBackAction.closePanel) {
          _closeExplanationPanel();
          return;
        }
        if (backAction != BoardBackAction.confirmSession) return;
        final shouldPop = await showDialog<bool>(
          context: context,
          builder: _themedReaderDialog(
            (context) => AlertDialog(
              title: const Text('مغادرة الجلسة', textAlign: TextAlign.right),
              content: const Text(
                'هل أنت متأكد من مغادرة التسميع؟ سيتم إلغاء هذه الجلسة ولن يتم حفظ التقدم.',
                textAlign: TextAlign.right,
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('تراجع'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppPalette.of(context).danger,
                  ),
                  child: Text(
                    'نعم، مغادرة وإلغاء',
                    style: TextStyle(color: AppPalette.of(context).onAccent),
                  ),
                ),
              ],
            ),
          ),
        );
        if (shouldPop == true && context.mounted) {
          await _cancelSession();
        }
      },
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Scaffold(
            backgroundColor: const Color(0xFF0F171A),
            extendBodyBehindAppBar: _showDrawingTools,
            appBar: (_isToolsPanelOpen && !_showDrawingTools)
                ? _buildReaderAppBar(context)
                : null,
            body: _withTadabburCompetitionToolbar(
              Stack(
                key: _dockStackKey,
                children: [
                  // 1. ط§ظ„ط¹ظ…ظˆط¯ ط§ظ„ط±ط¦ظٹط³ظٹ ط§ظ„ظ…طھط¬ط§ظˆط¨ ظ„طµظپط­ط© ط§ظ„ظ…طµط­ظپ ظˆط§ظ„ط£ط¯ظˆط§طھ
                  _buildReaderColumn(
                    context,
                    isFullScreen,
                    reserveDock,
                    dockLayout,
                    mediaQuery,
                    shouldExpand,
                    directImageUrl,
                    directFallbackImageUrl,
                    showDragHandle,
                    handleOpacity,
                    currentMistakes,
                    trackingColor,
                    trackingLineHeight,
                    statusResult,
                  ),

                  if (!widget.sessionMode &&
                      _planProgressBadge?.remainingCount != null)
                    CompositedTransformFollower(
                      link: _practiceLayerLink,
                      targetAnchor: Alignment.topCenter,
                      followerAnchor: Alignment.bottomCenter,
                      offset: Offset(
                        _BoardViewerScreenState
                            ._planProgressBadgeHorizontalOffsetPx,
                        0,
                      ),
                      showWhenUnlinked: false,
                      child: _buildPlanProgressCount(),
                    ),

                  // ط£ط¯ظˆط§طھ ط§ظ„ظ…ط³ط§ط¹ط¯ ط§ظ„ط¹ط§ط¦ظ…ط© ط¹ظ†ط¯ ط·ظٹ ط´ط±ظٹط· ط§ظ„ط£ط¯طوط§طھ (B5.2)
                  if (!_isToolsPanelOpen &&
                      widget.sessionMode &&
                      widget.isAssistantMode &&
                      !_showDrawingTools &&
                      !_isEndingSession)
                    Positioned(
                      top: MediaQuery.of(context).padding.top + 8,
                      left: 16,
                      child: SafeArea(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Consumer<EvaluationProvider>(
                              builder: (context, evalProv, child) {
                                final lastMistake = evalProv.lastDraft;
                                if (lastMistake == null)
                                  return const SizedBox.shrink();
                                return _buildControlCircle(
                                  icon: Icons.undo,
                                  color: Colors.orangeAccent,
                                  tooltip: 'تراجع عن آخر خطأ',
                                  onPressed: () {
                                    evalProv.removeMistake(
                                      studentUid: widget.studentUid!,
                                      boardDocId: _activeBoard.id!,
                                      mistakeId: lastMistake.id,
                                    );
                                  },
                                );
                              },
                            ),
                            const SizedBox(width: 8),
                            _buildControlCircle(
                              icon: Icons.touch_app,
                              color: Colors.tealAccent,
                              tooltip: 'تفعيل الإخفاء',
                              onPressed: () =>
                                  setState(() => _showDrawingTools = true),
                            ),
                            const SizedBox(width: 8),
                            _buildControlCircle(
                              icon: Icons.cancel,
                              color: Colors.redAccent,
                              tooltip: 'إلغاء الجلسة',
                              onPressed: () => _confirmCancelSession(context),
                            ),
                            const SizedBox(width: 8),
                            _buildControlCircle(
                              icon: Icons.check_circle,
                              color: Colors.greenAccent,
                              tooltip: 'إنهاء واعتماد الجلسة',
                              onPressed: () => _endSession(),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // ط¯. ط§ظ„ط²ط± ط§ظ„ط¹ط§ط¦ظ… ظ„طھظˆط³ظٹط¹/ط·ظٹ ظ‚ط§ط¦ظ…ط© ط§ظ„ط£ظ„ظˆط§ط­
                  if (_isToolsPanelOpen && !widget.sessionMode)
                    Positioned(
                      left: 12,
                      top: 80,
                      child: GestureDetector(
                        onTap: () => setState(
                          () => _isBoardListExpanded = !_isBoardListExpanded,
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          width: _isBoardListExpanded ? 44 : 22,
                          height: _isBoardListExpanded ? 44 : 22,
                          decoration: BoxDecoration(
                            color: _isBoardListExpanded
                                ? Colors.teal
                                : (statusResult.status == BoardStatus.unread
                                      ? const Color(0xFF0A0F11)
                                      : boardStatusColor.withValues(
                                          alpha: 0.15,
                                        )),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _isBoardListExpanded
                                  ? Colors.tealAccent
                                  : boardStatusColor.withValues(alpha: 0.8),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: _isBoardListExpanded
                                    ? Colors.teal.withValues(alpha: 0.3)
                                    : boardStatusColor.withValues(alpha: 0.3),
                                blurRadius: 8,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: Center(
                            child: _isBoardListExpanded
                                ? Icon(
                                    Icons.close,
                                    color: Colors.white,
                                    size: _isBoardListExpanded ? 14 : 10,
                                  )
                                : Text(
                                    "${_activeBoard.boardId}",
                                    style: TextStyle(
                                      color:
                                          statusResult.status ==
                                              BoardStatus.unread
                                          ? Colors.tealAccent
                                          : boardStatusColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: _isBoardListExpanded ? 14 : 9,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),

                  // ظ‡ظ€. ط§ظ„ط¹ظ…ظˆط¯ ط§ظ„ط¹ط§ط¦ظ… ظ„ط£ط±ظ‚ط§ظ… ط§ظ„ط£ظ„ظˆط§ط­ (ط§ظ„طھظ†ظ‚ظ„ ط§ظ„ط³ط±ظٹط¹) - ظٹط·ظپظˆ ظپظˆظ‚ ط§ظ„ط¬ط§ظ†ط¨ ط§ظ„ط£ظٹط³ط± ظ„طµظپط­ط© ط§ظ„ظ…طµط­ظپ ظˆظٹط¯ط¹ظ… ط§ظ„طھظ…ط¯ط¯ ظˆط§ظ„ط·ظٹ
                  if (_isToolsPanelOpen) _buildBoardNumberList(),

                  // 3. ط§ظ„طھظ†ط¨ظٹظ‡ط§طھ ط§ظ„ظ…ظ†ط¨ط«ظ‚ط© ظˆط§ظ„ط·ط¨ظ‚ط§طھ ط§ظ„ط¥ط¶ط§ظپظٹط© ط§ظ„طھظٹ طھط؛ط·ظٹ ظƒط§ظ…ظ„ ط§ظ„ط´ط§ط´ط© ط¹ظ†ط¯ ط§ظ„ط­ط§ط¬ط©

                  // ط¥ظٹظ…ط§ط،ط© ط§ظ„طھظ…ط±ظٹط± ظ„طھط³ط¬ظٹظ„ ط§ظ„ظ‚ط±ط§ط،ط© ظ„ظ„ظ…ط³ط§ط¹ط¯
                  if (widget.isAssistantMode &&
                      widget.studentUid != null &&
                      !_showDrawingTools)
                    Positioned.fill(
                      child: GestureDetector(
                        onHorizontalDragEnd: (details) {
                          final velocity = details.primaryVelocity ?? 0;
                          if (velocity > 100) _incrementRead();
                        },
                        behavior: HitTestBehavior.translucent,
                        child: Container(),
                      ),
                    ),

                  // ظˆظ…ظٹط¶ ط®ط§ط·ظپ ط¹ظ†ط¯ ط²ظٹط§ط¯ط© ط§ظ„ط¹ط¯ط§ط¯ ط¨ظ†ط¬ط§ط­
                  if (_showReadFlash)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Container(
                          color: _isVocalReadFlash
                              ? Colors.green.withValues(alpha: 0.18)
                              : Colors.blueAccent.withValues(alpha: 0.18),
                          child: Center(
                            child: Icon(
                              _isVocalReadFlash ? Icons.mic : Icons.visibility,
                              color: _isVocalReadFlash
                                  ? Colors.greenAccent
                                  : Colors.lightBlueAccent,
                              size: 64,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // طھظ†ط¨ظٹظ‡ ط§ظ„ط³ط±ط¹ط© ط§ظ„ظ…ظپط±ط·ط© ط¹ظ†ط¯ ط§ظ„ط³ط­ط¨
                  if (_currentScale > 1.01)
                    Positioned(
                      top: 80,
                      left: 20,
                      child: GestureDetector(
                        onTap: _resetZoom,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.tealAccent,
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.zoom_in_map,
                                color: Colors.white,
                                size: 16,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${(_currentScale * 100).round()}%',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // ط¥ط´ط¹ط§ط± ط§ظ„ط·ط§ظ„ط¨ ط§ظ„ظ†ط´ط· ط¨ط¬ظ„ط³ط© ط§ظ„طھط³ظ…ظٹط¹
                  if (widget.sessionMode && !widget.isAssistantMode)
                    _buildActiveSessionNotice(context),

                  /*
          // ظ…ظ†ط²ظ„ظ‚ط§طھ ط§ظ„طھط­ظƒظ… ط¨ط­ط¬ظ… ظˆط´ظپط§ظپظٹط© ط§ظ„طھط¸ظ„ظٹظ„ (ظ„ظ„ظ…ط³ط§ط¹ط¯)
          if (false)
            Positioned(
              left: 10,
              top: 100,
              child: Container(
                width: 44,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A0F11).withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.circle, size: 14, color: Colors.white70),
                    const Text('حجم', style: TextStyle(fontSize: 8, color: Colors.white70)),
                    RotatedBox(
                      quarterTurns: 3,
                      child: SizedBox(
                        height: 100,
                        child: Slider(
                          value: _brushSize,
                          min: 2,
                          max: 20,
                          divisions: 9,
                          activeColor: _drawingColor,
                          onChanged: (value) => setState(() => _brushSize = value),
                        ),
                      ),
                    ),
                    const Divider(color: Colors.white24, height: 12),
                    const Icon(Icons.blur_on, size: 14, color: Colors.white70),
                    const Text('شدة', style: TextStyle(fontSize: 8, color: Colors.white70)),
                    RotatedBox(
                      quarterTurns: 3,
                      child: SizedBox(
                        height: 100,
                        child: Slider(
                          value: _blurIntensity,
                          min: 2,
                          max: 30,
                          divisions: 7,
                          activeColor: _drawingColor,
                          onChanged: (value) => setState(() => _blurIntensity = value),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          */

                  // ط´ط§ط´ط© ط§ظ„طھط¹طھظٹظ… ط¹ظ†ط¯ ط­ظپط¸ ظˆطھط®ط²ظٹظ† ط§ظ„ط¬ظ„ط³ط©
                  if (_isEndingSession && !_navigatingAway)
                    Positioned.fill(
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.75),
                        child: const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(
                                color: Colors.tealAccent,
                              ),
                              SizedBox(height: 16),
                              Text(
                                'جاري مراجعة التقييم ... انتظر قليلا',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // ط´ط§ط´ط© ط§ظ†طھط¸ط§ط± ط¯ط®ظˆظ„ ط§ظ„ط·ط§ظ„ط¨ (ظ„ط¬ظ„ط³ط§طھ ط§ظ„ظ…ظ†ط§ظپط³ط©)
                  if (_isWaitingForStudent)
                    Positioned.fill(
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.8),
                        child: const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(
                                color: Colors.tealAccent,
                              ),
                              SizedBox(height: 24),
                              Text(
                                'في انتظار الطالب',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'لم يدخل الطالب الغرفة بعد ...',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // ظˆط§ط¬ظ‡ط© ط§ظ„ظ‚ط±ط§ط،ط© ظ„ظ„طھط¯ط¨ط± (Tadabbur Overlay)
                  if (_activeBoard.tadabburText != null &&
                      _activeBoard.tadabburText!.isNotEmpty)
                    _buildTadabburReadingPanel(),

                  // ط´ط±ظٹط· ظ…ط´ط؛ظ„ ط´ط±ط­ ط§ظ„ظ„ظˆط­ (ظ…طµط؛ط± ط£ط³ظپظ„ ط§ظ„ط´ط§ط´ط© ط£ظˆ ظ…ظˆط³ط¹)
                  if (!_practicePageSize.isEmpty)
                    Positioned(
                      width: _practicePageSize.width,
                      height: _practicePageSize.height + practicePageTopInset,
                      child: CompositedTransformFollower(
                        link: _practiceLayerLink,
                        showWhenUnlinked: false,
                        targetAnchor: Alignment.topLeft,
                        followerAnchor: Alignment.topLeft,
                        offset: Offset(0, -practicePageTopInset),
                        child: MushafPracticeOverlay(
                          key: ValueKey(
                            _activeBoard.id ?? 'board-${_activeBoard.boardId}',
                          ),
                          toolbarHeight: practiceToolbarHeight,
                          pageTopInset: practicePageTopInset,
                          // Keep the page number clear: move the page-progress
                          // badge right and this 24 px control left of center.
                          openButtonCenterOffsetFromPageCenter: -48,
                          showOpenButton: !_showTadabbur,
                          pageNumber: _activeBoard.pageNumber,
                          enablePageWordValidation: _useMadina,
                          speechService: _speechService,
                          onCaptureChanged: _setPracticeOverlayCapture,
                        ),
                      ),
                    ),

                  if (_isToolsPanelOpen &&
                      (_isVideoInitialized || _isExplanationAudioInitialized))
                    _buildVideoPanel(context, mediaQuery),

                  //ط£ط²ط±ط§ط± ط§ظ„ط§ظ†طھظ‚ط§ظ„ ط§ظ„ظ…ط¨ط§ط´ط± ط¨ظٹظ† ط§ظ„ط£ظ„ظˆط§ط­ ط§ظ„ظ…طھطھط§ظ„ظٹط© ظپظٹ ظˆط¶ط¹ ط§ظ„ط¬ظ„ط³ط©
                  if ((_isToolsPanelOpen || _showDrawingTools) &&
                      widget.sessionMode &&
                      _allBoards.length > 1)
                    _buildSessionPageButtons(),

                  // Moved floating widgets to outer stack
                  Align(
                    alignment: Alignment.center,
                    child: ConfettiWidget(
                      confettiController: _confettiController,
                      blastDirectionality: BlastDirectionality.explosive,
                      shouldLoop: false,
                      colors: const [Colors.amber, Colors.green, Colors.blue],
                    ),
                  ),

                  if (_competitionEncouragementMessage != null)
                    _buildCompetitionEncouragementBanner(),

                  // Competition completion celebration overlay
                  if (_showCompletionCelebration) _buildCompletionCelebration(),

                  // 2. Floating Back Button when tools are closed
                  if (!_isToolsPanelOpen &&
                      widget.tadabburCompetitionContext == null &&
                      !widget.hideFloatingBackButton &&
                      !widget.sessionMode)
                    Positioned(
                      top: MediaQuery.of(context).padding.top + 10,
                      right: 16,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          icon: const Icon(
                            Icons.arrow_forward,
                            color: Colors.white,
                          ),
                          onPressed: () => Navigator.of(context).maybePop(),
                          tooltip: 'رجوع',
                        ),
                      ),
                    ),

                  // 2. Custom Floating Header for Highlighting Mode
                  if (_showDrawingTools &&
                      widget.sessionMode &&
                      widget.isAssistantMode)
                    _buildHighlightHeader(context),

                  // 3. Sliding Drag Handle at the bottom
                  if (widget.sessionMode && !_showDrawingTools)
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: GestureDetector(
                        onVerticalDragUpdate: (details) {
                          if (details.primaryDelta! > 2) {
                            _setToolsPanelOpen(false);
                          } else if (details.primaryDelta! < -2) {
                            _setToolsPanelOpen(true);
                          }
                        },
                        onTap: () {
                          _setToolsPanelOpen(!_isToolsPanelOpen);
                        },
                        child: Container(
                          height: 40,
                          color: Colors
                              .transparent, // ظ…ظ†ط·ظ‚ط© ظ†ظ‚ط± ط´ظپط§ظپط©
                          alignment: Alignment.center,
                          child: Container(
                            width: 50,
                            height: 5,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: const [
                                BoxShadow(color: Colors.black54, blurRadius: 4),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  if (_fingerYPercentage != null &&
                      (_remainingSeconds > 0 ||
                          widget.mode != AppMode.freeReading ||
                          widget.routineTitle != null))
                    _buildCountdownBubble(context),
                  // 3. ط¥ط±ط´ط§ط¯ ط§ظ„ظ…ط³ط§ط¹ط¯ ظ„ط§ط³طھط®ط¯ط§ظ… ط£ط¯ط§ط© ط§ظ„طھط¸ظ„ظٹظ„ (B5-R2 â€” five-second entry hint)
                  if (!_isToolsPanelOpen &&
                      widget.sessionMode &&
                      widget.isAssistantMode &&
                      !_showDrawingTools &&
                      _showHighlightHint)
                    _buildHighlightHint(context),
                  // 4. Session Communication Tools (Mic & Chat) - Floating Draggable Right
                  if (widget.sessionMode && widget.sessionId != null)
                    _buildSessionCommunicationTools(), // Builder
                  _buildFullscreenDockOverlay(),
                ],
              ),
            ),
          ),
          // Chat top-banner notification
          if (sessionTextChatEnabled &&
              widget.sessionMode &&
              _chatBannerVisible)
            _buildChatBanner(),
          if (isFullScreen) ...[
            if (_canShowNextButton)
              dockLayout.arrow(
                PulsingNavArrow(
                  isLeft: true,
                  label: 'التالي',
                  onTap: () {
                    if (_isPageSoundEnabled) {
                      _sfxPlayer.stop().then(
                        (_) =>
                            _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
                      );
                    }
                    _navigateToNextBoard();
                  },
                ),
              ),
            if (_canShowPreviousButton)
              dockLayout.arrow(
                PulsingNavArrow(
                  isLeft: false,
                  label: 'السابق',
                  onTap: () {
                    if (_isPageSoundEnabled) {
                      _sfxPlayer.stop().then(
                        (_) =>
                            _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
                      );
                    }
                    _navigateToPreviousBoard();
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }

  AppBar _buildReaderAppBar(BuildContext context) {
    return AppBar(
      foregroundColor: Colors.white,
      centerTitle: false,
      flexibleSpace: widget.sessionMode
          ? SafeArea(child: Center(child: _buildSessionTimer()))
          : null,
      toolbarHeight: 75,
      title: Padding(
        padding: const EdgeInsets.only(top: 15.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [],
        ),
      ),
      backgroundColor: const Color(0xFF0A0F11),
      elevation: 0,
      iconTheme: const IconThemeData(color: Colors.white),
      actions: [
        // These actions remain in the Mushaf navigation drawer
        // on phones; keeping them here as well crowds the reader
        // controls in narrow web and mobile layouts.
        if (MediaQuery.sizeOf(context).width >= 600) ...[
          IconButton(
            icon: const Icon(Icons.lightbulb, color: Colors.amber),
            tooltip: 'نصيحة الحفظ المتقن',
            onPressed: () => _showAdviceDialog(context),
          ),
          if (!widget.sessionMode)
            IconButton(
              icon: const Icon(Icons.cloud_download, color: Colors.tealAccent),
              tooltip: 'مدير التحميلات (Offline)',
              onPressed: () {
                showDialog(
                  context: context,
                  builder: _themedReaderDialog(
                    (ctx) => DownloadManagerDialog(
                      currentPage: _activeBoard.pageNumber ?? _currentPage,
                    ),
                  ),
                );
              },
            ),
        ],
        if (widget.studentUid != null &&
            (_isTilaawahMode ? _tilaawahReadCount : _readCount) > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.menu_book,
                  color: _isTilaawahMode
                      ? Colors.orangeAccent
                      : Colors.amberAccent,
                  size: 16,
                ),
                const SizedBox(width: 4),
                Text(
                  '${_isTilaawahMode ? _tilaawahReadCount : _readCount}',
                  style: TextStyle(
                    color: _isTilaawahMode
                        ? Colors.purpleAccent
                        : Colors.greenAccent,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),

        // ط²ط± ط®ظٹط§ط±ط§طھ ط§ظ„ط¬ظ„ط³ط© - ظ„ظ„ظ…ط³ط§ط¹ط¯ ظپظ‚ط·
        if (widget.sessionMode && widget.isAssistantMode && !_isEndingSession)
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white),
            tooltip: 'خيارات الجلسة',
            onSelected: (value) {
              if (value == 'end') {
                _endSession();
              } else if (value == 'cancel') {
                _confirmCancelSession(context);
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'end',
                child: Row(
                  children: [
                    Icon(Icons.check_circle, color: Colors.green),
                    SizedBox(width: 8),
                    Text('إنهاء واعتماد الجلسة'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'cancel',
                child: Row(
                  children: [
                    Icon(Icons.cancel, color: Colors.red),
                    SizedBox(width: 8),
                    Text('إلغاء الجلسة (بدون حفظ)'),
                  ],
                ),
              ),
            ],
          ),
        // ط²ط± ط§ظ„طھط¸ظ„ظٹظ„ - ظ„ظ„ظ…ط³ط§ط¹ط¯ ظپظ‚ط·
        if (widget.sessionMode && widget.isAssistantMode)
          IconButton(
            icon: Icon(
              Icons.touch_app,
              color: _showDrawingTools ? Colors.tealAccent : Colors.white70,
            ),
            tooltip: _showDrawingTools ? 'إخفاء الأداة' : 'تفعيل الإخفاء',
            onPressed: () {
              setState(() => _showDrawingTools = !_showDrawingTools);
            },
          ),
        /*
          // ط²ط± ط§ظ„طھط¨ط¯ظٹظ„ ط¨ظٹظ† ط§ظ„ط±ط³ظ… ظˆط§ظ„ظ†ظ‚ط± ط§ظ„ط°ظƒظٹ
          if (false)
            IconButton(
              icon: Icon(
                _useSmartObjects ? Icons.touch_app : Icons.gesture,
                color: Colors.amberAccent,
              ),
              tooltip: _useSmartObjects ? 'الانتقال للرسم الحر' : 'الانتقال للنقر الذكي',
              onPressed: () {
                setState(() => _useSmartObjects = !_useSmartObjects);
              },
            ),
          */
        // ط²ط± طھط±ط§ط¬ط¹ ط¹ظ† ط¢ط®ط± طھط¸ظ„ظٹظ„
        if (widget.sessionMode && widget.isAssistantMode && _showDrawingTools)
          Consumer<EvaluationProvider>(
            builder: (context, evalProv, child) {
              final lastMistake = evalProv.lastDraft;
              if (lastMistake == null) return const SizedBox.shrink();
              return IconButton(
                icon: const Icon(Icons.undo, color: Colors.orangeAccent),
                tooltip: 'تراجع عن آخر خطأ',
                onPressed: () {
                  evalProv.removeMistake(
                    studentUid: widget.studentUid!,
                    boardDocId: _activeBoard.id!,
                    mistakeId: lastMistake.id,
                  );
                },
              );
            },
          ),
      ],
    );
  }

  Positioned _buildReaderColumn(
    BuildContext context,
    bool isFullScreen,
    bool reserveDock,
    MushafDockLayout dockLayout,
    MediaQueryData mediaQuery,
    bool shouldExpand,
    String directImageUrl,
    String directFallbackImageUrl,
    bool showDragHandle,
    double handleOpacity,
    List<Mistake> currentMistakes,
    Color trackingColor,
    double trackingLineHeight,
    BoardStatusResult statusResult,
  ) {
    return Positioned.fill(
      child: Column(
        children: [
          // ط¹ظ†ط¯ ط·ظٹ ط´ط±ظٹط· ط§ظ„ط£ط¯ظˆط§طھ ظپظٹ ط¬ظ„ط³ط© ط§ظ„ظ…ط³ط§ط¹ط¯: طµظپ ظ…ط¤ظ‚طھ ط§ظ„ط¬ظ„ط³ط© ط§ظ„ظ…ط¯ظ…ط¬
          if (!_isToolsPanelOpen &&
              widget.sessionMode &&
              widget.isAssistantMode &&
              !_showDrawingTools)
            Row(children: [const SizedBox(width: 40), _buildSessionTimer()]),
          // ط­ط¬ط² ظ…ط³ط§ط­ط© ط¹ظ†ط§طµط± ط§ظ„طھط­ظƒظ… ط§ظ„ط¹ظ„ظˆظٹط© ط¹ظ†ط¯ ط·ظٹ ط´ط±ظٹط· ط§ظ„ط£ط¯ظˆط§طھ
          if (!_isToolsPanelOpen &&
              widget.tadabburCompetitionContext == null &&
              !_showDrawingTools &&
              !(widget.sessionMode && widget.isAssistantMode))
            SizedBox(
              height:
                  MediaQuery.of(context).padding.top +
                  ((widget.mode == AppMode.freeReading &&
                          widget.routineTitle == null)
                      ? 50
                      : 60),
            ),
          // أ. شريط أدوات عداد القراءة العلوي (أفقي وموفر للمساحة)
          if (!_showDrawingTools &&
              (widget.mode != AppMode.freeReading ||
                  widget.routineTitle != null) &&
              !(!_isToolsPanelOpen &&
                  widget.sessionMode &&
                  widget.isAssistantMode))
            _buildReadCounterBar(),

          _buildPageArea(
            isFullScreen,
            reserveDock,
            dockLayout,
            mediaQuery,
            shouldExpand,
            directImageUrl,
            directFallbackImageUrl,
            showDragHandle,
            handleOpacity,
            currentMistakes,
            trackingColor,
            trackingLineHeight,
            statusResult,
          ), // end Expanded
          // ط¬. ظ„ظˆط­ط© ط§ظ„طھط­ظƒظ… ط§ظ„ط³ظپظ„ظٹط© ط§ظ„ظ…ط¯ظ…ط¬ط© (ظ…ط¹ SafeArea ظ„طھط¬ظ†ط¨ طھط¯ط§ط®ظ„ظ‡ط§ ظ…ط¹ ط£ط²ط±ط§ط± ط§ظ„ظ‡ط§طھظپ)
          // Hidden while the Tadabbur video opened the tools for
          // itself: recitation controls are not wanted there.
          if (_isToolsPanelOpen &&
              !_showDrawingTools &&
              !_toolsOpenedForTadabbur)
            _buildToolsPanel(context),
        ],
      ),
    );
  }

  Container _buildReadCounterBar() {
    return Container(
      height: 55,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0F11),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // ط¹ط¯ط§ط¯ ط§ظ„طھظƒط±ط§ط± + ط²ط± ط§ظ„طھظپط±ظٹط؛
          if (!widget.sessionMode)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF162227),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.teal.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        "تكرار:",
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Silent reading count
                      Icon(
                        Icons.visibility,
                        color: _isTilaawahMode
                            ? Colors.orangeAccent
                            : Colors.blueAccent,
                        size: 14,
                      ),
                      const SizedBox(width: 2),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(scale: animation, child: child),
                        child: Text(
                          '${_isTilaawahMode ? _tilaawahReadCount : _silentReadCount}',
                          key: ValueKey<int>(
                            _isTilaawahMode
                                ? _tilaawahReadCount
                                : _silentReadCount,
                          ),
                          style: TextStyle(
                            color: _isTilaawahMode
                                ? Colors.orangeAccent
                                : Colors.blueAccent,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Vocal reading count
                      Icon(
                        Icons.mic,
                        color: _isTilaawahMode
                            ? Colors.purpleAccent
                            : Colors.greenAccent,
                        size: 14,
                      ),
                      const SizedBox(width: 2),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(scale: animation, child: child),
                        child: Text(
                          '${_isTilaawahMode ? _tilaawahVoiceCount : _vocalReadCount}',
                          key: ValueKey<int>(
                            _isTilaawahMode
                                ? _tilaawahVoiceCount
                                : _vocalReadCount,
                          ),
                          style: TextStyle(
                            color: _isTilaawahMode
                                ? Colors.purpleAccent
                                : Colors.greenAccent,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          if (!(widget.sessionMode && widget.isAssistantMode))
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ط³ط±ط¹ط© ط§ظ„طھظ„ط§ظˆط©
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF162227).withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        "سرعة:",
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: Colors.white54,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _buildPaceButton(RecitationPace.tarteel, "ت"),
                      const SizedBox(width: 4),
                      _buildPaceButton(RecitationPace.tadweer, "د"),
                      const SizedBox(width: 4),
                      _buildPaceButton(RecitationPace.hadr, "ح"),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Expanded _buildPageArea(
    bool isFullScreen,
    bool reserveDock,
    MushafDockLayout dockLayout,
    MediaQueryData mediaQuery,
    bool shouldExpand,
    String directImageUrl,
    String directFallbackImageUrl,
    bool showDragHandle,
    double handleOpacity,
    List<Mistake> currentMistakes,
    Color trackingColor,
    double trackingLineHeight,
    BoardStatusResult statusResult,
  ) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          /*
                      // ظ…ط¤ظ‚طھط§ظ‹ طھظ… ط¥ظٹظ‚ط§ظپ ط¹ط±ط¶ ط±ط³ط§ظ„ط© طھظپط§طµظٹظ„ ط§ظ„ط£ط®ط·ط§ط، ظ„ظ„ظˆط­ط©
                      final evalProv = context.read<EvaluationProvider>();
                      final allLoaded = evalProv.currentMistakes;
                      final mistakesForPage = allLoaded.where((m) => m.pageNumber == _currentPage).toList();
                      final otherPages = allLoaded.where((m) => m.pageNumber != _currentPage).toList();

      final msg = 'إجمالي الأخطاء المحملة بالصفحة: ${allLoaded.length}\nأخطاء تطابق صفحة $_currentPage: ${mistakesForPage.length}\nأخطاء مسجلة بصفحات أخرى: ${otherPages.length} (أرقامها: ${otherPages.map((e) => e.pageNumber).toSet().join(',')})';
                      AppNotice.show(context, SnackBar(
                        content: Text(msg, textDirection: TextDirection.rtl, style: const TextStyle(fontWeight: FontWeight.bold)),
                        duration: const Duration(seconds: 6),
                        backgroundColor: Colors.teal.shade800,
                      ));
                      */
        },
        child: Container(
          padding: isFullScreen
              ? EdgeInsets.only(
                  bottom: reserveDock
                      ? dockLayout.reserved
                      : dockLayout.band + 8,
                )
              : _showDrawingTools
              ? EdgeInsets.zero
              : EdgeInsets.symmetric(
                  vertical: mediaQuery.size.height < 750 ? 20 : 50,
                  horizontal: 4,
                ).copyWith(bottom: reserveDock ? dockLayout.reserved : null),
          child: Center(
            child: MushafPageSlot(
              expand: shouldExpand,
              builder: (bleedInset) => AspectRatio(
                key: _pageAreaKey,
                aspectRatio: 0.65,
                child: CompositedTransformTarget(
                  link: _practiceLayerLink,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(
                        isFullScreen ? 0 : 12,
                      ),
                      boxShadow: isFullScreen
                          ? const []
                          : [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.5),
                                blurRadius: 20,
                                spreadRadius: 2,
                              ),
                            ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        _lastTrackerConstraints = constraints;
                        _rememberPracticePageSize(constraints.biggest);
                        final double cornerSlotSize =
                            (constraints.maxWidth * 0.07).clamp(24.0, 36.0);
                        final double resumeHandSize =
                            (constraints.maxWidth * 0.06).clamp(18.0, 28.0);
                        // Center five 48 dp slots, normally starting at x = 48.
                        final marginOffset = isFullScreen
                            ? (constraints.maxWidth - 7 * 48) / 2
                            : 0.0;
                        return _buildPageLayers(
                          constraints,
                          directImageUrl,
                          directFallbackImageUrl,
                          bleedInset,
                          showDragHandle,
                          resumeHandSize,
                          handleOpacity,
                          currentMistakes,
                          context,
                          trackingColor,
                          trackingLineHeight,
                          cornerSlotSize,
                          statusResult,
                          isFullScreen,
                          marginOffset,
                        );
                      },
                    ),
                  ), // end Container
                ), // end CompositedTransformTarget
              ), // end AspectRatio
            ), // end MushafPageSlot
          ), // end Center
        ), // end Container
      ), // end GestureDetector
    );
  }

  Widget _buildPaceButton(RecitationPace pace, String shortcut) {
    final isSelected = _selectedPace == pace;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedPace = pace;
        });
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "${_getRequiredSecondsForActiveBoard(pace)} ث",
            style: TextStyle(
              fontSize: 8,
              fontWeight: FontWeight.bold,
              color: isSelected ? Colors.tealAccent : Colors.white54,
            ),
          ),
          const SizedBox(height: 2),
          Tooltip(
            message: pace.name,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected ? Colors.tealAccent : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? Colors.tealAccent : Colors.white24,
                  width: 1,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: Colors.tealAccent.withValues(alpha: 0.4),
                          blurRadius: 6,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Text(
                shortcut,
                style: TextStyle(
                  color: isSelected ? const Color(0xFF0F171A) : Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
