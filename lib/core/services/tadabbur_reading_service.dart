import 'dart:async';

import 'tadabbur_reading_service_types.dart';
import 'tadabbur_reading_service_stub.dart'
    if (dart.library.js_interop) 'tadabbur_reading_service_web.dart'
    if (dart.library.io) 'tadabbur_reading_service_native.dart'
    as platform;

class TadabburReadingService {
  final TadabburReadingPlatform _platform = platform
      .createTadabburReadingPlatform();
  int _paragraphGeneration = 0;
  Completer<void>? _activeParagraphCompletion;

  bool get supported => _platform.supported;

  Future<List<TadabburReadingVoice>> getVoices() => _platform.getVoices();

  /// Removes the marked Quranic spans used by the visual renderer.
  ///
  /// The current tadabbur format stores Quranic text between `{}` and renders
  /// it in amber. We intentionally leave those spans out of speech so the
  /// general Arabic TTS engine never attempts to recite Quranic text.
  static String extractExplanationText(String source) {
    final buffer = StringBuffer();
    var cursor = 0;
    final ayahPattern = RegExp(r'\{[^}]*\}');
    for (final match in ayahPattern.allMatches(source)) {
      if (match.start > cursor) {
        buffer.write(source.substring(cursor, match.start));
      }
      cursor = match.end;
    }
    if (cursor < source.length) {
      buffer.write(source.substring(cursor));
    }

    return buffer
        .toString()
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  Future<void> speak(
    String source, {
    String language = 'ar',
    double rate = 1,
    String? voiceName,
    TadabburReadingCallback? onStarted,
    TadabburReadingCallback? onFinished,
    TadabburReadingErrorCallback? onError,
  }) {
    _cancelActiveParagraphWaiter();
    _paragraphGeneration++;
    final text = extractExplanationText(source);
    if (text.isEmpty) {
      onError?.call(StateError('لا يوجد نص شرح قابل للقراءة.'));
      return Future<void>.value();
    }
    return _platform.speak(
      text,
      language: language,
      rate: rate,
      voiceName: voiceName,
      onStarted: onStarted,
      onFinished: onFinished,
      onError: onError,
    );
  }

  /// Reads the displayed tadabbur paragraphs one at a time so the UI can
  /// highlight the paragraph that has actually started speaking. The index is
  /// the original display index, including paragraphs that contain Quranic
  /// text only and are therefore skipped from speech.
  Future<void> speakParagraphs(
    List<String> sources, {
    String language = 'ar',
    double rate = 1,
    String? voiceName,
    TadabburReadingParagraphCallback? onParagraphStarted,
    TadabburReadingCallback? onStarted,
    TadabburReadingCallback? onFinished,
    TadabburReadingErrorCallback? onError,
  }) async {
    _cancelActiveParagraphWaiter();
    final generation = ++_paragraphGeneration;
    await _platform.stop();
    var started = false;

    try {
      for (var index = 0; index < sources.length; index++) {
        if (generation != _paragraphGeneration) return;
        final text = extractExplanationText(sources[index]);
        if (text.isEmpty) continue;

        final completed = Completer<void>();
        _activeParagraphCompletion = completed;
        await _platform.speak(
          text,
          language: language,
          rate: rate,
          voiceName: voiceName,
          onStarted: () {
            if (generation != _paragraphGeneration) return;
            if (!started) {
              started = true;
              onStarted?.call();
            }
            onParagraphStarted?.call(index);
          },
          onFinished: () {
            if (!completed.isCompleted) completed.complete();
          },
          onError: (error) {
            if (!completed.isCompleted) completed.completeError(error);
          },
        );

        if (generation != _paragraphGeneration) return;
        await completed.future;
        if (identical(_activeParagraphCompletion, completed)) {
          _activeParagraphCompletion = null;
        }
      }
      if (generation == _paragraphGeneration) onFinished?.call();
    } catch (error) {
      if (generation == _paragraphGeneration) {
        _activeParagraphCompletion = null;
        onError?.call(error);
      }
    }
  }

  Future<void> pause() => _platform.pause();

  Future<void> resume() => _platform.resume();

  Future<void> stop() async {
    _cancelActiveParagraphWaiter();
    _paragraphGeneration++;
    await _platform.stop();
  }

  void _cancelActiveParagraphWaiter() {
    final completion = _activeParagraphCompletion;
    _activeParagraphCompletion = null;
    if (completion != null && !completion.isCompleted) {
      completion.complete();
    }
  }
}
