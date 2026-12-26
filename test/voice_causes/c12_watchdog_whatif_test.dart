// Probe test: prints VOICE_CAUSE verdict lines by design.
// ignore_for_file: avoid_print
import 'package:alsheikh_app/core/services/speech_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_speech_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('C12 watchdog cancel recovery what-if', () async {
    final fake = FakeSpeechChannel()..install();
    final service = SpeechService(requestMicPermission: () async => true);
    await service.init();
    await service.startListening(autoRestart: false);
    fake.emitPartial('الحمد لله رب العالمين');
    fake.emitFinal('الحمد لله رب العالمين');
    final finalAt = DateTime.now();
    await Future<void>.delayed(const Duration(seconds: 1));
    final cancelAt = DateTime.now();
    DateTime? notListeningAt;
    service.isListeningNotifier.addListener(() {
      if (!service.isListeningNotifier.value) notListeningAt ??= DateTime.now();
    });
    await service.cancelListening();
    notListeningAt ??= DateTime.now();
    await _waitUntil(() => !service.isListeningNotifier.value);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await service.startListening(autoRestart: false);
    await _waitUntil(() => service.isListeningNotifier.value);
    final cancelToNotListening = notListeningAt!.difference(cancelAt).inMilliseconds;
    final finalToListening = DateTime.now().difference(finalAt).inMilliseconds;
    final totalRecovery = DateTime.now().difference(cancelAt).inMilliseconds;
    final confirmed = cancelToNotListening <= 100 && fake.listenCount == 2;
    print('VOICE_CAUSE|C12|hypothesis=watchdog_recovers_within_100ms_and_second_listen|cancel_to_notListening_ms=$cancelToNotListening|final_to_listening_ms=$finalToListening|total_recovery_ms=$totalRecovery|listenCount=${fake.listenCount}|verdict=${confirmed ? 'CONFIRMED' : 'REFUTED'}');
    expect(cancelToNotListening, lessThanOrEqualTo(100));
    expect(fake.listenCount, 2);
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
