import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/utils/assigned_board_navigation.dart';

Board _board({
  String? id,
  required int partId,
  required int boardId,
  int? pageNumber,
}) => Board(
  id: id,
  boardId: boardId,
  partId: partId,
  title: '',
  startSurah: '',
  startVerse: '',
  endSurah: '',
  endVerse: '',
  pageNumber: pageNumber,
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
  group('assignedBoardIndex', () {
    test('maps a browsed page to its non-contiguous assignment index', () {
      final assigned = [
        _board(id: 'page-22', partId: 2, boardId: 1, pageNumber: 22),
        _board(id: 'page-28', partId: 2, boardId: 7, pageNumber: 28),
        _board(id: 'page-35', partId: 2, boardId: 14, pageNumber: 35),
      ];

      expect(
        assignedBoardIndex(
          _board(id: 'page-35', partId: 2, boardId: 14, pageNumber: 35),
          assigned,
        ),
        2,
      );
    });

    test('matches the same Quran page when document IDs differ', () {
      final assigned = [
        _board(id: 'server-board-id', partId: 3, boardId: 9, pageNumber: 57),
      ];

      expect(
        assignedBoardIndex(
          _board(id: 'jump-placeholder', partId: 3, boardId: 9, pageNumber: 57),
          assigned,
        ),
        0,
      );
    });

    test('does not treat a reference page as an assigned page', () {
      final assigned = [
        _board(id: 'page-22', partId: 2, boardId: 1, pageNumber: 22),
      ];

      expect(
        assignedBoardIndex(
          _board(id: 'page-23', partId: 2, boardId: 2, pageNumber: 23),
          assigned,
        ),
        -1,
      );
    });
  });

  group('shouldSyncToSessionAssignmentIndex', () {
    test('ignores a repeated index from an unrelated session snapshot', () {
      expect(
        shouldSyncToSessionAssignmentIndex(
          lastObservedIndex: 2,
          currentIndex: 2,
        ),
        isFalse,
      );
    });

    test('syncs when the assigned index changes', () {
      expect(
        shouldSyncToSessionAssignmentIndex(
          lastObservedIndex: 2,
          currentIndex: 3,
        ),
        isTrue,
      );
    });

    test('accepts the first observed assignment index', () {
      expect(
        shouldSyncToSessionAssignmentIndex(
          lastObservedIndex: null,
          currentIndex: 0,
        ),
        isTrue,
      );
    });

    test('retries the same index after a failed page load', () {
      expect(
        shouldSyncToSessionAssignmentIndex(
          lastObservedIndex: 2,
          currentIndex: 2,
          failedIndex: 2,
        ),
        isTrue,
      );
    });
  });
}
