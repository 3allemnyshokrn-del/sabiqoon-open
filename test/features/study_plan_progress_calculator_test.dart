import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:alsheikh_app/core/services/study_plan_progress_calculator.dart';

void main() {
  const boards = <String, StudyPlanBoard>{
    'p1-before': (partId: 1, boardId: 1),
    'p1-start': (partId: 1, boardId: 2),
    'p1-duplicate': (partId: 1, boardId: 2),
    'p1-next': (partId: 1, boardId: 3),
    'p1-old': (partId: 1, boardId: 4),
    'p1-eval-only': (partId: 1, boardId: 5),
    'p2-first': (partId: 2, boardId: 1),
    'p2-next': (partId: 2, boardId: 2),
    'p3-start': (partId: 3, boardId: 2),
    'outside': (partId: 4, boardId: 2),
  };
  final createdAt = DateTime.utc(2026, 12, 10, 18);

  test('memorization matches legacy green-board counts for each route', () {
    final first = MemorizationPosition(
      id: 'first',
      partId: 1,
      startBoardId: 2,
      currentBoardId: 3,
      readBoardsCount: 7,
      pendingNewBoardKeys: ['1:3'],
    );
    final second = MemorizationPosition(
      id: 'second',
      partId: 3,
      startBoardId: 2,
      perfectBoardsCount: 1,
    );
    final plan = StudyPlan(
      id: 'memorization',
      studentUid: 'student',
      createdAt: createdAt,
      positions: [first, second],
      targetParts: [1, 2, 3],
    );

    final result = calculateStudyPlanProgress(
      plan: plan,
      boards: boards,
      evaluations: const {
        'p1-before': {'status': 'perfect'},
        'p1-start': {'status': 'perfect'},
        'p1-duplicate': {'status': 'perfect'},
        'p1-next': {'status': 'needsReview'},
        'p1-old': {'status': 'BoardStatus.perfect'},
        'p2-first': {'status': 'perfect'},
        'p3-start': {'status': 'perfect'},
        'outside': {'status': 'perfect'},
        'unknown': {'status': 'perfect'},
      },
      completedSessions: const [],
    );

    expect(result.needsUpdate, isTrue);
    expect(result.positions.map((p) => p.perfectBoardsCount), [2, 1]);
    expect(result.positions.first.readBoardsCount, 7);
    expect(result.positions.first.currentBoardId, 3);
    expect(result.positions.first.pendingNewBoardKeys, ['1:3']);
    expect(result.positions.last, same(second));
    expect(first.perfectBoardsCount, 0);
  });

  test(
    'reading combines dated evaluations and sessions without duplicates',
    () {
      final position = MemorizationPosition(
        id: 'position',
        partId: 1,
        startBoardId: 2,
        perfectBoardsCount: 7,
      );
      final plan = StudyPlan(
        id: 'reading',
        studentUid: 'student',
        createdAt: createdAt,
        startDate: DateTime(2026, 12, 11),
        calendarTimeZoneId: 'Asia/Riyadh',
        planType: 'reading',
        positions: [position],
        targetParts: [1, 2],
      );
      final start = DateTime.utc(2026, 12, 10, 21);
      final before = start.subtract(const Duration(seconds: 1));
      final evaluations = <String, Map<String, dynamic>>{
        'p1-before': {'readCount': 1, 'lastReadAt': start},
        'p1-start': {'readCount': 1, 'lastReadAt': start},
        'p1-duplicate': {'tilaawahVoiceCount': 1, 'lastTilaawahReadAt': start},
        'p1-eval-only': {'tilaawahReadCount': 1, 'lastTilaawahReadAt': start},
        'p1-old': {
          'readCount': 1,
          'lastReadAt': start,
          'lastTilaawahReadAt': before,
        },
        'p2-next': {'readCount': 0, 'lastReadAt': start},
        'outside': {'readCount': 1, 'lastReadAt': start},
      };
      final completedSessions = <Map<String, dynamic>>[
        {
          'status': 'completed',
          'endedAt': start,
          'completedBoardDocIds': [
            'p1-start',
            'p1-next',
            'p2-first',
            'outside',
          ],
        },
        {
          'status': 'completed',
          'completedAt': before,
          'completedBoardDocIds': ['p1-old'],
        },
        {
          'status': 'inProgress',
          'requestedAt': start,
          'completedBoardDocIds': ['p2-next'],
        },
      ];

      final result = calculateStudyPlanProgress(
        plan: plan,
        boards: boards,
        evaluations: evaluations,
        completedSessions: completedSessions,
      );

      expect(result.needsUpdate, isTrue);
      expect(result.positions.single.readBoardsCount, 4);
      expect(result.positions.single.perfectBoardsCount, 7);
      expect(position.readBoardsCount, 0);
    },
  );

  test('matching legacy counts need no write and preserve the position', () {
    final position = MemorizationPosition(
      id: 'position',
      partId: 1,
      startBoardId: 2,
      readBoardsCount: 1,
    );
    final result = calculateStudyPlanProgress(
      plan: StudyPlan(
        id: 'legacy-reading',
        studentUid: 'student',
        createdAt: createdAt,
        planType: 'reading',
        positions: [position],
      ),
      boards: boards,
      evaluations: {
        'p1-start': {'readCount': 1, 'lastReadAt': createdAt},
      },
      completedSessions: [
        {
          'requestedAt': createdAt.add(const Duration(seconds: 1)),
          'completedBoardDocIds': ['p1-next'],
        },
      ],
    );

    expect(result.needsUpdate, isFalse);
    expect(result.positions.single, same(position));
  });
}
