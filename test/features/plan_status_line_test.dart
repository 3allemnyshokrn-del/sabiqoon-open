import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:alsheikh_app/features/mushaf/widgets/plan_status_line.dart';
import 'package:flutter_test/flutter_test.dart';

/// Juz 2 (20 pages), one new page every day from 1 Dec 2026, so the plan
/// ends on 20 Dec. On 11 Dec, 10 pages were due before today, 11 through it.
StudyPlan _plan({int done = 0, String type = 'memorization'}) => StudyPlan(
  id: 'p',
  studentUid: 'u',
  createdAt: DateTime(2026, 12, 1),
  startDate: DateTime(2026, 12, 1),
  targetParts: const [2],
  planType: type,
  positions: [
    MemorizationPosition(
      id: 'pos',
      partId: 2,
      startBoardId: 22,
      perfectBoardsCount: type == 'memorization' ? done : 0,
      readBoardsCount: type == 'reading' ? done : 0,
      schedule: [
        for (final day in DayOfWeek.values)
          DaySchedule(dayOfWeek: day, newBoardsCount: 1, reviewBoardsCount: 0),
      ],
    ),
  ],
);

List<String> _texts(StudyPlan plan, DateTime now) =>
    buildStudyPlanStatus(plan, now: now).map((s) => s.text).toList();

void main() {
  final dec11 = DateTime(2026, 12, 11, 12);

  test('late when below the quota due before today', () {
    expect(_texts(_plan(done: 5), dec11), [
      'أتقنت 5/20 صفحة',
      'متأخر 5 صفحات',
      'يتبقى 9 أيام',
    ]);
  });

  test("on time while only today's quota is missing", () {
    expect(_texts(_plan(done: 10), dec11)[1], 'في الموعد ✓');
    expect(_texts(_plan(done: 11), dec11)[1], 'في الموعد ✓');
  });

  test('ahead when past the quota due through today', () {
    expect(_texts(_plan(done: 13), dec11)[1], 'متقدم صفحتين');
  });

  test('reading plans use قرأت and read pages', () {
    expect(
      _texts(_plan(done: 11, type: 'reading'), dec11).first,
      'قرأت 11/20 صفحة',
    );
  });

  test('past the end date shows what is left', () {
    expect(_texts(_plan(done: 12), DateTime(2026, 12, 25, 12)), [
      'أتقنت 12/20 صفحة',
      'انتهت المدة',
      'بقي 8 صفحات',
    ]);
  });

  test('a plan that has not started says when it starts', () {
    expect(_texts(_plan(), DateTime(2026, 11, 28, 12)), [
      'أتقنت 0/20 صفحة',
      'تبدأ بعد 3 أيام',
    ]);
    expect(_texts(_plan(), DateTime(2026, 11, 30, 12)).last, 'تبدأ غدًا');
  });

  test('last day and completion', () {
    expect(
      _texts(_plan(done: 19), DateTime(2026, 12, 20, 12)).last,
      'آخر يوم في الخطة',
    );
    expect(_texts(_plan(done: 20), dec11), ['اكتملت الخطة 🎉 20/20 صفحة']);
  });
}
