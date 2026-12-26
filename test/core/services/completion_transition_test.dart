import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CompetitionService.inclusiveEndDate', () {
    test('one day ends on the same calendar day', () {
      final end = CompetitionService.inclusiveEndDate(
        startDate: DateTime(2026, 8, 4, 14, 30),
        durationDays: 1,
      );
      expect(end, DateTime(2026, 8, 4, 23, 59, 59));
    });

    test('thirty days spans the inclusive calendar range', () {
      final end = CompetitionService.inclusiveEndDate(
        startDate: DateTime(2026, 8, 4),
        durationDays: 30,
      );
      expect(end, DateTime(2026, 9, 2, 23, 59, 59));
    });
  });

  group('CompetitionService.weeklyFridayStartDate', () {
    test('returns the UTC Monday envelope for the Friday cycle week', () {
      expect(
        CompetitionService.weeklyFridayStartDate(DateTime(2026, 9, 4, 14)),
        DateTime.utc(2026, 8, 31),
      );
    });

    test('uses the ISO week cycle key across dates in that week', () {
      expect(
        CompetitionService.weeklyFridayStartDate(DateTime(2026, 9, 7)),
        DateTime.utc(2026, 9, 7),
      );
      expect(
        CompetitionService.weeklyFridayCycleKey(DateTime(2026, 9, 7)),
        '2026-W37',
      );
    });
  });

  group('CompetitionService.buildParticipantRoster', () {
    test('keeps creator first and removes duplicates/whitespace', () {
      expect(
        CompetitionService.buildParticipantRoster(
          creatorId: ' creator ',
          selectedIds: const ['student-1', ' creator ', 'student-1', '  '],
        ),
        ['creator', 'student-1'],
      );
    });
  });

  group('CompetitionService.canDeleteCompetition', () {
    test('admin can delete any competition', () {
      expect(
        CompetitionService.canDeleteCompetition(
          isAdmin: true,
          userId: 'admin',
          creatorId: 'assistant',
        ),
        isTrue,
      );
    });

    test('creator can delete their own competition only', () {
      expect(
        CompetitionService.canDeleteCompetition(
          isAdmin: false,
          userId: 'assistant',
          creatorId: 'assistant',
        ),
        isTrue,
      );
      expect(
        CompetitionService.canDeleteCompetition(
          isAdmin: false,
          userId: 'student',
          creatorId: 'assistant',
        ),
        isFalse,
      );
    });
  });

  group('CompetitionService.computeSelfReadingCompletion', () {
    // ── Below→100 transition ──────────────────────────────────
    test('new in-range page transitions from below 100% to 100%', () {
      const startPage = 1, endPage = 5;
      final completed = [1, 2, 3, 4];
      final result = CompetitionService.computeSelfReadingCompletion(
        currentCompleted: completed,
        page: 5,
        startPage: startPage,
        endPage: endPage,
      );
      expect(result.didBecomeComplete, isTrue);
      expect(result.newPercent, 100.0);
      expect(result.updatedCompleted, [1, 2, 3, 4, 5]);
      expect(result.isNewInRange, isTrue);
    });

    // ── Already complete ──────────────────────────────────────
    test('page in completed list is no-op and does not become complete', () {
      const startPage = 1, endPage = 5;
      final completed = [1, 2, 3, 4, 5];
      final result = CompetitionService.computeSelfReadingCompletion(
        currentCompleted: completed,
        page: 3,
        startPage: startPage,
        endPage: endPage,
      );
      expect(result.didBecomeComplete, isFalse);
      expect(result.newPercent, 100.0);
      expect(result.updatedCompleted, isEmpty);
      expect(result.isNewInRange, isFalse);
    });

    // ── Duplicate page ───────────────────────────────────────
    test('duplicate page returns false with current percent', () {
      const startPage = 1, endPage = 10;
      final completed = [1, 2, 4, 5];
      final result = CompetitionService.computeSelfReadingCompletion(
        currentCompleted: completed,
        page: 2,
        startPage: startPage,
        endPage: endPage,
      );
      expect(result.didBecomeComplete, isFalse);
      expect(result.newPercent, closeTo(40.0, 0.01));
      expect(result.updatedCompleted, isEmpty);
      expect(result.isNewInRange, isFalse);
    });

    // ── Out-of-range page ─────────────────────────────────────
    test('page below startPage is no-op and does not become complete', () {
      const startPage = 5, endPage = 10;
      final completed = [5, 6, 7];
      final result = CompetitionService.computeSelfReadingCompletion(
        currentCompleted: completed,
        page: 3,
        startPage: startPage,
        endPage: endPage,
      );
      expect(result.didBecomeComplete, isFalse);
      expect(result.newPercent, closeTo(50.0, 0.01));
      expect(result.updatedCompleted, isEmpty);
      expect(result.isNewInRange, isFalse);
    });

    test('page above endPage is no-op and does not become complete', () {
      const startPage = 1, endPage = 5;
      final completed = [1, 2];
      final result = CompetitionService.computeSelfReadingCompletion(
        currentCompleted: completed,
        page: 8,
        startPage: startPage,
        endPage: endPage,
      );
      expect(result.didBecomeComplete, isFalse);
      expect(result.newPercent, closeTo(40.0, 0.01));
      expect(result.updatedCompleted, isEmpty);
      expect(result.isNewInRange, isFalse);
    });

    // ── Valid non-completing page ─────────────────────────────
    test('new in-range page below 100% does not become complete', () {
      const startPage = 1, endPage = 10;
      final completed = [1, 2, 3];
      final result = CompetitionService.computeSelfReadingCompletion(
        currentCompleted: completed,
        page: 4,
        startPage: startPage,
        endPage: endPage,
      );
      expect(result.didBecomeComplete, isFalse);
      expect(result.newPercent, closeTo(40.0, 0.01));
      expect(result.updatedCompleted, [1, 2, 3, 4]);
      expect(result.isNewInRange, isTrue);
    });

    // ── Missing/invalid range ─────────────────────────────────
    test('startPage > endPage returns safe non-completing result', () {
      final result = CompetitionService.computeSelfReadingCompletion(
        currentCompleted: [1, 2, 3],
        page: 4,
        startPage: 10,
        endPage: 5,
      );
      expect(result.didBecomeComplete, isFalse);
      expect(result.newPercent, 0.0);
      expect(result.updatedCompleted, isEmpty);
      expect(result.isNewInRange, isFalse);
    });

    test('zero startPage returns safe non-completing result', () {
      final result = CompetitionService.computeSelfReadingCompletion(
        currentCompleted: [1, 2, 3],
        page: 4,
        startPage: 0,
        endPage: 10,
      );
      expect(result.didBecomeComplete, isFalse);
      expect(result.newPercent, 0.0);
      expect(result.updatedCompleted, isEmpty);
      expect(result.isNewInRange, isFalse);
    });

    // ── Deduplication ─────────────────────────────────────────
    test('deduplicates already-in-range pages with possible duplicates', () {
      const startPage = 1, endPage = 5;
      final completed = [1, 1, 2, 3, 3, 4];
      final result = CompetitionService.computeSelfReadingCompletion(
        currentCompleted: completed,
        page: 5,
        startPage: startPage,
        endPage: endPage,
      );
      expect(result.didBecomeComplete, isTrue);
      expect(result.newPercent, 100.0);
      expect(result.updatedCompleted, [1, 2, 3, 4, 5]);
      expect(result.isNewInRange, isTrue);
    });

    test('deduplicates ignoring out-of-range completed pages', () {
      const startPage = 5, endPage = 10;
      final completed = [1, 2, 3, 5, 6, 7, 11, 12];
      final result = CompetitionService.computeSelfReadingCompletion(
        currentCompleted: completed,
        page: 8,
        startPage: startPage,
        endPage: endPage,
      );
      expect(result.didBecomeComplete, isFalse);
      expect(result.newPercent, closeTo(66.6667, 0.01));
      expect(result.updatedCompleted, [5, 6, 7, 8]);
      expect(result.isNewInRange, isTrue);
    });
  });
}
