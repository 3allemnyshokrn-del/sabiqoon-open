import 'dart:typed_data';

import 'secure_ai_service.dart';

/// Generates a spoken version of the non-Quran explanation text.
///
/// Quranic spans are removed by the caller before reaching this service. This
/// keeps the experimental AI voice limited to the grey explanation text and
/// leaves Quran recitation to the app's existing reciter/audio path.
class AiTtsService {
  AiTtsService._();

  static const String defaultVoice = 'Charon';

  // Keep the list intentionally small for the first trial. These are Gemini
  // prebuilt voice IDs, not Quran reciter names.
  static const List<String> availableVoices = <String>[
    'Kore',
    'Aoede',
    'Charon',
    'Leda',
    'Orus',
    'Puck',
    'Zephyr',
  ];

  static final Map<String, Uint8List> _audioCache = <String, Uint8List>{};

  static Future<Uint8List> generateSpeech(
    String text, {
    String voice = defaultVoice,
  }) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) {
      throw StateError('لا يوجد نص شرح قابل للقراءة.');
    }

    final selectedVoice = availableVoices.contains(voice)
        ? voice
        : defaultVoice;
    final cacheKey = '$selectedVoice\n$cleanText';
    final cached = _audioCache[cacheKey];
    if (cached != null) return cached;

    final audio = await SecureAiService.generateSpeech(
      text: cleanText,
      voice: selectedVoice,
    );
    _audioCache[cacheKey] = audio;
    return audio;
  }
}
