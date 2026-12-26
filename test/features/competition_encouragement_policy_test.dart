import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/features/competitions/competition_encouragement_policy.dart';

void main() {
  group('CompetitionEncouragementPolicy', () {
    final start = DateTime(2026, 11, 1);

    CompetitionEncouragementEvent? select({
      required int previous,
      required int current,
      required int total,
      int durationDays = 1,
      DateTime? today,
    }) => CompetitionEncouragementPolicy.selectEvent(
      previousCompletedPages: previous,
      currentCompletedPages: current,
      totalPages: total,
      durationDays: durationDays,
      startDate: start,
      today: today ?? start,
    );

    test('a one-page competition has no intermediate celebration', () {
      expect(CompetitionEncouragementPolicy.milestonesFor(1), isEmpty);
      expect(select(previous: 0, current: 1, total: 1), isNull);
    });

    test('1/2 selects 50% only and carries the completed count', () {
      final event = select(previous: 0, current: 1, total: 2);
      expect(event?.milestonePercent, 50);
      expect(event?.completedPages, 1);
      expect(event?.totalPages, 2);
      expect(event?.actualPercent, 50);
    });

    test('1/3 selects 30% while showing the actual 33% progress', () {
      final event = select(previous: 0, current: 1, total: 3);
      expect(event?.milestonePercent, 30);
      expect(event?.actualPercent, 33);
    });

    test('2/3 selects 60% while showing the actual 67% progress', () {
      final event = select(previous: 1, current: 2, total: 3);
      expect(event?.milestonePercent, 60);
      expect(event?.actualPercent, 67);
    });

    test('a jump across milestones emits only the highest crossed marker', () {
      final event = select(previous: 0, current: 7, total: 10);
      expect(event?.milestonePercent, 70);
    });

    test('100% belongs only to the final celebration', () {
      expect(select(previous: 2, current: 3, total: 3), isNull);
      expect(CompetitionEncouragementPolicy.milestonesFor(3), [
        10,
        20,
        30,
        40,
        50,
        60,
        70,
        80,
        90,
      ]);
    });

    test('repeating the same confirmed count emits no second event', () {
      expect(select(previous: 1, current: 1, total: 2), isNull);
    });

    test('combines the existing daily goal with the same milestone event', () {
      final event = select(
        previous: 140,
        current: 182,
        total: 604,
        durationDays: 30,
        today: DateTime(2026, 11, 7),
      );
      expect(event?.milestonePercent, 30);
      expect(event?.reachedDailyGoal, isTrue);
      expect(event?.dayNumber, 7);
      expect(event?.dailyTargetPages, 141);
      expect(event?.completedPages, 182);
    });

    test('does not repeat a daily goal after it was already crossed', () {
      expect(
        select(previous: 20, current: 21, total: 604, durationDays: 30),
        isNull,
      );
    });

    test(
      'a daily goal below the next milestone still emits one daily event',
      () {
        final event = select(
          previous: 19,
          current: 20,
          total: 604,
          durationDays: 30,
        );
        expect(event?.milestonePercent, isNull);
        expect(event?.reachedDailyGoal, isTrue);
      },
    );

    test('omits daily goals when the competition pace is not meaningful', () {
      expect(
        select(previous: 1, current: 2, total: 100, durationDays: 7),
        isNull,
      );
    });
  });

  group('CompetitionEncouragementPolicy.paceFor', () {
    final start = DateTime(2026, 11, 1);

    void expectPace(
      int completed,
      int day,
      CompetitionPaceState state,
      int pages, {
      int total = 604,
      int days = 30,
    }) {
      final pace = CompetitionEncouragementPolicy.paceFor(
        completedPages: completed,
        totalPages: total,
        durationDays: days,
        startDate: start,
        today: start.add(Duration(days: day - 1, hours: 12)),
      );
      expect(pace?.state, state);
      expect(pace?.pages, pages);
    }

    test('a full Quran in 30 days starts with 20 pages due', () {
      expectPace(0, 1, CompetitionPaceState.due, 20);
      expectPace(12, 1, CompetitionPaceState.due, 8);
      expectPace(20, 1, CompetitionPaceState.done, 0);
    });

    test('unread earlier pages are late and extra pages are ahead', () {
      expectPace(12, 2, CompetitionPaceState.late, 8);
      expectPace(32, 2, CompetitionPaceState.due, 8);
      expectPace(52, 2, CompetitionPaceState.ahead, 12);
    });

    test('a one-day competition is due in full, then finished', () {
      expectPace(5, 1, CompetitionPaceState.due, 7, total: 12, days: 1);
      expectPace(12, 1, CompetitionPaceState.finished, 0, total: 12, days: 1);
    });

    test('a small long competition can have a day with nothing due', () {
      expectPace(0, 1, CompetitionPaceState.none, 0, total: 10);
    });

    test('the last day covers every remaining page', () {
      expectPace(600, 30, CompetitionPaceState.due, 4);
    });

    test('before the start it has not begun', () {
      final pace = CompetitionEncouragementPolicy.paceFor(
        completedPages: 0,
        totalPages: 604,
        durationDays: 30,
        startDate: start,
        today: start.subtract(const Duration(days: 1)),
      );
      expect(pace?.state, CompetitionPaceState.notStarted);
    });
  });
}
