import 'dart:math' as math;

/// Smooths the displayed word position between voice recognition matches.
///
/// Time is supplied by the caller so this class stays deterministic and does
/// not depend on a wall clock.
class VoiceDisplaySmoother {
  VoiceDisplaySmoother({required double wordsPerSecond})
      : _wordsPerSecond = wordsPerSecond,
        _paceWps = wordsPerSecond;

  final double _wordsPerSecond;

  int _matchedIdx = -1;
  double _lastMatchT = 0.0;
  double _shown = -1.0;
  double _paceWps;
  double? _lastCallT;

  /// Records a newly matched word and updates the estimated reading pace.
  void onMatch(int wordIndex, double tSeconds) {
    if (wordIndex <= _matchedIdx) return;

    final elapsed = math.max(tSeconds - _lastMatchT, 0.3);
    final wps = (wordIndex - _matchedIdx) / elapsed;
    final smoothedPace = 0.7 * _paceWps + 0.3 * wps;

    _paceWps = smoothedPace
        .clamp(_wordsPerSecond * 0.5, _wordsPerSecond * 1.5)
        .toDouble();
    _matchedIdx = wordIndex;
    _lastMatchT = tSeconds;
  }

  /// Returns the fractional word position to display at [tSeconds].
  double displayWordAt(double tSeconds) {
    if (_matchedIdx < 0) return -1.0;

    final dt = _lastCallT == null
        ? 0.0
        : math.max(0.0, tSeconds - _lastCallT!);
    _lastCallT = tSeconds;

    // Extrapolate at most 1.2 s, so a pause does not run the line ahead.
    final ahead =
        math.min(math.max(0.0, tSeconds - _lastMatchT), 1.2) * _paceWps;
    final target = math.min(_matchedIdx + ahead, _matchedIdx + 4.0);

    if (_shown < _matchedIdx) {
      _shown += (_matchedIdx - _shown) * math.min(1.0, dt / 0.6);
    }

    _shown = math.max(_shown, target).toDouble();
    return _shown;
  }

  /// Clears match, display, timing, and pace history.
  void reset() {
    _matchedIdx = -1;
    _lastMatchT = 0.0;
    _shown = -1.0;
    _paceWps = _wordsPerSecond;
    _lastCallT = null;
  }
}
