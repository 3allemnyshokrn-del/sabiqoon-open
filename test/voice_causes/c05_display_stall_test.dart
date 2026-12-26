// Probe test: prints VOICE_CAUSE verdict lines by design.
// ignore_for_file: avoid_print
import 'package:alsheikh_app/core/utils/voice_display_smoother.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('C05 display stall without new matches', () {
    final smoother = VoiceDisplaySmoother(wordsPerSecond: 2.5)..onMatch(20, 0);
    final values = <double>[];
    for (var tick = 0; tick <= (5 / 0.066).floor(); tick++) {
      values.add(smoother.displayWordAt(tick * 0.066));
    }
    var stallIndex = values.length - 1;
    for (var i = 0; i < values.length; i++) {
      if (values.skip(i + 1).every((value) => value == values[i])) {
        stallIndex = i;
        break;
      }
    }
    final stallStart = stallIndex * 0.066;
    final leadWords = values.last - 20;
    final expectedCap = 1.2 * 2.5 < 4 ? 1.2 * 2.5 : 4.0;
    final confirmed = stallStart >= 1.05 && stallStart <= 1.35 && leadWords <= 4.001;
    print('VOICE_CAUSE|C05|hypothesis=stall_1.05_to_1.35_and_lead<=4.001|stall_start_s=${stallStart.toStringAsFixed(2)}|lead_words=${leadWords.toStringAsFixed(2)}|expected_lead_cap=${expectedCap.toStringAsFixed(2)}|verdict=${confirmed ? 'CONFIRMED' : 'REFUTED'}');
    expect(stallStart, inInclusiveRange(1.05, 1.35));
    expect(leadWords, lessThanOrEqualTo(4.001));
  });
}
