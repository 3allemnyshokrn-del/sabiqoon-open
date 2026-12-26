// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Panels, notices and buttons that float above the page.
extension _ReaderOverlays on _BoardViewerScreenState {
  Positioned _buildActiveSessionNotice(BuildContext context) {
    return Positioned(
      top: 20,
      left: 0,
      right: 0,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.orange.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'جاري التسميع',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              if (_sessionSeconds >=
                  context
                          .read<AppConfigProvider>()
                          .settings
                          .studentAutoEndSessionTimeoutPerBoard *
                      (widget.requiredBoards?.isNotEmpty == true
                          ? widget.requiredBoards!.length
                          : 1)) ...[
                const SizedBox(width: 12),
                InkWell(
                  onTap: _endSession,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.redAccent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'إغلاق الجلسة',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Positioned _buildTadabburReadingPanel() {
    return Positioned.fill(
      top: 70, // ط£ط³ظپظ„ ط§ظ„ظ‡ظٹط¯ط±
      bottom: 100, // ط£ط¹ظ„ظ‰ ط´ط±ظٹط· ط§ظ„طھط­ظƒظ…
      child: Offstage(
        offstage: !_showTadabbur,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF121A1D).withValues(alpha: 0.98),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.orange.withValues(alpha: 0.4)),
            boxShadow: const [
              BoxShadow(
                blurRadius: 15,
                color: Colors.black87,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            children: [
              // ط´ط±ظٹط· ط§ظ„ط¹ظ†ظˆط§ظ† ظˆط£ط²ط±ط§ط± ط§ظ„طھط­ظƒظ… ط¨ط§ظ„ط®ط·
              _buildTadabburReadingHeader(),
              // ط§ظ„ظ†طµ
              Expanded(
                child: Scrollbar(
                  controller: _tadabburScrollController,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _tadabburScrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildTadabburContent(_activeBoard.tadabburText!),
                        const SizedBox(height: 20),
                        if (_activeBoard.effectiveTadabburQuestions.any(
                              (question) => question.isMandatory,
                            ) &&
                            (widget.tadabburCompetitionContext == null ||
                                _isAssignedBoard(_activeBoard)))
                          ElevatedButton.icon(
                            icon: const Icon(
                              Icons.workspace_premium,
                              color: Colors.amber,
                            ),
                            label: Text(
                              "قيم نفسك للحصول على تاج التدبر",
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal.shade800,
                              disabledBackgroundColor: Colors.teal.shade800
                                  .withValues(alpha: 0.65),
                              foregroundColor: Colors.white,
                              disabledForegroundColor: Colors.white70,
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _isQuestionShowing
                                ? null
                                : _startTadabburQuestions,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Container _buildTadabburReadingHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFF0A0F11),
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.menu_book, color: Colors.orangeAccent, size: 20),
                  SizedBox(width: 8),
                  Text(
                    "القراءة للتدبر",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: _isAiTadabburLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.amberAccent,
                        ),
                      )
                    : Icon(
                        _isAiTadabburReading
                            ? Icons.stop_circle_outlined
                            : Icons.auto_awesome,
                        color: _isAiTadabburReading
                            ? Colors.redAccent
                            : Colors.amberAccent,
                      ),
                style: IconButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(36, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _isAiTadabburLoading
                    ? null
                    : _toggleAiTadabburReading,
                tooltip: _isAiTadabburLoading
                    ? 'جاري تجهيز الصوت...'
                    : (_isAiTadabburReading
                          ? 'إيقاف قارئ الذكاء الاصطناعي'
                          : 'قارئ AI للشرح الرمادي'),
              ),
              PopupMenuButton<String>(
                tooltip: 'لغة الصوت',
                onSelected: _changeTadabburReadingLanguage,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'ar', child: Text('العربية')),
                  PopupMenuItem(value: 'en', child: Text('English')),
                ],
                child: Icon(
                  Icons.language,
                  color: _tadabburReadingLanguage == 'ar'
                      ? Colors.tealAccent
                      : Colors.white70,
                ),
              ),
              PopupMenuButton<String>(
                enabled:
                    _tadabburReadingService.supported &&
                    _tadabburReadingVoicesForLanguage.isNotEmpty,
                onOpened: () => unawaited(_refreshTadabburReadingVoices()),
                tooltip: _tadabburReadingVoicesForLanguage.isEmpty
                    ? 'لا توجد أصوات متاحة لهذه اللغة'
                    : 'اختيار صوت القارئ',
                onSelected: (value) =>
                    _selectTadabburReadingVoice(value.isEmpty ? null : value),
                itemBuilder: (_) => [
                  const PopupMenuItem<String>(value: '', child: Text('تلقائي')),
                  for (final voice in _tadabburReadingVoicesForLanguage)
                    PopupMenuItem<String>(
                      value: voice.name,
                      child: SizedBox(
                        width: 300,
                        child: Text(
                          voice.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
                child: Icon(
                  Icons.record_voice_over_outlined,
                  color: _effectiveTadabburReadingVoiceName == null
                      ? Colors.white70
                      : Colors.tealAccent,
                ),
              ),
              IconButton(
                icon: Icon(
                  _isTadabburReading
                      ? (_isTadabburReadingPaused
                            ? Icons.play_arrow
                            : Icons.pause)
                      : Icons.volume_up_outlined,
                  color: _isTadabburReading
                      ? Colors.tealAccent
                      : Colors.white70,
                ),
                style: IconButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(36, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _tadabburReadingService.supported
                    ? _toggleTadabburReading
                    : null,
                tooltip: _isTadabburReading
                    ? (_isTadabburReadingPaused
                          ? 'استئناف القراءة'
                          : 'إيقاف مؤقت')
                    : 'قراءة النص الرمادي صوتيًا',
              ),
              if (_isTadabburReading)
                IconButton(
                  icon: const Icon(
                    Icons.stop_circle_outlined,
                    color: Colors.redAccent,
                  ),
                  style: IconButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(36, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _stopTadabburReading,
                  tooltip: 'إيقاف القراءة',
                ),
              IconButton(
                icon: Icon(
                  _isAutoSyncEnabled
                      ? Icons.auto_awesome
                      : Icons.auto_awesome_outlined,
                  color: _isAutoSyncEnabled
                      ? Colors.tealAccent
                      : Colors.white54,
                ),
                style: IconButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(36, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _toggleTadabburAutoSync,
                tooltip: _isAutoSyncEnabled
                    ? "إيقاف التزامن التلقائي"
                    : "تفعيل التزامن التلقائي",
              ),
              IconButton(
                icon: const Icon(Icons.zoom_out, color: Colors.white70),
                style: IconButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(36, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  if (_tadabburFontSize > 14)
                    setState(() => _tadabburFontSize -= 2);
                },
                tooltip: "تصغير الخط",
              ),
              IconButton(
                icon: const Icon(Icons.zoom_in, color: Colors.white70),
                style: IconButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(36, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  if (_tadabburFontSize < 40)
                    setState(() => _tadabburFontSize += 2);
                },
                tooltip: "تكبير الخط",
              ),
              IconButton(
                icon: const Icon(Icons.cancel, color: Colors.redAccent),
                style: IconButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(36, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _closeTadabburOverlay,
                tooltip: "إغلاق",
              ),
            ],
          ),
        ],
      ),
    );
  }

  Positioned _buildVideoPanel(BuildContext context, MediaQueryData mediaQuery) {
    return Positioned(
      top: _isTadabburVideoPlayback ? 0 : null,
      bottom:
          120, // طھظ…ظˆط¶ط¹ ظپظˆظ‚ ط´ط±ظٹط· ط§ظ„ط£ظ„ظˆط§ط­ ط§ظ„ظ…طھطھط§ظ„ظٹط© ظˆط£ط¯ظˆط§طھ ط§ظ„طھط­ظƒظ…
      left: 16,
      right: 16,
      child: Offstage(
        offstage: !_showVideo,
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF162227).withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [
                BoxShadow(
                  blurRadius: 15,
                  color: Colors.black87,
                  offset: Offset(0, 5),
                ),
              ],
              border: Border.all(color: Colors.teal.withValues(alpha: 0.6)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ط´ط±ظٹط· ط§ظ„طھط­ظƒظ… ط§ظ„ظ…طµط؛ط±
                _buildVideoPanelControls(),

                if (_isAudioExplanation)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      height: 24, // Keep it compact
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.0,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6.0,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 14.0,
                          ),
                        ),
                        child: Slider(
                          value: _explanationAudioPosition.inSeconds
                              .toDouble()
                              .clamp(
                                0.0,
                                _explanationAudioDuration.inSeconds.toDouble(),
                              ),
                          min: 0.0,
                          max:
                              _explanationAudioDuration.inSeconds.toDouble() > 0
                              ? _explanationAudioDuration.inSeconds.toDouble()
                              : 1.0,
                          activeColor: Colors.tealAccent,
                          inactiveColor: Colors.white24,
                          onChanged: (val) {
                            _explanationAudioPlayer.seek(
                              Duration(seconds: val.toInt()),
                            );
                          },
                        ),
                      ),
                    ),
                  ),

                // ط§ظ„ظپظٹط¯ظٹظˆ ط§ظ„ظ…ط®ظپظٹ ط£ظˆ ط§ظ„ظ…ط¹ط±ظˆط¶
                if (_showVideoSpeeds && !_isAudioExplanation)
                  _videoSpeedChoices(),
                if (_isTadabburVideoPlayback)
                  Flexible(
                    child: LayoutBuilder(
                      builder: (_, bounds) => _videoFrame(
                        tadabburVideoHeight(bounds.maxWidth, bounds.maxHeight),
                      ),
                    ),
                  )
                else
                  _videoFrame((mediaQuery.size.width - 32) * 9 / 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Padding _buildVideoPanelControls() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                children: [
                  const Icon(
                    Icons.music_video,
                    color: Colors.tealAccent,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    "تدبر",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      fontSize: 13,
                    ),
                  ),
                  if (_isAudioExplanation)
                    Padding(
                      padding: const EdgeInsets.only(right: 8.0, left: 4.0),
                      child: Builder(
                        builder: (context) {
                          var remaining =
                              _explanationAudioDuration -
                              _explanationAudioPosition;
                          if (remaining.isNegative) remaining = Duration.zero;
                          final minutes = remaining.inMinutes
                              .remainder(60)
                              .toString()
                              .padLeft(2, '0');
                          final seconds = remaining.inSeconds
                              .remainder(60)
                              .toString()
                              .padLeft(2, '0');
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Text(
                                "$minutes:$seconds",
                                style: const TextStyle(
                                  color: Colors.amberAccent,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                                textDirection: TextDirection.ltr,
                              ),
                              Text(
                                "${_explanationAudioPosition.inSeconds}",
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                                textDirection: TextDirection.ltr,
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Loop Button (only for audio)
              if (_isAudioExplanation)
                IconButton(
                  icon: Icon(
                    Icons.repeat,
                    color: _isExplanationLooping
                        ? Colors.white
                        : Colors.tealAccent.withValues(alpha: 0.5),
                    size: 20,
                  ),
                  onPressed: () {
                    setState(() {
                      _isExplanationLooping = !_isExplanationLooping;
                    });
                  },
                  tooltip: "تكرار",
                ),

              // Speed Button (only for audio)
              if (_isAudioExplanation)
                InkWell(
                  onTap: () {
                    setState(() {
                      _explanationPlaybackSpeed = _nextSpeedStep(
                        _explanationPlaybackSpeed,
                      );
                      _explanationAudioPlayer.setPlaybackRate(
                        _explanationPlaybackSpeed,
                      );
                    });
                  },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.teal.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: Colors.teal.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      "${_explanationPlaybackSpeed}x",
                      style: const TextStyle(
                        color: Colors.tealAccent,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),

              if (!_isAudioExplanation) _videoSpeedButton(),

              // Play/Pause Button
              _isExplanationAudioLoading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12.0),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(Colors.tealAccent),
                        ),
                      ),
                    )
                  : IconButton(
                      icon: Icon(
                        _isVideoPlaying
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_fill,
                        color: Colors.tealAccent,
                        size: 28,
                      ),
                      onPressed: () {
                        if (_isVideoPlaying) {
                          if (_isAudioExplanation) {
                            _explanationAudioPlayer.pause();
                          } else {
                            _videoController?.pauseVideo();
                          }
                        } else {
                          if (_isPlaying) {
                            _audioPlayer.pause();
                            setState(() => _isPlaying = false);
                          }
                          if (_isAudioExplanation) {
                            _explanationAudioPlayer.resume();
                          } else {
                            _videoController?.playVideo();
                          }
                        }
                      },
                      tooltip: _isVideoPlaying ? "إيقاف مؤقت" : "تشغيل",
                    ),
              // Enlarge button, as on YouTube: the player's own full-screen mode.
              if (!_isAudioExplanation && !_isTadabburVideoPlayback)
                IconButton(
                  icon: const Icon(Icons.fullscreen, color: Colors.white),
                  onPressed: _enlargeVideo,
                  tooltip: "تكبير الفيديو",
                ),
              // Expand/Collapse Button
              IconButton(
                icon: Icon(
                  _isVideoExpanded
                      ? Icons.keyboard_arrow_down
                      : Icons.keyboard_arrow_up,
                  color: Colors.white,
                ),
                onPressed: () =>
                    setState(() => _isVideoExpanded = !_isVideoExpanded),
                tooltip: _isVideoExpanded ? "طي الفيديو" : "توسيع الفيديو",
              ),
              // Close Button
              IconButton(
                icon: const Icon(Icons.cancel, color: Colors.redAccent),
                onPressed: _closeExplanationPanel,
                tooltip: "إغلاق الشرح",
              ),
            ],
          ),
        ],
      ),
    );
  }

  Positioned _buildSessionPageButtons() {
    return Positioned(
      bottom: _showDrawingTools
          ? 6
          : 95, // طھظ…ظˆط¶ط¹ ظ…ط«ط§ظ„ظٹ ظپظˆظ‚ ط´ط±ظٹط· ط§ظ„طھط­ظƒظ… ط§ظ„ط³ظپظ„ظٹ ظ…ط¨ط§ط´ط±ط©
      left: 16,
      right: 16,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton.icon(
                onPressed: _canShowPreviousButton && !_isFlipping
                    ? () {
                        if (_isPageSoundEnabled) {
                          _sfxPlayer.stop().then(
                            (_) => _sfxPlayer.play(
                              AssetSource('audio/page-flip.mp3'),
                            ),
                          );
                        }
                        _navigateToPreviousBoard();
                      }
                    : null,
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text(
                  'السابق',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.teal.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.tealAccent.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  '${_currentIndex + 1} / ${_allBoards.length}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          ElevatedButton.icon(
            onPressed: _canShowNextButton && !_isFlipping
                ? () {
                    if (_isPageSoundEnabled) {
                      _sfxPlayer.stop().then(
                        (_) =>
                            _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
                      );
                    }
                    _navigateToNextBoard();
                  }
                : null,
            icon: const Icon(Icons.arrow_forward, size: 16),
            label: const Text(
              'التالي',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.teal,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
          ),
        ],
      ),
    );
  }

  Positioned _buildHighlightHeader(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(
              0xFF162227,
            ).withValues(alpha: 0.95), // ظ„ظˆظ† ظ‡ظˆظٹط© ط§ظ„طھط·ط¨ظٹظ‚
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.3)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // ط£ط²ط±ط§ط± ط§ظ„طھط­ظƒظ… ظپظٹ ط§ظ„ظٹظ…ظٹظ† (ظ„ط£ظ† ط§ظ„طھط·ط¨ظٹظ‚ RTL)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.cancel,
                      color: Colors.redAccent,
                      size: 20,
                    ),
                    tooltip: 'إلغاء الجلسة',
                    onPressed: () => _confirmCancelSession(context),
                    padding: const EdgeInsets.all(2),
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(
                      Icons.check_circle,
                      color: Colors.greenAccent,
                      size: 20,
                    ),
                    tooltip: 'إنهاء الجلسة',
                    onPressed: _endSession,
                    padding: const EdgeInsets.all(2),
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: Icon(
                      Icons.touch_app,
                      color: _showDrawingTools
                          ? Colors.tealAccent
                          : Colors.white70,
                      size: 20,
                    ),
                    tooltip: 'إخفاء الأداة',
                    onPressed: () => setState(() => _showDrawingTools = false),
                    padding: const EdgeInsets.all(2),
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 8),
                  Consumer<EvaluationProvider>(
                    builder: (context, evalProv, child) {
                      final lastMistake = evalProv.lastDraft;
                      if (lastMistake == null) return const SizedBox.shrink();
                      return IconButton(
                        icon: const Icon(
                          Icons.undo,
                          color: Colors.orangeAccent,
                          size: 20,
                        ),
                        tooltip: 'تراجع عن آخر خطأ',
                        onPressed: () {
                          evalProv.removeMistake(
                            studentUid: widget.studentUid!,
                            boardDocId: _activeBoard.id!,
                            mistakeId: lastMistake.id,
                          );
                        },
                        padding: const EdgeInsets.all(2),
                        constraints: const BoxConstraints(),
                      );
                    },
                  ),
                ],
              ),
              // ط§ظ„ظ†طµ ظ‡ظ†ط§ ظپظٹ ط§ظ„ظ…ظ†طھطµظپ
              if (_useSmartObjects)
                Expanded(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: _drawingColor.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _drawingColor.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.info_outline,
                            color: _drawingColor,
                            size: 12,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'لتحديد أخطاء الطالب، فعّل أداة الإخفاء',
                            style: TextStyle(
                              fontSize: 10,
                              color: _drawingColor,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // ط§ظ„ط¹ط¯ط§ط¯ ط§ظ„ط²ظ…ظ†ظٹ ظپظٹ ط§ظ„ظٹط³ط§ط±
              _buildSessionTimer(),
            ],
          ),
        ),
      ),
    );
  }

  Positioned _buildCountdownBubble(BuildContext context) {
    final double statusBarHt = MediaQuery.of(context).padding.top;
    final double bodyHt = MediaQuery.of(context).size.height - statusBarHt - 56;
    final double boardHt = bodyHt - 60;
    final double greenLineStackY =
        60 +
        (boardHt * (_fingerYPercentage! / 100) -
            _BoardViewerScreenState._greenLineFingerOffsetPx);
    const double countdownHt = 55;
    const double fourLineHt = 100;
    final double maxCountdownTop = greenLineStackY - fourLineHt - countdownHt;
    final double originalTop =
        statusBarHt +
        60 +
        (_fingerYPercentage! / 100) *
            (MediaQuery.of(context).size.height - statusBarHt - 160);
    final double minTop = statusBarHt + 60;
    final double safeMaxTop = maxCountdownTop > minTop
        ? maxCountdownTop
        : minTop;
    final double clampedTop = originalTop.clamp(minTop, safeMaxTop);
    return Positioned(
      left: 8,
      top: clampedTop,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 300),
        builder: (context, val, child) {
          return Opacity(
            opacity: val,
            child: Transform.translate(
              offset: Offset(0, -10 * (1 - val)),
              child: child,
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: _remainingSeconds > 0
                ? Colors.orange.withValues(alpha: 0.9)
                : (!_hasReachedBottom
                      ? Colors.blue.withValues(alpha: 0.9)
                      : Colors.green.withValues(alpha: 0.9)),
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 4,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _remainingSeconds > 0
                    ? Icons.timer
                    : (!_hasReachedBottom
                          ? Icons.arrow_downward
                          : Icons.check_circle),
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                _remainingSeconds > 0
                    ? 'تبقى $_remainingSeconds ثانية'
                    : (!_hasReachedBottom
                          ? 'أكمل القراءة لنهاية الصفحة'
                          : 'يمكنك إنهاء التلاوة الآن'),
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
    );
  }

  Positioned _buildHighlightHint(BuildContext context) {
    return Positioned(
      top: MediaQuery.of(context).padding.top + 60,
      right: 16,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 800),
        builder: (context, val, child) {
          return Opacity(
            opacity: val,
            child: Transform.translate(
              offset: Offset(0, 10 * (1 - val)),
              child: child,
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black87,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.tealAccent.withValues(alpha: 0.1),
                blurRadius: 10,
                spreadRadius: 2,
              ),
            ],
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'اضغط على أداة التظليل لتحديد مواضع الخطأ',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(width: 8),
              Icon(Icons.draw, color: Colors.tealAccent, size: 18),
              SizedBox(width: 8),
              Icon(Icons.arrow_upward, color: Colors.amberAccent, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
