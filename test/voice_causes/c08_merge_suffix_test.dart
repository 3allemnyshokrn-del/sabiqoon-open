// Probe test: prints VOICE_CAUSE verdict lines by design.
// ignore_for_file: avoid_print
import 'package:alsheikh_app/core/services/speech_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('C08 merge removes repeated suffix', () {
    final service = SpeechService(requestMicPermission: () async => true);
    final ordinary = service.mergeSpeechStrings('الحمد لله رب العالمين', 'الرحمن الرحيم');
    final controlOk = ordinary == 'الحمد لله رب العالمين الرحمن الرحيم';
    print('VOICE_CAUSE|C08a|hypothesis=non_overlapping_phrases_join|merge=$ordinary|verdict=${controlOk ? 'CONTROL_OK' : 'CONTROL_FAILED'}');
    expect(ordinary, 'الحمد لله رب العالمين الرحمن الرحيم');

    const refrain = 'فبأي آلاء ربكما تكذبان';
    final merged = service.mergeSpeechStrings(refrain, refrain);
    final dropped = refrain.trim().split(RegExp(r'\s+')).length;
    final confirmed = merged == refrain;
    print('VOICE_CAUSE|C08|hypothesis=repeated_refrain_dropped|words_dropped=$dropped|merge=$merged|verdict=${confirmed ? 'CONFIRMED' : 'REFUTED'}');
    expect(merged, refrain);

    final extended = service.mergeSpeechStrings(refrain, '$refrain الرحمن');
    print('VOICE_CAUSE|C08b|information=extended_refrain|merge=$extended');
  });
}
