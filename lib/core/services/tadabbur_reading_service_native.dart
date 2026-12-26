import 'package:flutter_tts/flutter_tts.dart';

import 'tadabbur_reading_service_types.dart';

TadabburReadingPlatform createTadabburReadingPlatform() =>
    _NativeTadabburReadingPlatform();

class _NativeTadabburReadingPlatform implements TadabburReadingPlatform {
  final FlutterTts _tts = FlutterTts();
  int _generation = 0;
  List<String> _chunks = const [];
  int _chunkIndex = 0;
  TadabburReadingCallback? _onStarted;
  TadabburReadingCallback? _onFinished;
  TadabburReadingErrorCallback? _onError;
  bool _startedNotified = false;
  List<TadabburReadingVoice> _voices = const [];

  _NativeTadabburReadingPlatform() {
    _tts.setStartHandler(() {
      if (!_startedNotified) {
        _startedNotified = true;
        _onStarted?.call();
      }
    });
    _tts.setCompletionHandler(() {
      final generation = _generation;
      if (generation <= 0) return;
      if (_chunkIndex + 1 < _chunks.length) {
        _chunkIndex++;
        _speakCurrent(generation);
      } else {
        _onFinished?.call();
      }
    });
    _tts.setErrorHandler((message) {
      final generation = _generation;
      if (generation <= 0) return;
      _generation++;
      _onError?.call(StateError('$message'));
    });
  }

  @override
  bool get supported => true;

  @override
  Future<List<TadabburReadingVoice>> getVoices() async {
    try {
      final rawVoices = await _tts.getVoices;
      if (rawVoices is List) {
        _voices = rawVoices
            .whereType<Map>()
            .map(
              (voice) => TadabburReadingVoice(
                name: '${voice['name'] ?? ''}',
                language: '${voice['locale'] ?? voice['language'] ?? ''}',
                local: true,
              ),
            )
            .where((voice) => voice.name.trim().isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {
      // Some native engines do not expose their installed voice list.
    }
    return _voices;
  }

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
    final generation = ++_generation;
    _onStarted = onStarted;
    _onFinished = onFinished;
    _onError = onError;
    _chunks = _splitText(text);
    _chunkIndex = 0;
    _startedNotified = false;

    await _tts.stop();
    if (generation != _generation) return;

    try {
      try {
        await _tts.setLanguage(language == 'en' ? 'en-US' : 'ar-SA');
      } catch (_) {
        await _tts.setLanguage(language == 'en' ? 'en' : 'ar');
      }
      if (voiceName != null && voiceName.trim().isNotEmpty) {
        TadabburReadingVoice? selected;
        for (final voice in _voices) {
          if (voice.name == voiceName) {
            selected = voice;
            break;
          }
        }
        if (selected != null) {
          await _tts.setVoice({
            'name': selected.name,
            'locale': selected.language,
          });
        }
      }
      await _tts.setSpeechRate((rate * .5).clamp(.25, 1.0));
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _speakCurrent(generation);
    } catch (error) {
      if (generation == _generation) {
        _generation++;
        _onError?.call(error);
      }
    }
  }

  Future<void> _speakCurrent(int generation) async {
    if (generation != _generation || _chunkIndex >= _chunks.length) return;
    await _tts.speak(_chunks[_chunkIndex]);
  }

  List<String> _splitText(String text) {
    // Keep chunks short enough that a native pause/resume fallback does not
    // replay a large portion of the explanation on engines without true
    // continuation support.
    const maxChunkLength = 650;
    final chunks = <String>[];
    var remaining = text.trim();
    while (remaining.length > maxChunkLength) {
      var cut = remaining.lastIndexOf(RegExp(r'[.?!؟؛،,:\n]'), maxChunkLength);
      if (cut < maxChunkLength ~/ 2) {
        cut = remaining.lastIndexOf(' ', maxChunkLength);
      }
      if (cut < maxChunkLength ~/ 2) cut = maxChunkLength;
      chunks.add(remaining.substring(0, cut).trim());
      remaining = remaining.substring(cut).trimLeft();
    }
    if (remaining.isNotEmpty) chunks.add(remaining);
    return chunks;
  }

  @override
  Future<void> pause() async {
    await _tts.pause();
  }

  @override
  Future<void> resume() async {
    // Android engines resume from the paused utterance. Engines without native
    // pause support may replay only the current short chunk.
    await _tts.speak(_chunks.isEmpty ? '' : _chunks[_chunkIndex]);
  }

  @override
  Future<void> stop() async {
    _generation++;
    _chunks = const [];
    _chunkIndex = 0;
    await _tts.stop();
  }
}
