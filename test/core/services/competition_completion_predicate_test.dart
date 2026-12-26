import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';

void main() {
  group('isCompetitionComplete', () {
    test('full range, unique pages', () {
      expect(
        CompetitionService.isCompetitionComplete(
          completedPages: [1, 2, 3, 4, 5],
          startPage: 1,
          endPage: 5,
        ),
        isTrue,
      );
    });

    test('full range with duplicates', () {
      expect(
        CompetitionService.isCompetitionComplete(
          completedPages: [1, 1, 2, 3, 3, 4, 5, 5],
          startPage: 1,
          endPage: 5,
        ),
        isTrue,
      );
    });

    test('partial progress', () {
      expect(
        CompetitionService.isCompetitionComplete(
          completedPages: [1, 2, 3],
          startPage: 1,
          endPage: 5,
        ),
        isFalse,
      );
    });

    test('gap with out-of-range pages', () {
      expect(
        CompetitionService.isCompetitionComplete(
          completedPages: [1, 2, 3, 10, 11],
          startPage: 1,
          endPage: 5,
        ),
        isFalse,
      );
    });

    test('null progress', () {
      expect(
        CompetitionService.isCompetitionComplete(
          completedPages: null,
          startPage: 1,
          endPage: 5,
        ),
        isFalse,
      );
    });

    test('empty progress', () {
      expect(
        CompetitionService.isCompetitionComplete(
          completedPages: [],
          startPage: 1,
          endPage: 5,
        ),
        isFalse,
      );
    });

    test('single-page range completed', () {
      expect(
        CompetitionService.isCompetitionComplete(
          completedPages: [7],
          startPage: 7,
          endPage: 7,
        ),
        isTrue,
      );
    });

    test('single-page range not completed', () {
      expect(
        CompetitionService.isCompetitionComplete(
          completedPages: [],
          startPage: 7,
          endPage: 7,
        ),
        isFalse,
      );
    });

    test('invalid reversed range', () {
      expect(
        CompetitionService.isCompetitionComplete(
          completedPages: [1, 2, 3],
          startPage: 5,
          endPage: 1,
        ),
        isFalse,
      );
    });
  });

  group('isCompetitionCompleteForCycle', () {
    test('accepts completed pages from the active cycle', () {
      expect(
        CompetitionService.isCompetitionCompleteForCycle(
          competitionId: 'comp',
          competitionCycleId: 'cycle-2',
          progressCycleId: 'cycle-2',
          completedPages: [1, 2],
          startPage: 1,
          endPage: 2,
        ),
        isTrue,
      );
    });

    test('does not reuse completed pages from an earlier cycle', () {
      expect(
        CompetitionService.isCompetitionCompleteForCycle(
          competitionId: 'comp',
          competitionCycleId: 'cycle-2',
          progressCycleId: 'cycle-1',
          completedPages: [1, 2],
          startPage: 1,
          endPage: 2,
        ),
        isFalse,
      );
    });

    test(
      'legacy missing cycleId is treated as the original competition cycle',
      () {
        expect(
          CompetitionService.isCompetitionCompleteForCycle(
            competitionId: 'comp',
            competitionCycleId: 'cycle-2',
            progressCycleId: null,
            completedPages: [1, 2],
            startPage: 1,
            endPage: 2,
          ),
          isFalse,
        );
        expect(
          CompetitionService.isCompetitionCompleteForCycle(
            competitionId: 'comp',
            competitionCycleId: 'comp',
            progressCycleId: null,
            completedPages: [1, 2],
            startPage: 1,
            endPage: 2,
          ),
          isTrue,
        );
      },
    );
  });
}
