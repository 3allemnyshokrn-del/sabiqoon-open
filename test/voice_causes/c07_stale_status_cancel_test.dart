// Probe test: prints VOICE_CAUSE verdict lines by design.
// ignore_for_file: avoid_print
import 'package:alsheikh_app/core/services/speech_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_speech_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('C07 guard: normal restarts are not cancelled by a stale status', () async {
    final fake = FakeSpeechChannel()..install();
    final service = SpeechService(requestMicPermission: () async => true);
    await service.init();
    final initialCancels = fake.cancelCalls;
    for (var cycle = 0; cycle < 10; cycle++) {
      await service.startListening(autoRestart: false);
      fake.emitPartial('الحمد لله');
      fake.emitNotListeningNow();
      await Future<void>.delayed(const Duration(milliseconds: 800));
    }
    final cancels = fake.cancelCalls - initialCancels;
    // Regression guard (2026-12-02). The original hypothesis, that normal
    // restarts are cancelled by the stale-status branch, was REFUTED: the
    // probe measured 0 cancels in 10 cycles. That branch in
    // speech_service.dart (_onPluginStatus) runs only when _shouldBeListening
    // is false, and every normal start sets it to true first.
    final confirmed = cancels == 0;
    print('VOICE_CAUSE|C07|guard=normal_restarts_not_cancelled_by_stale_branch|normal_restart_cancels=$cancels|verdict=${confirmed ? 'GUARD_OK' : 'GUARD_FAILED'}');
    await service.startListening(autoRestart: false);
    final before = fake.cancelCalls;
    await service.cancelListening();
    final afterCancel = fake.cancelCalls;
    fake.emitStatusNow('listening');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final lateCancels = fake.cancelCalls - before;
    final controlOk = lateCancels >= 1 && afterCancel >= before + 1;
    print('VOICE_CAUSE|C07a|hypothesis=late_status_cancelled|late_status_cancels=$lateCancels|verdict=${controlOk ? 'CONTROL_OK' : 'CONTROL_FAILED'}');
    fake.uninstall();
    expect(controlOk, isTrue, reason: 'CONTROL C07a: a late listening status is cancelled');
    expect(confirmed, isTrue, reason: 'GUARD C07: normal restarts must not be cancelled by the stale-status branch (probe measured 0)');
  });
}
