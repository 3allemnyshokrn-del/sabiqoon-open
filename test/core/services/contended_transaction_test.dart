// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:alsheikh_app/core/services/auth_service.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:alsheikh_app/core/services/contended_transaction.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:alsheikh_app/providers/auth_provider.dart';
import 'package:alsheikh_app/providers/study_plan_provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter_test/flutter_test.dart';

import '../../support/competition_request_firestore.dart';

/// Refuses the first [races] writes to [path] the way the rules do when
/// somebody else committed first, applying that other write meanwhile.
class _RacingFirestore extends CompetitionRequestFirestore {
  _RacingFirestore(this.path, this.races, this.otherWrite);
  final String path;
  int races;
  int attempts = 0;
  final void Function(Map<String, dynamic> document, int attempt) otherWrite;

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    attempts++;
    if (races <= 0) return super.runTransaction(transactionHandler);
    races--;
    forbiddenWritePaths.add(path);
    try {
      return await super.runTransaction(transactionHandler);
    } finally {
      forbiddenWritePaths.remove(path);
      otherWrite(documents[path]!, attempts);
    }
  }
}

class _SignedInUser extends Fake implements User {
  @override
  String get uid => 'A';
}

class _Auth extends Fake implements AuthService {
  @override
  final User currentUser = _SignedInUser();
  @override
  Stream<User?> get authStateChanges => Stream.value(currentUser);
  @override
  Future<bool> getHasAdminClaim({bool forceRefresh = false}) async => false;
  @override
  Future<AppUser?> getCurrentUser() async => AppUser(
    uid: 'A',
    email: 'A',
    fullName: 'A',
    username: 'A',
    gender: '',
    role: UserRole.student,
    createdAt: DateTime(2026),
  );
}

class _PlanService extends Fake implements FirestoreService {
  int created = 0;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #createStudyPlan) {
      created++;
      return Future<String>.value('plan-1');
    }
    if (invocation.memberName == #getStudyPlan) {
      return Future<StudyPlan?>.error(StateError('offline'));
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  group('competition join', () {
    const path = 'competitions/c';
    _RacingFirestore build(
      int races,
      void Function(Map<String, dynamic>, int) other,
    ) {
      final db = _RacingFirestore(path, races, other);
      db.documents[path] = {
        'cycleId': 'cycle-1',
        'participants': ['owner'],
        'participantsCount': 1,
      };
      return db;
    }

    test('a member who loses the race joins on a later attempt', () async {
      final db = build(3, (doc, n) {
        doc['participants'] = [...doc['participants'] as List, 'peer$n'];
        doc['participantsCount'] = (doc['participants'] as List).length;
      });
      await CompetitionService(
        firestore: db,
      ).joinCompetition(competitionId: 'c', studentId: 'me');
      expect(db.attempts, 4);
      expect(db.documents[path]!['participants'], [
        'owner',
        'peer1',
        'peer2',
        'peer3',
        'me',
      ]);
      expect(db.documents[path]!['participantsCount'], 5);
      expect(db.documents['$path/progress/me'], isNotNull);
    });

    test('a genuine refusal is not retried', () async {
      final db = build(9, (doc, n) {});
      await expectLater(
        CompetitionService(
          firestore: db,
        ).joinCompetition(competitionId: 'c', studentId: 'me'),
        throwsA(isA<FirebaseException>()),
      );
      expect(db.attempts, 1);
    });
  });

  group('assistant accepting a request', () {
    const path = 'recitationRequests/r';
    _RacingFirestore build(
      int races,
      void Function(Map<String, dynamic>, int) other,
    ) {
      final db = _RacingFirestore(path, races, other);
      db.documents[path] = {'studentUid': 's', 'status': 'open'};
      return db;
    }

    Future<RecitationClaimResult> claim(_RacingFirestore db) =>
        FirestoreService(firestore: db).claimRecitationRequest(
          requestId: 'r',
          assistantUid: 'me',
          assistantName: 'Me',
        );

    test('the second of two simultaneous assistants is queued', () async {
      final db = build(1, (doc, n) {
        doc['pendingAcceptance'] = {'assistantUid': 'other'};
      });
      expect((await claim(db)).queued, isTrue);
      expect(db.attempts, 2);
      final saved = db.documents[path]!;
      expect(saved['pendingAcceptance']['assistantUid'], 'other');
      expect((saved['queuedAcceptances'] as List).single['assistantUid'], 'me');
    });

    test('a genuine refusal is not retried', () async {
      final db = build(9, (doc, n) {});
      await expectLater(claim(db), throwsA(isA<FirebaseException>()));
      expect(db.attempts, 1);
    });
  });

  test('retries stop at the limit and other errors are not retried', () async {
    final db = _RacingFirestore('x/y', 0, (_, _) {});
    var checks = 0;
    Future<void> run() => runContendedTransaction<void>(
      db,
      (_) async {},
      contended: () async {
        checks++;
        return true;
      },
      maxAttempts: 3,
      wait: (_) async {},
    );
    db.denyTransactionsWithPermission = true;
    await expectLater(run(), throwsA(isA<FirebaseException>()));
    expect((db.attempts, checks), (3, 2));

    db.denyTransactionsWithPermission = false;
    db.transactionFailureCode = 'unavailable';
    await expectLater(run(), throwsA(isA<FirebaseException>()));
    expect((db.attempts, checks), (4, 2));
  });

  group('sign-in does not depend on notification setup', () {
    for (final (name, setup) in <(String, Future<void> Function())>[
      ('that never answers', () => Completer<void>().future),
      ('that fails', () async => throw StateError('blocked')),
      ('that throws at once', () => throw StateError('blocked')),
    ]) {
      test(name, () async {
        final db = CompetitionRequestFirestore();
        final provider = AuthProvider(
          authService: _Auth(),
          firestore: db,
          initializeNotifications: setup,
        );
        addTearDown(provider.dispose);
        await provider.init().timeout(const Duration(seconds: 2));
        for (var i = 0; i < 50 && provider.user == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(provider.user?.uid, 'A');
      });
    }
  });

  test('a saved plan is not reported as failed when its reload fails', () async {
    final service = _PlanService();
    final provider = StudyPlanProvider(firestoreService: service);
    final id = await provider.createStudyPlan(
      studentUid: 'me',
      positions: const [],
      startDate: DateTime(2026),
      targetParts: const [],
      calendarTimeZoneId: 'Africa/Cairo',
      planType: 'memorization',
    );
    expect(id, 'plan-1', reason: provider.error);
    expect(service.created, 1);
    expect(provider.error, isNull);
  });
}
