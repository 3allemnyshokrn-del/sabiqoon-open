// Probe test: prints VOICE_CAUSE verdict lines by design.
// ignore_for_file: avoid_print
import 'package:alsheikh_app/core/utils/voice_display_smoother.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Regression guard (2026-12-02). The original hypothesis, that the smoother
  // makes the display lag behind a new match for four or more ticks, was
  // REFUTED: the display reaches the matched word on the first tick. That is
  // the designed behaviour (test/core/utils/voice_display_smoother_test.dart,
  // "settles to a distant match"), and it keeps the line under the reader
  // (owner rule 1). The owner chose this guard over an easing change.
  // lib/core/utils/voice_display_smoother.dart still has an easing step that
  // the max() after it overrides. It has no effect, and it is not changed here.
  test('C04 guard: the display reaches a new match at once, with no smoother lag', () {
    final smoother = VoiceDisplaySmoother(wordsPerSecond: 2.5)..onMatch(0, 0);
    for (var tick = 0; tick <= 7; tick++) {
      smoother.displayWordAt(tick * 0.066);
    }
    smoother.onMatch(10, 0.5);
    var ticks = 0;
    var t = 0.5;
    while (ticks < 60 && smoother.displayWordAt(t) < 10) {
      ticks++;
      t += 0.066;
    }
    final ms = ticks * 66;
    final noLag = ticks <= 1;
    print('VOICE_CAUSE|C04|guard=display_reaches_new_match_within_one_tick|ticks_to_match=$ticks|ms_to_match=$ms|verdict=${noLag ? 'GUARD_OK' : 'GUARD_FAILED'}');
    expect(ticks, lessThanOrEqualTo(1), reason: 'GUARD C04: the display must reach a new match at once (no smoother lag); measured $ticks ticks');

    final control = VoiceDisplaySmoother(wordsPerSecond: 2.5)..onMatch(0, 0);
    for (var tick = 0; tick <= 7; tick++) {
      control.displayWordAt(tick * 0.066);
    }
    control.onMatch(3, 0.5);
    var controlTicks = 0;
    t = 0.5;
    while (controlTicks < 60 && control.displayWordAt(t) < 3) {
      controlTicks++;
      t += 0.066;
    }
    final controlOk = controlTicks < 60;
    print('VOICE_CAUSE|C04a|hypothesis=finite_below_60_ticks|ticks_to_match=$controlTicks|verdict=${controlOk ? 'CONTROL_OK' : 'CONTROL_FAILED'}');
    expect(controlTicks, lessThan(60));
  });
}
