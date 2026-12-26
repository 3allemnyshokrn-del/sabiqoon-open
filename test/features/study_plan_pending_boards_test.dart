import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/services/plan_board_suggestion_service.dart';
import 'package:alsheikh_app/providers/app_mode_provider.dart';
import 'package:alsheikh_app/providers/study_plan_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Board _board(int page, {int? boardId, int partId = 1}) => Board(
  id: 'board-$page-${boardId ?? page}',
  boardId: boardId ?? page,
  partId: partId,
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

Map<String, int> _readCounts(Iterable<String> ids) => {
  for (final id in ids) id: 1,
};

void main() {
  test('Reading plan opens the gap, then the next due page after approval', () {
    final assignment = [_board(1), _board(2), _board(3), _board(4)];
    final read = _readCounts(['board-1-1', 'board-3-3']);
    PlanStartResult resolve() => StudyPlanProvider.resolveReadingPlanResult(
      pendingBoards: StudyPlanProvider.pendingBoardsForPlan(
        assignment,
        read,
        false,
      ),
      assignedBoards: assignment,
      nextBoard: null,
    );

    expect(resolve().startBoard?.pageNumber, 2);
    read['board-2-2'] = 1;
    expect(resolve().startBoard?.pageNumber, 4);
    expect(resolve().scheduledBoards, assignment);
  });

  test('Memorization leaves an awaiting page due until it is approved', () {
    final assignment = [_board(1), _board(2), _board(3), _board(4)];
    final evaluations = {
      1: {'status': 'perfect'},
      2: {'status': 'yellow', 'newMemorizationPending': true},
      3: {'status': 'blue', 'firstMemorizedAt': DateTime(2026, 12, 1)},
    };
    ScheduledBoardsResult resolveSchedule({List<Board> review = const []}) =>
        ScheduledBoardsResult(
          newBoards: assignment,
          reviewBoards: review,
          approvedMemorizationBoardIdsByPart: {
            1: {
              for (final entry in evaluations.entries)
                if (PlanBoardSuggestionService.hasApprovedMemorization(
                  entry.value,
                ))
                  entry.key,
            },
          },
        );

    expect(
      StudyPlanProvider.firstDueMemorizationBoard(
        resolveSchedule(),
      )?.pageNumber,
      2,
    );
    evaluations[2] = {'status': 'perfect'};
    expect(
      StudyPlanProvider.firstDueMemorizationBoard(
        resolveSchedule(),
      )?.pageNumber,
      4,
    );
    evaluations[4] = {'status': 'perfect'};
    expect(
      StudyPlanProvider.firstDueMemorizationBoard(resolveSchedule()),
      isNull,
    );
    final dueReview = resolveSchedule(review: [assignment.first]);
    expect(
      StudyPlanProvider.firstDueMemorizationBoard(dueReview)?.pageNumber,
      1,
    );
    expect(dueReview.allSortedBoards, assignment);
  });

  group('pendingBoardsForPlan helper', () {
    test('reading: no completed pages returns all boards', () {
      final boards = [_board(1), _board(2), _board(3), _board(4)];
      final result = StudyPlanProvider.pendingBoardsForPlan(boards, {}, false);
      expect(result.map((b) => b.pageNumber), [1, 2, 3, 4]);
    });

    test('reading: leading completed pages trims from start', () {
      final boards = [_board(1), _board(2), _board(3), _board(4)];
      final result = StudyPlanProvider.pendingBoardsForPlan(
        boards,
        _readCounts(['board-1-1', 'board-2-2']),
        false,
      );
      expect(result.map((b) => b.pageNumber), [3, 4]);
    });

    test('reading: internal gap returns only unread boards', () {
      final boards = [_board(1), _board(2), _board(3), _board(4)];
      final result = StudyPlanProvider.pendingBoardsForPlan(
        boards,
        _readCounts(['board-1-1', 'board-3-3']),
        false,
      );
      expect(result.map((b) => b.pageNumber), [2, 4]);
    });

    test('reading: all completed returns empty', () {
      final boards = [_board(1), _board(2)];
      final result = StudyPlanProvider.pendingBoardsForPlan(
        boards,
        _readCounts(['board-1-1', 'board-2-2']),
        false,
      );
      expect(result, isEmpty);
    });

    test('reading: orders across parts and pages', () {
      final boards = [
        _board(5, partId: 2),
        _board(2, partId: 1),
        _board(1, partId: 1),
        _board(3, partId: 2),
      ];
      boards.sort((a, b) {
        final pc = a.partId.compareTo(b.partId);
        return pc != 0 ? pc : a.boardId.compareTo(b.boardId);
      });
      final result = StudyPlanProvider.pendingBoardsForPlan(
        boards,
        _readCounts(['board-1-1']),
        false,
      );
      expect(result.map((b) => b.pageNumber), [2, 3, 5]);
    });

    test('reading: boards with null id are always included', () {
      final boardWithNullId = Board(
        id: null,
        boardId: 99,
        partId: 1,
        title: 'null id',
        startSurah: '',
        startVerse: '',
        endSurah: '',
        endVerse: '',
        pageNumber: 99,
        imageMadina: '',
        imageShamrali: '',
        videoUrl: '',
        audioUrl: '',
        hTop: 0,
        hLeft: 0,
        hWidth: 100,
        hHeight: 100,
      );
      final boards = [_board(1), boardWithNullId, _board(2)];
      final result = StudyPlanProvider.pendingBoardsForPlan(
        boards,
        _readCounts(['board-1-1']),
        false,
      );
      expect(result.map((b) => b.pageNumber), [99, 2]);
    });

    test('memorization: returns all boards unchanged', () {
      final boards = [_board(1), _board(2), _board(3)];
      final result = StudyPlanProvider.pendingBoardsForPlan(
        boards,
        _readCounts(['board-1-1', 'board-2-2']),
        true,
      );
      expect(result.map((b) => b.pageNumber), [1, 2, 3]);
    });
  });

  group('resolveReadingPlanResult helper', () {
    test(
      'pending nonempty: returns first unread as start with pending queue',
      () {
        final pending = [_board(2), _board(4)];
        final result = StudyPlanProvider.resolveReadingPlanResult(
          pendingBoards: pending,
          nextBoard: null,
        );
        expect(result.startBoard?.pageNumber, 2);
        expect(result.scheduledBoards.map((b) => b.pageNumber), [2, 4]);
        expect(result.completionNotice, isNull);
      },
    );

    test('pending nonempty: ignores nextBoard when pending exists', () {
      final pending = [_board(5)];
      final next = _board(10);
      final result = StudyPlanProvider.resolveReadingPlanResult(
        pendingBoards: pending,
        nextBoard: next,
      );
      expect(result.startBoard?.pageNumber, 5);
      expect(result.scheduledBoards.map((b) => b.pageNumber), [5]);
      expect(result.completionNotice, isNull);
    });

    test('internal gap [1,2,3,4] read [1,3]: start/queue [2,4]', () {
      final boards = [_board(1), _board(2), _board(3), _board(4)];
      final pending = StudyPlanProvider.pendingBoardsForPlan(
        boards,
        _readCounts(['board-1-1', 'board-3-3']),
        false,
      );
      final result = StudyPlanProvider.resolveReadingPlanResult(
        pendingBoards: pending,
        nextBoard: null,
      );
      expect(result.startBoard?.pageNumber, 2);
      expect(result.scheduledBoards.map((b) => b.pageNumber), [2, 4]);
    });

    test(
      'no pending + nextBoard 5: optional page stays outside daily quota',
      () {
        final next = _board(5);
        final result = StudyPlanProvider.resolveReadingPlanResult(
          pendingBoards: [],
          nextBoard: next,
        );
        expect(result.startBoard?.pageNumber, 5);
        expect(result.scheduledBoards, isEmpty);
        expect(result.optionalProgressNotice, isNotNull);
        expect(result.completionNotice, isNull);
      },
    );

    test('no pending + no nextBoard: completionNotice with Arabic text', () {
      final result = StudyPlanProvider.resolveReadingPlanResult(
        pendingBoards: [],
        nextBoard: null,
      );
      expect(result.startBoard, isNull);
      expect(result.scheduledBoards, isEmpty);
      expect(result.completionNotice, isNotNull);
      expect(result.completionNotice, contains('أكملت'));
    });

    test('pending with null-id board: uses first non-null-id as start', () {
      final boardWithNullId = Board(
        id: null,
        boardId: 99,
        partId: 1,
        title: 'null id',
        startSurah: '',
        startVerse: '',
        endSurah: '',
        endVerse: '',
        pageNumber: 99,
        imageMadina: '',
        imageShamrali: '',
        videoUrl: '',
        audioUrl: '',
        hTop: 0,
        hLeft: 0,
        hWidth: 100,
        hHeight: 100,
      );
      final pending = [boardWithNullId, _board(2)];
      final result = StudyPlanProvider.resolveReadingPlanResult(
        pendingBoards: pending,
        nextBoard: null,
      );
      expect(result.scheduledBoards.length, 2);
      expect(result.scheduledBoards[0].boardId, 99);
      expect(result.scheduledBoards[1].pageNumber, 2);
    });
  });

  group('resolveReadingPlanResult terminal case', () {
    test('no pending + no nextBoard: completionNotice with Arabic text', () {
      final result = StudyPlanProvider.resolveReadingPlanResult(
        pendingBoards: [],
        nextBoard: null,
      );
      expect(result.completionNotice, isNotNull);
      expect(result.startBoard, isNull);
      expect(result.scheduledBoards, isEmpty);
    });
  });

  group('AppModeProvider persistence contract', () {
    test(
      'saveLastPosition writes freeReading mode and partId to SharedPreferences',
      () async {
        SharedPreferences.setMockInitialValues({});
        final provider = AppModeProvider();
        await provider.saveLastPosition(mode: AppMode.freeReading, partId: 5);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('lastMode'), 'freeReading');
        expect(prefs.getInt('lastPartId'), 5);
      },
    );

    test(
      'setMode does not overwrite persisted lastMode in SharedPreferences',
      () async {
        SharedPreferences.setMockInitialValues({'lastMode': 'planReading'});
        final provider = AppModeProvider();
        await provider.init();
        provider.setMode(AppMode.freeReading);
        expect(provider.currentMode, AppMode.freeReading);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('lastMode'), 'planReading');
      },
    );
  });
}
