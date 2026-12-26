import 'dart:collection';
import 'dart:io';

import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:alsheikh_app/core/offline/offline.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:alsheikh_app/providers/evaluation_provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../support/competition_request_firestore.dart';

const _page = 'students/S/evaluations/b';
const _stats = 'students/S/readingStats/total';
const _plan = 'studyPlans/p';
typedef _Data = Map<String, dynamic>;

// The request test double stages all writes until the transaction succeeds.
// Resolve the SDK transforms only at commit, against the latest stored value.
class _Documents extends MapBase<String, _Data> {
  final data = <String, _Data>{};
  int increments = 0;

  @override
  void operator []=(String key, _Data value) {
    final old = data[key] ?? {};
    data[key] = value.map((field, v) {
      if (v == FieldValue.increment(1)) {
        increments++;
        return MapEntry(field, (old[field] as int? ?? 0) + 1);
      }
      if (v == FieldValue.serverTimestamp()) v = Timestamp.now();
      return MapEntry(field, v);
    });
  }

  @override
  _Data? operator [](Object? key) => data[key];
  @override
  Iterable<String> get keys => data.keys;
  @override
  void clear() => data.clear();
  @override
  _Data? remove(Object? key) => data.remove(key);
}

class _Db extends CompetitionRequestFirestore {
  @override
  final _Documents documents = _Documents();
  bool loseAck = false;

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> handler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final result = await super.runTransaction(handler);
    if (loseAck) {
      loseAck = false;
      throw StateError('commit acknowledged too late');
    }
    return result;
  }
}

void main() {
  late _Db db;
  late FirestoreService service;
  late Directory dir;
  var online = true;
  var account = 'assistant';
  EvaluationProvider client() {
    final provider = EvaluationProvider(
      firestoreService: service,
      currentAccountUid: () => account,
      isOnline: () => online,
      accountChanges: const Stream.empty(),
      connectivityChanges: const Stream.empty(),
    );
    addTearDown(provider.dispose);
    return provider;
  }

  setUp(() async {
    db = _Db();
    service = FirestoreService(firestore: db);
    online = true;
    account = 'assistant';
    dir = await Directory.systemTemp.createTemp('reading-sync-');
    Hive.init(dir.path);
    for (final name in HiveBoxes.all) {
      await Hive.openBox<Map>(name);
    }
  });
  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  final original = StudyPlan(
    id: 'p',
    studentUid: 'S',
    createdAt: DateTime(2026),
    positions: [
      for (final part in [1, 2])
        MemorizationPosition(id: 'p$part', partId: part, startBoardId: 1),
    ],
  );
  Future<StudyPlan> recalculate() => service.updateStudyPlanProgressFromData(
    original,
    boards: {'b': (partId: 1, boardId: 2)},
    evaluations: {'b': {'status': 'perfect'}},
    completedSessions: const [],
  );

  test('05 preserves concurrent assignments, unknown fields and membership',
      () async {
    final data = original.toMap();
    final positions = data['positions'] as List;
    positions.first.addAll({
      'label': 'edited',
      'pendingNewBoardIds': [7],
      'futureField': true,
      'readBoardsCount': 14,
    });
    positions.last = {'id': 'added', 'partId': 3};
    db.documents[_plan] = data;
    final saved = await recalculate();
    final latest = db.documents[_plan]!['positions'] as List;
    expect(latest.first, {...positions.first as _Data, 'perfectBoardsCount': 1});
    expect(latest.last, positions.last);
    expect(saved.positions.last.id, 'added');
    expect(saved.positions.first.pendingNewBoardIds, [7]);
  });

  test('05 changed route or newer counter wins over stale calculation', () async {
    for (final change in [
      {'startBoardId': 4},
      {'perfectBoardsCount': 7},
    ]) {
      final data = original.toMap();
      (data['positions'] as List).first.addAll(change);
      db.documents[_plan] = data;
      await recalculate();
      expect(db.documents[_plan], data);
    }
    db.documents[_plan] = {...original.toMap(), 'targetParts': [1, 2, 3, 4]};
    (db.documents[_plan]!['positions'] as List).last['partId'] = 3;
    final changed = db.documents[_plan];
    await recalculate();
    expect(db.documents[_plan], changed);
  });

  test('05 offline shows calculated count without a stale replacement', () async {
    db.transactionFailureCode = 'unavailable';
    db.documents[_plan] = original.toMap();
    final local = await recalculate();
    expect(local.positions.first.perfectBoardsCount, 1);
    expect(db.documents[_plan], original.toMap());
    db.transactionFailureCode = null;
    final positions = db.documents[_plan]!['positions'] as List;
    positions.first['pendingNewBoardIds'] = [8];
    await service.updateStudyPlanProgressFromData(
      local,
      boards: {'b': (partId: 1, boardId: 2)},
      evaluations: {'b': {'status': 'perfect'}},
      completedSessions: const [],
    );
    final saved = (db.documents[_plan]!['positions'] as List).first;
    expect(saved['pendingNewBoardIds'], [8]);
    expect(saved['perfectBoardsCount'], 1);
  });

  test('05 reading merges its own count after reordering positions', () async {
    final data = {...original.toMap(), 'planType': 'reading'};
    final reading = StudyPlan.fromFirestore('p', data);
    final positions = data['positions'] as List;
    positions.first['perfectBoardsCount'] = 9;
    data['positions'] = positions.reversed.toList();
    db.documents[_plan] = data;
    final saved = await service.updateStudyPlanProgressFromData(
      reading,
      boards: {'b': (partId: 1, boardId: 2)},
      evaluations: {'b': {'readCount': 1, 'lastReadAt': DateTime(2026, 2)}},
      completedSessions: const [],
    );
    expect(saved.positions.first.id, 'p2');
    expect(saved.positions.last.perfectBoardsCount, 9);
    expect(saved.positions.last.readBoardsCount, 1);
  });

  Future<SwipeWriteResult> swipe(EvaluationProvider p, {bool vocal = false}) =>
      p.incrementReadCount(studentUid: 'S', boardDocId: 'b', isVocalRead: vocal);

  test('09 an online failure stays pending until automatic replay commits',
      () async {
    account = 'S';
    final p = client();
    db.documents[_stats] = {'migrationVersion': 1, 'verifiedSwipePageReads': 0};
    db.forbiddenWritePaths.add(_page);
    final total = p.swipeTotals.first;
    expect(await swipe(p), SwipeWriteResult.pending);
    expect(p.hasPendingSwipesFor('S'), isTrue);
    expect(db.documents[_page], isNull);

    // No restart, connectivity event, new swipe or manual replay.
    db.forbiddenWritePaths.clear();
    expect(await total.timeout(const Duration(seconds: 5)),
        (studentUid: 'S', total: 1));
    expect(p.hasPendingSwipesFor('S'), isFalse);
    expect(db.documents[_page]!['readCount'], 1);
    expect(await swipe(p), SwipeWriteResult.committed);
    expect(db.documents[_page]!['readCount'], 2);
  });

  test('13 concurrent first writes and a missing legacy category', () async {
    final p = client();
    await Future.wait([swipe(p), swipe(p, vocal: true)]);
    expect(db.documents[_page]!['readCount'], 2);
    expect(db.documents[_page]!['silentReadCount'], 1);
    expect(db.documents[_page]!['vocalReadCount'], 1);
    db.documents[_page] = {'readCount': 18, 'status': 'perfect'};
    await swipe(p);
    expect(db.documents[_page]!['readCount'], 19);
    expect(db.documents[_page]!['silentReadCount'], 1);
    expect(db.documents[_page]!['status'], 'perfect');
    expect(db.documents.increments, greaterThanOrEqualTo(6));
    expect(db.documents[_stats]!['verifiedSwipePageReads'], 3);
  });

  test('09 offline assistant replay survives restart and interrupted writes',
      () async {
    online = false;
    db.documents[_page] = {'readCount': 5};
    expect(await swipe(client()), SwipeWriteResult.pending);
    expect(db.documents[_page]!['readCount'], 5);
    await Hive.close();
    for (final name in HiveBoxes.all) {
      await Hive.openBox<Map>(name);
    }
    online = true;
    account = 'other';
    final next = client();
    await next.processSyncQueue();
    expect(db.documents[_page]!['readCount'], 5);
    account = 'assistant';
    expect(next.pendingSyncCount, 1);
    await service.ensureVerifiedSwipePageReadsMigrated('S');
    for (final path in [_stats, _page]) {
      db.forbiddenWritePaths.add(path);
      await next.processSyncQueue();
      db.forbiddenWritePaths.clear();
      expect(db.documents[_page]!['readCount'], 5);
      expect(db.documents[_stats]!['verifiedSwipePageReads'], 5);
      expect(next.pendingSyncCount, 1);
    }
    await next.processSyncQueue();
    expect(next.pendingSyncCount, 0);
    expect(db.documents[_page]!['readCount'], 6);
    expect(db.documents[_stats]!['verifiedSwipePageReads'], 6);
  });

  test('09/13 lost ACK and retry commit only one event', () async {
    db.documents[_stats] = {'migrationVersion': 1, 'verifiedSwipePageReads': 8};
    final p = client();
    db.loseAck = true;
    await swipe(p);
    expect(db.documents[_page]!['readCount'], 1);
    await p.processSyncQueue();
    expect(db.documents[_page]!['readCount'], 1);
    expect(db.documents[_stats]!['verifiedSwipePageReads'], 9);
    expect(db.documents.keys.where((k) => k.contains('/recitation_history/')),
        hasLength(1));
    expect(p.pendingSyncCount, 0);
  });

  test('09 denied history retries one durable event with only allowed fields',
      () async {
    account = 'S';
    online = false;
    final p = client();
    await p.incrementReadCount(
      studentUid: 'S',
      boardDocId: 'b',
      pageNumber: 12,
      elapsedSeconds: 27,
      selectedPace: 'tadweer',
      minRequiredTime: 10,
      isVocalRead: true,
      isTilaawahMode: true,
    );
    expect(Hive.box<Map>(HiveBoxes.syncQueue).isEmpty, isTrue);
    final item = SyncQueueService().getPendingItems().single;
    final path = '$_page/recitation_history/${item.id}';
    db.forbiddenWritePaths.add(path);
    online = true;
    for (var i = 0; i < SyncQueueService.maxRetries; i++) {
      await p.processSyncQueue();
    }
    expect(p.failedSyncItems.single.id, item.id);
    expect(db.documents[_page], isNull);
    expect(db.documents[_stats]!['verifiedSwipePageReads'], 0);

    db.forbiddenWritePaths.clear();
    final total = p.swipeTotals.first;
    await p.retryFailedSyncItem(item.id);
    expect(await total, (studentUid: 'S', total: 1));
    expect(db.documents[_page]!['tilaawahVoiceCount'], 1);
    final history = db.documents[path]!;
    expect(history['timestamp'], isA<Timestamp>());
    expect(history, {
      'timestamp': history['timestamp'],
      'elapsedSeconds': 27,
      'selectedPace': 'tadweer',
      'minRequiredTime': 10,
      'isVocalRead': true,
    });
    expect(p.pendingSyncCount, 0);
  });

  test('09 replay after a lost ACK does not undo a later reset', () async {
    final p = client();
    db.documents[_stats] = {'migrationVersion': 1, 'verifiedSwipePageReads': 2};
    db.loseAck = true;
    await swipe(p);
    expect(p.pendingSyncCount, 1);
    await service.resetReadCount(studentUid: 'S', boardDocId: 'b');
    await p.processSyncQueue();
    expect(p.pendingSyncCount, 0);
    expect(db.documents[_page]!['readCount'], 0);
    expect(db.documents[_stats]!['verifiedSwipePageReads'], 3);
  });
}
