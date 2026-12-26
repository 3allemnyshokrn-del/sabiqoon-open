import 'package:flutter_test/flutter_test.dart';

import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/utils/finger_tracker_release.dart';

void main() {
  group('shouldClearFingerTrackerOnRelease', () {
    test('keeps free reading without a routine', () {
      expect(
        shouldClearFingerTrackerOnRelease(
          mode: AppMode.freeReading,
          routineTitle: null,
        ),
        isFalse,
      );
    });

    test('clears free reading with a routine', () {
      expect(
        shouldClearFingerTrackerOnRelease(
          mode: AppMode.freeReading,
          routineTitle: 'Daily reading',
        ),
        isTrue,
      );
    });

    test('clears plan reading', () {
      expect(
        shouldClearFingerTrackerOnRelease(
          mode: AppMode.planReading,
          routineTitle: null,
        ),
        isTrue,
      );
    });

    test('clears competition reading', () {
      expect(
        shouldClearFingerTrackerOnRelease(
          mode: AppMode.compReading,
          routineTitle: null,
        ),
        isTrue,
      );
    });
  });
}
