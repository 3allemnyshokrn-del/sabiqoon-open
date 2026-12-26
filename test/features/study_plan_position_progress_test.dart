import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:flutter_test/flutter_test.dart';

MemorizationPosition _pos(String id, int part, int start, int done) =>
    MemorizationPosition(
      id: id,
      partId: part,
      startBoardId: start,
      perfectBoardsCount: done,
      schedule: [
        DaySchedule(
          dayOfWeek: DayOfWeek.values.first,
          newBoardsCount: 1,
          reviewBoardsCount: 0,
        ),
      ],
    );

void main() {
  test('position progress adds up to the plan total and is capped', () {
    final plan = StudyPlan(
      id: 'p',
      studentUid: 'u',
      createdAt: DateTime(2026, 12, 1),
      startDate: DateTime(2026, 12, 1),
      targetParts: const [2, 3],
      positions: [_pos('a', 2, 22, 4), _pos('b', 3, 42, 999)],
    );
    final a = plan.getPositionProgress(plan.positions[0]);
    final b = plan.getPositionProgress(plan.positions[1]);
    expect(a.done, 4);
    expect(b.done, b.total);
    expect(a.done + b.done, plan.getCompletedPagesCount());
    expect(a.total + b.total, plan.getTotalPagesCount());
  });
}
