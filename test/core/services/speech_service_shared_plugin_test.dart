import 'package:alsheikh_app/core/services/speech_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The speech_to_text plugin is one shared object on the native side, so every
/// SpeechService talks through the same method channel. These tests play the
/// native side with a fake channel handler.
const MethodChannel _channel = MethodChannel(
  'plugin.csdcorp.com/speech_to_text',
);

Future<void> _emitStatus(String status) async {
  final ByteData data = const StandardMethodCodec().encodeMethodCall(
    MethodCall('notifyStatus', status),
  );
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(_channel.name, data, (ByteData? reply) {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> calls;

  setUp(() {
    calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (MethodCall call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'initialize':
              return true;
            case 'listen':
              // The native recognizer reports 'listening' as soon as it starts.
              await _emitStatus('listening');
              return true;
            case 'stop':
            case 'cancel':
              await _emitStatus('notListening');
              await _emitStatus('doneNoResult');
              return true;
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test(
    'a later service keeps its session when an earlier service shares the plugin',
    () async {
      final earlier = SpeechService(requestMicPermission: () async => true);
      await earlier.init();

      final current = SpeechService(requestMicPermission: () async => true);
      await current.init();
      calls.clear();

      await current.startListening(autoRestart: false);
      await pumpEventQueue();

      expect(calls, ['listen']);
      expect(current.isListeningNotifier.value, isTrue);
    },
  );
}
