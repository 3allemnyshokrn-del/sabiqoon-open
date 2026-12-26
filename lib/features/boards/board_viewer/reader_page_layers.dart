// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// The layers drawn on the page itself.
extension _ReaderPageLayers on _BoardViewerScreenState {
  Stack _buildPageLayers(
    BoxConstraints constraints,
    String directImageUrl,
    String directFallbackImageUrl,
    double bleedInset,
    bool showDragHandle,
    double resumeHandSize,
    double handleOpacity,
    List<Mistake> currentMistakes,
    BuildContext context,
    Color trackingColor,
    double trackingLineHeight,
    double cornerSlotSize,
    BoardStatusResult statusResult,
    bool isFullScreen,
    double marginOffset,
  ) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _buildZoomablePage(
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
        ),
        if (!widget.sessionMode && widget.mode != null) ...[
          _buildRefreshCorner(constraints, cornerSlotSize),
          if (widget.mode == AppMode.planMemorization &&
              widget.categoryMap != null &&
              !_showDrawingTools &&
              !_isToolsPanelOpen) ...[
            _buildPlanCategoryBadge(cornerSlotSize),
          ],
          if (Env.tadabburAiEnabled)
            Positioned(
              top: 0,
              right: 0,
              child: TadabburFloatingButton(
                activeBoard: _activeBoard,
                isStatic: true,
                staticCornerSize: cornerSlotSize,
              ),
            ),
        ],
        if (_hasTadaburCrown || statusResult.status == BoardStatus.perfect)
          Positioned(
            top: cornerSlotSize + 4,
            left: 0,
            child: IgnorePointer(
              child: _BoardAchievementBadges(
                hasTadabburCrown: _hasTadaburCrown,
                isHafiz: statusResult.status == BoardStatus.perfect,
                size: cornerSlotSize,
              ),
            ),
          ),
        if (!isFullScreen) ...[
          Positioned(
            bottom: 0,
            left: 0,
            child: _canShowNextButton
                ? PageCurlButton(
                    isLeft: true,
                    label: 'التالي',
                    size: (constraints.maxWidth * 0.11).clamp(48.0, 64.0),
                    onTap: _navigateToNextBoard,
                  )
                : const SizedBox.shrink(),
          ),
          Positioned(
            bottom: 0,
            right: 0,
            child: _canShowPreviousButton
                ? PageCurlButton(
                    isLeft: false,
                    label: 'السابق',
                    size: (constraints.maxWidth * 0.11).clamp(48.0, 64.0),
                    onTap: _navigateToPreviousBoard,
                  )
                : const SizedBox.shrink(),
          ),
        ],
        Positioned(
          bottom: -8,
          left: 48 + marginOffset,
          child: IconButton(
            onPressed: () {
              setState(() {
                _isPageSoundEnabled = !_isPageSoundEnabled;
              });
            },
            icon: Icon(
              _isPageSoundEnabled ? Icons.volume_up : Icons.volume_off,
              size: 16,
              color: _isPageSoundEnabled ? Colors.teal : Colors.grey,
            ),
            tooltip: "صوت التقليب",
            padding: const EdgeInsets.all(8),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.85),
              shape: const CircleBorder(),
              shadowColor: Colors.black26,
              elevation: 2,
            ),
          ),
        ),
        if (!widget.sessionMode && !widget.isAssistantMode)
          _buildMicToggleButton(marginOffset, context),

        // ط²ط± ط§ط®طھظٹط§ط± ط§ظ„ظ‚ط§ط±ط¦ (طھظ„ط§ظˆط© ط§ظ„ظ„ظˆط­) - ظ…ظ„ط­ظ‚ ط¨ظˆط¶ط¹ ظ…ظ„ط، ط§ظ„ط´ط§ط´ط©
        // The ear is always shown: one tap starts voice tracking and
        // switches the microphone on.
        if (!widget.sessionMode && !widget.isAssistantMode)
          Positioned(
            bottom: -8,
            left: 240 + marginOffset,
            child: IconButton(
              tooltip: _voiceTrackingOn
                  ? 'إيقاف تتبع الخط بالصوت'
                  : 'تتبع الخط بالصوت',
              onPressed: () => _toggleVoiceTracking(),
              icon: Icon(
                _voiceTrackingOn ? Icons.graphic_eq : Icons.hearing,
                color: _voiceTrackingOn ? Colors.teal : Colors.grey.shade700,
              ),
              padding: const EdgeInsets.all(8),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                shape: const CircleBorder(),
                shadowColor: Colors.black26,
                elevation: 2,
              ),
            ),
          ),

        if (!widget.sessionMode &&
            !widget.isAssistantMode &&
            !_showDrawingTools)
          Positioned(
            bottom: -8,
            left: 144 + marginOffset,
            child: IconButton(
              onPressed: () {
                _showRecitersBottomSheet(showPlayerAfterSelection: true);
              },
              icon: const Icon(
                Icons.record_voice_over,
                size: 16,
                color: Colors.black54,
              ),
              tooltip: "تلاوة الصفحة",
              padding: const EdgeInsets.all(8),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                shape: const CircleBorder(),
                shadowColor: Colors.black26,
                elevation: 2,
              ),
            ),
          ),

        // ط²ط± ط§ظ„طھط¯ط¨ط± ط§ظ„طµظˆطھظٹ/ط§ظ„ظ‚ط±ط§ط¦ظٹ - ظ…ظ„ط­ظ‚ ط¨ظˆط¶ط¹ ظ…ظ„ط، ط§ظ„ط´ط§ط´ط©
        if (!widget.sessionMode &&
            !widget.isAssistantMode &&
            !_showDrawingTools &&
            _hasFullscreenTadabburResource)
          Positioned(
            bottom: -8,
            left: 192 + marginOffset,
            child: IconButton(
              onPressed: _isTadabburChooserBusy
                  ? null
                  : _showFullscreenTadabburChooser,
              icon: _isTadabburChooserBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.teal,
                      ),
                    )
                  : const Icon(
                      Icons.psychology_alt,
                      size: 16,
                      color: Colors.black54,
                    ),
              tooltip: _isTadabburChooserBusy
                  ? 'جارٍ التحقق من التدبر'
                  : 'التدبر',
              padding: const EdgeInsets.all(8),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                shape: const CircleBorder(),
                shadowColor: Colors.black26,
                elevation: 2,
              ),
            ),
          ),

        // ظ…ط¤ط´ط± ط§ظ„طµظˆطھ ط§ظ„ط±ط£ط³ظٹ (VU Meter) ظ„ظ„ظ…ط§ظٹظƒ
        if (!widget.sessionMode && !widget.isAssistantMode && _isMicEnabled)
          Positioned(
            left: 292 + marginOffset,
            bottom: -4,
            child: VerticalMicIndicatorWidget(
              soundLevel: _speechService.soundLevel,
              height: 40,
              width: 6,
              isListening: _voiceTrackingOn,
            ),
          ),
      ],
    );
  }

  Positioned _buildZoomablePage(
    BoxConstraints constraints,
    String directImageUrl,
    String directFallbackImageUrl,
    double bleedInset,
    bool showDragHandle,
    double resumeHandSize,
    double handleOpacity,
    List<Mistake> currentMistakes,
    BuildContext context,
    Color trackingColor,
    double trackingLineHeight,
  ) {
    return Positioned.fill(
      child: InteractiveViewer(
        transformationController: _transformationController,
        minScale: 1.0,
        maxScale: 4.0,
        panEnabled: !_isFlipping && !_practiceOverlayCapturesPage,
        scaleEnabled: !_isFlipping && !_practiceOverlayCapturesPage,
        onInteractionUpdate: (details) {
          final double scale = _transformationController.value
              .getMaxScaleOnAxis();
          if (scale != _currentScale) {
            setState(() {
              _currentScale = scale;
            });
          }
        },
        child: Listener(
          onPointerDown:
              (_showDrawingTools ||
                  _practiceOverlayCapturesPage ||
                  widget.isAssistantMode)
              ? null
              : (event) {
                  if (kDebugMode) _voiceDiagLastPointerAt = DateTime.now();
                  _activePointers++;
                  if (_activePointers == 1) {
                    _handleFingerTrackerStart(event.localPosition, constraints);
                  } else {
                    // ط¥ط°ط§ ظƒط§ظ† ظ‡ظ†ط§ظƒ ط£ظƒط«ط± ظ…ظ† ط¥طµط¨ط¹طŒ ظپظ‡ط°ط§ ظٹط¹ظ†ظٹ ط£ظ† ط§ظ„ظ…ط³طھط®ط¯ظ… ظٹط­ط§ظˆظ„ ط§ظ„طھظƒط¨ظٹط±
                    // ظٹط¬ط¨ ط¥ظٹظ‚ط§ظپ ط§ظ„طھطھط¨ط¹ ظپظˆط±ط§ظ‹
                    _resetDragVariables();
                  }
                },
          onPointerMove:
              (_showDrawingTools ||
                  _practiceOverlayCapturesPage ||
                  widget.isAssistantMode)
              ? null
              : (event) {
                  if (_activePointers == 1) {
                    _handleFingerTrackerUpdate(
                      event.localPosition,
                      constraints,
                    );
                  }
                },
          onPointerUp:
              (_showDrawingTools ||
                  _practiceOverlayCapturesPage ||
                  widget.isAssistantMode)
              ? null
              : (event) {
                  if (kDebugMode) _voiceDiagLastPointerAt = DateTime.now();
                  _activePointers--;
                  if (_activePointers == 0) {
                    _handleFingerTrackerEnd();
                  }
                },
          onPointerCancel:
              (_showDrawingTools ||
                  _practiceOverlayCapturesPage ||
                  widget.isAssistantMode)
              ? null
              : (event) {
                  if (kDebugMode) _voiceDiagLastPointerAt = DateTime.now();
                  _activePointers = 0;
                  _handleFingerTrackerEnd();
                },
          behavior: HitTestBehavior.opaque,
          child: Stack(
            children: [
              _buildPageImage(directImageUrl, directFallbackImageUrl),

              _buildPageGuides(
                constraints,
                bleedInset,
                showDragHandle,
                resumeHandSize,
                handleOpacity,
              ),

              _buildReadingSpotlight(),

              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: HeatmapOverlay(
                      mistakes: currentMistakes,
                      currentBoardId: _activeBoard.id ?? '',
                      currentBoardNumber: _activeBoard.boardId,
                      currentPageNumber: _activeBoard.pageNumber ?? 1,
                    ),
                  ),
                ),
              ),

              if (_showDrawingTools && !_useSmartObjects)
                Positioned.fill(
                  child: DrawingCanvas(
                    onDrawingComplete: (paths) {
                      context.read<EvaluationProvider>().addMistake(paths);
                    },
                    drawingColor: _drawingColor,
                    brushSize: _brushSize,
                    blurIntensity: _blurIntensity,
                  ),
                ),

              if (_showDrawingTools && _useSmartObjects)
                Positioned.fill(
                  child: InteractiveMistakeCanvas(
                    mistakes: currentMistakes,
                    studentUid: widget.studentUid,
                    boardDocId: _activeBoard.id,
                    sessionMode: widget.sessionMode,
                  ),
                ),

              if (_fingerYPercentage != null)
                _buildTrackedAreaShade(
                  constraints,
                  trackingColor,
                  handleOpacity,
                ),

              if (_fingerYPercentage != null)
                _buildTrackingLine(
                  constraints,
                  trackingLineHeight,
                  trackingColor,
                  handleOpacity,
                ),

              if (_educationalMessage != null && _educationalMessageY != null)
                _buildEducationalMessage(constraints),
            ],
          ),
        ),
      ),
    );
  }

  Positioned _buildPageImage(
    String directImageUrl,
    String directFallbackImageUrl,
  ) {
    return Positioned.fill(
      child: () {
        if (widget.sessionMode && !widget.isAssistantMode) {
          return Container(
            color: Colors.white,
            alignment: Alignment.center,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.teal.shade300, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.teal.withValues(alpha: 0.1),
                    blurRadius: 20,
                    spreadRadius: 5,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.mic, color: Colors.teal, size: 56),
                  const SizedBox(height: 16),
                  const Text(
                    "جاري التسميع...",
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Colors.teal,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    "الصفحة ${_activeBoard.pageNumber ?? _activeBoard.boardId}",
                    style: const TextStyle(fontSize: 16, color: Colors.teal),
                  ),
                ],
              ),
            ),
          );
        }
        return directImageUrl.isNotEmpty
            ? OfflineAwareImage(
                imageUrl: directImageUrl,
                fallbackUrl: directFallbackImageUrl,
              )
            : const Center(child: Text("لا توجد صورة"));
      }(),
    );
  }

  Positioned _buildPageGuides(
    BoxConstraints constraints,
    double bleedInset,
    bool showDragHandle,
    double resumeHandSize,
    double handleOpacity,
  ) {
    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, _) = _getPageBounds(pageNum);
    final List<Widget> guideChildren = [];

    if (!widget.sessionMode && _planProgressBadge != null) {
      guideChildren.add(
        Positioned(
          top: 4,
          left: 0,
          right: 0,
          child: Align(
            alignment: Alignment.topCenter,
            child: Transform.translate(
              offset: const Offset(
                _BoardViewerScreenState._planProgressBadgeHorizontalOffsetPx,
                0,
              ),
              child: _buildPlanProgressBadge(),
            ),
          ),
        ),
      );
    }

    final planBoardLabel = _activeBoardPlanLabel();
    if (planBoardLabel != null) {
      guideChildren.add(
        Positioned(
          top: 35,
          left: 0,
          right: 0,
          child: Align(
            alignment: Alignment.topCenter,
            child: _buildPlanBoardContextBadge(planBoardLabel),
          ),
        ),
      );
    }

    if (!_showDrawingTools &&
        !widget.isAssistantMode &&
        !widget.sessionMode &&
        _lastMaxPosition == null) {
      final double guideTop = constraints.maxHeight * (hTop / 100);

      guideChildren.add(
        Positioned(
          top: guideTop,
          right: bleedInset,
          child: IgnorePointer(
            child: SizedBox(width: 20, child: DragGuideIcon(showGuide: true)),
          ),
        ),
      );
    }

    if (showDragHandle &&
        _showFingerIndicator &&
        _lastMaxPosition != null &&
        !_showDrawingTools &&
        !widget.isAssistantMode &&
        !widget.sessionMode) {
      final double lineTop =
          constraints.maxHeight * (_lastMaxPosition! / 100) -
          _BoardViewerScreenState._greenLineFingerOffsetPx -
          2;
      final double fingerTop =
          (lineTop +
                  4 +
                  _BoardViewerScreenState._resumeHandTipGapPx -
                  _BoardViewerScreenState._resumeHandGlyphTopInsetPx)
              .clamp(0.0, constraints.maxHeight - resumeHandSize);
      guideChildren.add(
        Positioned(
          top: fingerTop,
          right: bleedInset,
          child: Icon(
            Icons.touch_app,
            color: Colors.white.withValues(alpha: handleOpacity),
            size: resumeHandSize,
            shadows: const [Shadow(color: Colors.black87, blurRadius: 2.0)],
          ),
        ),
      );
    }

    final bool isFullscreenPlanMemorization =
        !widget.sessionMode &&
        widget.competitionId == null &&
        widget.mode == AppMode.planMemorization;
    if (widget.categoryMap != null &&
        (widget.sessionMode ||
            (!_showDrawingTools &&
                !_isToolsPanelOpen &&
                _fingerYPercentage == null &&
                !isFullscreenPlanMemorization))) {
      final key = boardCompositeKey(_activeBoard.partId, _activeBoard.boardId);
      final category = widget.categoryMap![key];
      final isPlanOrSession =
          widget.mode == AppMode.planMemorization ||
          (widget.sessionMode && widget.categoryMap!.isNotEmpty);
      if (category != null && isPlanOrSession) {
        final double guideTop = constraints.maxHeight * (hTop / 100);
        final bool preTrackingGuideCollides =
            !widget.sessionMode &&
            !widget.isAssistantMode &&
            _lastMaxPosition == null &&
            guideTop < 54;
        if (!preTrackingGuideCollides) {
          final (
            String label,
            Color color,
            String semantics,
          ) = switch (category) {
            BoardCategory.newMemorization => (
              'ج',
              const Color(0xFF388E3C),
              'حفظ جديد',
            ),
            BoardCategory.review => ('م', const Color(0xFFFF8F00), 'مراجعة'),
            BoardCategory.nearReview => (
              'ق',
              const Color(0xFF3949AB),
              'مراجعة قريبة',
            ),
            BoardCategory.reinforcement => (
              'ت',
              const Color(0xFFD32F2F),
              'تثبيت',
            ),
          };
          guideChildren.add(
            Positioned(
              top: 36,
              right: bleedInset,
              child: IgnorePointer(
                child: Semantics(
                  label: semantics,
                  child: Container(
                    width: 20,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
      }
    }

    return Positioned.fill(child: Stack(children: guideChildren));
  }

  Positioned _buildReadingSpotlight() {
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraintsSpot) {
          double hTop = _activeBoard.activeHTop;
          double hLeft = _activeBoard.activeHLeft;
          double hWidth = _activeBoard.activeHWidth;
          double hHeight = _activeBoard.activeHHeight;
          return Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: constraintsSpot.maxHeight * (hTop / 100),
                child: Container(color: Colors.black.withValues(alpha: 0.75)),
              ),
              Positioned(
                top: constraintsSpot.maxHeight * ((hTop + hHeight) / 100),
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(color: Colors.black.withValues(alpha: 0.75)),
              ),
              Positioned(
                top: constraintsSpot.maxHeight * (hTop / 100),
                left: 0,
                width: constraintsSpot.maxWidth * (hLeft / 100),
                height: constraintsSpot.maxHeight * (hHeight / 100),
                child: Container(color: Colors.black.withValues(alpha: 0.75)),
              ),
              Positioned(
                top: constraintsSpot.maxHeight * (hTop / 100),
                left: constraintsSpot.maxWidth * ((hLeft + hWidth) / 100),
                right: 0,
                height: constraintsSpot.maxHeight * (hHeight / 100),
                child: Container(color: Colors.black.withValues(alpha: 0.75)),
              ),
              if (_isFlipping && _fromImageUrl != null)
                Positioned.fill(
                  child: PageFlipWidget(
                    animation: _pageFlip.animation,
                    alignment: _isFlipForward
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    clip: true,
                    getAngle: (v) =>
                        _isFlipForward ? -v * math.pi / 2 : v * math.pi / 2,
                    child: Container(
                      color: Colors.white,
                      child: OfflineAwareImage(
                        imageUrl: _fromImageUrl!,
                        fallbackUrl: _fromFallbackUrl ?? '',
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Positioned _buildTrackedAreaShade(
    BoxConstraints constraints,
    Color trackingColor,
    double handleOpacity,
  ) {
    final int? pageNum = _activeBoard.pageNumber;
    final double boardTop = (pageNum == 1 ? 30.0 : (pageNum == 2 ? 25.0 : 8.0));
    final double hLeft = _activeBoard.activeHLeft;
    final double hWidth = _activeBoard.activeHWidth;
    final double clampedY =
        (_fingerYPercentage! -
                ((_BoardViewerScreenState._greenLineFingerOffsetPx /
                        constraints.maxHeight) *
                    100))
            .clamp(boardTop, 100.0);
    return Positioned(
      top: constraints.maxHeight * (boardTop / 100),
      left: constraints.maxWidth * (hLeft / 100),
      width: constraints.maxWidth * (hWidth / 100),
      bottom: constraints.maxHeight * (1.0 - (clampedY / 100.0)),
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: trackingColor.withValues(
              alpha: (0.25 * (handleOpacity / 0.85)).clamp(0.05, 0.45),
            ),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
    );
  }

  Positioned _buildTrackingLine(
    BoxConstraints constraints,
    double trackingLineHeight,
    Color trackingColor,
    double handleOpacity,
  ) {
    final int? pageNum = _activeBoard.pageNumber;
    final double boardTop = (pageNum == 1 ? 30.0 : (pageNum == 2 ? 25.0 : 8.0));
    final double hLeft = _activeBoard.activeHLeft;
    final double hWidth = _activeBoard.activeHWidth;
    return Positioned(
      top:
          (constraints.maxHeight * (_fingerYPercentage! / 100) -
                  _BoardViewerScreenState._greenLineFingerOffsetPx)
              .clamp(
                constraints.maxHeight * (boardTop / 100),
                constraints.maxHeight,
              ) -
          trackingLineHeight / 2,
      left: constraints.maxWidth * (hLeft / 100),
      width: constraints.maxWidth * (hWidth / 100),
      child: IgnorePointer(
        child: Container(
          height: trackingLineHeight,
          decoration: BoxDecoration(
            color: trackingColor.withValues(
              alpha: (0.95 * (handleOpacity / 0.85)).clamp(0.2, 1.0),
            ),
            borderRadius: BorderRadius.circular(2),
            boxShadow: [
              BoxShadow(
                color: trackingColor.withValues(
                  alpha: (0.8 * (handleOpacity / 0.85)).clamp(0.15, 1.0),
                ),
                blurRadius: 10,
                spreadRadius: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Positioned _buildEducationalMessage(BoxConstraints constraints) {
    final double hLeft = _activeBoard.activeHLeft;
    final double hWidth = _activeBoard.activeHWidth;
    final double msgTop = _fingerYPercentage != null
        ? (constraints.maxHeight * (_fingerYPercentage! / 100) - 200).clamp(
            8.0,
            constraints.maxHeight - 120.0,
          )
        : constraints.maxHeight * 0.35;
    return Positioned(
      top: msgTop,
      left: constraints.maxWidth * (hLeft / 100),
      width: constraints.maxWidth * (hWidth / 100),
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.88),
            border: Border.all(
              color: Colors.amberAccent.withValues(alpha: 0.6),
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _educationalMessage!,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
              ),
              const SizedBox(height: 4),
              Icon(
                Icons.arrow_downward,
                color: Colors.amberAccent.withValues(alpha: 0.7),
                size: 14,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Builder _buildRefreshCorner(
    BoxConstraints constraints,
    double cornerSlotSize,
  ) {
    return Builder(
      builder: (context) {
        final refreshSize = constraints.maxWidth < 420 ? 20.0 : 24.0;
        return Positioned(
          top: 0,
          left: cornerSlotSize + 4,
          child: SizedBox(
            width: refreshSize,
            height: refreshSize,
            child: IconButton(
              onPressed: (_isRefreshingReaderPosition || _isFlipping)
                  ? null
                  : _refreshReaderPosition,
              tooltip: 'تحديث موضع القراءة',
              padding: EdgeInsets.zero,
              constraints: BoxConstraints.tightFor(
                width: refreshSize,
                height: refreshSize,
              ),
              style: IconButton.styleFrom(
                foregroundColor: Colors.tealAccent,
                backgroundColor: const Color(0xDD0F171A),
                side: BorderSide(
                  color: Colors.tealAccent.withValues(alpha: 0.55),
                ),
                shape: const CircleBorder(),
              ),
              icon: _isRefreshingReaderPosition
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.tealAccent,
                      ),
                    )
                  : const Icon(Icons.refresh_rounded, size: 17),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPlanCategoryBadge(double cornerSlotSize) {
    final key = boardCompositeKey(_activeBoard.partId, _activeBoard.boardId);
    final category = widget.categoryMap![key];
    if (category == null) return const SizedBox.shrink();
    final (String label, Color color, String semantics) = switch (category) {
      BoardCategory.newMemorization => (
        'ج',
        const Color(0xFF388E3C),
        'حفظ جديد',
      ),
      BoardCategory.review => ('م', const Color(0xFFFF8F00), 'مراجعة'),
      BoardCategory.nearReview => (
        'ق',
        const Color(0xFF3949AB),
        'مراجعة قريبة',
      ),
      BoardCategory.reinforcement => ('ت', const Color(0xFFD32F2F), 'تثبيت'),
    };
    // Top-right corner slot: the tadabbur heart button uses
    // it when enabled, so the letter moves left of it then.
    return Positioned(
      top: 0,
      right: Env.tadabburAiEnabled ? cornerSlotSize + 4 : 0,
      child: IgnorePointer(
        child: Semantics(
          label: semantics,
          child: Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.5),
            ),
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Positioned _buildMicToggleButton(double marginOffset, BuildContext context) {
    return Positioned(
      bottom: -8,
      left: 96 + marginOffset,
      child: IconButton(
        onPressed: () async {
          if (_voiceTrackingOn) _stopVoiceTracking();
          final enabling = !_isMicEnabled;
          if (!enabling) {
            await _speechService.cancelListening();
          } else {
            final initialized = await _speechService.init();
            if (!mounted) return;
            setState(() => _isMicEnabled = initialized);
          }
          if (!context.mounted) {
            return;
          }
          if (!enabling) {
            setState(() => _isMicEnabled = false);
          }
          AppNotice.show(
            context,
            SnackBar(
              content: Text(
                _isMicEnabled
                    ? 'تم تفعيل المايك (${!_isTilaawahMode ? 'تثبيت جهري' : 'تلاوة جهري'})'
                    : 'تم إيقاف المايك (${!_isTilaawahMode ? 'تثبيت بصري' : 'تلاوة بصري'})',
              ),
              duration: const Duration(seconds: 2),
              backgroundColor: _isMicEnabled ? Colors.green : Colors.grey[800],
            ),
          );
        },
        icon: Icon(
          _isMicEnabled ? Icons.mic : Icons.mic_off,
          size: 16,
          color: _isMicEnabled ? Colors.green : Colors.black54,
        ),
        tooltip: _isMicEnabled
            ? "إيقاف المايك (${!_isTilaawahMode ? 'تثبيت بصري' : 'تلاوة بصري'})"
            : "تفعيل المايك (${!_isTilaawahMode ? 'تثبيت جهري' : 'تلاوة جهري'})",
        padding: const EdgeInsets.all(8),
        style: IconButton.styleFrom(
          backgroundColor: Colors.white,
          shape: const CircleBorder(),
          shadowColor: Colors.black26,
          elevation: 2,
        ),
      ),
    );
  }
}
