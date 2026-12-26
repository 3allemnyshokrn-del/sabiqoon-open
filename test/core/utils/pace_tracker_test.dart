import 'package:flutter_test/flutter_test.dart';

import 'package:alsheikh_app/core/utils/pace_tracker.dart';

void main() {
  group('PaceTracker', () {
    test('detects speech after 200 milliseconds above the threshold', () {
      final tracker = PaceTracker();

      tracker.addLevel(0.05, const Duration(milliseconds: 199));
      expect(tracker.isSpeaking, isFalse);

      tracker.addLevel(0.05, const Duration(milliseconds: 1));
      expect(tracker.isSpeaking, isTrue);
    });

    test('detects silence after 400 milliseconds below the threshold', () {
      final tracker = PaceTracker();
      tracker.addLevel(0.1, const Duration(milliseconds: 200));

      tracker.addLevel(0.0, const Duration(milliseconds: 399));
      expect(tracker.isSpeaking, isTrue);

      tracker.addLevel(0.0, const Duration(milliseconds: 1));
      expect(tracker.isSpeaking, isFalse);
    });

    test('calibrates over ten speaking seconds and reports the rate', () {
      final tracker = PaceTracker();

      tracker.addLevel(0.1, const Duration(seconds: 10));

      expect(tracker.isCalibrated, isTrue);
      expect(tracker.speedPerSecond, closeTo(1.0, 0.001));
      expect(tracker.percent, closeTo(10.0, 0.001));

      tracker.addLevel(0.1, const Duration(seconds: 2));
      expect(tracker.percent, closeTo(12.0, 0.001));
    });

    test('applies the manual speed multiplier', () {
      final tracker = PaceTracker()..speedMultiplier = 1.5;

      tracker.addLevel(0.1, const Duration(seconds: 1));

      expect(tracker.speedPerSecond, closeTo(1.5, 0.001));
      expect(tracker.percent, closeTo(1.5, 0.001));
    });

    test('syncTo moves the page position to a tapped percentage', () {
      final tracker = PaceTracker();

      tracker.syncTo(42.5);
      expect(tracker.percent, 42.5);

      tracker.syncTo(120);
      expect(tracker.percent, 100);
      tracker.syncTo(-5);
      expect(tracker.percent, 0);
    });

    test('does not advance beyond 100 percent', () {
      final tracker = PaceTracker();

      tracker.addLevel(0.1, const Duration(seconds: 250));

      expect(tracker.percent, 100);
    });
  });
}
