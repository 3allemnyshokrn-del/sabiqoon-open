// Probe test: prints VOICE_CAUSE verdict lines by design.
// ignore_for_file: avoid_print
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'fake_speech_channel.dart';
import 'package:alsheikh_app/core/services/speech_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('C01 final result without status', () async {
    final fake = FakeSpeechChannel()..install();
    final direct = SpeechToText();
    final statuses = <String>[];
    final signal = Completer<int>();
    final clock = Stopwatch();
    await direct.initialize();
    // initialize() replaces statusListener with its onStatus argument (null
    // here), so the observer must be attached after initialize().
    direct.statusListener = (status) {
      statuses.add(status);
      if (status == 'notListening' && !signal.isCompleted) {
        signal.complete(clock.elapsedMilliseconds);
      }
    };
    clock.start();
    await direct.listen(
      onResult: (_) {},
      listenOptions: SpeechListenOptions(
        pauseFor: const Duration(seconds: 1),
        partialResults: true,
      ),
    );
    fake.emitEndOfSpeech();
    final controlMs = await signal.future;
    final controlOk = controlMs >= 900 && controlMs <= 1500;
    print('VOICE_CAUSE|C01a|signal_after_end_ms=$controlMs|verdict=${controlOk ? 'CONTROL_OK' : 'CONTROL_FAILED'}');
    expect(controlMs, inInclusiveRange(900, 1500));
    await direct.cancel();
    await _waitForDone(fake);

    fake.statusLog.clear();
    final service = SpeechService(requestMicPermission: () async => true);
    await service.init();
    await service.startListening(autoRestart: false);
    fake.emitBeginningOfSpeech();
    fake.emitPartial('الحمد لله رب العالمين');
    fake.emitEndOfSpeech();
    fake.emitFinal('الحمد لله رب العالمين');
    await Future<void>.delayed(const Duration(seconds: 2));
    final listening = service.isListeningNotifier.value;
    final noNotListening = !fake.statusLog.contains('notListening');
    final pauseFor = (fake.listenCalls.last['pauseFor'] as num).toInt();
    final confirmed = listening && noNotListening && pauseFor == 1800000;
    print('VOICE_CAUSE|C01|hypothesis=listening_stays_true_without_notListening|listening_still_true_after_2000ms=$listening|no_notListening_after_final=$noNotListening|pause_for_ms=$pauseFor|verdict=${confirmed ? 'CONFIRMED' : 'REFUTED'}');
    expect(listening, isTrue);
    expect(noNotListening, isTrue);
    expect(pauseFor, 1800000);

    final before = fake.listenCount;
    await service.startListening(autoRestart: false);
    final ignored = fake.listenCount == before;
    print('VOICE_CAUSE|C01b|restart_while_stuck_ignored=$ignored|verdict=${ignored ? 'CONTROL_OK' : 'CONTROL_FAILED'}');
    expect(ignored, isTrue);
    await service.cancelListening();
    await _waitForDone(fake);
    fake.uninstall();
  });
}

Future<void> _waitForDone(FakeSpeechChannel fake) async {
  for (var i = 0; i < 100; i++) {
    if (fake.statusLog.contains('done') || fake.statusLog.contains('doneNoResult')) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for done/doneNoResult');
}
