import 'package:alsheikh_app/core/models/mistake.dart';
import 'package:alsheikh_app/core/utils/healing_algorithm.dart';
import 'package:flutter_test/flutter_test.dart';

Mistake _makeMistake({
  required String id,
  required int pageNumber,
  required int severity,
  required double x,
  required double y,
  int markCount = 1,
}) {
  return Mistake(
    id: id,
    sessionId: 'session_1',
    boardDocId: 'board_1',
    boardNumber: 1,
    pageNumber: pageNumber,
    severity: severity,
    paths: [
      [
        {'x': x, 'y': y},
        {'x': x + 0.01, 'y': y + 0.01},
      ],
    ],
    timestamp: DateTime.now(),
    markCount: markCount,
  );
}

void main() {
  group('HealingAlgorithm.applyHealing', () {
    test('returns all current as new when no previous mistakes exist', () {
      var current = [
        _makeMistake(id: 'c1', pageNumber: 1, severity: 0, x: 0.1, y: 0.2),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: [],
        currentMistakes: current,
      );

      expect(result.updatedPrevious, isEmpty);
      expect(result.deletedIds, isEmpty);
      expect(result.newMistakes, hasLength(1));
      expect(result.newMistakes.first.id, 'c1');
    });

    test('returns empty result when both lists are empty', () {
      var result = HealingAlgorithm.applyHealing(
        previousMistakes: [],
        currentMistakes: [],
      );

      expect(result.updatedPrevious, isEmpty);
      expect(result.deletedIds, isEmpty);
      expect(result.newMistakes, isEmpty);
    });

    test('heals the previous record and keeps the repeated current record', () {
      var previous = [
        _makeMistake(id: 'p1', pageNumber: 1, severity: 1, x: 0.1, y: 0.2),
      ];
      var current = [
        _makeMistake(id: 'c1', pageNumber: 1, severity: 0, x: 0.1, y: 0.2),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious, hasLength(1));
      expect(result.updatedPrevious.first.severity, 0);
      expect(result.updatedPrevious.first.id, 'p1');
      expect(result.newMistakes, hasLength(1));
      expect(result.newMistakes.first.id, 'c1');
      expect(result.deletedIds, isEmpty);
    });

    test('heals a high-severity previous record by one degree', () {
      var previous = [
        _makeMistake(id: 'p1', pageNumber: 1, severity: 3, x: 0.1, y: 0.2),
      ];
      var current = [
        _makeMistake(id: 'c1', pageNumber: 1, severity: 0, x: 0.1, y: 0.2),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious, hasLength(1));
      expect(result.updatedPrevious.first.severity, 2);
      expect(result.deletedIds, isEmpty);
      expect(result.newMistakes, hasLength(1));
    });

    test('adds new mistake when location does not overlap with previous', () {
      var previous = [
        _makeMistake(id: 'p1', pageNumber: 1, severity: 1, x: 0.1, y: 0.2),
      ];
      var current = [
        _makeMistake(id: 'c1', pageNumber: 1, severity: 0, x: 0.9, y: 0.9),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious, hasLength(1));
      expect(result.updatedPrevious.first.severity, 0);
      expect(result.deletedIds, isEmpty);
      expect(result.newMistakes, hasLength(1));
      expect(result.newMistakes.first.id, 'c1');
    });

    test('decays severity when previous mistake not repeated', () {
      var previous = [
        _makeMistake(id: 'p1', pageNumber: 1, severity: 2, x: 0.1, y: 0.2),
      ];
      var current = [
        _makeMistake(id: 'c1', pageNumber: 1, severity: 0, x: 0.9, y: 0.9),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious, hasLength(1));
      expect(result.updatedPrevious.first.severity, 1);
      expect(result.deletedIds, isEmpty);
    });

    test('heals mistake when decay drops severity below 0', () {
      var previous = [
        _makeMistake(id: 'p1', pageNumber: 1, severity: 0, x: 0.1, y: 0.2),
      ];
      var current = [
        _makeMistake(id: 'c1', pageNumber: 1, severity: 0, x: 0.9, y: 0.9),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious, isEmpty);
      expect(result.deletedIds, hasLength(1));
      expect(result.deletedIds.first, 'p1');
      expect(result.newMistakes, hasLength(1));
    });

    test('handles mix of repeated, non-repeated, and new mistakes', () {
      var previous = [
        _makeMistake(
          id: 'p1',
          pageNumber: 1,
          severity: 1,
          x: 0.1,
          y: 0.2,
        ), // heals to 0
        _makeMistake(
          id: 'p2',
          pageNumber: 1,
          severity: 2,
          x: 0.5,
          y: 0.5,
        ), // heals to 1
        _makeMistake(
          id: 'p3',
          pageNumber: 1,
          severity: 0,
          x: 0.8,
          y: 0.8,
        ), // deleted
      ];
      var current = [
        _makeMistake(
          id: 'c1',
          pageNumber: 1,
          severity: 0,
          x: 0.1,
          y: 0.2,
        ), // new current record
        _makeMistake(
          id: 'c2',
          pageNumber: 1,
          severity: 0,
          x: 0.3,
          y: 0.3,
        ), // new current record
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious, hasLength(2));
      expect(result.updatedPrevious[0].id, 'p1');
      expect(result.updatedPrevious[0].severity, 0); // healed from 1
      expect(result.updatedPrevious[1].id, 'p2');
      expect(result.updatedPrevious[1].severity, 1); // decayed from 2

      expect(result.deletedIds, hasLength(1));
      expect(result.deletedIds.first, 'p3'); // healed

      expect(result.newMistakes, hasLength(2));
      expect(
        result.newMistakes.map((mistake) => mistake.id),
        containsAll(<String>['c1', 'c2']),
      );
    });

    test('heals previous records regardless of current path proximity', () {
      var previous = [
        _makeMistake(id: 'p1', pageNumber: 1, severity: 1, x: 0.1, y: 0.2),
      ];
      var current = [
        Mistake(
          id: 'c1',
          sessionId: 'session_1',
          boardDocId: 'board_1',
          boardNumber: 1,
          pageNumber: 1,
          severity: 0,
          paths: [
            [
              {'x': 0.12, 'y': 0.22},
              {'x': 0.13, 'y': 0.23},
            ],
          ],
          timestamp: DateTime.now(),
        ),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious, hasLength(1));
      expect(result.updatedPrevious.first.severity, 0);
      expect(result.newMistakes, hasLength(1));
    });

    test('treats far apart paths as non-overlapping', () {
      var previous = [
        _makeMistake(id: 'p1', pageNumber: 1, severity: 1, x: 0.1, y: 0.2),
      ];
      var current = [
        Mistake(
          id: 'c1',
          sessionId: 'session_1',
          boardDocId: 'board_1',
          boardNumber: 1,
          pageNumber: 1,
          severity: 0,
          paths: [
            [
              {'x': 0.9, 'y': 0.9},
              {'x': 0.91, 'y': 0.91},
            ],
          ],
          timestamp: DateTime.now(),
        ),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious, hasLength(1));
      expect(result.updatedPrevious.first.severity, 0); // decayed
      expect(result.newMistakes, hasLength(1));
    });

    test('severity decays by one degree from the current previous value', () {
      var previous = [
        _makeMistake(id: 'p1', pageNumber: 1, severity: 2, x: 0.1, y: 0.2),
      ];
      var current = [
        _makeMistake(id: 'c1', pageNumber: 1, severity: 0, x: 0.1, y: 0.2),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious.first.severity, 1);
    });

    test('markCount heals by one without dropping below one', () {
      var previous = [
        _makeMistake(
          id: 'p1',
          pageNumber: 1,
          severity: 1,
          x: 0.1,
          y: 0.2,
          markCount: 3,
        ),
      ];
      var current = [
        _makeMistake(
          id: 'c1',
          pageNumber: 1,
          severity: 0,
          x: 0.1,
          y: 0.2,
          markCount: 1,
        ),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious.first.markCount, 2);
    });

    test('empty paths do not cause overlap', () {
      var previous = [
        Mistake(
          id: 'p1',
          sessionId: 'session_1',
          boardDocId: 'board_1',
          boardNumber: 1,
          pageNumber: 1,
          severity: 1,
          paths: [],
          timestamp: DateTime.now(),
        ),
      ];
      var current = [
        Mistake(
          id: 'c1',
          sessionId: 'session_1',
          boardDocId: 'board_1',
          boardNumber: 1,
          pageNumber: 1,
          severity: 0,
          paths: [
            [
              {'x': 0.1, 'y': 0.2},
            ],
          ],
          timestamp: DateTime.now(),
        ),
      ];

      var result = HealingAlgorithm.applyHealing(
        previousMistakes: previous,
        currentMistakes: current,
      );

      expect(result.updatedPrevious, hasLength(1));
      expect(result.updatedPrevious.first.severity, 0); // decayed, not repeated
      expect(result.newMistakes, hasLength(1));
    });
  });

  group('HealingAlgorithm.planSessionHealing', () {
    test('never heals a document twice in the same session', () {
      final a = _makeMistake(id: 'a', pageNumber: 1, severity: 2, x: 0.1, y: 0.1);
      final b = _makeMistake(id: 'b', pageNumber: 1, severity: 1, x: 0.5, y: 0.5);
      final repeated =
          _makeMistake(id: 'r', pageNumber: 1, severity: 3, x: 0.8, y: 0.8);
      final plan = HealingAlgorithm.planSessionHealing(
        existing: [a, b, repeated],
        healedInSessionOf: {'b': 's1'},
        newMistakes: [repeated],
        sessionId: 's1',
        boardDocId: 'board',
      );
      final setIds =
          plan.ops.where((o) => !o.isDelete).map((o) => o.id).toList();
      expect(setIds, ['a', 'r']); // b already healed by s1, r is current
      expect(plan.ops.first.mistake!.severity, 1);
      expect(plan.ops.first.markHealedInSession, isTrue);
      expect(plan.ops.last.mistake!.sessionId, 's1');
      expect(plan.activeMistakes.map((m) => m.id).toSet(), {'a', 'b', 'r'});
    });

    test('an empty session id keeps the legacy behaviour', () {
      final b = _makeMistake(id: 'b', pageNumber: 1, severity: 0, x: 0.5, y: 0.5);
      final plan = HealingAlgorithm.planSessionHealing(
        existing: [b],
        healedInSessionOf: {'b': ''},
        newMistakes: const [],
        sessionId: '',
        boardDocId: 'board',
      );
      expect(plan.ops.single.isDelete, isTrue);
      expect(plan.healedCount, 1);
    });
  });
}
