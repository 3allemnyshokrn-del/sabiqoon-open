import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/utils/plan_board_navigation.dart';

Board _board({required int partId, required int boardId}) => Board(
  id: '$partId-$boardId',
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
  test('manual next can move beyond a plan assignment', () {
    final mushafBoards = [
      _board(partId: 1, boardId: 12),
      _board(partId: 1, boardId: 13),
      _board(partId: 1, boardId: 14),
    ];
    final planAssignment = [mushafBoards[0], mushafBoards[1]];

    final nextIndex = nextManualBoardIndex(
      mushafBoards: mushafBoards,
      currentBoard: mushafBoards[1],
    );

    expect(planAssignment.map((board) => board.boardId), [12, 13]);
    expect(nextIndex, 2);
    expect(mushafBoards[nextIndex!].boardId, 14);
  });

  test('manual next stops at the end of the full mushaf list', () {
    final mushafBoards = [
      _board(partId: 1, boardId: 12),
      _board(partId: 1, boardId: 13),
    ];

    expect(
      nextManualBoardIndex(
        mushafBoards: mushafBoards,
        currentBoard: mushafBoards.last,
      ),
      isNull,
    );
  });

  test(
    'manual next continues outside the plan after assigned pages are done',
    () {
      final mushafBoards = [
        _board(partId: 1, boardId: 12),
        _board(partId: 1, boardId: 13),
        _board(partId: 1, boardId: 14),
      ];
      final assignment = [mushafBoards[0], mushafBoards[1]];

      final nextUnread = nextPlanBoardAfter(
        orderedBoards: assignment,
        currentBoard: mushafBoards[1],
        orderedRouteParts: [1],
        completedBoardKeys: {'1-12', '1-13'},
      );
      final nextManualIndex = nextManualBoardIndex(
        mushafBoards: mushafBoards,
        currentBoard: mushafBoards[1],
      );

      expect(nextUnread, isNull);
      expect(mushafBoards[nextManualIndex!].boardId, 14);
    },
  );

  test('orders scheduled pages by the study-plan route', () {
    final ordered = orderPlanBoardsByRoute(
      boards: [
        _board(partId: 2, boardId: 8),
        _board(partId: 7, boardId: 4),
        _board(partId: 2, boardId: 3),
      ],
      orderedRouteParts: [7, 2],
    );

    expect(ordered.map((board) => '${board.partId}-${board.boardId}'), [
      '7-4',
      '2-3',
      '2-8',
    ]);
  });

  test('includes added pages in plan playback route order', () {
    final ordered = orderPlanBoardsByRoute(
      boards: [_board(partId: 2, boardId: 8), _board(partId: 7, boardId: 4)],
      extraBoards: [
        _board(partId: 2, boardId: 3),
        _board(partId: 7, boardId: 4),
      ],
      orderedRouteParts: [7, 2],
    );

    expect(ordered.map((board) => '${board.partId}-${board.boardId}'), [
      '7-4',
      '2-3',
      '2-8',
    ]);
  });

  test('keeps only pending pages for plan playback', () {
    final route = [
      _board(partId: 1, boardId: 1),
      _board(partId: 1, boardId: 2),
      _board(partId: 1, boardId: 3),
    ];

    final pending = pendingPlanBoards(
      orderedBoards: route,
      completedBoardKeys: {'1-1', '1-2'},
    );

    expect(pending.map((board) => board.boardId), [3]);
  });

  test('advances past completed reading pages to the next unread page', () {
    final route = List<Board>.generate(
      5,
      (index) => _board(partId: 1, boardId: index + 12),
    );

    final next = nextPlanBoardAfter(
      orderedBoards: route,
      currentBoard: route.first,
      orderedRouteParts: [1],
      completedBoardKeys: {'1-13', '1-14', '1-15'},
    );

    expect(next?.boardId, 16);
  });

  test('starts from the current page when it belongs to the plan', () {
    final assigned = [
      _board(partId: 1, boardId: 1),
      _board(partId: 1, boardId: 16),
    ];
    final currentPlanPage = assigned.last;

    final start = startingPlanBoardForPlayback(
      orderedBoards: assigned,
      currentBoard: currentPlanPage,
      orderedRouteParts: [1],
    );

    expect(start?.boardId, 16);
  });

  test('does not play an optional page when no assigned page follows it', () {
    final assigned = [_board(partId: 1, boardId: 1)];
    final currentOptionalPage = _board(partId: 1, boardId: 16);

    final start = startingPlanBoardForPlayback(
      orderedBoards: assigned,
      currentBoard: currentOptionalPage,
      orderedRouteParts: [1],
    );

    expect(start, isNull);
  });

  test(
    'starts from the next assigned page when current page is outside the plan',
    () {
      final assigned = [
        _board(partId: 1, boardId: 14),
        _board(partId: 1, boardId: 16),
      ];
      final currentOptionalPage = _board(partId: 1, boardId: 13);

      final start = startingPlanBoardForPlayback(
        orderedBoards: assigned,
        currentBoard: currentOptionalPage,
        orderedRouteParts: [1],
      );

      expect(start?.boardId, 14);
    },
  );

  test('moves to the next assigned page across a non-numeric route', () {
    final route = orderPlanBoardsByRoute(
      boards: [_board(partId: 2, boardId: 5), _board(partId: 7, boardId: 9)],
      orderedRouteParts: [7, 2],
    );

    final next = nextPlanBoardAfter(
      orderedBoards: route,
      currentBoard: route.first,
      orderedRouteParts: [7, 2],
    );

    expect(next?.partId, 2);
    expect(next?.boardId, 5);
  });
}
