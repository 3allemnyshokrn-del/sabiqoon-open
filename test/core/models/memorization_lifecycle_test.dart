import 'package:alsheikh_app/core/models/memorization_lifecycle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final day0 = DateTime(2026, 9, 1, 18);

  test('legacy evaluation never becomes near review implicitly', () {
    final lifecycle = MemorizationLifecycle.fromMap({
      'status': 'perfect',
      'nextReviewAt': DateTime(2026, 9, 2),
    });

    expect(lifecycle.nearReviewActive, isFalse);
    expect(lifecycle.isNearReviewDue(DateTime(2030)), isFalse);
  });

  test('perfect new page follows exact 1, 3, 7, 14, 28 day ladder', () {
    var lifecycle = const MemorizationLifecycle().applyResult(
      completedAt: day0,
      isPerfect: true,
      wasNewObligation: true,
      wasNearReviewObligation: false,
    );
    expect(lifecycle.nearReviewStage, 1);
    expect(lifecycle.nextNearReviewAt, DateTime.utc(2026, 9, 2));

    final expectedDates = [
      DateTime.utc(2026, 9, 4),
      DateTime.utc(2026, 9, 8),
      DateTime.utc(2026, 9, 15),
      DateTime.utc(2026, 9, 29),
    ];
    var completion = DateTime.utc(2026, 9, 2);
    for (var i = 0; i < expectedDates.length; i++) {
      lifecycle = lifecycle.applyResult(
        completedAt: completion,
        isPerfect: true,
        wasNewObligation: false,
        wasNearReviewObligation: true,
      );
      expect(lifecycle.nearReviewStage, i + 2);
      expect(lifecycle.nextNearReviewAt, expectedDates[i]);
      completion = expectedDates[i];
    }

    lifecycle = lifecycle.applyResult(
      completedAt: completion,
      isPerfect: true,
      wasNewObligation: false,
      wasNearReviewObligation: true,
    );
    expect(lifecycle.nearReviewActive, isFalse);
    expect(lifecycle.oldReviewEligible, isTrue);
  });

  test('failed near review keeps its stage and retries next day', () {
    final stageTwo = MemorizationLifecycle(
      nearReviewActive: true,
      nearReviewStage: 2,
      nextNearReviewAt: DateTime(2026, 9, 3),
    );

    final failed = stageTwo.applyResult(
      completedAt: DateTime(2026, 9, 3, 21),
      isPerfect: false,
      wasNewObligation: false,
      wasNearReviewObligation: true,
    );

    expect(failed.nearReviewStage, 2);
    expect(failed.nextNearReviewAt, DateTime.utc(2026, 9, 4));
    expect(failed.oldReviewEligible, isFalse);
  });

  test(
    'failed new page stays pending and starts near review after recovery',
    () {
      var lifecycle = const MemorizationLifecycle().applyResult(
        completedAt: day0,
        isPerfect: false,
        wasNewObligation: true,
        wasNearReviewObligation: false,
      );
      expect(lifecycle.newMemorizationPending, isTrue);
      expect(lifecycle.nearReviewActive, isFalse);

      lifecycle = lifecycle.applyResult(
        completedAt: DateTime(2026, 9, 2),
        isPerfect: true,
        wasNewObligation: false,
        wasNearReviewObligation: false,
      );
      expect(lifecycle.newMemorizationPending, isFalse);
      expect(lifecycle.nearReviewStage, 1);
      expect(lifecycle.nextNearReviewAt, DateTime.utc(2026, 9, 3));
    },
  );

  test(
    'one-year daily plan graduates every page without an unbounded queue',
    () {
      final start = DateTime(2026, 1, 1);
      final pages = <int, MemorizationLifecycle>{};
      var maximumDueInOneDay = 0;

      for (var day = 0; day < 393; day++) {
        final date = start.add(Duration(days: day));
        if (day < 365) {
          pages[day] = const MemorizationLifecycle().applyResult(
            completedAt: date,
            isPerfect: true,
            wasNewObligation: true,
            wasNearReviewObligation: false,
          );
        }

        final due = pages.entries.where((entry) {
          final lifecycle = entry.value;
          return lifecycle.isNearReviewDue(date);
        }).toList();
        if (due.length > maximumDueInOneDay) maximumDueInOneDay = due.length;
        for (final entry in due) {
          pages[entry.key] = entry.value.applyResult(
            completedAt: date,
            isPerfect: true,
            wasNewObligation: false,
            wasNearReviewObligation: true,
          );
        }
      }

      expect(maximumDueInOneDay, lessThanOrEqualTo(5));
      expect(pages.values.every((page) => page.oldReviewEligible), isTrue);
    },
  );
}
