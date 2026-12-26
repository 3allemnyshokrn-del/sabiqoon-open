import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:alsheikh_app/core/services/plan_board_suggestion_service.dart';
import 'package:alsheikh_app/providers/study_plan_provider.dart';
import 'package:flutter_test/flutter_test.dart';

Board _board(int page, {int partId = 1}) => Board(
  id: 'board-$partId-$page',
  boardId: page,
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

DaySchedule _day(DayOfWeek day, int newCount, int reviewCount) => DaySchedule(
  dayOfWeek: day,
  newBoardsCount: newCount,
  reviewBoardsCount: reviewCount,
);

MemorizationPosition _position({
  required String id,
  required int partId,
  required int startBoardId,
  int? currentBoardId,
  List<DaySchedule> schedule = const [],
}) => MemorizationPosition(
  id: id,
  partId: partId,
  startBoardId: startBoardId,
  currentBoardId: currentBoardId,
  schedule: schedule,
);

Map<int, List<Board>> _boardsByPart(List<int> parts, int count) => {
  for (final partId in parts)
    partId: [for (int i = 1; i <= count; i++) _board(i, partId: partId)],
};

List<String> _format(Iterable<Board> boards) =>
    boards.map((b) => '${b.partId}-${b.boardId}').toList();

/// بؤرة اختبار المصفوفة الأسبوعية: نفس المسار الذي تستخدمه
/// getTodayScheduledBoards() وطلب التسميع المشتق من الخطة
/// (suggestForPosition) عبر scheduleForDay + suggestionsForSchedule.
ScheduledBoardsResult _suggestForDay({
  required List<MemorizationPosition> positions,
  required DayOfWeek day,
  required Map<int, List<Board>> boardsByPart,
  required Map<int, Set<int>> recitedByPart,
}) {
  final results = <ScheduledBoardsResult>[];
  for (final pos in positions) {
    final daySchedule = PlanBoardSuggestionService.scheduleForDay(pos, day);
    if (daySchedule == null) continue;
    final allIds = boardsByPart[pos.partId]!.map((b) => b.boardId).toList();
    final recited = recitedByPart[pos.partId] ?? const <int>{};
    final memorizedIds = allIds.where(recited.contains).toList();
    results.add(
      PlanBoardSuggestionService.suggestionsForSchedule(
        position: pos,
        daySchedule: daySchedule,
        allIds: allIds,
        allBoards: {for (final b in boardsByPart[pos.partId]!) b.boardId: b},
        recitedBoardIds: recited,
        memorizedIds: memorizedIds,
      ),
    );
  }
  return StudyPlanProvider.aggregatePositionResults(results);
}

/// مثال المالك: A=جزء 1، B=جزء 15، C=جزء 28.
final ownerPositions = <MemorizationPosition>[
  _position(
    id: 'pos-A',
    partId: 1,
    startBoardId: 1,
    currentBoardId: 4,
    schedule: [for (final day in DayOfWeek.values) _day(day, 1, 2)],
  ),
  _position(
    id: 'pos-B',
    partId: 15,
    startBoardId: 5,
    currentBoardId: 5,
    schedule: [
      _day(DayOfWeek.saturday, 1, 1),
      _day(DayOfWeek.tuesday, 1, 1),
      _day(DayOfWeek.thursday, 1, 1),
    ],
  ),
  _position(
    id: 'pos-C',
    partId: 28,
    startBoardId: 10,
    currentBoardId: 10,
    schedule: [
      _day(DayOfWeek.sunday, 2, 4),
      _day(DayOfWeek.tuesday, 2, 4),
      _day(DayOfWeek.friday, 2, 4),
    ],
  ),
];

const ownerParts = [1, 15, 28];

// محفوظات الفرض: الجزء 1 (1..3)، الجزء 15 (1..4)، الجزء 28 (1..9).
const ownerRecitedByPart = <int, Set<int>>{
  1: {1, 2, 3},
  15: {1, 2, 3, 4},
  28: {1, 2, 3, 4, 5, 6, 7, 8, 9},
};

final ownerBoardsByPart = _boardsByPart(ownerParts, 20);

void main() {
  group('effective schedule date', () {
    test('additional suggestions continue after the official assignment', () {
      final position = MemorizationPosition(
        id: 'extra',
        partId: 1,
        startBoardId: 1,
        currentBoardId: 3,
        lastRotatedBoardId: 5,
        schedule: [_day(DayOfWeek.monday, 1, 2)],
      );
      final boards = _boardsByPart([1], 8)[1]!;
      final result =
          PlanBoardSuggestionService.additionalSuggestionsForSchedule(
            position: position,
            daySchedule: _day(DayOfWeek.monday, 1, 2),
            allIds: boards.map((b) => b.boardId).toList(),
            allBoards: {for (final b in boards) b.boardId: b},
            recitedBoardIds: const {},
            memorizedIds: [1, 2, 3, 4, 5, 6, 7, 8],
            baseNewBoardIds: const {3},
            baseReviewBoardIds: const {6, 7},
            extraNewCount: 2,
            extraReviewCount: 2,
          );

      expect(_format(result.newBoards), ['1-4', '1-5']);
      expect(_format(result.reviewBoards), ['1-8', '1-1']);
    });

    test('pending new assignment stays fixed and is not refilled', () {
      final position = MemorizationPosition(
        id: 'pending',
        partId: 1,
        startBoardId: 1,
        pendingNewBoardIds: const [2],
        nextNewScheduleDate: DateTime(2026, 9, 5),
        schedule: [_day(DayOfWeek.monday, 2, 0)],
      );
      final boards = _boardsByPart([1], 10)[1]!;
      final result = PlanBoardSuggestionService.suggestionsForSchedule(
        position: position,
        daySchedule: null,
        allIds: boards.map((b) => b.boardId).toList(),
        allBoards: {for (final board in boards) board.boardId: board},
        recitedBoardIds: const {1},
        memorizedIds: const [],
      );

      expect(_format(result.newBoards), ['1-2']);
    });

    test(
      'completed track advances to the first enabled day after completion',
      () {
        final position = _position(
          id: 'advance',
          partId: 1,
          startBoardId: 1,
          schedule: [
            _day(DayOfWeek.saturday, 1, 1),
            _day(DayOfWeek.monday, 1, 1),
            _day(DayOfWeek.wednesday, 1, 1),
          ],
        );

        final next = position.nextEnabledTrackDate(
          DateTime(2026, 9, 7), // Monday completed
          forNewMemorization: true,
        );
        expect(next, DateTime.utc(2026, 9, 9));
      },
    );

    test('an overdue stored slot remains due instead of being skipped', () {
      final position = MemorizationPosition(
        id: 'overdue',
        partId: 1,
        startBoardId: 1,
        nextNewScheduleDate: DateTime(2026, 9, 7),
        schedule: [_day(DayOfWeek.monday, 1, 0)],
      );
      final plan = StudyPlan(
        id: 'plan-overdue',
        studentUid: 'student',
        createdAt: DateTime(2026, 9, 1),
        positions: [position],
      );

      final effective = PlanBoardSuggestionService.effectivePlanScheduleDate(
        plan,
        referenceDate: DateTime(2026, 9, 10),
      );
      expect(effective, DateTime.utc(2026, 9, 10));

      final boards = _boardsByPart([1], 3)[1]!;
      final result = PlanBoardSuggestionService.suggestionsForSchedule(
        position: position,
        daySchedule: null,
        allIds: boards.map((b) => b.boardId).toList(),
        allBoards: {for (final board in boards) board.boardId: board},
        recitedBoardIds: const {},
        memorizedIds: const [],
        newBoardCountOverride: 1,
      );
      expect(_format(result.newBoards), ['1-1']);
    });

    test('whole plan uses one nearest date and does not mix future days', () {
      final mondayOnly = _position(
        id: 'monday',
        partId: 1,
        startBoardId: 1,
        schedule: [_day(DayOfWeek.monday, 1, 1)],
      );
      final tuesdayOnly = _position(
        id: 'tuesday',
        partId: 15,
        startBoardId: 1,
        schedule: [_day(DayOfWeek.tuesday, 1, 1)],
      );
      final plan = StudyPlan(
        id: 'plan',
        studentUid: 'student',
        createdAt: DateTime(2026, 9, 1),
        positions: [mondayOnly, tuesdayOnly],
      );

      final date = PlanBoardSuggestionService.effectivePlanScheduleDate(
        plan,
        referenceDate: DateTime(2026, 9, 6), // Sunday
      );
      expect(date, DateTime.utc(2026, 9, 7));
      expect(mondayOnly.getScheduleForDate(date!), isNotNull);
      expect(tuesdayOnly.getScheduleForDate(date), isNull);
    });

    test('active day keeps the current date', () {
      final position = _position(
        id: 'pos-active',
        partId: 1,
        startBoardId: 1,
        schedule: [
          _day(DayOfWeek.monday, 1, 2),
          _day(DayOfWeek.wednesday, 1, 2),
        ],
      );

      final date = position.getEffectiveScheduleDate(DateTime(2026, 9, 7));
      expect(date, DateTime.utc(2026, 9, 7));
      expect(position.getScheduleForDate(date!), isNotNull);
    });

    test('off day selects the next enabled day within the week', () {
      final position = _position(
        id: 'pos-off',
        partId: 1,
        startBoardId: 1,
        schedule: [
          _day(DayOfWeek.saturday, 1, 2),
          _day(DayOfWeek.monday, 1, 2),
          _day(DayOfWeek.wednesday, 1, 2),
        ],
      );

      final date = position.getEffectiveScheduleDate(DateTime(2026, 9, 6));
      expect(date, DateTime.utc(2026, 9, 7));
      expect(position.getScheduleForDate(date!), isNotNull);
    });
  });

  group('owner weekday matrix (scheduleForDay + suggestionsForSchedule)', () {
    test('Tuesday: union of A(1) + B(15) + C(28)', () {
      final result = _suggestForDay(
        positions: ownerPositions,
        day: DayOfWeek.tuesday,
        boardsByPart: ownerBoardsByPart,
        recitedByPart: ownerRecitedByPart,
      );

      // الجديد: A من مؤشرها 4، B من مؤشرها 5، C لوحين من مؤشرها 10.
      expect(_format(result.newBoards), ['1-4', '15-5', '28-10', '28-11']);

      // المراجعة: A (2 من 1..3) + B (1 من 1..4) + C (4 من 1..9).
      expect(_format(result.reviewBoards), [
        '1-1',
        '1-2',
        '15-1',
        '28-1',
        '28-2',
        '28-3',
        '28-4',
      ]);

      // الدمج بترتيب مصحفي: الجزء ثم اللوح، مع إزالة التكرار.
      expect(_format(result.allSortedBoards), [
        '1-1',
        '1-2',
        '1-4',
        '15-1',
        '15-5',
        '28-1',
        '28-2',
        '28-3',
        '28-4',
        '28-10',
        '28-11',
      ]);
    });

    test('Monday: only position A contributes', () {
      final result = _suggestForDay(
        positions: ownerPositions,
        day: DayOfWeek.monday,
        boardsByPart: ownerBoardsByPart,
        recitedByPart: ownerRecitedByPart,
      );

      expect(_format(result.newBoards), ['1-4']);
      expect(_format(result.reviewBoards), ['1-1', '1-2']);
    });

    test('Sunday: A + C contribute', () {
      final result = _suggestForDay(
        positions: ownerPositions,
        day: DayOfWeek.sunday,
        boardsByPart: ownerBoardsByPart,
        recitedByPart: ownerRecitedByPart,
      );

      expect(_format(result.newBoards), ['1-4', '28-10', '28-11']);
      expect(_format(result.reviewBoards), [
        '1-1',
        '1-2',
        '28-1',
        '28-2',
        '28-3',
        '28-4',
      ]);
    });

    test('Saturday: A + B contribute', () {
      final result = _suggestForDay(
        positions: ownerPositions,
        day: DayOfWeek.saturday,
        boardsByPart: ownerBoardsByPart,
        recitedByPart: ownerRecitedByPart,
      );

      expect(_format(result.newBoards), ['1-4', '15-5']);
      expect(_format(result.reviewBoards), ['1-1', '1-2', '15-1']);
    });
  });

  group('start page is the position cursor', () {
    test('B (start 5, part 15) suggests 5 first, not 1', () {
      final result = _suggestForDay(
        positions: [ownerPositions[1]],
        day: DayOfWeek.saturday,
        boardsByPart: ownerBoardsByPart,
        recitedByPart: {15: <int>{}},
      );

      expect(_format(result.newBoards), ['15-5']);
      // لا محفوظات بعد، فلا توجد مراجعة دورية.
      expect(result.reviewBoards, isEmpty);
    });

    test(
      'suggestedNewBoardIds starts at currentBoardId, advancing past recited',
      () {
        final pos = _position(id: 'pos-x', partId: 28, startBoardId: 10);
        final ids = PlanBoardSuggestionService.suggestedNewBoardIds(
          position: pos,
          allIds: List<int>.generate(20, (i) => i + 1),
          recitedBoardIds: const {10, 11},
          count: 2,
        );

        // المؤشر 10 محفوظ (10 و11)، فيبدأ من 12.
        expect(ids, [12, 13]);
      },
    );

    test(
      'suggestedNewBoardIds picks the first board at/after a missing cursor',
      () {
        final pos = _position(
          id: 'pos-int',
          partId: 1,
          startBoardId: 1,
          currentBoardId: 4,
        );
        // allIds بلا لوح 4: المؤشر غير موجود في المنتصف، فيبدأ من 5 لا من 1.
        final ids = PlanBoardSuggestionService.suggestedNewBoardIds(
          position: pos,
          allIds: [1, 2, 3, 5, 6, 7, 8],
          recitedBoardIds: const {},
          count: 2,
        );

        expect(ids, [5, 6]);
      },
    );

    test('suggestedNewBoardIds never wraps to the first board when cursor is '
        'beyond the last board', () {
      final pos = _position(
        id: 'pos-end',
        partId: 1,
        startBoardId: 1,
        currentBoardId: 25,
      );
      final ids = PlanBoardSuggestionService.suggestedNewBoardIds(
        position: pos,
        allIds: List<int>.generate(20, (i) => i + 1),
        recitedBoardIds: const {},
        count: 2,
      );

      expect(ids, isEmpty);
    });

    test('suggestedNewBoardIds starts at the first board when cursor is before '
        'the range', () {
      final pos = _position(
        id: 'pos-low',
        partId: 1,
        startBoardId: 1,
        currentBoardId: 0,
      );
      final ids = PlanBoardSuggestionService.suggestedNewBoardIds(
        position: pos,
        allIds: [5, 6, 7],
        recitedBoardIds: const {},
        count: 2,
      );

      expect(ids, [5, 6]);
    });
  });

  group('nextBoardForPositions position independence', () {
    test('a far-ahead position in another part does not advance position 1', () {
      final posA = _position(
        id: 'pos-A',
        partId: 1,
        startBoardId: 1,
        schedule: [for (final day in DayOfWeek.values) _day(day, 1, 2)],
      );
      final posB = _position(
        id: 'pos-B',
        partId: 15,
        startBoardId: 1,
        currentBoardId: 12,
        schedule: [for (final day in DayOfWeek.values) _day(day, 1, 1)],
      );
      final boardsByPart = _boardsByPart([1, 15], 20);
      // الموضع الثاني تقدم كثيراً (11 لوحاً محفوظاً) بينما الأول لم يحفظ شيئاً.
      final recitedByPart = {
        15: {for (int i = 1; i <= 11; i++) i},
      };

      final next = StudyPlanProvider.nextBoardForPositions(
        positions: [posA, posB],
        boardsByPart: boardsByPart,
        recitedByPart: recitedByPart,
      );

      // لا يجوز أن يؤثر تقدم جزء 15 على موضع جزء 1: التالي هو 1-1.
      expect(next, isNotNull);
      expect(next!.partId, 1);
      expect(next.boardId, 1);
    });

    test(
      'plan order is respected: next position picked only after first completes',
      () {
        final posA = _position(
          id: 'pos-A',
          partId: 1,
          startBoardId: 1,
          schedule: [for (final day in DayOfWeek.values) _day(day, 1, 2)],
        );
        final posB = _position(
          id: 'pos-B',
          partId: 15,
          startBoardId: 5,
          schedule: [
            _day(DayOfWeek.saturday, 1, 1),
            _day(DayOfWeek.tuesday, 1, 1),
            _day(DayOfWeek.thursday, 1, 1),
          ],
        );
        final boardsByPart = _boardsByPart([1, 15], 20);
        // الجزء 1 مكتمل الحفظ، فيُختار تالي الجزء 15 من مؤشره (5).
        final recitedByPart = {
          1: {for (int i = 1; i <= 20; i++) i},
        };

        final next = StudyPlanProvider.nextBoardForPositions(
          positions: [posA, posB],
          boardsByPart: boardsByPart,
          recitedByPart: recitedByPart,
        );

        expect(next!.partId, 15);
        expect(next.boardId, 5);
      },
    );

    test('returns null when every position is fully memorized', () {
      final posA = _position(id: 'pos-A', partId: 1, startBoardId: 1);
      final boardsByPart = _boardsByPart([1], 20);
      final recitedByPart = {
        1: {for (int i = 1; i <= 20; i++) i},
      };

      final next = StudyPlanProvider.nextBoardForPositions(
        positions: [posA],
        boardsByPart: boardsByPart,
        recitedByPart: recitedByPart,
      );

      expect(next, isNull);
    });

    test('nextBoardForPositions returns null for a fully approved position '
        'with a cursor beyond the last board', () {
      final pos = _position(
        id: 'pos-end',
        partId: 1,
        startBoardId: 1,
        currentBoardId: 25,
      );
      final boardsByPart = _boardsByPart([1], 20);

      final next = StudyPlanProvider.nextBoardForPositions(
        positions: [pos],
        boardsByPart: boardsByPart,
        recitedByPart: {
          1: {for (var i = 1; i <= 20; i++) i},
        },
      );

      expect(next, isNull);
    });

    test('nextBoardForPositions skips an exhausted position and falls through '
        'to the next', () {
      final posA = _position(
        id: 'pos-A',
        partId: 1,
        startBoardId: 1,
        currentBoardId: 25,
      );
      final posB = _position(id: 'pos-B', partId: 15, startBoardId: 5);
      final boardsByPart = _boardsByPart([1, 15], 20);

      final next = StudyPlanProvider.nextBoardForPositions(
        positions: [posA, posB],
        boardsByPart: boardsByPart,
        recitedByPart: {
          1: {for (var i = 1; i <= 20; i++) i},
        },
      );

      // الجزء 1 معتمد بالكامل، فننتقل إلى بداية نطاق الجزء 15.
      expect(next!.partId, 15);
      expect(next.boardId, 5);
    });

    test(
      'nextBoardForPositions finds the missing approval before the cursor',
      () {
        final pos = _position(
          id: 'pos-int',
          partId: 1,
          startBoardId: 1,
          currentBoardId: 4,
        );
        // ألواح الجزء 1..20 بلا لوح 4: المؤشر غير موجود في المنتصف.
        final boardsByPart = {
          1: [
            for (int i = 1; i <= 20; i++)
              if (i != 4) _board(i, partId: 1),
          ],
        };

        final next = StudyPlanProvider.nextBoardForPositions(
          positions: [pos],
          boardsByPart: boardsByPart,
          recitedByPart: const {
            1: {1, 3},
          },
        );

        expect(next!.boardId, 2);
      },
    );
  });

  group('shared plan-derived request seam (RecitationRequestDialog path)', () {
    test('an off-day position yields empty new/review for the dialog', () {
      final daySchedule = PlanBoardSuggestionService.scheduleForDay(
        ownerPositions[1],
        DayOfWeek.monday,
      );
      expect(daySchedule, isNull);

      final result = PlanBoardSuggestionService.suggestionsForSchedule(
        position: ownerPositions[1],
        daySchedule: daySchedule,
        allIds: ownerBoardsByPart[15]!.map((b) => b.boardId).toList(),
        allBoards: {for (final b in ownerBoardsByPart[15]!) b.boardId: b},
        recitedBoardIds: ownerRecitedByPart[15]!,
        memorizedIds: ownerRecitedByPart[15]!.toList(),
      );

      expect(result.isEmpty, isTrue);
    });

    test(
      'an enabled-day position yields the same new pages the plan queue uses',
      () {
        final daySchedule = PlanBoardSuggestionService.scheduleForDay(
          ownerPositions[2],
          DayOfWeek.tuesday,
        );
        expect(daySchedule, isNotNull);

        final result = PlanBoardSuggestionService.suggestionsForSchedule(
          position: ownerPositions[2],
          daySchedule: daySchedule,
          allIds: ownerBoardsByPart[28]!.map((b) => b.boardId).toList(),
          allBoards: {for (final b in ownerBoardsByPart[28]!) b.boardId: b},
          recitedBoardIds: ownerRecitedByPart[28]!,
          memorizedIds: ownerRecitedByPart[28]!.toList(),
        );

        expect(_format(result.newBoards), ['28-10', '28-11']);
      },
    );

    test('scheduleForDay ignores disabled days', () {
      final pos = _position(
        id: 'pos-disabled',
        partId: 1,
        startBoardId: 1,
        schedule: [
          DaySchedule(
            dayOfWeek: DayOfWeek.monday,
            newBoardsCount: 1,
            reviewBoardsCount: 1,
            isEnabled: false,
          ),
        ],
      );

      expect(
        PlanBoardSuggestionService.scheduleForDay(pos, DayOfWeek.monday),
        isNull,
      );
    });
  });
}
