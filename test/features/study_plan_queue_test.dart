import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/models/board_category.dart';
import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:alsheikh_app/core/services/plan_board_suggestion_service.dart';
import 'package:alsheikh_app/providers/study_plan_provider.dart';
import 'package:flutter_test/flutter_test.dart';

Board _board(int page, {int? boardId, int partId = 1}) => Board(
  id: 'board-$partId-$page-${boardId ?? page}',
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

ScheduledBoardsResult _result({
  List<Board> newBoards = const [],
  List<Board> reviewBoards = const [],
  List<Board> reinforcementBoards = const [],
}) => ScheduledBoardsResult(
  newBoards: newBoards,
  reviewBoards: reviewBoards,
  reinforcementBoards: reinforcementBoards,
);

MemorizationPosition _position({
  required String id,
  required int partId,
  List<DaySchedule> schedule = const [],
}) => MemorizationPosition(
  id: id,
  partId: partId,
  startBoardId: 1,
  schedule: schedule,
);

void main() {
  group('aggregatePositionResults', () {
    test(
      'two positions across different parts keep both new and review queues',
      () {
        final resultA = _result(
          newBoards: [_board(1, partId: 1)],
          reviewBoards: [_board(2, partId: 1)],
        );
        final resultB = _result(
          newBoards: [_board(1, partId: 15)],
          reviewBoards: [_board(2, partId: 15)],
        );

        final combined = StudyPlanProvider.aggregatePositionResults([
          resultA,
          resultB,
        ]);

        expect(combined.newBoards.map((b) => b.partId), [1, 15]);
        expect(combined.reviewBoards.map((b) => b.partId), [1, 15]);
        // القائمة النهائية مرتبة ترتيباً مصحفياً (جزء ثم لوح)
        expect(
          combined.allSortedBoards
              .map((b) => '${b.partId}-${b.boardId}')
              .toList(),
          ['1-1', '1-2', '15-1', '15-2'],
        );
      },
    );

    test('reinforcement-only inclusion is preserved', () {
      final resultA = _result(reinforcementBoards: [_board(3, partId: 1)]);

      final combined = StudyPlanProvider.aggregatePositionResults([resultA]);

      expect(combined.reinforcementBoards.length, 1);
      expect(combined.reinforcementBoards.single.boardId, 3);
      // لوح تعزيز فقط يبقى حاضراً في قائمة التنقل
      expect(combined.allSortedBoards.single.boardId, 3);
    });

    test('an off-day position with no suggestions contributes nothing', () {
      final empty = _result();
      final active = _result(
        newBoards: [_board(1, partId: 1)],
        reviewBoards: [_board(2, partId: 1)],
      );

      final combined = StudyPlanProvider.aggregatePositionResults([
        empty,
        active,
      ]);

      expect(combined.newBoards.length, 1);
      expect(combined.reviewBoards.length, 1);
      expect(combined.reinforcementBoards, isEmpty);
    });
  });

  group('category-map coverage', () {
    test('new, review and reinforcement categories are all represented', () {
      final resultA = _result(
        newBoards: [_board(1, partId: 1)],
        reviewBoards: [_board(2, partId: 1)],
        reinforcementBoards: [_board(3, partId: 1)],
      );
      final resultB = _result(
        newBoards: [_board(1, partId: 15)],
        reviewBoards: [_board(2, partId: 15)],
      );

      final combined = StudyPlanProvider.aggregatePositionResults([
        resultA,
        resultB,
      ]);
      final map = buildCategoryMap([
        for (final partId in [1, 15])
          BoardCategoryAssignmentGroup(
            partId: partId,
            boardIds: combined.newBoards
                .where((b) => b.partId == partId)
                .map((b) => b.boardId)
                .toList(),
            reviewBoardIds: combined.reviewBoards
                .where((b) => b.partId == partId)
                .map((b) => b.boardId)
                .toList(),
            reinforcementBoardIds: combined.reinforcementBoards
                .where((b) => b.partId == partId)
                .map((b) => b.boardId)
                .toList(),
          ),
      ]);

      expect(map[boardCompositeKey(1, 1)], BoardCategory.newMemorization);
      expect(map[boardCompositeKey(1, 2)], BoardCategory.review);
      expect(map[boardCompositeKey(1, 3)], BoardCategory.reinforcement);
      expect(map[boardCompositeKey(15, 1)], BoardCategory.newMemorization);
      expect(map[boardCompositeKey(15, 2)], BoardCategory.review);
    });
  });

  group('rotationReviewForDay', () {
    test('off-day (null schedule) returns no review boards', () {
      final position = _position(
        id: 'pos-off',
        partId: 1,
        schedule: [
          DaySchedule(
            dayOfWeek: DayOfWeek.saturday,
            newBoardsCount: 1,
            reviewBoardsCount: 2,
          ),
        ],
      );

      final rotation = PlanBoardSuggestionService.rotationReviewForDay(
        position: position,
        daySchedule: null,
        memorizedIds: [1, 2, 3],
      );

      expect(rotation, isEmpty);
    });

    test('scheduled day rotates through memorized boards', () {
      final position = _position(
        id: 'pos-on',
        partId: 1,
        schedule: [
          for (final day in DayOfWeek.values)
            DaySchedule(
              dayOfWeek: day,
              newBoardsCount: 1,
              reviewBoardsCount: 2,
            ),
        ],
      );
      final todaySchedule = position.getTodaySchedule();
      expect(todaySchedule, isNotNull);

      final rotation = PlanBoardSuggestionService.rotationReviewForDay(
        position: position,
        daySchedule: todaySchedule,
        memorizedIds: [1, 2, 3],
      );

      expect(rotation, [1, 2]);
    });
  });

  group('validatePositionParts', () {
    const targetParts = [1, 2, 3, 15, 16, 28, 29, 30];

    test('valid selected parts pass', () {
      final error = StudyPlanProvider.validatePositionParts(
        targetParts: targetParts,
        positionPartIds: [1, 15, 28],
      );
      expect(error, isNull);
    });

    test('a part outside the selected set is rejected', () {
      final error = StudyPlanProvider.validatePositionParts(
        targetParts: targetParts,
        positionPartIds: [1, 15, 4],
      );
      expect(error, isNotNull);
      expect(error, contains('4'));
    });

    test('duplicate part rows are rejected', () {
      final error = StudyPlanProvider.validatePositionParts(
        targetParts: targetParts,
        positionPartIds: [1, 15, 1],
      );
      expect(error, isNotNull);
      expect(error, contains('1'));
    });
  });

  group('resolveMemorizationStart', () {
    test('first unread board is the start cursor; queue keeps every board', () {
      final boards = [_board(1, partId: 1), _board(2, partId: 1)];
      final readCounts = {'board-1-1-1': 1}; // page 1 read today

      final result = StudyPlanProvider.resolveMemorizationStart(
        pendingBoards: boards,
        readCounts: readCounts,
      );

      expect(result, isNotNull);
      // startBoard هو مؤشر فقط، وليس بديلاً عن قائمة الجدول
      expect(result!.startBoard?.boardId, 2);
      expect(result.scheduledBoards.map((b) => b.boardId), [1, 2]);
    });

    test('all boards read returns null so caller proceeds to next logic', () {
      final boards = [_board(1, partId: 1), _board(2, partId: 1)];
      final readCounts = {'board-1-1-1': 1, 'board-1-2-2': 1};

      final result = StudyPlanProvider.resolveMemorizationStart(
        pendingBoards: boards,
        readCounts: readCounts,
      );

      expect(result, isNull);
    });

    test('boards with null id are never chosen as start', () {
      final nullIdBoard = Board(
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
      final boards = [nullIdBoard, _board(2, partId: 1)];

      final result = StudyPlanProvider.resolveMemorizationStart(
        pendingBoards: boards,
        readCounts: {},
      );

      expect(result, isNotNull);
      expect(result!.startBoard?.boardId, 2);
      expect(result.scheduledBoards.length, 2);
    });
  });
}
