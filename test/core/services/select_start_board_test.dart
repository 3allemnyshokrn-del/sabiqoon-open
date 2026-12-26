import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:flutter_test/flutter_test.dart';

Board board(int page, {int? boardId}) => Board(
  id: 'board-$page-${boardId ?? page}',
  boardId: boardId ?? page,
  partId: 1,
  title: 'Page $page',
  startSurah: '',
  startVerse: '',
  endSurah: '',
  endVerse: '',
  pageNumber: page,
  imageMadina: '',
  imageShamrali: '',
  videoUrl: '',
  audioUrl: '',
  hTop: 0,
  hLeft: 0,
  hWidth: 100,
  hHeight: 100,
);

void main() {
  group('CompetitionService.selectStartBoard', () {
    test(
      'selects the first missing page instead of max completed plus one',
      () {
        final result = CompetitionService.selectStartBoard(
          boards: [board(4), board(1), board(3), board(2)],
          startPage: 1,
          endPage: 4,
          rawCompletedPages: [1, 2, 4],
        );

        expect(result.startBoard.pageNumber, 3);
        expect(result.index, 2);
        expect(result.sortedBoards.map((item) => item.pageNumber), [
          1,
          2,
          3,
          4,
        ]);
      },
    );

    test('uses first page when progress is empty and last when complete', () {
      final boards = [board(1), board(2), board(3)];
      expect(
        CompetitionService.selectStartBoard(
          boards: boards,
          startPage: 1,
          endPage: 3,
          rawCompletedPages: const [],
        ).startBoard.pageNumber,
        1,
      );
      expect(
        CompetitionService.selectStartBoard(
          boards: boards,
          startPage: 1,
          endPage: 3,
          rawCompletedPages: [1, 2, 3],
        ).startBoard.pageNumber,
        3,
      );
    });

    test(
      'ignores malformed, fractional, duplicate, and out-of-range progress',
      () {
        final result = CompetitionService.selectStartBoard(
          boards: [board(1), board(2), board(3)],
          startPage: 1,
          endPage: 3,
          rawCompletedPages: [1, 1, 2.5, '2', 99],
        );

        expect(result.startBoard.pageNumber, 2);
      },
    );

    test('sorts equal pages by boardId without mutating input', () {
      final input = [board(2), board(1, boardId: 2), board(1, boardId: 1)];
      final originalIds = input.map((item) => item.boardId).toList();
      final result = CompetitionService.selectStartBoard(
        boards: input,
        startPage: 1,
        endPage: 2,
        rawCompletedPages: const [],
      );

      expect(result.sortedBoards.map((item) => item.boardId), [1, 2, 2]);
      expect(input.map((item) => item.boardId), originalIds);
    });

    test('rejects invalid ranges and empty valid board sets', () {
      expect(
        () => CompetitionService.selectStartBoard(
          boards: [board(1)],
          startPage: 3,
          endPage: 2,
          rawCompletedPages: const [],
        ),
        throwsFormatException,
      );
      expect(
        () => CompetitionService.selectStartBoard(
          boards: [board(1)],
          startPage: 2,
          endPage: 3,
          rawCompletedPages: const [],
        ),
        throwsFormatException,
      );
    });
  });

  group('CompetitionService.buildPendingHifzBoards', () {
    test('completed [1..10, 12..15] -> pending queue starts [11, 16, ...]', () {
      final boards = List.generate(20, (i) => board(i + 1));
      final completed = [
        for (int p = 1; p <= 10; p++) p,
        for (int p = 12; p <= 15; p++) p,
      ];
      final result = CompetitionService.buildPendingHifzBoards(
        boards: boards,
        startPage: 1,
        endPage: 20,
        rawCompletedPages: completed,
      );
      expect(result, isNotNull);
      expect(result!.map((b) => b.pageNumber), [11, 16, 17, 18, 19, 20]);
    });

    test('all complete returns null', () {
      final result = CompetitionService.buildPendingHifzBoards(
        boards: [board(1), board(2), board(3)],
        startPage: 1,
        endPage: 3,
        rawCompletedPages: [1, 2, 3],
      );
      expect(result, isNull);
    });

    test('no progress returns all boards in order', () {
      final result = CompetitionService.buildPendingHifzBoards(
        boards: [board(3), board(1), board(2)],
        startPage: 1,
        endPage: 3,
        rawCompletedPages: const [],
      );
      expect(result, isNotNull);
      expect(result!.map((b) => b.pageNumber), [1, 2, 3]);
    });

    test('ignores invalid and out-of-range progress', () {
      final result = CompetitionService.buildPendingHifzBoards(
        boards: [board(1), board(2), board(3)],
        startPage: 1,
        endPage: 3,
        rawCompletedPages: [1, 1, 2.5, '2', 99],
      );
      expect(result, isNotNull);
      expect(result!.map((b) => b.pageNumber), [2, 3]);
    });

    test('rejects invalid ranges', () {
      expect(
        () => CompetitionService.buildPendingHifzBoards(
          boards: [board(1)],
          startPage: 3,
          endPage: 2,
          rawCompletedPages: const [],
        ),
        throwsFormatException,
      );
    });
  });

  group('CompetitionService.buildPendingRecitationBoards', () {
    test(
      'selects the smallest unapproved page when completed pages have gaps',
      () {
        final boards = List.generate(5, (i) => board(i + 1));

        final whilePage2IsPending =
            CompetitionService.buildPendingRecitationBoards(
              boards: boards,
              startPage: 1,
              endPage: 5,
              rawCompletedPages: [1, 3],
            );
        final afterPage2IsApproved =
            CompetitionService.buildPendingRecitationBoards(
              boards: boards,
              startPage: 1,
              endPage: 5,
              rawCompletedPages: [1, 2, 3],
            );

        expect(whilePage2IsPending.first.pageNumber, 2);
        expect(afterPage2IsApproved.first.pageNumber, 4);
      },
    );

    test('filters completed pages with gap', () {
      final boards = List.generate(12, (i) => board(i + 1));
      final result = CompetitionService.buildPendingRecitationBoards(
        boards: boards,
        startPage: 1,
        endPage: 12,
        rawCompletedPages: [1, 2, 3, 4, 5, 7, 8, 9, 10],
      );
      expect(result.map((b) => b.pageNumber), [6, 11, 12]);
    });

    test('completed 1..10,12..15 -> pending starts at 11 then 16', () {
      final boards = List.generate(20, (i) => board(i + 1));
      final completed = [
        for (int p = 1; p <= 10; p++) p,
        for (int p = 12; p <= 15; p++) p,
      ];
      final result = CompetitionService.buildPendingRecitationBoards(
        boards: boards,
        startPage: 1,
        endPage: 20,
        rawCompletedPages: completed,
      );
      expect(result.map((b) => b.pageNumber), [11, 16, 17, 18, 19, 20]);
    });

    test('empty progress returns all boards in order', () {
      final result = CompetitionService.buildPendingRecitationBoards(
        boards: [board(1), board(2), board(3)],
        startPage: 1,
        endPage: 3,
        rawCompletedPages: const [],
      );
      expect(result.map((b) => b.pageNumber), [1, 2, 3]);
    });

    test('throws NoRecitationPagesRemaining when all pages completed', () {
      expect(
        () => CompetitionService.buildPendingRecitationBoards(
          boards: [board(1), board(2)],
          startPage: 1,
          endPage: 2,
          rawCompletedPages: [1, 2],
        ),
        throwsA(isA<NoRecitationPagesRemaining>()),
      );
    });

    test(
      'ignores invalid, fractional, duplicate, and out-of-range progress',
      () {
        final result = CompetitionService.buildPendingRecitationBoards(
          boards: [board(1), board(2), board(3)],
          startPage: 1,
          endPage: 3,
          rawCompletedPages: [1, 1, 2.5, '2', 99],
        );
        expect(result.map((b) => b.pageNumber), [2, 3]);
      },
    );

    test('sorts equal pages by boardId', () {
      final result = CompetitionService.buildPendingRecitationBoards(
        boards: [board(2), board(1, boardId: 2), board(1, boardId: 1)],
        startPage: 1,
        endPage: 2,
        rawCompletedPages: [],
      );
      expect(result.map((b) => b.boardId), [1, 2, 2]);
    });

    test('rejects invalid ranges', () {
      expect(
        () => CompetitionService.buildPendingRecitationBoards(
          boards: [board(1)],
          startPage: 3,
          endPage: 2,
          rawCompletedPages: const [],
        ),
        throwsFormatException,
      );
    });
  });
}
