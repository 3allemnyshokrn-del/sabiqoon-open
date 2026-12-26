class OnsetPaceTracker {
  static const Duration minimumOnsetInterval = Duration(milliseconds: 120);
  // Levels below this are silence and only re-arm onset detection.
  static const double _silenceLevel = 0.01;
  // A drop this large relative to the speech mean starts a new segment.
  static const double _rearmRatio = 0.7;
  // A rise this large relative to the speech mean marks a new onset.
  static const double _onsetRatio = 0.85;
  // Smooth the reader's typical voice level without following every syllable.
  static const double _speechMeanSmoothing = 0.05;
  static final RegExp _arabicLetters = RegExp(
    r'[\u0621-\u063A\u0641-\u064A\u066E-\u066F\u0671-\u06D3\u06FA-\u06FC\u0750-\u077F\u08A0-\u08C9]',
  );

  OnsetPaceTracker({
    required int expectedOnsets,
    double speedMultiplier = 1.0,
  }) : expectedOnsets = expectedOnsets < 1 ? 1 : expectedOnsets {
    this.speedMultiplier = speedMultiplier;
  }

  final int expectedOnsets;
  int onsets = 0;
  double _speedMultiplier = 1.0;
  double _speechMean = 0;
  bool _armed = true;
  DateTime? _lastOnsetAt;

  double get speedMultiplier => _speedMultiplier;

  set speedMultiplier(double value) {
    if (!value.isFinite || value <= 0) {
      throw ArgumentError.value(value, 'speedMultiplier');
    }
    _speedMultiplier = value;
  }

  double get progress01 {
    final baseProgress = onsets >= expectedOnsets
        ? 1.0
        : onsets / expectedOnsets;
    final scaledProgress = baseProgress * _speedMultiplier;
    if (scaledProgress <= 0) return 0;
    if (scaledProgress >= 1) return 1;
    return scaledProgress;
  }

  bool addLevel(double level, DateTime timestamp) {
    final normalizedLevel = level.clamp(0.0, 1.0).toDouble();
    if (normalizedLevel < _silenceLevel) {
      _armed = true;
      return false;
    }

    if (_speechMean > 0 && normalizedLevel < _rearmRatio * _speechMean) {
      _armed = true;
    }

    if (_speechMean == 0) {
      _speechMean = normalizedLevel;
    } else {
      _speechMean +=
          (normalizedLevel - _speechMean) * _speechMeanSmoothing;
    }

    if (!_armed || normalizedLevel < _onsetRatio * _speechMean) return false;
    _armed = false;

    final lastOnsetAt = _lastOnsetAt;
    if (lastOnsetAt != null &&
        timestamp.difference(lastOnsetAt) < minimumOnsetInterval) {
      return false;
    }

    _lastOnsetAt = timestamp;
    onsets++;
    return true;
  }

  void reset() {
    onsets = 0;
    _speedMultiplier = 1.0;
    _speechMean = 0;
    _armed = true;
    _lastOnsetAt = null;
  }

  static int expectedOnsetsForText(String text) {
    final letterCount = _arabicLetters.allMatches(text).length;
    final estimate = (letterCount / 2.2).round();
    return estimate < 1 ? 1 : estimate;
  }
}

class OnsetPaceTrackingSession {
  OnsetPaceTrackingSession({
    required this.tracker,
    required Future<bool> Function(void Function(double level) onLevel)
    startMeter,
    required Future<void> Function() stopMeter,
  }) : _startMeter = startMeter,
       _stopMeter = stopMeter;

  static final Expando<OnsetPaceTrackingSession> _sessions =
      Expando<OnsetPaceTrackingSession>('onsetPaceTrackingSessions');

  final OnsetPaceTracker tracker;
  final Future<bool> Function(void Function(double level) onLevel) _startMeter;
  final Future<void> Function() _stopMeter;
  Future<bool>? _startFuture;
  Future<void>? _stopFuture;
  bool _stopRequested = false;

  static void attach(Object owner, OnsetPaceTrackingSession session) {
    _sessions[owner] = session;
  }

  static OnsetPaceTrackingSession? forOwner(Object owner) => _sessions[owner];

  static Future<void> stopFor(Object owner) async {
    final session = _sessions[owner];
    _sessions[owner] = null;
    if (session != null) await session.stopMeter();
  }

  Future<bool> startMeter(void Function(double level) onLevel) {
    if (_stopRequested) return Future<bool>.value(false);
    final startFuture = _startMeter(onLevel);
    _startFuture = startFuture;
    return startFuture;
  }

  Future<void> stopMeter() {
    _stopRequested = true;
    return _stopFuture ??= _stopAfterStart();
  }

  Future<void> _stopAfterStart() async {
    final startFuture = _startFuture;
    if (startFuture != null) {
      try {
        await startFuture;
      } catch (_) {
        // Stop is still required when microphone startup reports an error.
      }
    }
    await _stopMeter();
  }
}
