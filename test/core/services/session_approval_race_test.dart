import 'package:alsheikh_app/core/offline/board_finalizer.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/competition_request_firestore.dart';

/// The rules reject the write that loses a race with permission-denied, so
/// the SDK does not retry it. Our transaction runs against the state before
/// the race, then [winner] and [winnerWrites] are stored and ours is refused.
class _RacingFirestore extends CompetitionRequestFirestore {
  _RacingFirestore(this.winner, {this.winnerWrites = const {}}) {
    documents['sessions/s'] = {'studentUid': 'student', 'status': 'active'};
  }
  final String winner;
  final Map<String, Map<String, dynamic>> winnerWrites;
  Map<String, dynamic> refusedWrites = {};

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) => super.runTransaction<T>((tx) async {
    await transactionHandler(tx);
    refusedWrites = Map.of((tx as dynamic).writes as Map<String, dynamic>);
    documents['sessions/s'] = {'studentUid': 'student', 'status': winner};
    documents.addAll(winnerWrites);
    throw FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
    );
  });
}

void main() {
  final denied = throwsA(
    isA<FirebaseException>().having((e) => e.code, 'code', 'permission-denied'),
  );

  group('approval lock that lost a race', () {
    Future<bool> lock(String winner) async {
      final db = _RacingFirestore(winner);
      try {
        return await FirestoreBoardFinalizationStore(
          db,
        ).lockForApproval(studentUid: 'student', sessionId: 's');
      } finally {
        expect(db.refusedWrites['sessions/s']['status'], 'finalizing');
        expect(db.serverReads, ['sessions/s']);
      }
    }

    test('continues when the session is already locked or completed', () async {
      expect(await lock('finalizing'), isTrue);
      expect(await lock('completed'), isTrue);
    });
    test('stops without saving when cancellation won', () async {
      expect(await lock('cancelled'), isFalse);
    });
    test('still fails when the assistant is really not allowed', () async {
      await expectLater(lock('active'), denied);
    });
  });

  group('page saved by another tab first', () {
    const evalPath = 'students/student/evaluations/b';
    const markerPath = 'students/student/memorizationProgressEvents/s_b';
    _RacingFirestore race({required bool marker}) => _RacingFirestore(
      'finalizing',
      winnerWrites: marker
          ? {
              markerPath: {'sessionId': 's'},
              evalPath: {'sessionCount': 1},
            }
          : const {},
    );
    Future<BoardFinalizationOutcome> publish(_RacingFirestore db) =>
        FirestoreBoardFinalizationStore(db).publish(
        sessionId: 's',
        ops: const [],
        studentUid: 'student',
        boardDocId: 'b',
        markerId: 's_b',
        buildEval: (_) => {},
        increments: const {'sessionCount': 1},
        serverTimestampFields: const [],
        markerData: const {},
      );

    test('counts once and lets the approval continue', () async {
      final db = race(marker: true);
      expect(await publish(db), BoardFinalizationOutcome.alreadyFinalized);
      expect(db.refusedWrites.keys, containsAll([evalPath, markerPath]));
      expect(db.serverReads, [markerPath]);
      expect(db.documents[evalPath], {'sessionCount': 1});
    });
    test('still fails when nothing was saved', () async {
      final db = race(marker: false);
      await expectLater(publish(db), denied);
      expect(db.documents[evalPath], isNull);
    });
  });

  group('session completion that lost a race', () {
    Future<bool> end(String winner) async {
      final db = _RacingFirestore(winner);
      try {
        return await FirestoreService(firestore: db).endSession(sessionId: 's');
      } finally {
        expect(db.refusedWrites['sessions/s']['status'], 'completed');
        expect(db.serverReads, ['sessions/s']);
      }
    }

    test('counts as done when the session is already completed', () async {
      expect(await end('completed'), isTrue);
    });
    test('reports a cancelled session', () async {
      await expectLater(end('cancelled'), throwsA(isA<SessionCancelledException>()));
    });
    test('still fails when the completion is really refused', () async {
      await expectLater(end('finalizing'), denied);
    });
  });
}
