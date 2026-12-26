// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Audio and video explanation of the page.
extension _ExplanationPlayback on _BoardViewerScreenState {
  Future<void> _playExplanation({
    required bool isYoutube,
    String? youtubeUrl,
    bool isTadabburVideo = false,
    bool keepFullscreenDock = false,
    int? fullscreenToken,
    _FullscreenAudioMode? fullscreenMode,
  }) async {
    if (_allBoards.isEmpty) return;

    final currentBoard = _allBoards[_currentIndex];
    _isTadabburVideoPlayback = isYoutube && isTadabburVideo;

    if (!keepFullscreenDock) {
      _fullscreenAudioMode = _FullscreenAudioMode.none;
    }

    // Stop any existing playback
    if (_isVideoInitialized) {
      _videoController?.pauseVideo();
    }
    if (_isExplanationAudioInitialized) {
      await _explanationAudioPlayer.stop();
      if (isTadabburVideo && (!mounted || !_showVideo)) return;
    }

    String mediaUrl = '';

    if (isYoutube) {
      mediaUrl =
          youtubeUrl ?? (QuranLibrary.appConfig?.youtubeExplanationUrl ?? '');
      _isAudioExplanation = false;
    } else {
      final pageToUse = currentBoard.pageNumber ?? _currentPage;
      mediaUrl = _explanationUrlForPage(pageToUse);
      _isAudioExplanation = true;
    }

    if (mediaUrl.isEmpty) {
      _isVideoInitialized = false;
      _isExplanationAudioInitialized = false;
      if (mounted && isTadabburVideo) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('لا يوجد رابط مادة تدبر متاح لهذه الصفحة.'),
          ),
        );
      }
      return;
    }

    if (_isAudioExplanation) {
      // Pause recitation if playing
      if (_isPlaying) {
        await _audioPlayer.pause();
        if (mounted) setState(() => _isPlaying = false);
      }

      if (mounted) setState(() => _isExplanationAudioLoading = true);

      // It's an audio explanation
      try {
        ap.Source source;
        final service = DownloadService();
        if (kIsWeb) {
          if (service.hasFileSync(mediaUrl)) {
            final bytes = await service.getLocalFileBytes(mediaUrl);
            source = ap.BytesSource(bytes!);
          } else {
            source = ap.UrlSource(mediaUrl);
          }
        } else {
          final localPath = service.getLocalFilePathSync(mediaUrl);
          if (localPath != null) {
            source = ap.DeviceFileSource(localPath);
          } else {
            source = ap.UrlSource(mediaUrl);
          }
        }
        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }
        await _explanationAudioPlayer.setSource(source);
        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }
        await _explanationAudioPlayer.setPlaybackRate(
          _explanationPlaybackSpeed,
        );
        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }

        if (!_isExplanationAudioInitialized) {
          _explanationAudioPlayer.onPlayerStateChanged.listen((state) {
            if (mounted) {
              setState(() {
                _isVideoPlaying = state == ap.PlayerState.playing;
              });
              if (state == ap.PlayerState.playing) {
                _videoCheckTimer ??= Timer.periodic(
                  const Duration(milliseconds: 100),
                  (_) => _checkAudioPosition(),
                );
              } else {
                _videoCheckTimer?.cancel();
                _videoCheckTimer = null;
              }
            }
          });

          _explanationAudioPlayer.onDurationChanged.listen((d) {
            if (mounted) setState(() => _explanationAudioDuration = d);
          });

          _explanationAudioPlayer.onPositionChanged.listen((p) {
            if (!mounted) return;
            setState(() => _explanationAudioPosition = p);

            if (!_isAutoSyncEnabled ||
                _activeBoard.tadabburText == null ||
                !_showTadabbur) {
              return;
            }

            final paragraphs = _tadabburParagraphs(_activeBoard.tadabburText!);
            if (paragraphs.isEmpty ||
                _explanationAudioDuration.inMilliseconds <= 0) {
              return;
            }

            final totalDurationMs = _explanationAudioDuration.inMilliseconds;
            final currentMs = p.inMilliseconds;
            final totalChars = paragraphs.fold<int>(
              0,
              (acc, paragraph) => acc + paragraph.length,
            );
            if (totalChars <= 0) return;

            int accumulatedChars = 0;
            int newIndex = paragraphs.length - 1;
            for (int i = 0; i < paragraphs.length; i++) {
              accumulatedChars += paragraphs[i].length;
              final targetMs =
                  (accumulatedChars / totalChars) * totalDurationMs;
              if (currentMs <= targetMs) {
                newIndex = i;
                break;
              }
            }

            _setActiveTadabburParagraph(
              newIndex,
              paragraphCount: paragraphs.length,
              scrollRatio: currentMs / totalDurationMs,
            );
          });

          _explanationAudioPlayer.onPlayerComplete.listen((_) async {
            if (mounted) {
              if (_isExplanationLooping) {
                final int token = _fullscreenAudioToken;
                final mode = _fullscreenAudioMode;
                await _explanationAudioPlayer.seek(Duration.zero);
                if (!_isFullscreenPlaybackCurrent(token, mode)) return;
                if (_fullscreenAudioMode == _FullscreenAudioMode.explanation) {
                  await _explanationAudioPlayer.setPlaybackRate(
                    _explanationPlaybackSpeed,
                  );
                  if (!_isFullscreenPlaybackCurrent(token, mode)) return;
                }
                await _explanationAudioPlayer.resume();
              } else {
                setState(() => _isVideoPlaying = false);
                _clearActiveTadabburParagraph();
                if (widget.tadabburCompetitionContext != null &&
                    _showTadabbur) {
                  setState(() => _currentTadabburQuestionIndex = 0);
                  _startTadabburQuestions();
                }
                _explanationAudioPlayer.seek(Duration.zero);
                if (_fullscreenAudioMode == _FullscreenAudioMode.explanation &&
                    _isFullscreenContinuous) {
                  _autoAdvanceFullscreen(_FullscreenAudioMode.explanation);
                }
              }
            }
          });
        }

        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }
        if (mounted) {
          setState(() {
            _isExplanationAudioInitialized = true;
          });
        }

        // If user cancelled loading, don't resume
        if (!_isExplanationAudioLoading) return;
        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }

        // Auto play when loaded
        await _explanationAudioPlayer.resume();
        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }
        if (mounted) {
          setState(() {
            _isVideoPlaying = true;
            _showVideo = true;
          });
        }
      } catch (e) {
        debugPrint('Error loading explanation audio: $e');
        if (mounted &&
            _isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text(
                'تعذر تحميل الشرح الصوتي. يرجى التأكد من الاتصال بالإنترنت.',
              ),
            ),
          );
        }
      } finally {
        if (mounted && _isFullscreenTokenCurrent(fullscreenToken)) {
          setState(() => _isExplanationAudioLoading = false);
        }
      }
    } else {
      // It's a YouTube video
      final videoId = YouTubeVideoUrl.videoId(mediaUrl) ?? '';
      if (videoId.isEmpty) {
        if (mounted) {
          if (isTadabburVideo) _closeExplanationPanel();
          AppNotice.show(
            context,
            const SnackBar(content: Text('رابط فيديو التدبر غير صالح.')),
          );
        }
        return;
      }

      // A player that left the screen reloads an empty page and drops the
      // commands sent before that, so every opening gets its own controller.
      _releaseVideoPlayer();
      final controller = YoutubePlayerController.fromVideoId(
        videoId: videoId,
        params: const YoutubePlayerParams(
          showControls: true,
          showFullscreenButton: true,
        ),
      );

      _videoController = controller;
      controller.listen((state) {
        if (_videoEnlargedLandscape &&
            _videoController == controller &&
            !controller.value.fullScreenOption.enabled) {
          _restoreVideoOrientation();
        }
        if (mounted && _videoController == controller) {
          // Note: YoutubePlayer state has its own PlayerState
          if (state.playerState == PlayerState.playing) {
            setState(() => _isVideoPlaying = true);
            _videoCheckTimer ??= Timer.periodic(
              const Duration(milliseconds: 100),
              (_) => _checkVideoPosition(),
            );
          } else {
            setState(() => _isVideoPlaying = false);
            _videoCheckTimer?.cancel();
            _videoCheckTimer = null;
            if (state.playerState == PlayerState.ended &&
                _isTadabburVideoPlayback) {
              _handleTadabburVideoEnded();
            }
          }
        }
      });
      if (!mounted) {
        controller.close();
        _videoController = null;
        return;
      }
      if (mounted) {
        setState(() {
          _isVideoInitialized = true;
        });
      }
    }
  }

  void _checkAudioPosition() async {
    if (!mounted || _isQuestionShowing) return;

    final position = await _explanationAudioPlayer.getCurrentPosition();
    final duration = await _explanationAudioPlayer.getDuration();
    if (position == null || !mounted) return;

    setState(() {
      _explanationAudioPosition = position;
      if (duration != null) {
        _explanationAudioDuration = duration;
      }
    });

    int currentSecond = position.inSeconds;
    if (currentSecond != _lastCheckedSecond) {
      _lastCheckedSecond = currentSecond;
      _checkQuestionsForAudio(currentSecond);
    }
  }

  Future<void> _startTadabburVideo(String videoUrl) async {
    if (videoUrl.trim().isEmpty) return;
    _loadMissingTadabburQuestions();
    _completedTadabburQuestionIndexes.clear();
    _tadabburCompetitionSelections.clear();
    _completedQuestionSeconds.clear();
    _tadabburQuestionQueue = null;
    _tadabburQuestionQueuePosition = 0;
    _currentTadabburQuestionIndex = 0;
    _lastCheckedSecond = -1;
    _didStartTadabburVideoEndQuestions = false;
    if (!mounted || _allBoards.isEmpty) return;
    // An enlarged-mode audio dock (page recitation) must release its page
    // before the video takes over, or it keeps playing with hidden controls.
    if (_fullscreenAudioMode != _FullscreenAudioMode.none) {
      await _closeFullscreenDock();
      if (!mounted) return;
    }
    // The competition toolbar and MushafScreen both follow the tools state.
    if (!_isToolsPanelOpen) _toolsOpenedForTadabbur = true;
    _setToolsPanelOpen(true);
    setState(() {
      _showVideo = true;
      _isVideoExpanded = true;
      _isAudioExplanation = false;
    });
    await _playExplanation(
      isYoutube: true,
      youtubeUrl: videoUrl,
      isTadabburVideo: true,
    );
  }

  void _releaseVideoPlayer() {
    _videoCheckTimer?.cancel();
    _videoCheckTimer = null;
    _videoDurationSeconds = 0;
    _lastVideoPosition = -1;
    _showVideoSpeeds = false;
    final controller = _videoController;
    if (controller == null) return;
    _videoController = null;
    _isVideoInitialized = false;
    _isVideoPlaying = false;
    if (controller.value.fullScreenOption.enabled) {
      controller.exitFullScreen(lock: false);
    }
    unawaited(controller.close());
  }

  void _closeExplanationPanel() {
    if (_fullscreenAudioMode == _FullscreenAudioMode.explanation) {
      unawaited(_closeFullscreenDock());
      return;
    }
    if (_isAudioExplanation) {
      _explanationAudioPlayer.pause();
    } else {
      _releaseVideoPlayer();
    }
    _restoreVideoOrientation();
    setState(() {
      _showVideo = false;
      _isVideoExpanded = false;
    });
    if (_toolsOpenedForTadabbur) {
      _toolsOpenedForTadabbur = false;
      _setToolsPanelOpen(false);
    }
  }

  String _speedLabel(double speed) =>
      '${speed == speed.roundToDouble() ? speed.toInt() : speed}x';

  Widget _videoSpeedButton() {
    return TextButton(
      onPressed: () => setState(() => _showVideoSpeeds = !_showVideoSpeeds),
      style: TextButton.styleFrom(
        foregroundColor: Colors.tealAccent,
        minimumSize: const Size(44, 40),
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      child: Tooltip(
        message: 'سرعة الفيديو',
        child: Text(
          _speedLabel(_videoController?.value.playbackRate ?? 1),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  /// The choices sit above the player, not over it: on the web the player takes
  /// every tap inside its own area.
  Widget _videoSpeedChoices() {
    final current = _videoController?.value.playbackRate ?? 1;
    return Padding(
      padding: const EdgeInsets.only(left: 8, right: 8, bottom: 6),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          textDirection: TextDirection.ltr,
          children: [
            for (final speed in _BoardViewerScreenState._videoSpeedSteps)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: ChoiceChip(
                  label: Text(_speedLabel(speed)),
                  selected: speed == current,
                  showCheckmark: false,
                  onSelected: (_) {
                    final controller = _videoController;
                    if (controller != null) {
                      unawaited(controller.setPlaybackRate(speed));
                    }
                    setState(() => _showVideoSpeeds = false);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _videoFrame(double height) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      height: _isVideoExpanded && !_isAudioExplanation ? height : 1.0,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
        child: OverflowBox(
          minHeight: 0,
          maxHeight: double.infinity,
          alignment: Alignment.topCenter,
          child: Center(
            child: SizedBox(
              height: height,
              width: _isTadabburVideoPlayback ? height * 9 / 16 : null,
              child:
                  !_isAudioExplanation &&
                      _isVideoInitialized &&
                      _videoController != null
                  ? YoutubePlayer(
                      key: GlobalObjectKey(_videoController!),
                      controller: _videoController!,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }

  /// Enlarges the video to full screen, as YouTube's button does: the phone
  /// turns to landscape and the player fills the screen. Turning back to
  /// portrait, the exit button, or the back button ends it.
  void _enlargeVideo() {
    final controller = _videoController;
    if (controller == null) return;
    _videoEnlargedLandscape = true;
    unawaited(
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]),
    );
    controller.enterFullScreen(lock: false);
  }

  /// Gives the phone its free rotation back once an enlarged video has ended.
  void _restoreVideoOrientation() {
    if (!_videoEnlargedLandscape) return;
    _videoEnlargedLandscape = false;
    unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
  }

  Future<void> _openTadabburReadingWithPreQuestions() async {
    if (!mounted) return;
    final proceed = await _showTadabburIntro();
    if (!proceed || !mounted) return;
    _loadMissingTadabburQuestions();
    _tadabburQuestionQueue = null;
    _tadabburQuestionQueuePosition = 0;
    if (mounted) {
      setState(() => _showTadabbur = true);
    }
  }
}
