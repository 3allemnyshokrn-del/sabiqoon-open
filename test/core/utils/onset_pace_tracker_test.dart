import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/utils/onset_pace_tracker.dart';

void main() {
  final start = DateTime.utc(2026, 1, 1);

  DateTime at(int milliseconds) =>
      start.add(Duration(milliseconds: milliseconds));

  void addTrain(
    OnsetPaceTracker tracker, {
    required double peak,
    required double valley,
  }) {
    for (var cycle = 0; cycle < 4; cycle++) {
      for (var sample = 0; sample < 8; sample++) {
        final milliseconds = cycle * 264 + sample * 33;
        tracker.addLevel(sample < 5 ? peak : valley, at(milliseconds));
      }
    }
  }

  test('counts repeated syllables separated by silence', () {
    final tracker = OnsetPaceTracker(expectedOnsets: 4);

    addTrain(tracker, peak: 0.2, valley: 0.02);

    expect(tracker.onsets, 4);
  });

  test('counts segments with valleys above the former fixed threshold', () {
    final tracker = OnsetPaceTracker(expectedOnsets: 4);

    addTrain(tracker, peak: 0.12, valley: 0.05);

    expect(tracker.onsets, 4);
  });

  test('counts quiet speech relative to the reader voice mean', () {
    final tracker = OnsetPaceTracker(expectedOnsets: 4);

    addTrain(tracker, peak: 0.02, valley: 0.002);

    expect(tracker.onsets, 4);
  });

  test('does not count steady background noise', () {
    final tracker = OnsetPaceTracker(expectedOnsets: 4);

    for (var milliseconds = 0; milliseconds <= 3000; milliseconds += 33) {
      expect(tracker.addLevel(0.004, at(milliseconds)), isFalse);
    }

    expect(tracker.onsets, 0);
  });

  test('enforces the minimum onset interval after re-arming', () {
    final tracker = OnsetPaceTracker(expectedOnsets: 4);

    expect(tracker.addLevel(0.2, at(0)), isTrue);
    tracker.addLevel(0.02, at(33));
    expect(tracker.addLevel(0.2, at(66)), isFalse);
    tracker.addLevel(0.02, at(99));
    expect(tracker.addLevel(0.2, at(132)), isTrue);
    expect(tracker.onsets, 2);
  });

  test('scales progress and clamps it at 100 percent', () {
    final tracker = OnsetPaceTracker(expectedOnsets: 2, speedMultiplier: 1.5);

    tracker.addLevel(0.2, at(0));
    expect(tracker.progress01, closeTo(0.75, 0.001));
    tracker.addLevel(0.01, at(10));
    tracker.addLevel(0.2, at(130));
    expect(tracker.progress01, 1);
    tracker.addLevel(0.01, at(140));
    tracker.addLevel(0.2, at(260));
    expect(tracker.progress01, 1);

    tracker.reset();
    expect(tracker.onsets, 0);
    expect(tracker.progress01, 0);
    expect(tracker.speedMultiplier, 1);
  });

  test('rejects non-positive and non-finite speed multipliers', () {
    final tracker = OnsetPaceTracker(expectedOnsets: 2);

    expect(() => tracker.speedMultiplier = 0, throwsArgumentError);
    expect(() => tracker.speedMultiplier = -1, throwsArgumentError);
    expect(
      () => tracker.speedMultiplier = double.infinity,
      throwsArgumentError,
    );
    expect(
      () => tracker.speedMultiplier = double.nan,
      throwsArgumentError,
    );
  });

  test('estimates expected onsets from Arabic letters without tashkeel', () {
    expect(OnsetPaceTracker.expectedOnsetsForText('بَسْمِ'), 1);
    expect(OnsetPaceTracker.expectedOnsetsForText(''), 1);
    expect(
      OnsetPaceTracker.expectedOnsetsForText(
        String.fromCharCodes(List<int>.filled(11, 0x0627)),
      ),
      5,
    );
  });
}
