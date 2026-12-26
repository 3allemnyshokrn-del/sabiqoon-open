// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Playback controlled from the full-screen dock.
extension _FullscreenPlayback on _BoardViewerScreenState {
  Future<void> _startFullscreenRecitation({
    bool isAutoAdvance = false,
    bool autoPlay = true,
  }) async {
    final int token = ++_fullscreenAudioToken;
    _dockSpaceWarningShown = false;
    if (mounted && _isFullscreenContinuous) {
      setState(() => _isRecitationLooping = false);
    }
    if (!await _preflightFullscreenSpace(token, isAutoAdvance: isAutoAdvance))
      return;
    // From here the open dock holds its own space; a failed or canceled start
    // gives the space back to the page.
    await _enqueueFullscreenOp(() async {
      try {
        await _runFullscreenRecitation(token, autoPlay);
      } finally {
        _releaseDockReservation(token);
      }
    });
  }

  Future<void> _runFullscreenRecitation(int token, bool autoPlay) async {
    if (!mounted) return;
    final selectedReciter = context.read<ReciterProvider>().selectedReciter;
    if (!_isFullscreenTokenCurrent(token)) return;
    await _resetFullscreenPlayback();
    if (!_isFullscreenTokenCurrent(token)) return;
    final String? directAudioUrl = await _resolveRecitationDirectUrl();
    if (!_isFullscreenTokenCurrent(token)) return;
    if (directAudioUrl == null) {
      if (mounted && _isFullscreenTokenCurrent(token)) {
        if (_fullscreenAudioMode != _FullscreenAudioMode.none) {
          setState(() {
            _fullscreenAudioMode = _FullscreenAudioMode.none;
            _showRecitationPlayer = false;
          });
        }
        AppNotice.show(
          context,
          const SnackBar(
            content: Text("تعذر العثور على رابط التلاوة الصوتية لهذه الصفحة"),
          ),
        );
      }
      return;
    }
    if (mounted) {
      setState(() {
        _fullscreenAudioMode = _FullscreenAudioMode.recitation;
        _showVideo = false;
        _isAudioExplanation = false;
        _showRecitationPlayer = true;
        _isPlaying = false;
        _isVideoPlaying = false;
        _isExplanationAudioLoading = false;
        _isAudioLoading = true;
      });
    }
    try {
      // Choosing a reciter opens and prepares the player, but waits for an
      // explicit play action before emitting audio.
      await _openRecitation(
        directAudioUrl,
        autoPlay: autoPlay,
        isCurrent: () => _isFullscreenPlaybackCurrent(
          token,
          _FullscreenAudioMode.recitation,
        ),
      );
      if (!_isFullscreenPlaybackCurrent(
        token,
        _FullscreenAudioMode.recitation,
      )) {
        return;
      }
      await _audioPlayer.setPlaybackRate(_playbackSpeed);
      if (!_isFullscreenPlaybackCurrent(
        token,
        _FullscreenAudioMode.recitation,
      )) {
        return;
      }
      if (mounted) setState(() => _isPlaying = autoPlay);
    } catch (e) {
      debugPrint("Fullscreen recitation audio error: $e");
      if (!_isFullscreenPlaybackCurrent(
        token,
        _FullscreenAudioMode.recitation,
      )) {
        return;
      }
      // محاولة تشغيل الصوت الافتراضي للمصحف في حال تعثر رابط القارئ المحدد
      if (selectedReciter != null) {
        try {
          final pageToUse = _activeBoard.pageNumber ?? _currentPage;
          final defaultAudioUrl = _convertToDirectLink(
            QuranLibrary.getAudioUrl(pageToUse),
          );
          if (defaultAudioUrl.isNotEmpty && defaultAudioUrl != directAudioUrl) {
            final service = DownloadService();
            ap.Source fallbackSource;
            if (kIsWeb) {
              if (service.hasFileSync(defaultAudioUrl)) {
                final bytes = await service.getLocalFileBytes(defaultAudioUrl);
                fallbackSource = ap.BytesSource(bytes!);
              } else {
                fallbackSource = ap.UrlSource(defaultAudioUrl);
              }
            } else {
              final localPath = service.getLocalFilePathSync(defaultAudioUrl);
              if (localPath != null) {
                fallbackSource = ap.DeviceFileSource(localPath);
              } else {
                fallbackSource = ap.UrlSource(defaultAudioUrl);
              }
            }
            if (!_isFullscreenPlaybackCurrent(
              token,
              _FullscreenAudioMode.recitation,
            )) {
              return;
            }
            if (autoPlay) {
              await _audioPlayer.play(fallbackSource);
            } else {
              await _audioPlayer.setSource(fallbackSource);
            }
            if (!_isFullscreenPlaybackCurrent(
              token,
              _FullscreenAudioMode.recitation,
            )) {
              return;
            }
            await _audioPlayer.setPlaybackRate(_playbackSpeed);
            if (mounted) {
              setState(() => _isPlaying = autoPlay);
              AppNotice.show(
                context,
                const SnackBar(
                  content: Text(
                    'تعذر تشغيل صوت القارئ المحدد، تم التبديل للصوت الافتراضي',
                  ),
                  duration: Duration(seconds: 3),
                ),
              );
            }
            return;
          }
        } catch (fallbackError) {
          debugPrint("Fallback recitation error: $fallbackError");
        }
      }

      if (!_isFullscreenPlaybackCurrent(
        token,
        _FullscreenAudioMode.recitation,
      )) {
        return;
      }
      if (mounted) {
        setState(() {
          _fullscreenAudioMode = _FullscreenAudioMode.none;
          _showRecitationPlayer = false;
        });
      }
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text(
              "تعذر تشغيل التلاوة الصوتية، يرجى التحقق من اتصال الإنترنت",
            ),
          ),
        );
      }
    } finally {
      if (mounted && _isFullscreenTokenCurrent(token)) {
        setState(() => _isAudioLoading = false);
      }
    }
  }

  Future<void> _startFullscreenExplanation({bool isAutoAdvance = false}) async {
    final int token = ++_fullscreenAudioToken;
    _dockSpaceWarningShown = false;
    if (mounted && _isFullscreenContinuous) {
      setState(() => _isExplanationLooping = false);
    }
    final hasAudio = await _hasAvailableFullscreenExplanationAudio();
    if (!hasAudio) {
      await _enqueueFullscreenOp(() async {
        if (!_isFullscreenTokenCurrent(token)) return;
        if (_fullscreenAudioMode != _FullscreenAudioMode.none) {
          await _resetFullscreenPlayback(clearMode: true);
        }
        if (!_isFullscreenTokenCurrent(token)) return;
        if (mounted && !isAutoAdvance) {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text('لم يتم إضافة التدبر بعد لهذه الصفحة'),
            ),
          );
        }
      });
      return;
    }
    if (!await _preflightFullscreenSpace(token, isAutoAdvance: isAutoAdvance))
      return;
    // From here the open dock holds its own space; a failed or canceled start
    // gives the space back to the page.
    await _enqueueFullscreenOp(() async {
      try {
        await _runFullscreenExplanation(token);
      } finally {
        _releaseDockReservation(token);
      }
    });
  }

  Future<void> _runFullscreenExplanation(int token) async {
    if (!_isFullscreenTokenCurrent(token)) return;
    await _resetFullscreenPlayback();
    if (!_isFullscreenTokenCurrent(token)) return;
    if (mounted) {
      setState(() {
        _fullscreenAudioMode = _FullscreenAudioMode.explanation;
        _isPlaying = false;
        _showRecitationPlayer = false;
        _isExplanationAudioLoading = false;
      });
    }
    await _playExplanation(
      isYoutube: false,
      keepFullscreenDock: true,
      fullscreenToken: token,
      fullscreenMode: _FullscreenAudioMode.explanation,
    );
  }

  Future<void> _closeFullscreenDock() async {
    _fullscreenAudioToken++;
    await _enqueueFullscreenOp(_closeFullscreenDockNow);
  }

  void _toggleFullscreenRepeat(bool isRecitation) {
    setState(() {
      if (isRecitation) {
        _isRecitationLooping = !_isRecitationLooping;
        if (_isRecitationLooping) {
          _isFullscreenContinuous = false;
        }
      } else {
        _isExplanationLooping = !_isExplanationLooping;
        if (_isExplanationLooping) {
          _isFullscreenContinuous = false;
        }
      }
    });
  }

  Future<void> _toggleFullscreenContinuous(bool isRecitation) async {
    if (isRecitation) {
      if (_isFullscreenContinuous) {
        if (mounted) setState(() => _isFullscreenContinuous = false);
      } else {
        await _configureContinuousPlayback(forFullscreenRecitation: true);
      }
      return;
    }

    setState(() {
      _isFullscreenContinuous = !_isFullscreenContinuous;
      if (_isFullscreenContinuous) {
        if (isRecitation) {
          _isRecitationLooping = false;
        } else {
          _isExplanationLooping = false;
        }
      }
    });
  }

  // Idempotent fullscreen playback reset: stops both players, pauses the
  // video, and clears the loading flags. With clearMode it also removes the
  // dock/mode state. Safe to call from the serialized queue or terminal paths.
  Future<void> _resetFullscreenPlayback({bool clearMode = false}) async {
    try {
      await _audioPlayer.stop();
      await _explanationAudioPlayer.stop();
    } catch (e) {
      debugPrint("Error resetting fullscreen audio: $e");
    }
    _videoController?.pauseVideo();
    if (!mounted) return;
    setState(() {
      _isAudioLoading = false;
      _isExplanationAudioLoading = false;
      if (clearMode) {
        _fullscreenAudioMode = _FullscreenAudioMode.none;
        _isPlaying = false;
        _isVideoPlaying = false;
        _showVideo = false;
        _showRecitationPlayer = false;
        _isAudioExplanation = false;
      }
    });
  }

  // Preflight the exact dock geometry before any fullscreen source/play
  // operation is enqueued. If the page is not yet laid out, defer the start
  // decision until after layout. On insufficient space, leaves both players
  // stopped, mode none, and no dock, and shows the established feedback.
  Future<bool> _preflightFullscreenSpace(
    int token, {
    bool isAutoAdvance = false,
  }) async {
    // An outdated start must not replace the reservation of a newer one.
    if (!_isFullscreenTokenCurrent(token)) return false;
    final alreadyReserved = _isDockReserved;
    setState(() => _dockReservation.request(token));
    if (!isAutoAdvance || !alreadyReserved) {
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!_isFullscreenTokenCurrent(token)) {
      _releaseDockReservation(token);
      return false;
    }
    if (!mounted) return false;
    if (_dockFitsBelowPage() ?? false) return true;
    _releaseDockReservation(token);
    if (!_dockSpaceWarningShown) {
      if (_fullscreenAudioMode != _FullscreenAudioMode.none) {
        _closeFullscreenDock();
      }
      _showDockSpaceWarning();
    }
    return false;
  }

  // Null while the page is not laid out yet.
  bool? _dockFitsBelowPage() {
    final page = _pageAreaKey.currentContext?.findRenderObject() as RenderBox?;
    final stack =
        _dockStackKey.currentContext?.findRenderObject() as RenderBox?;
    if (page == null || !page.hasSize || stack == null || !stack.hasSize) {
      return null;
    }
    return MushafDockLayout(MediaQuery.paddingOf(context).bottom).fits(
      pageHeight: page.size.height,
      pageBottom: page
          .localToGlobal(Offset(0, page.size.height), ancestor: stack)
          .dy,
      stackHeight: stack.size.height,
    );
  }

  void _showDockSpaceWarning() {
    if (_dockSpaceWarningShown) return;
    _dockSpaceWarningShown = true;
    AppNotice.show(
      context,
      const SnackBar(
        content: Text('مساحة الشاشة غير كافية لعرض المشغل أسفل الصفحة.'),
      ),
    );
  }

  void _releaseDockReservation(int token) {
    if (mounted) setState(() => _dockReservation.release(token));
  }

  bool _isFullscreenTokenCurrent(int? token) {
    if (token == null) return true;
    return mounted && token == _fullscreenAudioToken;
  }

  bool _isFullscreenPlaybackCurrent(int? token, _FullscreenAudioMode? mode) {
    if (token == null || mode == null) return true;
    return mounted &&
        token == _fullscreenAudioToken &&
        _fullscreenAudioMode == mode;
  }

  Future<void> _enqueueFullscreenOp(Future<void> Function() action) {
    final Future<void> future = _fullscreenOpTail.then((_) async {
      try {
        await action();
      } catch (e) {
        debugPrint('Fullscreen audio op error: $e');
      }
    });
    _fullscreenOpTail = future;
    return future;
  }

  void _stopDockOnManualNavigation() {
    // Invalidate every pending or active fullscreen intent, even one that has
    // not yet claimed its mode, so a queued start can never resolve against the
    // newly navigated board after the user explicitly navigated away.
    _fullscreenAudioToken++;
    if (_fullscreenAudioMode != _FullscreenAudioMode.none) {
      _closeFullscreenDock();
    }
  }

  Future<void> _autoAdvanceFullscreen(_FullscreenAudioMode mode) async {
    final int token = ++_fullscreenAudioToken;
    int targetIndex;

    if (mode == _FullscreenAudioMode.recitation &&
        _isFullscreenContinuous &&
        _usesScheduledPlanPlayback) {
      final targetBoard = _nextScheduledPlanPlaybackBoard();
      if (targetBoard == null) {
        await _closeFullscreenDock();
        return;
      }
      final navigated = await _navigateToPlanPlaybackBoard(
        targetBoard,
        fullscreenToken: token,
      );
      if (!mounted || !navigated) return;
      if (token != _fullscreenAudioToken ||
          _fullscreenAudioMode != mode ||
          !_isSameBoard(_activeBoard, targetBoard)) {
        return;
      }
      await WidgetsBinding.instance.endOfFrame;
      if (token != _fullscreenAudioToken) return;
      _startFullscreenRecitation(isAutoAdvance: true);
      return;
    }

    if (mode == _FullscreenAudioMode.recitation &&
        _continuousPlaybackSettings != null &&
        _isFullscreenContinuous) {
      final reachedEnd = _currentIndex >= _continuousPlaybackEndIndex;
      if (reachedEnd) {
        if (!_consumeContinuousCycle()) {
          await _closeFullscreenDock();
          return;
        }
        targetIndex = _continuousPlaybackStartIndex;
      } else {
        targetIndex = _currentIndex + 1;
      }
    } else {
      if (_currentIndex >= _allBoards.length - 1) {
        await _closeFullscreenDock();
        return;
      }
      targetIndex = _currentIndex + 1;
    }

    await _navigateToContinuousIndex(targetIndex);
    if (!mounted) return;
    if (token != _fullscreenAudioToken) return;
    if (_fullscreenAudioMode != mode) return;
    if (_currentIndex != targetIndex) return;

    // Explicitly wait for layout frame completion so the dock space logic isn't racing the flip.
    await WidgetsBinding.instance.endOfFrame;
    if (token != _fullscreenAudioToken) return;

    if (mode == _FullscreenAudioMode.recitation) {
      _startFullscreenRecitation(isAutoAdvance: true);
    } else {
      _startFullscreenExplanation(isAutoAdvance: true);
    }
  }

  Board? _nextScheduledPlanPlaybackBoard() {
    final boards = _continuousPlanPlaybackBoards.isNotEmpty
        ? _continuousPlanPlaybackBoards
        : _scheduledPlanPlaybackBoards;
    if (boards.isEmpty) return null;

    final currentIndex = boards.indexWhere(
      (board) => _isSameBoard(board, _activeBoard),
    );
    if (currentIndex < 0) {
      return nextPlanBoardAfter(
        orderedBoards: boards,
        currentBoard: _activeBoard,
        orderedRouteParts: _continuousPlanPlaybackRouteParts.isNotEmpty
            ? _continuousPlanPlaybackRouteParts
            : _planRoutePartOrder(_planForProgressBadge),
      );
    }
    if (currentIndex < boards.length - 1) return boards[currentIndex + 1];
    return _consumeContinuousCycle() ? boards.first : null;
  }

  Future<bool> _navigateToPlanPlaybackBoard(
    Board targetBoard, {
    int? fullscreenToken,
  }) async {
    if (!mounted || _allBoards.isEmpty) return false;
    if (fullscreenToken != null &&
        !_isFullscreenTokenCurrent(fullscreenToken)) {
      return false;
    }

    final currentPartIndex = _allBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (currentPartIndex >= 0) {
      await _navigateToContinuousIndex(currentPartIndex);
      return mounted &&
          (fullscreenToken == null ||
              _isFullscreenTokenCurrent(fullscreenToken)) &&
          _isSameBoard(_activeBoard, targetBoard);
    }

    List<Board> targetPartBoards;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('boards')
          .where('partId', isEqualTo: targetBoard.partId)
          .get();
      targetPartBoards = snapshot.docs
          .map((doc) => Board.fromFirestore(doc.id, doc.data()))
          .toList();
    } catch (error) {
      debugPrint('Failed to load plan playback part: $error');
      targetPartBoards = _contextualPlanBoardsInRouteOrder
          .where((board) => board.partId == targetBoard.partId)
          .toList();
    }
    if (!mounted ||
        (fullscreenToken != null &&
            !_isFullscreenTokenCurrent(fullscreenToken))) {
      return false;
    }

    targetPartBoards.sort((a, b) => a.boardId.compareTo(b.boardId));
    if (!targetPartBoards.any((board) => _isSameBoard(board, targetBoard))) {
      targetPartBoards.add(targetBoard);
      targetPartBoards.sort((a, b) => a.boardId.compareTo(b.boardId));
    }

    final targetIndex = targetPartBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (targetIndex < 0) return false;
    await _animateToBoard(targetIndex, targetBoards: targetPartBoards);
    return mounted &&
        (fullscreenToken == null ||
            _isFullscreenTokenCurrent(fullscreenToken)) &&
        _isSameBoard(_activeBoard, targetBoard);
  }

  bool? _knownFullscreenAudio(String url) {
    if (url.isEmpty) return false;
    if (widget.tadabburCompetitionContext != null ||
        DownloadService().hasFileSync(url)) {
      return true;
    }
    return _explanationAvailabilityCache[url];
  }

  Future<bool> _hasAvailableFullscreenExplanationAudio([
    String? selectedUrl,
  ]) async {
    final url =
        selectedUrl ??
        _explanationUrlForPage(_activeBoard.pageNumber ?? _currentPage);
    final known = _knownFullscreenAudio(url);
    if (known != null) return known;
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final client = http.Client();
    try {
      final status = await probeTadabburAudioHeaders(client, uri);
      final isAvailable = status >= 200 && status < 400;
      if (isAvailable || status == 404 || status == 410) {
        _explanationAvailabilityCache[url] = isAvailable;
      }
      return isAvailable;
    } catch (_) {
      // A transient network/CORS failure must not permanently hide a valid
      // explanation; the next chooser opening will retry the probe.
      return false;
    } finally {
      client.close();
    }
  }

  bool get _hasFullscreenTadabburText =>
      (_activeBoard.tadabburText ?? '').trim().isNotEmpty;

  String get _effectiveTadabburVideoUrl {
    final pageVideo = _activeBoard.tadabburVideoUrl.trim();
    if (YouTubeVideoUrl.isValid(pageVideo)) return pageVideo;
    final legacyPageVideo = _activeBoard.videoUrl.trim();
    return YouTubeVideoUrl.isValid(legacyPageVideo) ? legacyPageVideo : '';
  }

  String _explanationUrlForPage(int pageNumber) {
    final competition = widget.tadabburCompetitionContext;
    if (competition != null && competition.pageNumber == pageNumber) {
      return competition.explanationAudioUrl?.trim() ?? '';
    }
    return QuranLibrary.getExplanationUrl(pageNumber).trim();
  }

  // The entry point remains available so a page with no resources can explain
  // that tadabbur has not been added; the chooser performs the real audio
  // availability probe before exposing the audio option.
  bool get _hasFullscreenTadabburResource =>
      _hasFullscreenTadabburText ||
      _effectiveTadabburVideoUrl.isNotEmpty ||
      _explanationUrlForPage(
        _activeBoard.pageNumber ?? _currentPage,
      ).isNotEmpty;
}
