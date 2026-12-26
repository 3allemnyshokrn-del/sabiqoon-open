import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/models/board_category.dart';
import 'package:alsheikh_app/core/models/recitation_request.dart';

Board _board({int? id, int boardId = 1, int partId = 1}) => Board(
  id: id != null ? 'b$id' : null,
  boardId: boardId,
  partId: partId,
  title: '',
  startSurah: '',
  startVerse: '',
  endSurah: '',
  endVerse: '',
  pageNumber: null,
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
  group('BoardCategory precedence (ت > م > ج)', () {
    test('reinforcement overwrites review for same board', () {
      final map = buildCategoryMap([
        const BoardCategoryAssignmentGroup(
          partId: 1,
          reviewBoardIds: [5],
          reinforcementBoardIds: [5],
        ),
      ]);
      expect(map['1-5'], equals(BoardCategory.reinforcement));
    });

    test('reinforcement overwrites newMemorization for same board', () {
      final map = buildCategoryMap([
        const BoardCategoryAssignmentGroup(
          partId: 1,
          boardIds: [3],
          reinforcementBoardIds: [3],
        ),
      ]);
      expect(map['1-3'], equals(BoardCategory.reinforcement));
    });

    test('review overwrites newMemorization for same board', () {
      final map = buildCategoryMap([
        const BoardCategoryAssignmentGroup(
          partId: 1,
          boardIds: [7],
          reviewBoardIds: [7],
        ),
      ]);
      expect(map['1-7'], equals(BoardCategory.review));
    });

    test('near review overwrites regular review for same board', () {
      final map = buildCategoryMap([
        const BoardCategoryAssignmentGroup(
          partId: 1,
          reviewBoardIds: [8],
          nearReviewBoardIds: [8],
        ),
      ]);
      expect(map['1-8'], equals(BoardCategory.nearReview));
    });
  });

  group('Duplicate suppression in buildDeduplicatedNavigableBoards', () {
    test('same board in review + reinforcement returns one entry', () {
      final board = _board(boardId: 5, partId: 1);
      final result = buildDeduplicatedNavigableBoards(
        newBoards: [],
        reviewBoards: [board],
        reinforcementBoards: [board],
      );
      expect(result.length, equals(1));
      expect(result.first.boardId, equals(5));
    });

    test('equal boardId in two different parts returns two entries', () {
      final board1 = _board(boardId: 10, partId: 1);
      final board2 = _board(boardId: 10, partId: 2);
      final result = buildDeduplicatedNavigableBoards(
        newBoards: [board1],
        reviewBoards: [board2],
        reinforcementBoards: [],
      );
      expect(result.length, equals(2));
      expect(result[0].partId, equals(1));
      expect(result[1].partId, equals(2));
    });
  });

  group('boardCompositeKey uniqueness', () {
    test('same partId and boardId produces identical key', () {
      expect(boardCompositeKey(1, 5), equals('1-5'));
    });

    test('different partId same boardId produces different keys', () {
      expect(boardCompositeKey(1, 5), isNot(equals('2-5')));
    });
  });

  group('RequestSegment legacy backward compatibility', () {
    test('fromMap without reinforcementBoardIds returns empty list', () {
      final segment = RequestSegment.fromMap({
        'partId': 1,
        'boardIds': [1, 2, 3],
        'reviewBoardIds': [4, 5],
      });
      expect(segment.reinforcementBoardIds, isEmpty);
      expect(segment.nearReviewBoardIds, isEmpty);
    });

    test('fromMap with reinforcementBoardIds reads correctly', () {
      final segment = RequestSegment.fromMap({
        'partId': 2,
        'boardIds': [1],
        'reviewBoardIds': [2],
        'reinforcementBoardIds': [3, 4],
      });
      expect(segment.reinforcementBoardIds, equals([3, 4]));
    });

    test('allRequestedBoardIds includes every category', () {
      final segment = RequestSegment(
        partId: 2,
        boardIds: [1],
        reviewBoardIds: [2],
        nearReviewBoardIds: [3],
        reinforcementBoardIds: [4, 5],
        extraNewBoardIds: [6, 7],
        extraReviewBoardIds: [8],
      );
      expect(segment.allRequestedBoardIds, equals([1, 2, 3, 4, 5, 6, 7, 8]));
      expect(segment.allExtraBoardIds, equals([6, 7, 8]));
    });

    test('legacy maps without extra fields remain compatible', () {
      final segment = RequestSegment.fromMap({
        'partId': 1,
        'boardIds': [1],
        'reviewBoardIds': [2],
      });
      expect(segment.extraNewBoardIds, isEmpty);
      expect(segment.extraReviewBoardIds, isEmpty);
      expect(segment.toMap().containsKey('extraNewBoardIds'), isFalse);
    });
  });

  group('compareBoardsByPartAndId ordering', () {
    test('sorts by partId first, then boardId', () {
      final boards = <Board>[
        _board(boardId: 5, partId: 2),
        _board(boardId: 1, partId: 1),
        _board(boardId: 3, partId: 1),
      ];
      sortBoardsCanonical(boards);
      expect(boards[0].partId, equals(1));
      expect(boards[0].boardId, equals(1));
      expect(boards[1].partId, equals(1));
      expect(boards[1].boardId, equals(3));
      expect(boards[2].partId, equals(2));
      expect(boards[2].boardId, equals(5));
    });
  });
}
