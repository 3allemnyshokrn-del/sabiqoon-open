import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeSpeechChannel {
  static const MethodChannel channel = MethodChannel(
    'plugin.csdcorp.com/speech_to_text',
  );

  final List<Map<String, dynamic>> listenCalls = <Map<String, dynamic>>[];
  final List<String> statusLog = <String>[];
  int listenCount = 0;
  int cancelCalls = 0;
  int stopCalls = 0;
  bool listening = false;
  bool resultSent = false;
  Timer? endOfSpeechTimer;

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          switch (call.method) {
            case 'initialize':
            case 'has_permission':
              return true;
            case 'listen':
              final args = Map<String, dynamic>.from(
                (call.arguments as Map).cast<String, dynamic>(),
              );
              listenCalls.add(args);
              listenCount++;
              listening = true;
              resultSent = false;
              await _sendStatus('listening');
              return true;
            case 'stop':
              stopCalls++;
              if (listening) await sendNotListening();
              return true;
            case 'cancel':
              cancelCalls++;
              if (listening) await sendNotListening();
              return true;
            case 'locales':
              return <dynamic>[];
            default:
              return null;
          }
        });
  }

  void emitPartial(String text) {
    resultSent = true;
    unawaited(_send('textRecognition', <String, Object>{
      'alternates': <Map<String, Object>>[
        <String, Object>{'recognizedWords': text, 'confidence': 0.0},
      ],
      'resultType': 0,
    }));
  }

  void emitFinal(String text) {
    resultSent = true;
    unawaited(_send('textRecognition', <String, Object>{
      'alternates': <Map<String, Object>>[
        <String, Object>{'recognizedWords': text, 'confidence': 0.0},
      ],
      'resultType': 2,
    }));
  }

  void emitEndOfSpeech() {
    endOfSpeechTimer?.cancel();
    final args = listenCalls.isEmpty ? null : listenCalls.last;
    final rawPause = args?['pauseFor'];
    final pauseForMs = rawPause is num ? rawPause.toInt() : 1000;
    endOfSpeechTimer = Timer(Duration(milliseconds: pauseForMs), () {
      if (listening) unawaited(sendNotListening());
    });
  }

  void emitBeginningOfSpeech() {
    endOfSpeechTimer?.cancel();
    endOfSpeechTimer = null;
  }

  void emitNotListeningNow() => unawaited(sendNotListening());

  void emitError(String errorMsg) {
    unawaited(() async {
      await _send('notifyError', <String, Object>{
        'errorMsg': errorMsg,
        'permanent': true,
      });
      if (listening) await sendNotListening();
    }());
  }

  void emitStatusNow(String status) => unawaited(_sendStatus(status));

  Future<void> sendNotListening() async {
    listening = false;
    endOfSpeechTimer?.cancel();
    endOfSpeechTimer = null;
    await _sendStatus('notListening');
    await _sendStatus(resultSent ? 'done' : 'doneNoResult');
  }

  Future<void> _sendStatus(String status) async {
    statusLog.add(status);
    await _send('notifyStatus', status);
  }

  Future<void> _send(String method, Object arguments) async {
    await Future<void>.delayed(Duration.zero);
    final data = const StandardMethodCodec().encodeMethodCall(
      MethodCall(method, arguments),
    );
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(channel.name, data, (ByteData? reply) {});
  }

  void uninstall() {
    endOfSpeechTimer?.cancel();
    endOfSpeechTimer = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  }
}
