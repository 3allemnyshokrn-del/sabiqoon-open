import 'package:flutter_test/flutter_test.dart';

import 'package:alsheikh_app/core/models/study_plan.dart';

void main() {
  StudyPlan dailyPlan({
    required DateTime startDate,
    required DateTime createdAt,
    int completedPages = 0,
  }) {
    return StudyPlan(
      id: 'test-plan',
      studentUid: 'test-student',
      createdAt: createdAt,
      startDate: startDate,
      targetParts: List<int>.generate(30, (index) => index + 1),
      positions: [
        MemorizationPosition(
          id: 'position-1',
          partId: 1,
          startBoardId: 1,
          perfectBoardsCount: completedPages,
          schedule: [
            for (final day in DayOfWeek.values)
              DaySchedule(
                dayOfWeek: day,
                newBoardsCount: 1,
                reviewBoardsCount: 0,
              ),
          ],
        ),
      ],
    );
  }

  test(
    'counts the selected start date even when the plan was created later',
    () {
      final plan = dailyPlan(
        startDate: DateTime(2026, 6, 13),
        createdAt: DateTime(2026, 9, 1),
      );

      expect(plan.getScheduledNewPagesThrough(DateTime(2026, 9, 13)), 93);
    },
  );

  test('projects the completion date using the same inclusive day rule', () {
    final plan = dailyPlan(
      startDate: DateTime(2026, 6, 13),
      createdAt: DateTime(2026, 9, 1),
    );

    expect(plan.getProjectedTargetDate(), DateTime.utc(2028, 2, 6));
  });

  test('separates today quota from the quota due before today', () {
    final plan = dailyPlan(
      startDate: DateTime(2026, 9, 13),
      createdAt: DateTime(2026, 9, 13),
    );

    expect(plan.getScheduledNewPagesBefore(DateTime(2026, 9, 13)), 0);
    expect(plan.getScheduledNewPagesOn(DateTime(2026, 9, 13)), 1);
  });

  test('does not create a quota before a future start date', () {
    final plan = dailyPlan(
      startDate: DateTime(2026, 9, 14),
      createdAt: DateTime(2026, 9, 13),
    );

    expect(plan.getScheduledNewPagesBefore(DateTime(2026, 9, 13)), 0);
    expect(plan.getScheduledNewPagesOn(DateTime(2026, 9, 13)), 0);
  });

  test('persists every pending daily assignment category', () {
    final position = MemorizationPosition(
      id: 'position-1',
      partId: 1,
      startBoardId: 1,
      pendingNewBoardIds: const [4],
      pendingReviewBoardIds: const [1, 2],
      pendingNearReviewBoardIds: const [3],
      pendingReinforcementBoardIds: const [5, 6],
      nextNewScheduleDate: DateTime(2026, 9, 18),
      nextReviewScheduleDate: DateTime(2026, 9, 18),
      nextNearReviewScheduleDate: DateTime(2026, 9, 18),
      nextReinforcementScheduleDate: DateTime(2026, 9, 18),
    );

    final restored = MemorizationPosition.fromMap(position.toMap());

    expect(restored.pendingNewBoardIds, [4]);
    expect(restored.pendingReviewBoardIds, [1, 2]);
    expect(restored.pendingNearReviewBoardIds, [3]);
    expect(restored.pendingReinforcementBoardIds, [5, 6]);
    expect(restored.nextReinforcementScheduleDate, DateTime.utc(2026, 9, 18));
  });
}
