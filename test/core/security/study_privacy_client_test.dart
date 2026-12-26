import 'package:alsheikh_app/core/models/mistake.dart';
import 'package:alsheikh_app/features/boards/board_viewer_screen.dart';
import 'package:alsheikh_app/providers/evaluation_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('peer marks survive page changes without importing history', () {
    final provider = EvaluationProvider();
    addTearDown(provider.dispose);
    void visit(String board) => provider.setBoard(board, studentUid: 'student');
    visit('first');
    final local = provider.addMistake([
      [
        {'x': 0.2, 'y': 0.3},
      ],
    ])!;
    visit('second');
    final old = Mistake(
      id: 'old',
      sessionId: 'previous',
      boardDocId: 'second',
      boardNumber: 2,
      pageNumber: 2,
      severity: 2,
      paths: [],
      timestamp: DateTime(2025),
    );
    provider.updateLocalMistakesForBoard('student', 'second', [old]);
    expect(localCompetitionMarks(provider, provider.currentMistakes), isEmpty);
    visit('first');
    expect(localCompetitionMarks(provider, provider.allSessionMistakes), [
      local,
    ]);
    expect(provider.currentMistakes, [local]);
  });

  Future<bool> access(
    String? viewer, {
    bool admin = false,
    Future<bool> Function(String, String)? link,
  }) => canUseCompetitionStudyData(
    studentUid: 'student',
    viewerUid: viewer,
    isAdmin: admin,
    currentLink: link ?? (_, _) => throw StateError('Unexpected lookup'),
  );

  test('self and admin need no relationship lookup', () async {
    expect(await access('student'), isTrue);
    expect(await access('admin', admin: true), isTrue);
  });

  test(
    'only the current link to this student counts, regardless of role',
    () async {
      final assistants = {'linked'};
      Future<bool> linked(String student, String viewer) async =>
          student == 'student' && assistants.contains(viewer);
      expect(await access('linked', link: linked), isTrue);
      expect(await access('peer', link: linked), isFalse);
      assistants.clear();
      expect(await access('linked', link: linked), isFalse);
    },
  );

  test('anonymous and unavailable relationship fail closed', () async {
    expect(await access(null), isFalse);
    expect(
      await access('peer', link: (_, _) async => throw Exception('offline')),
      isFalse,
    );
  });
}
