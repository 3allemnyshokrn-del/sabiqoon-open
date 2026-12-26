import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/utils/voice_display_smoother.dart';

void main() {
  group('VoiceDisplaySmoother', () {
    test('does not move before the first match', () {
      final smoother = VoiceDisplaySmoother(wordsPerSecond: 1.0);

      expect(smoother.displayWordAt(0.0), -1.0);
      expect(smoother.displayWordAt(1000.0), -1.0);
    });

    test('display position is monotonic, including after stale matches', () {
      final smoother = VoiceDisplaySmoother(wordsPerSecond: 1.0);
      smoother.onMatch(0, 1.0);

      final positions = <double>[
        smoother.displayWordAt(1.0),
        smoother.displayWordAt(1.2),
        smoother.displayWordAt(1.4),
      ];
      smoother.onMatch(1, 2.0);
      smoother.onMatch(0, 1.5); // A stale match must be ignored.
      positions.add(smoother.displayWordAt(2.2));
      positions.add(smoother.displayWordAt(2.5));

      for (var i = 1; i < positions.length; i++) {
        expect(positions[i], greaterThanOrEqualTo(positions[i - 1]));
      }
    });

    test('never extrapolates more than four words ahead', () {
      final smoother = VoiceDisplaySmoother(wordsPerSecond: 1.0);
      smoother.onMatch(0, 1.0);

      expect(smoother.displayWordAt(100.0), lessThanOrEqualTo(4.0));
    });

    test('settles to a distant match and retains at least 90 percent', () {
      final smoother = VoiceDisplaySmoother(wordsPerSecond: 1.0);
      smoother.onMatch(0, 1.0);
      smoother.displayWordAt(1.0);
      smoother.onMatch(4, 2.0);

      final atMatch = smoother.displayWordAt(2.0);
      expect(atMatch, closeTo(4.0, 0.01));

      final after600ms = smoother.displayWordAt(2.6);
      expect(after600ms, greaterThanOrEqualTo(4.0 * 0.9));
    });

    test('moves at approximately the reading pace between matches', () {
      final smoother = VoiceDisplaySmoother(wordsPerSecond: 1.0);
      smoother.onMatch(0, 1.0);
      smoother.displayWordAt(1.0);
      smoother.displayWordAt(1.5);
      smoother.onMatch(1, 2.0);

      final start = smoother.displayWordAt(2.0);
      final end = smoother.displayWordAt(2.5);

      // Half a second at about one word per second, within 30 percent.
      expect(end - start, inInclusiveRange(0.35, 0.65));
    });

    test('pace estimate respects both reference-speed bounds', () {
      final fast = VoiceDisplaySmoother(wordsPerSecond: 1.0);
      fast.onMatch(0, 1.0);
      fast.onMatch(1, 1.1);
      fast.displayWordAt(1.1);
      final fastAdvance = fast.displayWordAt(1.6) - 1.0;
      expect(fastAdvance, closeTo(1.5 * 0.5, 0.001));

      final slow = VoiceDisplaySmoother(wordsPerSecond: 1.0);
      slow.onMatch(0, 1.0);
      slow.onMatch(1, 1.1);
      var time = 1.1;
      for (var index = 2; index <= 40; index++) {
        time += 10.0;
        slow.onMatch(index, time);
      }
      final matchedIndex = 40.0;
      slow.displayWordAt(time);
      final slowAdvance = slow.displayWordAt(time + 1.0) - matchedIndex;
      expect(slowAdvance, closeTo(0.5, 0.001));
    });

    test('does not run ahead during a long pause', () {
      final smoother = VoiceDisplaySmoother(wordsPerSecond: 1.0);
      smoother.onMatch(0, 1.0);
      smoother.displayWordAt(1.0);

      expect(smoother.displayWordAt(10.0), lessThanOrEqualTo(1.2 + 1e-9));
    });

    test('reset clears match and pace history', () {
      final smoother = VoiceDisplaySmoother(wordsPerSecond: 1.0);
      smoother.onMatch(0, 1.0);
      smoother.onMatch(1, 1.1);
      smoother.displayWordAt(1.1);
      smoother.displayWordAt(1.6);

      smoother.reset();
      expect(smoother.displayWordAt(100.0), -1.0);

      smoother.onMatch(0, 1.0);
      expect(smoother.displayWordAt(1.0), 0.0);
      // Half a second at the reference pace of one word per second.
      expect(smoother.displayWordAt(1.5), closeTo(0.5, 0.001));
    });
  });
}
