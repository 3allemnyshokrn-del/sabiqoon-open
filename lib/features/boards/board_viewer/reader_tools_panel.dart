// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// The tools panel, its buttons and the page list.
extension _ReaderToolsPanel on _BoardViewerScreenState {
  Container _buildToolsPanel(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 85),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0F11),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 15,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        math.max(32.0, MediaQuery.of(context).padding.bottom + 16.0),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!(widget.sessionMode && widget.isAssistantMode) &&
              _showRecitationPlayer &&
              _audioDuration.inSeconds > 0)
            _buildRecitationProgressRow(),
          _buildToolsPanelButtons(),
        ],
      ),
    );
  }

  Padding _buildRecitationProgressRow() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: StreamBuilder<Duration>(
        stream: _audioPlayer.onPositionChanged,
        initialData: Duration.zero,
        builder: (context, snapshot) {
          final position = snapshot.data ?? Duration.zero;
          return Row(
            children: [
              Text(
                _formatDuration(position),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.0,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6.0,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14.0,
                    ),
                    activeTrackColor: Colors.tealAccent,
                    inactiveTrackColor: Colors.white24,
                    thumbColor: Colors.tealAccent,
                  ),
                  child: Slider(
                    min: 0.0,
                    max: _audioDuration.inSeconds.toDouble(),
                    value: position.inSeconds.toDouble().clamp(
                      0.0,
                      _audioDuration.inSeconds.toDouble(),
                    ),
                    onChanged: (val) {
                      _audioPlayer.seek(Duration(seconds: val.toInt()));
                    },
                  ),
                ),
              ),
              Text(
                _formatDuration(_audioDuration),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _changeSpeed,
                child: Container(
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
                    "${_playbackSpeed}x",
                    style: const TextStyle(
                      color: Colors.tealAccent,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _stopAudio,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.red.withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Icon(
                    Icons.close,
                    size: 16,
                    color: Colors.redAccent,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Wrap _buildToolsPanelButtons() {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 10,
      children: [
        // طھظ…طھ ط¥ط²ط§ظ„ط© ط²ط± "╪ح╪«┘╪د╪ة ╪د┘╪ز╪╕┘┘è┘" ط§ظ„ط¨ط±طھظ‚ط§ظ„ظٹ ظ„ط£ظ†ظ‡ طھظ… ط¯ظ…ط¬ظ‡ ظپظٹ ط§ظ„ط´ط±ظٹط· ط§ظ„ط¹ظ„ظˆظٹ ط§ظ„ط¹ط§ط¦ظ…
        if (!widget.sessionMode) ...[
          IconButton(
            onPressed: _toggleNormalContinuousPlayback,
            icon: Icon(
              _isContinuousPlay ? Icons.repeat : Icons.repeat_one,
              size: 18,
              color: _isContinuousPlay ? Colors.tealAccent : Colors.white54,
            ),
            tooltip: _isContinuousPlay
                ? "إيقاف التشغيل المتواصل"
                : "إعداد التشغيل المتواصل",
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            style: IconButton.styleFrom(
              backgroundColor: const Color(0xFF162227),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              side: BorderSide(
                color: _isContinuousPlay
                    ? Colors.tealAccent.withValues(alpha: 0.3)
                    : Colors.transparent,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton.icon(
                onPressed: _isAudioLoading ? null : _toggleAudio,
                icon: _isAudioLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.tealAccent,
                        ),
                      )
                    : Icon(
                        _isPlaying ? Icons.pause : Icons.play_arrow,
                        size: 16,
                      ),
                label: Text(
                  _isAudioLoading
                      ? "تحميل..."
                      : _isPlaying
                      ? "إيقاف"
                      : "تلاوة الصفحة",
                  style: const TextStyle(fontSize: 11),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF162227),
                  foregroundColor: Colors.tealAccent,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.horizontal(
                      right: Radius.circular(20),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
              ),
              Container(
                height: 36,
                width: 1,
                color: Colors.teal.withValues(alpha: 0.3),
              ),
              IconButton(
                onPressed: _showRecitersBottomSheet,
                icon: const Icon(
                  Icons.record_voice_over,
                  size: 16,
                  color: Colors.tealAccent,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFF162227),
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.horizontal(
                      left: Radius.circular(20),
                    ),
                  ),
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                tooltip: "تغيير القارئ",
              ),
            ],
          ),
          if (_activeBoard.tadabburText?.isNotEmpty == true &&
              !_isVideoPanelOpen)
            ElevatedButton.icon(
              onPressed: () {
                setState(() {
                  if (_showVideo && _isAudioExplanation) {
                    _showVideo = false;
                    _explanationAudioPlayer.pause();
                  } else if (_isExplanationAudioLoading) {
                    _isExplanationAudioLoading = false;
                    _explanationAudioPlayer.stop();
                  } else {
                    _isExplanationFlashing = false;
                    _playExplanation(isYoutube: false);
                  }
                });
              },
              icon: _isExplanationAudioLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: Colors.tealAccent,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.audio_file, size: 16),
              label: Text(
                _isExplanationAudioLoading
                    ? "تحميل..."
                    : (_showVideo && _isAudioExplanation)
                    ? "إخفاء الشرح"
                    : "شرح الصفحة",
                style: const TextStyle(fontSize: 11),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _isExplanationFlashing
                    ? Colors.redAccent
                    : const Color(0xFF162227),
                foregroundColor: _isExplanationFlashing
                    ? Colors.white
                    : Colors.tealAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
            ),
          if (_activeBoard.tadabburText?.isNotEmpty == true &&
              (QuranLibrary.appConfig?.youtubeExplanationUrl ?? '')
                  .isNotEmpty) ...[
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: () {
                if (_isVideoPanelOpen && _isTadabburVideoPlayback) {
                  _closeExplanationPanel();
                  return;
                }
                if (_isVideoPanelOpen) {
                  // Ordinary video: hide only, keep its expanded frame.
                  setState(() => _showVideo = false);
                  _videoController?.pauseVideo();
                  return;
                }
                setState(() {
                  _showVideo = true;
                  _isExplanationFlashing = false;
                  _playExplanation(isYoutube: true);
                });
              },
              icon: const Icon(Icons.video_library, size: 16),
              label: Text(
                (_showVideo && !_isAudioExplanation)
                    ? "إخفاء اليوتيوب"
                    : "شرح مرئي",
                style: const TextStyle(fontSize: 11),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF162227),
                foregroundColor: Colors.redAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
            ),
          ],
          if (_activeBoard.tadabburText != null &&
              _activeBoard.tadabburText!.isNotEmpty) ...[
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: () {
                if (_showTadabbur) {
                  _closeTadabburOverlay();
                } else {
                  _openTadabburReadingWithPreQuestions();
                }
              },
              icon: const Icon(Icons.menu_book, size: 16),
              label: Text(
                _showTadabbur ? "إخفاء التدبر" : "قراءة للتدبر",
                style: const TextStyle(fontSize: 11),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF162227),
                foregroundColor: Colors.orangeAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  AnimatedPositioned _buildBoardNumberList() {
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      left: _isBoardListExpanded ? 12 : -60,
      top: 135,
      bottom: 110,
      width: 44,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF0A0F11).withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              children: () {
                return _allBoards.asMap().entries.map((entry) {
                  final board = entry.value;
                  final navIndex = entry.key;
                  final isCurrent = navIndex == _currentIndex;

                  return GestureDetector(
                    onTap: navIndex >= 0 && !_isFlipping
                        ? () {
                            _stopDockOnManualNavigation();
                            _animateToBoard(navIndex);
                            if (_showVideo) {
                              _playExplanation(isYoutube: !_isAudioExplanation);
                            }
                          }
                        : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isCurrent
                            ? Colors.teal
                            : Colors.orange.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isCurrent ? Colors.tealAccent : Colors.orange,
                          width: isCurrent ? 2 : 1,
                        ),
                        boxShadow: isCurrent
                            ? [
                                BoxShadow(
                                  color: Colors.teal.withValues(alpha: 0.6),
                                  blurRadius: 6,
                                  spreadRadius: 1,
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        "${board.boardId}",
                        style: TextStyle(
                          color: isCurrent ? Colors.white : Colors.orange,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  );
                }).toList();
              }(),
            ),
          ),
        ),
      ),
    );
  }
}
