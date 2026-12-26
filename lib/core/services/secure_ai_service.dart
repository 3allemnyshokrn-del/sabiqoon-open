import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../models/ai_generated_content.dart';
import '../models/question.dart';
import 'app_telemetry_service.dart';
import 'personal_ai_config_service.dart';

/// Client-side facade for the server-side AI gateway.
///
/// Provider credentials never belong in this class. The callable function
/// authenticates the user, applies the safety policy, and talks to providers
/// using Firebase Secret Manager.
class SecureAiService {
  SecureAiService._();

  static Future<Map<String, dynamic>> _call(
    String operation,
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 60),
  }) {
    final traceName = switch (operation) {
      'tadabbur' => 'ai_tadabbur_request',
      'questions' => 'ai_questions_request',
      'text' => 'ai_text_request',
      'tts' => 'ai_tts_request',
      _ => 'ai_request',
    };
    return AppTelemetryService.trace(traceName, () async {
      try {
        final requestData = <String, dynamic>{
          'operation': operation,
          ...payload,
        };
        if (operation != 'tts') {
          try {
            final personalAi = await PersonalAiConfigService.loadForRequest();
            if (personalAi != null) requestData['personalAi'] = personalAi;
          } catch (_) {
            // A local credential-store problem must not disable the existing
            // application provider fallback path.
          }
        }
        final data = await _callFunction(
          'generateAi',
          requestData,
          timeout: timeout,
        );
        if (data is! Map) {
          throw StateError('استجابة بوابة الذكاء الاصطناعي غير صالحة.');
        }
        return Map<String, dynamic>.from(data);
      } catch (error, stack) {
        AppTelemetryService.recordNonFatal(error, stack, featureCode: 'ai');
        rethrow;
      }
    });
  }

  static Future<dynamic> _callFunction(
    String functionName,
    Map<String, dynamic> data, {
    required Duration timeout,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('يجب تسجيل الدخول لاستخدام خدمات الذكاء الاصطناعي.');
    }

    final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable(
          functionName,
          options: HttpsCallableOptions(timeout: timeout),
        );
    try {
      final result = await callable.call(data);
      return result.data;
    } on FirebaseFunctionsException catch (error) {
      throw StateError(
        error.message ?? 'رفض الخادم طلب الذكاء الاصطناعي.',
      );
    }
  }

  static Future<AiGeneratedContent> generateTadabbur({
    required String query,
    List<Map<String, String>> history = const [],
    required String language,
    required Map<String, dynamic> boardContext,
  }) async {
    final data = await _call('tadabbur', {
      'query': query,
      'history': history,
      'language': language == 'en' ? 'en' : 'ar',
      'boardContext': boardContext,
    }, timeout: const Duration(seconds: 120));
    return AiGeneratedContent.fromMap(data);
  }

  static Future<List<Question>> generateQuestions({
    required String prompt,
    required String explanationText,
  }) async {
    final data = await _call('questions', {
      'prompt': prompt,
      'explanationText': explanationText,
    });
    final content = (data['content'] as String?)?.trim() ?? '';
    return _parseQuestionsJson(content);
  }

  /// Generic text generation retained for the standalone AI screen.
  /// The server always prepends its fixed safety policy to [systemPrompt].
  static Future<String> generateText({
    required String systemPrompt,
    required String userPrompt,
  }) async {
    final data = await _call('text', {
      'systemPrompt': systemPrompt,
      'userPrompt': userPrompt,
    });
    return (data['content'] as String?)?.trim() ?? '';
  }

  static Future<Uint8List> generateSpeech({
    required String text,
    required String voice,
  }) async {
    final data = await _call('tts', {
      'text': text,
      'voice': voice,
    }, timeout: const Duration(seconds: 180));
    final encoded = data['audioBase64'];
    if (encoded is! String || encoded.isEmpty) {
      throw StateError('استجابة الصوت من بوابة الذكاء الاصطناعي غير صالحة.');
    }
    final mimeType = data['mimeType'] as String?;
    final pcmBytes = Uint8List.fromList(base64Decode(encoded));
    return _audioBytesForMimeType(pcmBytes, mimeType);
  }

  static Uint8List _audioBytesForMimeType(Uint8List bytes, String? mimeType) {
    if (mimeType == null || mimeType.isEmpty || mimeType.contains('wav')) {
      return bytes;
    }

    // Gemini's TTS endpoint returns raw PCM. Browsers require a container
    // header to recognize it as WAV when audioplayers receives memory bytes.
    if (mimeType.startsWith('audio/L')) {
      final sampleRateMatch = RegExp(
        r'sampleRateHertz=(\d+)',
      ).firstMatch(mimeType);
      final sampleRate = int.tryParse(sampleRateMatch?.group(1) ?? '') ?? 24000;
      final channelsMatch = RegExp(r'numChannels=(\d+)').firstMatch(mimeType);
      final channels = int.tryParse(channelsMatch?.group(1) ?? '') ?? 1;
      return _wrapPcmAsWav(bytes, sampleRate: sampleRate, channels: channels);
    }
    return bytes;
  }

  static Uint8List _wrapPcmAsWav(
    Uint8List pcm, {
    required int sampleRate,
    required int channels,
  }) {
    final header = ByteData(44);
    void writeAscii(int offset, String value) {
      for (var i = 0; i < value.length; i++) {
        header.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    final byteRate = sampleRate * channels * 2;
    header
      ..setUint8(0, 82)
      ..setUint8(1, 73)
      ..setUint8(2, 70)
      ..setUint8(3, 70)
      ..setUint32(4, 36 + pcm.length, Endian.little)
      ..setUint8(8, 87)
      ..setUint8(9, 65)
      ..setUint8(10, 86)
      ..setUint8(11, 69);
    writeAscii(12, 'fmt ');
    header
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, channels, Endian.little)
      ..setUint32(24, sampleRate, Endian.little)
      ..setUint32(28, byteRate, Endian.little)
      ..setUint16(32, channels * 2, Endian.little)
      ..setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    header.setUint32(40, pcm.length, Endian.little);

    return Uint8List.fromList(<int>[...header.buffer.asUint8List(), ...pcm]);
  }

  static Future<void> migrateAiSecrets() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('يجب تسجيل الدخول بحساب الأدمن قبل ترحيل الإعدادات.');
    }

    await _callFunction(
      'migrateAiSecrets',
      const {},
      timeout: const Duration(seconds: 30),
    );
  }

  static Future<void> resetAiGatewayMetrics() async {
    await _callFunction(
      'resetAiGatewayMetrics',
      const {},
      timeout: const Duration(seconds: 30),
    );
  }

  static List<Question> _parseQuestionsJson(String content) {
    var jsonString = content.trim();
    if (jsonString.startsWith('```json')) {
      jsonString = jsonString.substring('```json'.length);
    }
    if (jsonString.startsWith('```')) {
      jsonString = jsonString.substring(3);
    }
    if (jsonString.endsWith('```')) {
      jsonString = jsonString.substring(0, jsonString.length - 3);
    }
    jsonString = jsonString.trim();

    final decoded = _decodeJson(jsonString);
    final items = decoded is List
        ? decoded
        : decoded is Map && decoded['questions'] is List
        ? decoded['questions'] as List
        : decoded is Map
        ? [decoded]
        : const [];

    return items
        .whereType<Map>()
        .map((item) {
          final map = Map<String, dynamic>.from(item);
          final options = List<String>.from(map['options'] ?? const []);
          var correctIndex = (map['correctIndex'] as num?)?.toInt() ?? 0;
          if (correctIndex < 0 || correctIndex >= options.length) {
            correctIndex = 0;
          }
          return Question(
            second: 0,
            questionText:
                (map['questionText'] ?? map['question'] ?? map['text'] ?? '')
                    .toString(),
            options: options,
            correctIndex: correctIndex,
            isMandatory: false,
          );
        })
        .toList(growable: false);
  }

  static dynamic _decodeJson(String value) {
    try {
      return jsonDecode(value);
    } catch (_) {
      return const [];
    }
  }
}
