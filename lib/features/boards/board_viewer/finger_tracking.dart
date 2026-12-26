// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Follows the reader's finger down the page.
extension _FingerTracking on _BoardViewerScreenState {
  bool get _hasReachedBottom {
    if (_maxYReached == null) return false;
    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, hHeight) = _getPageBounds(pageNum);
    final double boardBottom = hTop + hHeight;
    final double trackingBottom =
        boardBottom +
        ((_BoardViewerScreenState._greenLineBottomExtensionPx /
                _lastScreenHeight) *
            100);

    // حساب موقع الخط الأخضر الفعلي بالنسبة لموضع الإصبع
    final double greenLineY =
        _maxYReached! -
        ((_BoardViewerScreenState._greenLineFingerOffsetPx /
                _lastScreenHeight) *
            100);
    // السماح بنسبة تفاوت 1% فقط (حوالي 8 بكسل)
    return greenLineY >= (trackingBottom - 1.0);
  }

  void _resetDragVariables({
    bool clearMaxPosition = false,
    bool stopManualSpeech = true,
  }) {
    final nativeVoice = _usesNativeVoiceTracking;
    if (!nativeVoice && stopManualSpeech && !widget.isAssistantMode) {
      _speechService.stopListening();
    }
    _countdownTimer?.cancel();
    setState(() {
      _fingerYPercentage = null;
      _minYReached = null;
      _maxYReached = null;
      _dragStartX = null;
      _dragEndX = null;
      _dragStartTimestamp = null;
      _accumulatedMs = 0;
      _remainingSeconds = 0;
      _lastInstantCheckTime = null;
      _lastInstantProgress = null;
      _speedViolationCount = 0;
      _accumulatedRecognizedWords = '';
      _showFingerIndicator = false;
      _touchStartMinY = null;
      _educationalMessage = null;
      _educationalMessageY = null;
      _voiceCountdownPaused = false;
      if (clearMaxPosition || nativeVoice) {
        _lastMaxPosition = null;
      }
    });
    _voiceSilence.reset();
    if (nativeVoice) unawaited(_restartNativeVoiceAttempt());
  }

  bool get _isKahfRoutine =>
      widget.routineTitle != null &&
      (widget.routineTitle!.contains('الكهف') ||
          widget.routineTitle!.contains('الجمعة'));

  int _getRequiredSecondsForActiveBoard([RecitationPace? pace]) {
    final effectivePace = pace ?? _selectedPace;
    final pageNum = _activeBoard.pageNumber ?? _activeBoard.boardId;
    final base = effectivePace.getDurationSec(pageNum);
    if (_isKahfRoutine && pageNum == 293) {
      return (base * 0.35).round().clamp(10, base);
    }
    return base;
  }

  void _startOrResumeTimer() {
    if (_countdownTimer != null && _countdownTimer!.isActive) return;

    final int requiredSeconds = _getRequiredSecondsForActiveBoard();
    _countdownTimer = Timer.periodic(const Duration(milliseconds: 100), (
      timer,
    ) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      int currentElapsedMs = _accumulatedMs;
      if (_dragStartTimestamp != null) {
        currentElapsedMs += DateTime.now()
            .difference(_dragStartTimestamp!)
            .inMilliseconds;
      }

      final int elapsedSec = currentElapsedMs ~/ 1000;
      final int newRemaining = requiredSeconds - elapsedSec;

      if (newRemaining != _remainingSeconds) {
        setState(() {
          _remainingSeconds = newRemaining;
          if (_remainingSeconds <= 0) {
            _remainingSeconds = 0;
            timer.cancel();
          }
        });
      } else if (newRemaining <= 0) {
        timer.cancel();
      }
    });
  }

  // Get precise bounding box for page text area to skip headers
  (double, double) _getPageBounds(int? pageNum) {
    if (pageNum == null) return (8.0, 84.0);

    if (pageNum == 293) {
      if (_isKahfRoutine) {
        return (62.0, 30.0);
      }
      return (8.0, 84.0);
    }

    if (pageNum == 1)
      return (30.0, 48.0); // الفاتحة (تم زيادة الطول ليصل لآخر سطر)
    if (pageNum == 2) return (25.0, 52.0); // أول البقرة

    // الصفحات التي تبدأ بترويسة اسم سورة أعلى الصفحة مباشرة
    const List<int> surahStartPages = [
      50,
      77,
      106,
      128,
      151,
      177,
      187,
      208,
      221,
      235,
      249,
      255,
      262,
      267,
      282,
      305,
      312,
      322,
      332,
      342,
      350,
      359,
      367,
      377,
      385,
      396,
      404,
      411,
      415,
      418,
      428,
      434,
      440,
      446,
      453,
      458,
      467,
      477,
      483,
      489,
      496,
      499,
      502,
      507,
      511,
      515,
      518,
      520,
      523,
      526,
      528,
      531,
      534,
      537,
      542,
      545,
      549,
      551,
      553,
      554,
      556,
      558,
      560,
      562,
      564,
      566,
      568,
      570,
      572,
      574,
      575,
      577,
      578,
      580,
      582,
      583,
      585,
      586,
      587,
      589,
      590,
      591,
      593,
      594,
      595,
      596,
      597,
      598,
      599,
      600,
      601,
      602,
      603,
      604,
    ];

    if (surahStartPages.contains(pageNum)) {
      return (15.5, 76.5); // تخطي الترويسة العلوية للبدء من السطر الأول الفعلي
    }

    return (8.0, 84.0); // الصفحات العادية
  }

  void _handleFingerTrackerStart(
    Offset localPosition,
    BoxConstraints constraints, {
    bool voiceDriven = false,
  }) {
    _lastTrackerConstraints = constraints;
    // A new read (no line on screen) starts fresh after a speed violation.
    if (_fingerYPercentage == null) _isSpeedViolated = false;
    if (_showDrawingTools ||
        widget.isAssistantMode ||
        _isSpeedViolated ||
        widget.sessionMode)
      return;
    _educationalMessageTimer?.cancel();
    _educationalMessage = null;
    final yPercent = (localPosition.dy / constraints.maxHeight) * 100;
    final xPercent = (localPosition.dx / constraints.maxWidth) * 100;

    final double hLeft = _activeBoard.activeHLeft;
    final double hWidth = _activeBoard.activeHWidth;

    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, hHeight) = _getPageBounds(pageNum);

    // Expanded flexible starting touch zone: from the right edge inward to the middle (48%) of active page width,
    // with a safe inward margin (6px) to avoid accidental Android/iOS system back gestures.
    final bool isTrackingTouchArea =
        xPercent >= (hLeft + hWidth * 0.48) &&
        (localPosition.dx < constraints.maxWidth - 6);
    final bool isTopRegion =
        (yPercent <= (hTop + hHeight * 0.50)) &&
        (hTop <= 45.0 || yPercent >= (hTop - 5.0));

    final bool isResumeTarget =
        _lastMaxPosition != null &&
        (localPosition.dy - (constraints.maxHeight * (_lastMaxPosition! / 100)))
                .abs() <=
            18;

    final bool isNewSwipe = _fingerYPercentage == null;

    setState(() {
      if (isNewSwipe) {
        if (isTrackingTouchArea && (isTopRegion || isResumeTarget)) {
          final double clampedY = yPercent.clamp(hTop, hTop + hHeight);
          final double startY = _lastMaxPosition != null
              ? math.max(clampedY, _lastMaxPosition!)
              : clampedY;
          _fingerYPercentage = startY;
          _minYReached = startY;
          _maxYReached = startY;
          _showFingerIndicator = false;
          _touchStartMinY = startY;
          _dragStartX = xPercent;
          _dragEndX = xPercent;

          // ابدأ المؤقت فقط إذا تجاوز الإصبع نقطة البداية الفعلية للآيات (Snap to text logic)
          if (yPercent > hTop || voiceDriven) {
            _dragStartTimestamp = DateTime.now();
            _voiceCountdownPaused = false;
            final requiredSeconds = _getRequiredSecondsForActiveBoard();
            _accumulatedMs = voiceDriven
                ? _voiceTracker!.initialRecognitionElapsedMs(
                    elapsedMs: _voiceClock.elapsedMilliseconds,
                    requiredSeconds: requiredSeconds,
                  )
                : 0;
            _remainingSeconds = requiredSeconds;
            _startOrResumeTimer();
          }
        }
      } else {
        if (_lastMaxPosition != null) {
          if (_touchStartMinY == null || _lastMaxPosition! > _touchStartMinY!) {
            _touchStartMinY = _lastMaxPosition;
          }
          if (_maxYReached == null || _lastMaxPosition! > _maxYReached!) {
            _maxYReached = _lastMaxPosition;
          }
        }
        _lastInstantCheckTime = null;
        _lastInstantProgress = null;
        _showFingerIndicator = false;
        if (_dragStartTimestamp == null && yPercent > hTop) {
          _dragStartTimestamp = DateTime.now();
          _voiceCountdownPaused = false;
          _startOrResumeTimer();
        }
        _updateTrackerPosition(xPercent, yPercent, constraints);
      }
    });

    if (!_usesNativeVoiceTracking &&
        !widget.isAssistantMode &&
        _dragStartTimestamp != null &&
        _isMicEnabled) {
      _speechService.startListening();
      if (isNewSwipe) {
        _accumulatedRecognizedWords = '';
      }
    }
  }

  void _handleFingerTrackerUpdate(
    Offset localPosition,
    BoxConstraints constraints, {
    bool voiceDriven = false,
  }) {
    _lastTrackerConstraints = constraints;
    if (_showDrawingTools ||
        widget.isAssistantMode ||
        _isSpeedViolated ||
        widget.sessionMode)
      return;
    final yPercent = (localPosition.dy / constraints.maxHeight) * 100;
    final xPercent = (localPosition.dx / constraints.maxWidth) * 100;

    final double hLeft = _activeBoard.activeHLeft;
    final double hWidth = _activeBoard.activeHWidth;

    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, hHeight) = _getPageBounds(pageNum);

    // Expanded flexible tracking touch zone: right 48% of active page width with safe margin
    final bool isTrackingTouchArea =
        xPercent >= (hLeft + hWidth * 0.48) &&
        (localPosition.dx < constraints.maxWidth - 6);
    final bool isTopRegion =
        (yPercent <= (hTop + hHeight * 0.50)) &&
        (hTop <= 45.0 || yPercent >= (hTop - 5.0));

    final bool isResumeTarget =
        _lastMaxPosition != null &&
        (localPosition.dy - (constraints.maxHeight * (_lastMaxPosition! / 100)))
                .abs() <=
            18;

    if (_fingerYPercentage != null) {
      // Throttle rapid updates to prevent flickering
      if ((_fingerYPercentage! - yPercent).abs() < 0.3) return;
    }

    setState(() {
      if (_fingerYPercentage != null) {
        if (_dragStartTimestamp == null &&
            yPercent > hTop &&
            !_voiceCountdownPaused) {
          _dragStartTimestamp = DateTime.now();
          // Free reading and voice tracking resume a paused countdown from the
          // same point: a touch does not end a voice read. Other modes start a
          // fresh countdown on a new drag, as before.
          if (!_voiceTrackingOn &&
              shouldClearFingerTrackerOnRelease(
                mode: widget.mode,
                routineTitle: widget.routineTitle,
              )) {
            _accumulatedMs = 0;
            _remainingSeconds = _getRequiredSecondsForActiveBoard();
          }
          _startOrResumeTimer();
          if (!_usesNativeVoiceTracking &&
              !widget.isAssistantMode &&
              _isMicEnabled) {
            _speechService.startListening();
          }
        }
        _updateTrackerPosition(
          xPercent,
          yPercent,
          constraints,
          voiceDriven: voiceDriven,
        );
      } else if (isTrackingTouchArea && (isTopRegion || isResumeTarget)) {
        final double clampedY = yPercent.clamp(hTop, hTop + hHeight);
        final double startY = _lastMaxPosition != null
            ? math.max(clampedY, _lastMaxPosition!)
            : clampedY;
        _fingerYPercentage = startY;
        _minYReached = startY;
        _maxYReached = startY;
        _lastInstantCheckTime = null;
        _lastInstantProgress = null;
        _showFingerIndicator = false;
        _dragStartX = xPercent;
        _dragEndX = xPercent;

        if (yPercent > hTop) {
          _dragStartTimestamp = DateTime.now();
          _accumulatedMs = 0;
          _remainingSeconds = _getRequiredSecondsForActiveBoard();
          _startOrResumeTimer();
          if (!_usesNativeVoiceTracking &&
              !widget.isAssistantMode &&
              _isMicEnabled) {
            _speechService.startListening();
          }
        }
      }
    });
  }

  void _updateTrackerPosition(
    double xPercent,
    double targetY,
    BoxConstraints constraints, {
    bool voiceDriven = false,
  }) {
    _lastScreenHeight = constraints.maxHeight;
    final int requiredSeconds = _getRequiredSecondsForActiveBoard();
    int currentElapsedMs = _accumulatedMs;
    if (_dragStartTimestamp != null) {
      currentElapsedMs += DateTime.now()
          .difference(_dragStartTimestamp!)
          .inMilliseconds;
    }

    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, hHeight) = _getPageBounds(pageNum);
    final double boardBottom = hTop + hHeight;
    final double trackingBottom =
        boardBottom +
        ((_BoardViewerScreenState._greenLineBottomExtensionPx /
                constraints.maxHeight) *
            100);

    // السماح للخط الأخضر بمتابعة السحب 20 بكسل أسفل السطر الأخير فقط.
    final double greenLineOffsetPercent =
        (_BoardViewerScreenState._greenLineFingerOffsetPx /
            constraints.maxHeight) *
        100;
    final double clampedY = targetY.clamp(
      hTop,
      trackingBottom + greenLineOffsetPercent,
    );
    _fingerYPercentage = _lastMaxPosition != null
        ? math.max(clampedY, _lastMaxPosition!)
        : clampedY;
    if (_lastMaxPosition == null || _fingerYPercentage! > _lastMaxPosition!) {
      _lastMaxPosition = _fingerYPercentage;
      // A finger that moves the line is reading, so it is not a silence.
      if (_voiceTrackingOn && !voiceDriven) _noteVoiceSpeech();
    }
    _dragEndX = xPercent;

    if (_maxYReached == null || clampedY > _maxYReached!)
      _maxYReached = clampedY;

    // نظام ساهر اللحظي والتراكمي
    if (_minYReached != null &&
        hHeight > 0 &&
        !(voiceDriven && _voiceCountdownPaused)) {
      final double sweptDistance =
          clampedY - (_touchStartMinY ?? _minYReached!);
      if (sweptDistance > 0) {
        final voiceTracker = voiceDriven ? _voiceTracker : null;
        final double progress =
            voiceTracker?.confirmedProgress ??
            (sweptDistance / hHeight).clamp(0.0, 1.0);

        final settings = context.read<AppConfigProvider>().settings;
        final double safeZone = settings.speedSafeZonePercent / 100.0;

        // منطقة الأمان: لا تحسب السرعة إذا كنا في منطقة الأمان
        if (progress <= safeZone) {
          final now = DateTime.now();
          _lastInstantCheckTime = now;
          _lastInstantProgress = progress;
          return;
        }

        final double expectedMs = (requiredSeconds * 1000.0) * progress;
        final double baseGrace = settings.speedBaseGraceSeconds * 1000.0;
        final double calculatedGrace =
            baseGrace * (130.0 / (_cachedWordCount > 0 ? _cachedWordCount : 1));
        final double graceMs = calculatedGrace.clamp(baseGrace, 15000.0);

        // 1. الفحص التراكمي (متوسط السرعة منذ البداية)
        // نضيف وقت منطقة الأمان إلى فترة السماح التراكمية، حتى لا يُعاقب الطالب إذا تخطى منطقة الأمان بسرعة
        final double safeZoneAllowanceMs =
            (requiredSeconds * 1000.0) * safeZone;
        // Voice moves get a latency allowance, because recognition arrives in bursts.
        final double latencyAllowanceMs = voiceDriven
            ? _BoardViewerScreenState._voiceLatencyAllowanceMs
            : 0.0;
        if (expectedMs - currentElapsedMs >
            (graceMs + safeZoneAllowanceMs + latencyAllowanceMs)) {
          _handleSpeedViolation();
          return;
        }

        // 2. الفحص اللحظي (لمنع السحب السريع المفاجئ حتى لو انتهى الوقت)
        // Voice moves skip it: recognition bursts are latency, not fast reading.
        if (voiceDriven) return;
        final now = DateTime.now();
        if (_lastInstantCheckTime == null) {
          _lastInstantCheckTime = now;
          _lastInstantProgress = progress;
        } else {
          final int deltaMs = now
              .difference(_lastInstantCheckTime!)
              .inMilliseconds;
          if (deltaMs > 200) {
            final double deltaProgress = progress - _lastInstantProgress!;
            if (deltaProgress > 0) {
              final double instantExpectedMs =
                  (requiredSeconds * 1000.0) * deltaProgress;
              if (instantExpectedMs - deltaMs > graceMs) {
                _handleSpeedViolation();
                return;
              }
            }
            _lastInstantCheckTime = now;
            _lastInstantProgress = progress;
          }
        }
      }
    }
  }

  void _handleSpeedViolation() {
    if (widget.mode == AppMode.freeReading && widget.routineTitle == null)
      return;
    final now = DateTime.now();
    if (_lastViolationTime != null &&
        now.difference(_lastViolationTime!).inSeconds < 2) {
      return; // Ignore violations during the 2-second cooldown period
    }

    _lastViolationTime = now;
    _speedViolationCount++;
    if (kDebugMode) {
      final int maxViolations = context
          .read<AppConfigProvider>()
          .settings
          .speedViolationMaxCount;
      _voiceDiag?.onSpeedViolation(
        DateTime.now(),
        count: _speedViolationCount,
        max: maxViolations,
        reset: _speedViolationCount >= maxViolations,
      );
    }

    if (_speedViolationCount >=
        context.read<AppConfigProvider>().settings.speedViolationMaxCount) {
      _isSpeedViolated = true;
      final savedY = _educationalMessageY = _fingerYPercentage;
      _resetDragVariables(clearMaxPosition: true);
      if (!_usesNativeVoiceTracking) {
        _speechService.stopListening();
      }
      _speedViolationCount = 0;

      setState(() {
        _educationalMessage = _BoardViewerScreenState._educationalMessages[2];
        _educationalMessageY = savedY;
      });
      _educationalMessageTimer?.cancel();
      _educationalMessageTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _educationalMessage = null);
      });

      AppNotice.show(
        context,
        const SnackBar(
          content: Text(
            "مخالفة سرعة، تم إعادتك إلى خط البداية",
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 3),
        ),
      );
    } else {
      setState(() {
        _educationalMessage = _BoardViewerScreenState
            ._educationalMessages[_speedViolationCount - 1];
        _educationalMessageY = _fingerYPercentage;
      });
      _educationalMessageTimer?.cancel();
      _educationalMessageTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _educationalMessage = null);
      });

      AppNotice.show(
        context,
        SnackBar(
          content: Text(
            "تحذير تجاوز سرعة (إنذار $_speedViolationCount من 3)، بطّئ من سرعتك",
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          backgroundColor: Colors.yellowAccent,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  /// Pauses the countdown while tracking stops: a finger lifts in free reading,
  /// or the reader goes silent in voice tracking. The time already counted is
  /// kept, so the countdown resumes from the same point.
  void _pauseTrackingCountdown() {
    _countdownTimer?.cancel();
    if (!mounted || _dragStartTimestamp == null) return;
    setState(() {
      _accumulatedMs += DateTime.now()
          .difference(_dragStartTimestamp!)
          .inMilliseconds;
      _dragStartTimestamp = null;
    });
  }

  Future<void> _handleFingerTrackerEnd({bool traceVoiceEnd = false}) async {
    if (_showDrawingTools || widget.isAssistantMode) return;
    final nativeVoice = _usesNativeVoiceTracking;
    if (nativeVoice && (!_syncNativeVoiceScope() || _voiceFinishing)) return;
    if (!shouldClearFingerTrackerOnRelease(
      mode: widget.mode,
      routineTitle: widget.routineTitle,
    )) {
      // Free reading keeps the line. Its countdown runs only while voice
      // tracking is on, so a release that leaves tracking off pauses it.
      if (!_voiceTrackingOn) _pauseTrackingCountdown();
      return;
    }

    // إعادة تعيين المخالفة لتبدأ من جديد بشكل طبيعي
    _isSpeedViolated = false;
    _voiceCountdownPaused = false;

    setState(() {
      if (_dragStartTimestamp != null) {
        _accumulatedMs += DateTime.now()
            .difference(_dragStartTimestamp!)
            .inMilliseconds;
        _dragStartTimestamp = null;
        if (!nativeVoice && !widget.isAssistantMode) {
          _speechService.allowAutoRestart = false;
        }
      }
    });

    final voiceTimingAttempt = kDebugMode && nativeVoice && traceVoiceEnd
        ? _voiceAttempt
        : null;
    if (kDebugMode && voiceTimingAttempt != null) {
      _logVoiceEndTiming(voiceTimingAttempt, 'approval start');
    }

    final double hLeft = _activeBoard.activeHLeft;
    final double hWidth = _activeBoard.activeHWidth;

    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, hHeight) = _getPageBounds(pageNum);
    final double boardBottom = hTop + hHeight;
    final double trackingBottom =
        boardBottom +
        ((_BoardViewerScreenState._greenLineBottomExtensionPx /
                _lastScreenHeight) *
            100);

    if (_minYReached != null &&
        _maxYReached != null &&
        _dragStartX != null &&
        _dragEndX != null) {
      final double sweptStart = _minYReached!;
      final double sweptEnd = _maxYReached!;
      final int elapsedSeconds = _accumulatedMs ~/ 1000;
      final int requiredSeconds = _getRequiredSecondsForActiveBoard();

      final bool startedAtTopRight =
          (sweptStart <= (hTop + hHeight * 0.40) ||
              (hTop <= 35.0 && sweptStart <= 35.0)) &&
          (_dragStartX! >= (hLeft + hWidth * 0.65));
      final double greenLineY =
          sweptEnd -
          ((_BoardViewerScreenState._greenLineFingerOffsetPx /
                  _lastScreenHeight) *
              100);
      final bool endedAtBottomRight = greenLineY >= (trackingBottom - 1.0);
      debugPrint(
        'END check: startedTopRight=$startedAtTopRight endedBottom=$endedAtBottomRight remaining=$_remainingSeconds locked=$_isSpeedViolated',
      );

      if (startedAtTopRight && endedAtBottomRight) {
        // Finishing early is judged once, at the end, with the same grace as a
        // drag. It rejects this attempt at once: no warnings and no lock.
        final settings = context.read<AppConfigProvider>().settings;
        final double baseGrace = settings.speedBaseGraceSeconds * 1000.0;
        final double requiredMs = requiredSeconds * 1000.0;
        final double endGraceMs = earlyFinishGraceMs(
          baseGraceMs: baseGrace,
          requiredMs: requiredMs,
        );
        final double elapsedMs = _accumulatedMs.toDouble();
        if (elapsedMs < requiredMs - endGraceMs) {
          final int secondsEarly = ((requiredMs - elapsedMs) / 1000).ceil();
          _resetDragVariables(clearMaxPosition: true);
          if (!nativeVoice) _speechService.stopListening();
          AppNotice.show(
            context,
            SnackBar(
              content: Text(
                "أنهيت الصفحة قبل المدة المطلوبة بنحو $secondsEarly ثانية، أعد القراءة من أول الصفحة",
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 4),
            ),
          );
        } else {
          // A voice read must cover most of the page before its end is accepted.
          final coverageTracker = _voiceTracker;
          if (!kIsWeb &&
              coverageTracker != null &&
              coverageTracker.cursor + 1 < 0.7 * coverageTracker.wordCount) {
            _resetDragVariables(clearMaxPosition: true);
            AppNotice.show(
              context,
              const SnackBar(
                content: Text(
                  "لم تُكمل الصفحة بما يكفي للاعتماد، أعد القراءة من أول الصفحة",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                duration: Duration(seconds: 4),
              ),
            );
            return;
          }
          // Browser voice reads are a demo only. They never count for approval.
          if (kIsWeb && (_webVoiceDemoRead || _voiceTrackingOn)) {
            _resetDragVariables(clearMaxPosition: true);
            AppNotice.show(
              context,
              const SnackBar(
                content: Text(
                  "تتبع الصوت على المتصفح تجريبي، ولا يُحسب للاعتماد",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                duration: Duration(seconds: 4),
              ),
            );
            return;
          }
          // Freeze the accepted swipe context before microphone/network awaits.
          // The visible board or competition can change while recognition is
          // finishing; that must not retarget this read.
          final acceptedSwipe = _captureAcceptedReadSnapshot();
          if (kDebugMode && voiceTimingAttempt != null) {
            _BoardViewerScreenState._voiceEndTimingAttempts[acceptedSwipe] =
                voiceTimingAttempt;
          }
          final attempt = _voiceAttempt;
          final selectedPace = _selectedPace.name;
          var recognizedWords = _accumulatedRecognizedWords;
          // Captured before the awaits below, so a later toggle cannot change it.
          final bool micOnAtApproval = _isMicEnabled;
          // Owner rule (2026-12-01): microphone on = vocal (reading aloud),
          // microphone off = visual (silent reading), as the rules screen states.
          final bool isVocalMatch = micOnAtApproval;

          if (!widget.isAssistantMode && _isMicEnabled) {
            final segmentWords = nativeVoice
                ? await _finishNativeVoiceSpeech(voiceTimingAttempt)
                : await _speechService.stopListening();
            debugPrint("=== VOCAL TEST ===");
            debugPrint("Segment Words: '$segmentWords'");
            if (segmentWords.trim().isNotEmpty) {
              if (nativeVoice) {
                recognizedWords += ' $segmentWords';
              } else {
                _accumulatedRecognizedWords += ' $segmentWords';
              }
            }
            if (!nativeVoice) recognizedWords = _accumulatedRecognizedWords;
            debugPrint("Accumulated Words: '$recognizedWords'");
          }

          debugPrint(
            "isVocalMatch: $isVocalMatch (microphone on at approval: $micOnAtApproval)",
          );
          debugPrint("==================");

          if (nativeVoice && !mounted) return;
          _incrementRead(
            elapsedSeconds: elapsedSeconds,
            selectedPace: nativeVoice ? selectedPace : _selectedPace.name,
            minRequiredTime: requiredSeconds,
            isVocalRead: isVocalMatch,
            acceptedSwipe: acceptedSwipe,
          );
          if (!nativeVoice || attempt == _voiceAttempt) {
            _resetDragVariables(clearMaxPosition: true);
          }
        }
      } else {
        if (!startedAtTopRight) {
          _resetDragVariables();
        } else {
          setState(() {
            _showFingerIndicator = true;
          });
        }
      }
    } else {
      _resetDragVariables();
    }
  }
}
