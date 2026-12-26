import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'tadabbur_reading_service_types.dart';

TadabburReadingPlatform createTadabburReadingPlatform() =>
    _WebTadabburReadingPlatform();

class _WebTadabburReadingPlatform implements TadabburReadingPlatform {
  int _generation = 0;

  web.SpeechSynthesis get _synthesis => web.window.speechSynthesis;

  @override
  bool get supported {
    try {
      web.window.speechSynthesis;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<TadabburReadingVoice>> getVoices() async {
    if (!supported) return const [];

    // Chrome and Edge can populate the list asynchronously. In particular,
    // returning the first local voice immediately may hide the remote voices
    // that arrive through the browser's `voiceschanged` event.
    final voicesChanged = Completer<void>();
    _synthesis.onvoiceschanged = ((web.Event _) {
      if (!voicesChanged.isCompleted) voicesChanged.complete();
    }).toJS;

    try {
      await Future.any<void>([
        voicesChanged.future,
        Future<void>.delayed(const Duration(milliseconds: 1200)),
      ]);
    } catch (_) {
      // Keep the voices already exposed by the browser.
    }

    // Give the browser one short turn to commit the changed voice list.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    return _readVoices();
  }

  List<TadabburReadingVoice> _readVoices() => _synthesis
      .getVoices()
      .toDart
      .map(
        (voice) => TadabburReadingVoice(
          name: voice.name,
          language: voice.lang,
          local: voice.localService,
        ),
      )
      .toList(growable: false);

  @override
  Future<void> speak(
    String text, {
    required String language,
    required double rate,
    String? voiceName,
    TadabburReadingCallback? onStarted,
    TadabburReadingCallback? onFinished,
    TadabburReadingErrorCallback? onError,
  }) async {
    if (!supported) {
      onError?.call(
        UnsupportedError('القراءة الصوتية غير مدعومة في هذا المتصفح.'),
      );
      return;
    }

    final generation = ++_generation;
    _synthesis.cancel();
    await _speakWhenReady(
      text,
      language: language,
      rate: rate,
      voiceName: voiceName,
      generation: generation,
      onStarted: onStarted,
      onFinished: onFinished,
      onError: onError,
    );
  }

  Future<void> _speakWhenReady(
    String text, {
    required String language,
    required double rate,
    String? voiceName,
    required int generation,
    TadabburReadingCallback? onStarted,
    TadabburReadingCallback? onFinished,
    TadabburReadingErrorCallback? onError,
  }) async {
    // Chrome and Edge may populate voices shortly after the page starts.
    for (var attempt = 0; attempt < 12; attempt++) {
      if (generation != _generation) return;
      if (_synthesis.getVoices().toDart.isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (generation != _generation) return;

    try {
      final chunks = _splitText(text);
      for (var index = 0; index < chunks.length; index++) {
        if (generation != _generation) return;
        final utterance = web.SpeechSynthesisUtterance(chunks[index]);
        final selected = _pickVoice(language, voiceName);
        utterance.lang = selected?.lang ?? _defaultLocale(language);
        utterance.rate = rate.clamp(.5, 2.0);
        utterance.pitch = 1;
        utterance.volume = 1;
        if (selected != null) utterance.voice = selected;

        if (index == 0) {
          utterance.onstart = ((web.Event _) {
            if (generation == _generation) onStarted?.call();
          }).toJS;
        }
        if (index == chunks.length - 1) {
          utterance.onend = ((web.Event _) {
            if (generation == _generation) onFinished?.call();
          }).toJS;
        }
        utterance.onerror = ((web.Event _) {
          if (generation == _generation) {
            _generation++;
            _synthesis.cancel();
            onError?.call(StateError('تعذر تشغيل القراءة الصوتية في المتصفح.'));
          }
        }).toJS;
        _synthesis.speak(utterance);
      }
    } catch (error) {
      if (generation == _generation) onError?.call(error);
    }
  }

  List<String> _splitText(String text) {
    const maxChunkLength = 650;
    const breakChars = '.!?؟؛،,:\n';
    final chunks = <String>[];
    var remaining = text.replaceAll('\r\n', '\n').trim();
    while (remaining.length > maxChunkLength) {
      var cut = -1;
      for (var index = maxChunkLength; index >= maxChunkLength ~/ 2; index--) {
        if (breakChars.contains(remaining[index - 1])) {
          cut = index;
          break;
        }
      }
      if (cut < 0) cut = remaining.lastIndexOf(' ', maxChunkLength);
      if (cut < maxChunkLength ~/ 2) cut = maxChunkLength;
      chunks.add(remaining.substring(0, cut).trim());
      remaining = remaining.substring(cut).trimLeft();
    }
    if (remaining.isNotEmpty) chunks.add(remaining);
    return chunks;
  }

  web.SpeechSynthesisVoice? _pickVoice(String language, String? voiceName) {
    final voices = _synthesis.getVoices().toDart;
    if (voices.isEmpty) return null;
    if (voiceName != null && voiceName.trim().isNotEmpty) {
      for (final voice in voices) {
        if (voice.name == voiceName && _languageMatches(voice.lang, language)) {
          return voice;
        }
      }
    }

    final preferredLocales = language == 'en'
        ? const ['en-us', 'en-gb', 'en']
        : const ['ar-sa', 'ar-eg', 'ar-ae', 'ar-ma', 'ar'];
    web.SpeechSynthesisVoice? best;
    var bestScore = -1;
    for (final voice in voices) {
      final locale = voice.lang.toLowerCase().replaceAll('_', '-');
      var score = -1;
      for (var index = 0; index < preferredLocales.length; index++) {
        final target = preferredLocales[index];
        if (locale == target) {
          score = 100 - index * 10;
          break;
        }
        if (target.length == 2 && locale.startsWith('$target-')) {
          score = 70 - index * 5;
          break;
        }
      }
      if (score < 0) continue;
      if (voice.localService) score += 2;
      if (score > bestScore) {
        best = voice;
        bestScore = score;
      }
    }
    return best;
  }

  String _defaultLocale(String language) =>
      language == 'en' ? 'en-US' : 'ar-SA';

  bool _languageMatches(String locale, String language) => locale
      .toLowerCase()
      .replaceAll('_', '-')
      .startsWith(language == 'en' ? 'en' : 'ar');

  @override
  Future<void> pause() async => _synthesis.pause();

  @override
  Future<void> resume() async => _synthesis.resume();

  @override
  Future<void> stop() async {
    _generation++;
    _synthesis.cancel();
  }
}
