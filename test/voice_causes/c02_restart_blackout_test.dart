// Probe test: prints VOICE_CAUSE verdict lines by design.
// ignore_for_file: avoid_print
import 'package:alsheikh_app/core/services/speech_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_speech_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('C02 restart blackout and estimated lost words', () async {
    final fake = FakeSpeechChannel()..install();
    final service = SpeechService(requestMicPermission: () async => true);
    await service.init();
    await service.startListening(autoRestart: false);
    final clock = Stopwatch()..start();
    int? t0;
    int? t1;
    service.isListeningNotifier.addListener(() {
      if (!service.isListeningNotifier.value) {
        t0 ??= clock.elapsedMilliseconds;
      } else if (t0 != null) {
        t1 ??= clock.elapsedMilliseconds;
      }
    });
    fake.emitPartial('الحمد لله');
    fake.emitNotListeningNow();
    await _waitUntil(() => t0 != null);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await service.startListening(autoRestart: false);
    await _waitUntil(() => t1 != null);
    final blackoutMs = t1! - t0!;
    final confirmed = blackoutMs >= 800 && blackoutMs <= 1000;
    print('VOICE_CAUSE|C02|hypothesis=blackout_ms_800_to_1000|blackout_ms=$blackoutMs|verdict=${confirmed ? 'CONFIRMED' : 'REFUTED'}');
    expect(blackoutMs, inInclusiveRange(800, 1000));
    for (final wps in <double>[1.5, 2.5, 3.5]) {
      final lost = blackoutMs / 1000 * wps;
      print('VOICE_CAUSE|C02|wordsPerSecond=${wps.toStringAsFixed(1)}|lost_words=${lost.toStringAsFixed(1)}');
    }
    await service.cancelListening();
    await _waitUntil(() => fake.statusLog.contains('done'));
    fake.uninstall();
  });
}

Future<void> _waitUntil(bool Function() condition) async {
  for (var i = 0; i < 100; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for condition');
}
