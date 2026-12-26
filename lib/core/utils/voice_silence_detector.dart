/// Tells when the reader has stopped speaking for long enough to pause the
/// countdown. A shorter gap (a breath, a word gap, a late recognizer update)
/// keeps the countdown running, as a finger held still does in a drag.
class VoiceSilenceDetector {
  VoiceSilenceDetector({this.pauseAfter = const Duration(seconds: 3)});

  /// How long without new words counts as silence.
  final Duration pauseAfter;

  DateTime? _lastHeardAt;

  /// Records that the recognizer reported new words at [now].
  void heard(DateTime now) => _lastHeardAt = now;

  /// True once no new words have arrived for [pauseAfter]. Before any words
  /// have been heard the reader is not silent, because nothing has started.
  bool isSilentAt(DateTime now) {
    final last = _lastHeardAt;
    if (last == null) return false;
    return now.difference(last) >= pauseAfter;
  }

  /// Forgets earlier speech, for example when a new read starts.
  void reset() => _lastHeardAt = null;
}
