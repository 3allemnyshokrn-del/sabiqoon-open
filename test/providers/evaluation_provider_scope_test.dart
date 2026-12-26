import 'package:alsheikh_app/core/models/mistake.dart';
import 'package:alsheikh_app/providers/evaluation_provider.dart';
import 'package:flutter_test/flutter_test.dart';

Mistake _mistake(String id, String boardDocId) {
  return Mistake(
    id: id,
    sessionId: '',
    boardDocId: boardDocId,
    boardNumber: 1,
    pageNumber: 1,
    severity: 1,
    paths: [
      [
        {'x': 0.1, 'y': 0.1},
        {'x': 0.2, 'y': 0.2},
      ],
    ],
    timestamp: DateTime(2026, 1, 1),
    markCount: 1,
  );
}

void main() {
  group('EvaluationProvider mistake scope isolation', () {
    test(
      'values for (student A, board X) are not returned when (student B, board X) is active',
      () {
        final provider = EvaluationProvider();
        addTearDown(provider.dispose);

        provider.setBoard('boardX', studentUid: 'A');
        provider.updateLocalMistakesForBoard('A', 'boardX', [
          _mistake('a1', 'boardX'),
        ]);
        expect(
          provider.currentMistakes.map((m) => m.id),
          ['a1'],
          reason: 'active scope (A, boardX) exposes A marks',
        );

        provider.setBoard('boardX', studentUid: 'B');
        expect(
          provider.currentMistakes,
          isEmpty,
          reason: 'active scope (B, boardX) must not expose A marks',
        );
      },
    );

    test(
      'the synchronous selection of (B, board X) immediately replaces the active (A, board X) scope before any async work',
      () {
        final provider = EvaluationProvider();
        addTearDown(provider.dispose);

        // Populate A/boardX and keep it active.
        provider.setBoard('boardX', studentUid: 'A');
        provider.updateLocalMistakesForBoard('A', 'boardX', [
          _mistake('a1', 'boardX'),
        ]);
        expect(
          provider.currentMistakes.map((m) => m.id),
          ['a1'],
          reason: 'precondition: A/boardX is populated and active',
        );

        // Synchronous scope switch to B/boardX: no await, no stream, no timer.
        provider.setBoard('boardX', studentUid: 'B');
        expect(
          provider.currentMistakes,
          isEmpty,
          reason:
              'B/boardX scope must be selected synchronously so the first '
              'paint shows B-only (here empty) marks, never A marks',
        );

        // B's own marks for the same board become the active overlay.
        provider.updateLocalMistakesForBoard('B', 'boardX', [
          _mistake('b1', 'boardX'),
        ]);
        expect(
          provider.currentMistakes.map((m) => m.id),
          ['b1'],
          reason: 'active scope after switch is (B, boardX)',
        );
      },
    );

    test(
      'a late update for (student A, board X) cannot replace the active (student B, board X) overlay',
      () {
        final provider = EvaluationProvider();
        addTearDown(provider.dispose);

        provider.setBoard('boardX', studentUid: 'B');
        provider.updateLocalMistakesForBoard('B', 'boardX', [
          _mistake('b1', 'boardX'),
        ]);

        // Simulates a delayed assistant-session stream/read for account A
        // landing after account B is already active on the same board.
        provider.updateLocalMistakesForBoard('A', 'boardX', [
          _mistake('a1', 'boardX'),
        ]);

        expect(
          provider.currentMistakes.map((m) => m.id),
          ['b1'],
          reason:
              'active (B, boardX) overlay must remain untouched by a late '
              'A, boardX update',
        );
      },
    );

    test(
      'cached values for (student B, board Y) do not appear while board X is active',
      () {
        final provider = EvaluationProvider();
        addTearDown(provider.dispose);

        provider.setBoard('boardX', studentUid: 'B');
        provider.updateLocalMistakesForBoard('B', 'boardX', [
          _mistake('bx1', 'boardX'),
        ]);
        provider.updateLocalMistakesForBoard('B', 'boardY', [
          _mistake('by1', 'boardY'),
        ]);

        expect(
          provider.currentMistakes.map((m) => m.id),
          ['bx1'],
          reason:
              'board Y cached marks must not be painted on the active '
              'board X overlay',
        );
      },
    );
  });

  group('EvaluationProvider severity semantics', () {
    test('explicitly selected color is stored on a new mistake', () {
      final provider = EvaluationProvider();
      addTearDown(provider.dispose);
      provider.setBoard('boardX', studentUid: 'A');
      provider.setSeverity(3);

      final mistake = provider.addMistake([
        [
          {'x': 0.1, 'y': 0.1},
          {'x': 0.2, 'y': 0.2},
        ],
      ]);

      expect(mistake?.severity, 3);
    });

    test('repeating an old error strengthens the same logical record', () {
      final provider = EvaluationProvider();
      addTearDown(provider.dispose);
      provider.setBoard('boardX', studentUid: 'A');
      provider.updateLocalMistakesForBoard('A', 'boardX', [
        _mistake('old-1', 'boardX'),
      ]);
      provider.setSeverity(0);

      final repeated = provider.addMistake([
        [
          {'x': 0.11, 'y': 0.11},
          {'x': 0.19, 'y': 0.19},
        ],
      ]);

      expect(repeated?.id, 'old-1');
      expect(repeated?.severity, 2);
      expect(provider.currentMistakes, hasLength(1));
      expect(provider.newMistakeIdsThisSession, contains('old-1'));
    });
  });
}
