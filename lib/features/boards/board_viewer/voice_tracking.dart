// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Follows the reader's voice down the page.
extension _VoiceTracking on _BoardViewerScreenState {
  /// Speech ends a silence. A countdown paused by silence resumes from the same
  /// point, without a reset.
  void _noteVoiceSpeech() {
    _voiceSilence.heard(DateTime.now());
    if (_voiceCountdownPaused) _resumeVoiceCountdown();
  }

  /// Pauses the countdown once the reader has been silent for the pause length.
  void _checkVoiceSilence() {
    if (_dragStartTimestamp == null) return;
    if (!_voiceSilence.isSilentAt(DateTime.now())) return;
    _voiceCountdownPaused = true;
    if (kDebugMode) debugPrint('VOICE countdown paused: reader is silent');
    _pauseTrackingCountdown();
  }

  void _resumeVoiceCountdown() {
    _voiceCountdownPaused = false;
    if (kDebugMode) debugPrint('VOICE countdown resumed: reader speaks');
    if (!mounted || _dragStartTimestamp != null) return;
    setState(() {
      _dragStartTimestamp = DateTime.now();
    });
    _startOrResumeTimer();
  }

  // Voice-driven reading tracker. A matched word moves the same green line
  // that a touch moves, through the same handlers, so the speed check,
  // warnings, countdown and approval read one position. A finger on the page
  // always wins, and manual dragging is unchanged.

  bool get _usesNativeVoiceTracking => !kIsWeb && _voiceTrackingOn;

  ({int page, bool tadabbur, bool practice}) get _currentVoiceScope => (
    page: _activeBoard.pageNumber ?? _activeBoard.boardId,
    tadabbur: _showTadabbur,
    practice: _practiceOverlayCapturesPage,
  );

  void _logVoiceEndTiming(int attempt, String event) {
    if (kDebugMode) {
      debugPrint(
        'VOICE end timing ${DateTime.now().toUtc().toIso8601String()} '
        'viewer=${identityHashCode(this)} attempt=$attempt $event',
      );
    }
  }

  Future<T> _queueNativeVoiceMic<T>(Future<T> Function() operation) {
    final result = _voiceMicOperation.then((_) => operation());
    _voiceMicOperation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<String> _finishNativeVoiceSpeech(int? voiceTimingAttempt) async {
    _voiceFinishing = true;
    _voiceRestartTimer?.cancel();
    final prefix = _voiceTranscriptPrefix;
    final current = _speechService.recognizedTextNotifier.value;
    try {
      if (kDebugMode && voiceTimingAttempt != null) {
        _logVoiceEndTiming(voiceTimingAttempt, 'mic stop queued');
      }
      final lastSegment = await _queueNativeVoiceMic(() {
        if (kDebugMode && voiceTimingAttempt != null) {
          _logVoiceEndTiming(voiceTimingAttempt, 'mic stop started');
        }
        return _speechService.stopListening();
      }).timeout(const Duration(milliseconds: 300));
      if (kDebugMode && voiceTimingAttempt != null) {
        _logVoiceEndTiming(voiceTimingAttempt, 'mic stop returned');
      }
      return _speechService.mergeSpeechStrings(prefix, lastSegment);
    } on TimeoutException {
      if (kDebugMode && voiceTimingAttempt != null) {
        _logVoiceEndTiming(voiceTimingAttempt, 'mic stop timed out');
      }
      return _speechService.mergeSpeechStrings(
        prefix,
        _speechService.recognizedTextNotifier.value,
      );
    } catch (error) {
      if (kDebugMode) debugPrint('VOICE could not stop listening: $error');
      return _speechService.mergeSpeechStrings(prefix, current);
    }
  }

  bool _syncNativeVoiceScope() {
    if (!mounted || !_usesNativeVoiceTracking) return false;
    // The overlay changes in a separate UI path. Check its state before
    // processing a transcript, drawing a line, or finishing an attempt.
    if (_voiceScope != _currentVoiceScope) {
      _resetDragVariables(clearMaxPosition: true);
      return false;
    }
    return !_practiceOverlayCapturesPage;
  }

  bool _isCurrentVoiceAttempt(int attempt) =>
      attempt == _voiceAttempt && _syncNativeVoiceScope();

  Future<void> _restartNativeVoiceAttempt() async {
    final attempt = ++_voiceAttempt;
    final previousPage = _voiceScope?.page;
    final scope = _voiceScope = _currentVoiceScope;
    _isSpeedViolated = false;
    _lastViolationTime = null;
    _educationalMessageTimer?.cancel();
    _voiceRestartTimer?.cancel();
    _voiceClock.stop();
    _voiceTracker = null;
    _voiceSmoother = null;
    _voiceFinishing = false;
    _voiceMicReady = false;
    _voiceTranscriptPrefix = '';
    _voiceSilentRestarts = 0;
    _voiceSilence.reset();
    _voiceCountdownPaused = false;
    if (_practiceOverlayCapturesPage) return;

    final layout = await MadinahPageLayoutService.getPageLayout(scope.page);
    if (!_isCurrentVoiceAttempt(attempt)) return;
    final textLines = [
      for (final line in layout?.lines ?? const <MadinahPageLine>[])
        if (line.isText) line.words,
    ];
    final tracker = VoiceReadingTracker(
      textLines,
      followsEarlierRead: previousPage == scope.page,
    );
    if (tracker.wordCount == 0) {
      _stopVoiceTracking(message: 'تعذّر تحميل نص هذه الصفحة للتتبع الصوتي');
      return;
    }
    _voiceTracker = tracker;
    _voiceTrackerLineCount = textLines.length;
    _voiceSmoother = VoiceDisplaySmoother(
      wordsPerSecond: tracker.wordCount / _getRequiredSecondsForActiveBoard(),
    );

    await _queueNativeVoiceMic(() async {
      if (!_isCurrentVoiceAttempt(attempt) || !_voiceTrackingOn) return;
      if (_speechService.platformListening) {
        await _speechService.cancelListening();
        // Android rejects a listen that follows a cancel at once (error_client).
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      if (!_isCurrentVoiceAttempt(attempt) || !_voiceTrackingOn) return;
      tracker.reset();
      _voiceClock
        ..reset()
        ..start();
      _voiceMicReady = true;
      await _armNativeVoiceListening(attempt);
    });
  }

  Future<void> _toggleVoiceTracking() async {
    if (_voiceTrackingOn) {
      _stopVoiceTracking(message: 'تم إيقاف تتبع الخط بالصوت');
      return;
    }
    if (!_isMicEnabled) {
      // One tap is enough: the ear also switches the microphone on.
      final initialized = await _speechService.init();
      if (!mounted) return;
      setState(() => _isMicEnabled = initialized);
      if (!initialized) {
        _showVoiceNotice('تعذّر تفعيل المايك. تحقق من إذن الميكروفون.');
        return;
      }
    }
    await _startVoiceTracking(announce: true);
  }

  Future<void> _startVoiceTracking({required bool announce}) async {
    if (_voiceTrackingOn || _voiceStarting || !_isMicEnabled) return;
    if (!kIsWeb) {
      _resetDragVariables(clearMaxPosition: true, stopManualSpeech: false);
      _speechService.recognizedTextNotifier.addListener(
        _onVoiceTranscriptChanged,
      );
      _speechService.isListeningNotifier.addListener(_onVoiceListeningChanged);
      setState(() => _voiceTrackingOn = true);
      _voiceDisplayTimer = Timer.periodic(
        const Duration(milliseconds: 66),
        (_) => _onVoiceDisplayTick(),
      );
      if (kDebugMode) _attachVoiceDiagnostics();
      final starting = _restartNativeVoiceAttempt();
      final attempt = _voiceAttempt;
      await starting;
      if (announce && _isCurrentVoiceAttempt(attempt)) {
        _showVoiceNotice(
          'تتبع الخط بالصوت مفعّل. ابدأ القراءة وسيتحرك الخط مع كلماتك. '
          'الصوت يُعالج بخدمة التعرف على الكلام في جهازك.',
        );
      }
      return;
    }
    _voiceStarting = true;
    // Every voice start is a fresh read from the top, so an old position from a
    // previous read or page cannot hold the line.
    _resetDragVariables(clearMaxPosition: true);
    try {
      final int page = _activeBoard.pageNumber ?? _currentPage;
      final pageText = await QuranTextService.getPageText(page);
      if (!mounted) return;
      if (pageText.trim().isEmpty) {
        _showVoiceNotice('تعذّر تحميل نص هذه الصفحة للتتبع الصوتي');
        return;
      }

      final constraints =
          _lastTrackerConstraints ??
          BoxConstraints.tight(MediaQuery.of(context).size);
      final (hTop, hHeight) = _getPageBounds(page);
      if (constraints.maxWidth <= 0 ||
          constraints.maxHeight <= 0 ||
          hHeight <= 0) {
        _showVoiceNotice('تعذّر تحديد مساحة الصفحة للتتبع الصوتي');
        return;
      }
      final double xPercent =
          _activeBoard.activeHLeft + _activeBoard.activeHWidth * 0.75;
      const double startPercentOffset = 0.01;
      final double startYPercent = hTop + startPercentOffset;
      final meter = VoiceLevelMeterService();
      final tracker = OnsetPaceTracker(
        expectedOnsets: OnsetPaceTracker.expectedOnsetsForText(pageText),
      );
      OnsetPaceTrackingSession.attach(
        this,
        OnsetPaceTrackingSession(
          tracker: tracker,
          startMeter: meter.start,
          stopMeter: meter.stop,
        ),
      );
      _voiceSilentRestarts = 0;
      setState(() => _voiceTrackingOn = true);
      final bool micWasEnabled = _isMicEnabled;
      _isMicEnabled = false;
      try {
        _handleFingerTrackerStart(
          Offset(
            constraints.maxWidth * xPercent / 100,
            constraints.maxHeight * startYPercent / 100,
          ),
          constraints,
        );
      } finally {
        _isMicEnabled = micWasEnabled;
      }
      if (_fingerYPercentage == null) {
        _stopVoiceTracking(message: 'تعذّر بدء السحب الافتراضي للتتبع الصوتي');
        return;
      }
      await _speechService.cancelListening();
      await _armVoiceListening();
      if (_voiceTrackingOn && announce) {
        _showVoiceNotice(
          'تتبع الإيقاع الصوتي مفعّل. ابدأ القراءة وسيتحرك الخط مع النبرات.',
        );
      }
    } finally {
      _voiceStarting = false;
    }
  }

  void _stopVoiceTracking({String? message}) {
    if (!_voiceTrackingOn) return;
    if (_usesNativeVoiceTracking && _hasReachedBottom && !_voiceFinishing) {
      unawaited(_handleFingerTrackerEnd());
    }
    _voiceTrackingOn = false;
    _voiceRestartTimer?.cancel();
    final attempt = ++_voiceAttempt;
    _voiceSmoother = null;
    _voiceTracker = null;
    _detachVoiceListeners();
    final bool endsRead = _fingerYPercentage != null;
    if (kIsWeb) {
      setState(() {});
      unawaited(() async {
        await OnsetPaceTrackingSession.stopFor(this);
        await _speechService.cancelListening();
        if (endsRead) {
          _webVoiceDemoRead = true;
          try {
            await _handleFingerTrackerEnd();
          } finally {
            _webVoiceDemoRead = false;
          }
        }
      }());
    } else {
      _isSpeedViolated = false;
      _lastViolationTime = null;
      _educationalMessageTimer?.cancel();
      _resetDragVariables(clearMaxPosition: true, stopManualSpeech: false);
      if (kDebugMode) {
        debugPrint(
          'VOICE stop: attempt=$attempt '
          'platformListening=${_speechService.platformListening}',
        );
      }
      // Cancel at once, and do not depend on the attempt number: a newer
      // attempt would make a queued-only cancel skip, leaving the mic open.
      if (!_practiceOverlayCapturesPage) {
        unawaited(_speechService.cancelListening());
      }
      unawaited(
        _queueNativeVoiceMic(() async {
          if (mounted && !_practiceOverlayCapturesPage) {
            await _speechService.cancelListening();
          }
        }),
      );
    }
    if (message != null) _showVoiceNotice(message);
  }

  void _detachVoiceListeners() {
    _voiceDisplayTimer?.cancel();
    _voiceClock.stop();
    _speechService.recognizedTextNotifier.removeListener(
      _onVoiceTranscriptChanged,
    );
    _speechService.isListeningNotifier.removeListener(_onVoiceListeningChanged);
    if (kDebugMode) _detachVoiceDiagnostics();
  }

  // Debug only. Flutter asserts when a timings callback is removed while it is
  // not registered, so add and remove run only on a real state change.
  void _attachVoiceDiagnostics() {
    _voiceDiag ??= VoiceDiagnostics();
    if (_voiceDiagAttached) return;
    _voiceDiagAttached = true;
    _speechService.rawRecognitionEventsNotifier.addListener(_onVoiceDiagRaw);
    _speechService.soundLevel.addListener(_onVoiceDiagSound);
    WidgetsBinding.instance.addTimingsCallback(_onVoiceDiagFrames);
  }

  void _detachVoiceDiagnostics() {
    if (!_voiceDiagAttached) return;
    _voiceDiagAttached = false;
    _speechService.rawRecognitionEventsNotifier.removeListener(_onVoiceDiagRaw);
    _speechService.soundLevel.removeListener(_onVoiceDiagSound);
    WidgetsBinding.instance.removeTimingsCallback(_onVoiceDiagFrames);
  }

  bool _applyVoiceAdvance(VoiceReadingAdvance advance) {
    final constraints = _lastTrackerConstraints;
    if (constraints == null || !mounted || _activePointers > 0) {
      debugPrint(
        'VOICE advance blocked: pointers=$_activePointers constraints=${constraints != null}',
      );
      return false;
    }
    if (_fingerYPercentage == null) {
      // A new read starts at the top of the text, as a touch does.
      final (hTop, _) = _getPageBounds(_activeBoard.pageNumber);
      final double xPx =
          constraints.maxWidth *
          (_activeBoard.activeHLeft + _activeBoard.activeHWidth * 0.75) /
          100;
      _handleFingerTrackerStart(
        Offset(xPx, constraints.maxHeight * hTop / 100),
        constraints,
        voiceDriven: true,
      );
    }
    // The line itself is moved by _onVoiceDisplayTick, which eases toward the
    // matched word at the reader's pace instead of jumping to it.
    _voiceSmoother?.onMatch(advance.wordIndex, _voiceNowSeconds());
    return true;
  }

  double _voiceNowSeconds() => _voiceClock.elapsedMicroseconds / 1000000.0;

  /// Moves the line toward the eased word position while voice tracking is on.
  void _onVoiceDisplayTick() {
    final smoother = _voiceSmoother;
    final tracker = _voiceTracker;
    final constraints = _lastTrackerConstraints;
    if (!_syncNativeVoiceScope() ||
        _voiceFinishing ||
        smoother == null ||
        tracker == null ||
        constraints == null ||
        _fingerYPercentage == null) {
      return;
    }
    if (_activePointers > 0) {
      // Silence stops the countdown under a resting finger too.
      _checkVoiceSilence();
      return;
    }
    final attempt = _voiceAttempt;
    final isComplete = tracker.isComplete;
    final double position = smoother.displayWordAt(_voiceNowSeconds());
    if (kDebugMode) {
      _voiceDiag?.onTick(
        DateTime.now(),
        position: position,
        cursor: tracker.cursor,
        activePointers: _activePointers,
        lastPointerAt: _voiceDiagLastPointerAt,
        practiceCapture: _practiceOverlayCapturesPage,
        drawingTools: _showDrawingTools,
        listening: _speechService.isListeningNotifier.value,
        speedViolations: _speedViolationCount,
      );
    }
    if (!isComplete && position < 0) return;
    final (hTop, hHeight) = _getPageBounds(_activeBoard.pageNumber);
    final double trackingBottom =
        hTop +
        hHeight +
        ((_BoardViewerScreenState._greenLineBottomExtensionPx /
                constraints.maxHeight) *
            100);
    final double greenLineY;
    if (isComplete || position >= tracker.wordCount - 1) {
      // The last word goes to the bottom limit, which is the finish test.
      greenLineY = trackingBottom;
    } else {
      final spot = tracker.positionAt(position);
      greenLineY = VoiceLineGeometry.yPercent(
        topPercent: hTop,
        heightPercent: hHeight,
        lineCount: _voiceTrackerLineCount,
        lineIndex: spot.lineIndex,
        fractionInLine: spot.fractionInLine,
      );
    }
    // The finger sits below the green line, as with a touch.
    final double fingerY = greenLineY + _fingerOffsetPercent();
    final double xPx =
        constraints.maxWidth *
        (_activeBoard.activeHLeft + _activeBoard.activeHWidth * 0.75) /
        100;
    _checkVoiceSilence();
    _handleFingerTrackerUpdate(
      Offset(xPx, constraints.maxHeight * fingerY / 100),
      constraints,
      voiceDriven: true,
    );
    if (kDebugMode &&
        _voiceBottomTimingAttempt != _voiceAttempt &&
        identical(tracker, _voiceTracker) &&
        _hasReachedBottom) {
      _voiceBottomTimingAttempt = _voiceAttempt;
      _logVoiceEndTiming(_voiceAttempt, 'line at bottom');
    }
    if (isComplete &&
        _isCurrentVoiceAttempt(attempt) &&
        !_voiceFinishing &&
        _activePointers == 0 &&
        _fingerYPercentage != null &&
        _hasReachedBottom &&
        shouldClearFingerTrackerOnRelease(
          mode: widget.mode,
          routineTitle: widget.routineTitle,
        )) {
      unawaited(_handleFingerTrackerEnd(traceVoiceEnd: kDebugMode));
    }
  }

  double _fingerOffsetPercent() {
    final double height = _lastTrackerConstraints?.maxHeight ?? 0;
    return height <= 0
        ? 0
        : (_BoardViewerScreenState._greenLineFingerOffsetPx / height) * 100;
  }

  Future<void> _armNativeVoiceListening(int attempt) async {
    // Nothing may open the microphone while voice tracking is off.
    if (!_voiceTrackingOn) return;
    _voiceArmedAt = DateTime.now();
    try {
      // The board alone restarts voice sessions, so SpeechService must not
      // restart them too: two starts racing is what Android rejects.
      await _speechService.startListening(
        partialResults: true,
        autoRestart: false,
      );
    } catch (error) {
      if (kDebugMode) debugPrint('VOICE could not start listening: $error');
    }
    if (_isCurrentVoiceAttempt(attempt)) _onVoiceListeningChanged();
  }

  Future<void> _armVoiceListening() async {
    if (kIsWeb) {
      if (!_voiceTrackingOn || !mounted) return;
      final session = OnsetPaceTrackingSession.forOwner(this);
      if (session == null) {
        _stopVoiceTracking(message: 'تعذّر بدء مقياس الصوت للتتبع');
        return;
      }

      final constraints =
          _lastTrackerConstraints ??
          BoxConstraints.tight(MediaQuery.of(context).size);
      final int page = _activeBoard.pageNumber ?? _currentPage;
      final (hTop, hHeight) = _getPageBounds(page);
      if (constraints.maxWidth <= 0 ||
          constraints.maxHeight <= 0 ||
          hHeight <= 0) {
        _stopVoiceTracking(message: 'تعذّر تحديد مساحة الصفحة للتتبع الصوتي');
        return;
      }

      final double xPercent =
          _activeBoard.activeHLeft + _activeBoard.activeHWidth * 0.75;
      const double startPercentOffset = 0.01;
      final double startYPercent = hTop + startPercentOffset;
      final double endYPercent =
          hTop +
          hHeight +
          ((_BoardViewerScreenState._greenLineBottomExtensionPx +
                  _BoardViewerScreenState._greenLineFingerOffsetPx) /
              constraints.maxHeight *
              100);
      var lastSubmittedYPercent = startYPercent;

      try {
        final started = await session.startMeter((level) {
          if (!mounted || !_voiceTrackingOn) return;
          final previousProgress = session.tracker.progress01;
          session.tracker.addLevel(level, DateTime.now());
          final progress = session.tracker.progress01;
          if (progress == previousProgress) return;

          final targetYPercent =
              startYPercent + (endYPercent - startYPercent) * progress;
          if (targetYPercent == lastSubmittedYPercent) return;
          lastSubmittedYPercent = targetYPercent;
          _handleFingerTrackerUpdate(
            Offset(
              constraints.maxWidth * xPercent / 100,
              constraints.maxHeight * targetYPercent / 100,
            ),
            constraints,
            voiceDriven: true,
          );
          if (progress >= 1) _stopVoiceTracking();
        });
        if (!mounted || !_voiceTrackingOn) {
          await session.stopMeter();
          return;
        }
        if (!started) {
          _stopVoiceTracking(message: 'تعذّر تشغيل الميكروفون للتتبع الصوتي');
        }
      } catch (_) {
        _stopVoiceTracking(message: 'تعذّر تشغيل الميكروفون للتتبع الصوتي');
      }
      return;
    }
  }

  void _showVoiceNotice(String message) {
    if (!mounted) return;
    AppNotice.show(
      context,
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }
}
