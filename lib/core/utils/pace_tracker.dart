class PaceTracker {
  PaceTracker({this.speakThreshold = 0.04});

  static const Duration _speakConfirmation = Duration(milliseconds: 200);
  static const Duration _silenceConfirmation = Duration(milliseconds: 400);
  static const Duration _calibrationDuration = Duration(seconds: 10);

  final double speakThreshold;

  double _speedMultiplier = 1.0;
  double _percent = 0.0;
  double _baseSpeedPerSecond = 1.0;
  bool _isSpeaking = false;
  int _pendingSpeechMicros = 0;
  int _silenceMicros = 0;
  int _calibrationMicros = 0;
  double _calibrationMovement = 0.0;

  double get speedMultiplier => _speedMultiplier;

  set speedMultiplier(double value) {
    if (value.isFinite) {
      _speedMultiplier = value.clamp(0.5, 2.0).toDouble();
    }
  }

  double get percent => _percent;
  bool get isSpeaking => _isSpeaking;
  double get speedPerSecond => _baseSpeedPerSecond * _speedMultiplier;
  bool get isCalibrated => _calibrationMicros >= _calibrationDuration.inMicroseconds;

  void addLevel(double level, Duration elapsed) {
    final elapsedMicros = elapsed.inMicroseconds;
    if (elapsedMicros <= 0) return;

    final isAboveThreshold = level.isFinite && level > speakThreshold;
    if (isAboveThreshold) {
      _silenceMicros = 0;
      if (_isSpeaking) {
        _advanceSpeech(elapsedMicros);
      } else {
        _pendingSpeechMicros += elapsedMicros;
        if (_pendingSpeechMicros >= _speakConfirmation.inMicroseconds) {
          _isSpeaking = true;
          _advanceSpeech(_pendingSpeechMicros);
          _pendingSpeechMicros = 0;
        }
      }
      return;
    }

    _pendingSpeechMicros = 0;
    if (!_isSpeaking) return;

    final remainingUntilSilence =
        _silenceConfirmation.inMicroseconds - _silenceMicros;
    final confirmedSpeechMicros = elapsedMicros < remainingUntilSilence
        ? elapsedMicros
        : remainingUntilSilence;
    if (confirmedSpeechMicros > 0) {
      _advanceSpeech(confirmedSpeechMicros);
    }
    _silenceMicros += elapsedMicros;
    if (_silenceMicros >= _silenceConfirmation.inMicroseconds) {
      _isSpeaking = false;
      _silenceMicros = 0;
    }
  }

  void syncTo(double percent) {
    if (!percent.isFinite) return;
    _percent = percent.clamp(0.0, 100.0).toDouble();
  }

  void reset() {
    _speedMultiplier = 1.0;
    _percent = 0.0;
    _baseSpeedPerSecond = 1.0;
    _isSpeaking = false;
    _pendingSpeechMicros = 0;
    _silenceMicros = 0;
    _calibrationMicros = 0;
    _calibrationMovement = 0.0;
  }

  void _advanceSpeech(int elapsedMicros) {
    var remainingMicros = elapsedMicros;
    while (remainingMicros > 0) {
      if (!isCalibrated) {
        final calibrationRemaining =
            _calibrationDuration.inMicroseconds - _calibrationMicros;
        final calibratedMicros = remainingMicros < calibrationRemaining
            ? remainingMicros
            : calibrationRemaining;
        final seconds = calibratedMicros / Duration.microsecondsPerSecond;
        final movement = seconds * _baseSpeedPerSecond;
        _calibrationMicros += calibratedMicros;
        _calibrationMovement += movement;
        _advancePercent(movement * _speedMultiplier);
        remainingMicros -= calibratedMicros;

        if (isCalibrated && _calibrationMicros > 0) {
          final calibrationSeconds =
              _calibrationMicros / Duration.microsecondsPerSecond;
          _baseSpeedPerSecond = _calibrationMovement / calibrationSeconds;
        }
      } else {
        final seconds = remainingMicros / Duration.microsecondsPerSecond;
        _advancePercent(seconds * speedPerSecond);
        remainingMicros = 0;
      }
    }
  }

  void _advancePercent(double amount) {
    _percent = (_percent + amount).clamp(0.0, 100.0).toDouble();
  }
}
