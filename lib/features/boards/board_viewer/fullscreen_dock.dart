// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// The full-screen dock and its speed control.
extension _FullscreenDock on _BoardViewerScreenState {
  Widget _buildFullscreenDock() {
    final bool isRecitation =
        _fullscreenAudioMode == _FullscreenAudioMode.recitation;
    final String title = isRecitation ? 'تلاوة الصفحة' : 'تدبر صوتي';
    final bool isLoading = isRecitation
        ? _isAudioLoading
        : _isExplanationAudioLoading;
    final bool isPlaying = isRecitation ? _isPlaying : _isVideoPlaying;
    final Duration duration = isRecitation
        ? _audioDuration
        : _explanationAudioDuration;
    final double speed = isRecitation
        ? _playbackSpeed
        : _explanationPlaybackSpeed;
    final bool looping = isRecitation
        ? _isRecitationLooping
        : _isExplanationLooping;
    final ap.AudioPlayer player = isRecitation
        ? _audioPlayer
        : _explanationAudioPlayer;
    final double maxSec = duration.inSeconds.toDouble();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0F11).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.teal.withValues(alpha: 0.5)),
      ),
      child: StreamBuilder<Duration>(
        stream: player.onPositionChanged,
        initialData: isRecitation ? Duration.zero : _explanationAudioPosition,
        builder: (context, snapshot) {
          final Duration position = snapshot.data ?? Duration.zero;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 14,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 5,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 10,
                    ),
                    activeTrackColor: Colors.tealAccent,
                    inactiveTrackColor: Colors.white24,
                    thumbColor: Colors.tealAccent,
                    overlayColor: Colors.tealAccent.withValues(alpha: 0.2),
                  ),
                  child: Slider(
                    value: position.inSeconds.toDouble().clamp(
                      0.0,
                      maxSec > 0 ? maxSec : 0.0,
                    ),
                    min: 0.0,
                    max: maxSec > 0 ? maxSec : 1.0,
                    onChanged: maxSec > 0
                        ? (val) {
                            player.seek(Duration(seconds: val.toInt()));
                          }
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(
                    isRecitation ? Icons.record_voice_over : Icons.headset,
                    color: Colors.tealAccent,
                    size: 14,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${_formatDuration(position)} / ${_formatDuration(duration)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 9,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: isLoading
                        ? null
                        : () {
                            if (isPlaying) {
                              player.pause();
                              setState(() {
                                if (isRecitation) {
                                  _isPlaying = false;
                                } else {
                                  _isVideoPlaying = false;
                                }
                              });
                            } else {
                              if (isRecitation) {
                                _audioPlayer.resume();
                                setState(() => _isPlaying = true);
                              } else {
                                _explanationAudioPlayer.resume();
                                setState(() => _isVideoPlaying = true);
                              }
                            }
                          },
                    icon: isLoading
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.tealAccent,
                            ),
                          )
                        : Icon(
                            isPlaying
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_fill,
                            color: Colors.tealAccent,
                            size: 22,
                          ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: isPlaying ? 'إيقاف مؤقت' : 'تشغيل',
                  ),
                  InkWell(
                    onTap: () {
                      if (isRecitation) {
                        _changeSpeed();
                      } else {
                        setState(() {
                          _explanationPlaybackSpeed = _nextSpeedStep(
                            _explanationPlaybackSpeed,
                          );
                          _explanationAudioPlayer.setPlaybackRate(
                            _explanationPlaybackSpeed,
                          );
                        });
                      }
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: Colors.teal.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        '${speed}x',
                        style: const TextStyle(
                          color: Colors.tealAccent,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  if (!isRecitation)
                    IconButton(
                      onPressed: () => _toggleFullscreenRepeat(isRecitation),
                      icon: Icon(
                        Icons.repeat,
                        size: 16,
                        color: looping
                            ? Colors.white
                            : Colors.tealAccent.withValues(alpha: 0.5),
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      visualDensity: VisualDensity.compact,
                      tooltip: 'تكرار التدبر الصوتي',
                    ),
                  IconButton(
                    onPressed: () => _toggleFullscreenContinuous(isRecitation),
                    icon: Icon(
                      isRecitation ? Icons.repeat : Icons.skip_next,
                      size: 16,
                      color: _isFullscreenContinuous
                          ? Colors.white
                          : Colors.tealAccent.withValues(alpha: 0.5),
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: isRecitation
                        ? (_isFullscreenContinuous
                              ? 'إيقاف التشغيل المتواصل'
                              : 'إعداد التشغيل المتواصل')
                        : 'التشغيل المتواصل للتدبر التالي',
                  ),
                  IconButton(
                    onPressed: _closeFullscreenDock,
                    icon: const Icon(
                      Icons.close,
                      size: 16,
                      color: Colors.redAccent,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'إغلاق المشغل',
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFullscreenDockOverlay() {
    if (widget.sessionMode ||
        _isToolsPanelOpen ||
        _showDrawingTools ||
        _fullscreenAudioMode == _FullscreenAudioMode.none) {
      return const SizedBox.shrink();
    }
    // The screen can shrink while the dock is open (rotation, split screen).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _fullscreenAudioMode == _FullscreenAudioMode.none ||
          _dockFitsBelowPage() != false) {
        return;
      }
      _closeFullscreenDock();
      _showDockSpaceWarning();
    });
    return MushafDockLayout(
      MediaQuery.paddingOf(context).bottom,
    ).overlay(_buildFullscreenDock());
  }

  void _playVideoAfterPlayerReturns() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _videoController?.playVideo();
      }
    });
  }

  double _nextSpeedStep(double current) {
    final index = _BoardViewerScreenState._audioSpeedSteps.indexOf(current);
    if (index < 0) return 1.25;
    return _BoardViewerScreenState._audioSpeedSteps[(index + 1) %
        _BoardViewerScreenState._audioSpeedSteps.length];
  }

  void _changeSpeed() {
    setState(() {
      _playbackSpeed = _nextSpeedStep(_playbackSpeed);
      _audioPlayer.setPlaybackRate(_playbackSpeed);
    });
  }
}
