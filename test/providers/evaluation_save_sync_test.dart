import 'dart:ui' show Color;
import 'dart:async';
import 'dart:io';

import 'package:alsheikh_app/core/models/board_category.dart';
import 'package:alsheikh_app/core/models/mistake.dart';
import 'package:alsheikh_app/core/offline/board_finalizer.dart';
import 'package:alsheikh_app/core/offline/connectivity_service.dart';
import 'package:alsheikh_app/core/offline/hive_boxes.dart';
import 'package:alsheikh_app/core/offline/sync_queue_service.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:alsheikh_app/core/utils/board_status_calculator.dart';
import 'package:alsheikh_app/core/utils/healing_algorithm.dart';
import 'package:alsheikh_app/core/utils/healing_algorithm.dart' as healing;
import 'package:alsheikh_app/core/utils/mastery_calculator.dart';
import 'package:alsheikh_app/providers/evaluation_provider.dart';
import 'package:alsheikh_app/features/boards/widgets/heatmap_overlay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _student = 'student-1';
const _board = 'board-7';
const _session = 'session-42';
const _accountA = 'assistant-A';
const _accountB = 'assistant-B';

/// In-memory stand-in for Firestore with the same semantics the finalizer
/// relies on: batch commits, a server read, and an atomic publish with a
/// create-only marker.
class _MemStore implements BoardFinalizationStore {
  String? cancelledBy;
  bool markerUnavailable = false;
  final Map<String, Map<String, dynamic>> mistakes = {};
  final Map<String, dynamic> evaluation = {};
  final Map<String, Map<String, dynamic>> markers = {};
  final List<int> commitSizes = [];
  int reads = 0;
  int publishes = 0;

  bool failReads = false;
  int failCommitNumber = -1; // 1-based commit number that throws once
  bool failPublishOnce = false;
  Completer<void>? publishGate;
  void Function(int commitNumber)? onCommit;
  void Function()? beforePublishWrites;
  final List<String> publishedSessions = [];

  void seed(Mistake m) => mistakes[m.id] = m.toMap();

  int severityOf(String id) => (mistakes[id]!['severity'] as num).toInt();

  @override
  Future<bool> markerExists(String studentUid, String markerId) async {
    if (markerUnavailable) throw StateError('offline');
    reads++;
    return markers.containsKey(markerId);
  }

  @override
  Future<List<StoredBoardMistake>> readBoardMistakes(
    String studentUid,
    String boardDocId,
  ) async {
    if (failReads) throw StateError('unavailable');
    reads += mistakes.length;
    return mistakes.entries
        .map(
          (e) => StoredBoardMistake(
            Mistake.fromFirestore(e.key, Map<String, dynamic>.from(e.value)),
            e.value['healedInSessionId'] as String?,
            recordedAt: e.value['timestamp'] as DateTime?,
          ),
        )
        .toList();
  }

  int locks = 0;
  void Function()? onLock;

  @override
  Future<bool> lockForApproval({
    required String studentUid,
    required String sessionId,
  }) async {
    if (cancelledBy != null) return false;
    // The lock has to precede every mark write of the approval.
    if (locks++ == 0) expect(commitSizes, isEmpty);
    onLock?.call();
    return true;
  }

  @override
  Future<bool> commitOps({
    required bool checkSession,
    required String studentUid,
    required String boardDocId,
    required String sessionId,
    required List<BoardMistakeOp> ops,
  }) async {
    if (checkSession && cancelledBy != null) return false;
    _applyOps(sessionId, ops);
    return true;
  }

  void _applyOps(String sessionId, List<BoardMistakeOp> ops) {
    if (ops.isEmpty) return;
    if (commitSizes.length + 1 == failCommitNumber) {
      failCommitNumber = -1;
      throw StateError('network lost mid-commit');
    }
    expect(ops.length, lessThan(500));
    commitSizes.add(ops.length);
    onCommit?.call(commitSizes.length);
    for (final op in ops) {
      if (op.isDelete) {
        mistakes.remove(op.id);
      } else {
        mistakes[op.id] = {
          ...op.mistake!.toMap(),
          if (op.markHealedInSession) 'healedInSessionId': sessionId,
        };
      }
    }
  }

  @override
  Future<BoardFinalizationOutcome> publish({
    required String sessionId,
    required List<BoardMistakeOp> ops,
    required String studentUid,
    required String boardDocId,
    required String? markerId,
    required Map<String, dynamic> Function(Map<String, dynamic> current)
    buildEval,
    required Map<String, int> increments,
    required List<String> serverTimestampFields,
    required Map<String, dynamic> markerData,
    void Function()? checkpoint,
  }) async {
    if (publishGate != null) await publishGate!.future;
    beforePublishWrites?.call();
    checkpoint?.call();
    if (failPublishOnce) {
      failPublishOnce = false;
      throw StateError('transaction aborted');
    }
    // Atomic: no awaits between the check and the writes.
    if (markerId != null && markers.containsKey(markerId)) {
      return BoardFinalizationOutcome.alreadyFinalized;
    }
    if (sessionId.isNotEmpty && cancelledBy != null) {
      return BoardFinalizationOutcome.cancelled;
    }
    reads += 2;
    final fields = buildEval(Map<String, dynamic>.from(evaluation));
    _applyOps(sessionId, ops);
    publishes++;
    evaluation.addAll(fields);
    for (final e in increments.entries) {
      evaluation[e.key] = ((evaluation[e.key] as num?) ?? 0) + e.value;
    }
    for (final f in serverTimestampFields) {
      evaluation[f] = 'SERVER_TIMESTAMP';
    }
    if (markerId != null) markers[markerId] = {...markerData};
    publishedSessions.add(markerData['sessionId'] as String);
    return BoardFinalizationOutcome.published;
  }
}

Mistake _stored(String id, int severity, {String sessionId = 'old'}) =>
    Mistake(
      id: id,
      sessionId: sessionId,
      boardDocId: _board,
      boardNumber: 1,
      pageNumber: 1,
      severity: severity,
      paths: [
        [
          {'x': 0.9, 'y': 0.9},
        ],
      ],
      timestamp: DateTime(2026, 1, 1),
      markCount: severity < 1 ? 1 : severity,
    );

class _Harness {
  _Harness({Future<void> Function(SyncQueueItem)? sessionCompleter}) {
    provider = EvaluationProvider(
      finalizationStore: store,
      sessionCompleter: sessionCompleter,
      currentAccountUid: () {
        accountReads++;
        final current = account;
        afterAccountRead?.call();
        return current;
      },
      isOnline: () => online,
      connectivityChanges: connectivity.stream,
      accountChanges: accounts.stream,
    );
  }

  final store = _MemStore();
  final connectivity = StreamController<ConnectionStatus>.broadcast();
  final accounts = StreamController<String?>.broadcast();
  String? account = _accountA;
  int accountReads = 0;
  void Function()? afterAccountRead;
  bool online = true;
  late final EvaluationProvider provider;

  /// Marks [count] new mistakes on the board at distinct places.
  void markNewMistakes(int count, {int severity = 2}) {
    provider.setBoard(_board, studentUid: _student);
    provider.setSeverity(severity);
    for (var i = 0; i < count; i++) {
      final x = 0.05 + (i % 8) * 0.11;
      final y = 0.05 + (i ~/ 8) * 0.11;
      provider.addMistake([
        [
          {'x': x, 'y': y},
          {'x': x + 0.01, 'y': y},
        ],
      ], disableTimeMerge: true);
      // Mistake ids are millisecond timestamps; keep them distinct.
      sleep(const Duration(milliseconds: 2));
    }
  }

  Future<void> finish({
    Set<BoardCategory>? obligations,
    String sessionId = _session,
    SessionCompletion? completion,
  }) =>
      provider.saveAllSessionMistakes(
        completion: completion,
        studentUid: _student,
        sessionId: sessionId,
        allRecitedBoardDocIds: const [_board],
        boardObligations: {
          _board: obligations ?? {BoardCategory.newMemorization},
        },
        calendarTimeZoneId: 'Asia/Riyadh',
      );

  Future<void> close() async {
    provider.dispose();
    await connectivity.close();
    await accounts.close();
  }
}

List<SyncQueueItem> _queue() => SyncQueueService().getPendingItems();

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('eval-sync-test-');
    Hive.init(dir.path);
    for (final name in HiveBoxes.all) {
      await Hive.openBox<Map>(name);
    }
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });
  testWidgets('heatmap and board summary both use healed severity', (tester) async {
    final blue = _stored('blue', 1); // Legacy markCount is only one.
    final summary = BoardStatusCalculator.computeStatus(
      mistakes: [blue],
      recitationCount: 1,
    );
    expect(summary.severityCounts['blue'], 1);
    await tester.pumpWidget(HeatmapOverlay(mistakes: [blue]));
    expect(
      find.byType(HeatmapOverlay),
      paints..rrect(color: const Color(0xFF2196F3).withValues(alpha: 0.30)),
    );
  });


  test('cancel after planning prevents marks and publication', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.markNewMistakes(1);
    h.store.beforePublishWrites = () => h.store.cancelledBy = _student;
    await h.finish();
    expect(h.store.cancelledBy, _student);
    expect(h.store.mistakes, isEmpty);
    expect(h.store.evaluation, isEmpty);
    expect(h.store.markers, isEmpty);
    expect(h.store.publishes, 0);
    expect(_queue(), isEmpty);
  });

  test('normal finish saves marks and publishes once', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.markNewMistakes(1);
    await h.finish();
    expect(h.store.mistakes, hasLength(1));
    expect(h.store.publishes, 1);
    expect(h.store.evaluation['sessionCount'], 1);
    expect(h.store.evaluation['recitationCount'], 1);
    expect(h.store.markers, hasLength(1));
  });

  test('a cancelled session cannot publish queued marks on reconnect', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('approved', 1));
    h.markNewMistakes(1);
    h.online = false;
    await h.finish();
    expect(_queue(), isNotEmpty);
    h.store.cancelledBy = _student;
    h.online = true;
    await h.provider.processSyncQueue();
    expect(h.store.mistakes.keys, ['approved']);
    expect(h.store.severityOf('approved'), 1);
    expect(h.store.publishes, 0);
    expect(_queue(), isEmpty);
  });

  test('cancel discards new and repeated marks on the assistant device', () async {
    final h = _Harness();
    addTearDown(h.close);
    final old = _stored('old', 1);
    h.store.seed(old);
    final session = Object();
    final p = h.provider..beginMistakeSession(session);
    p.setBoard(_board, studentUid: _student);
    p.updateLocalMistakesForBoard(_student, _board, [old]);
    p.addMistake(old.paths, tappedId: old.id);
    h.markNewMistakes(1);
    expect(p.sessionMistakesCount, 2);
    expect(h.store.severityOf(old.id), 1);
    expect(_queue(), isEmpty);

    p.discardMistakeSession(session);
    p.setBoard(_board, studentUid: _student);
    p.updateLocalMistakesForBoard(_student, _board, [old]);
    expect(p.currentMistakes, [old]);
    expect(p.lastDraft, isNull);
    expect(h.store.commitSizes, isEmpty);
    expect(_queue(), isEmpty);
  });

  test('undo restores the exact approved mark and ignores history', () async {
    final h = _Harness();
    addTearDown(h.close);
    final p = h.provider;
    final old = _stored('first', 1);
    final other = _stored('last', 0);
    p.setBoard(_board, studentUid: _student);
    p.updateLocalMistakesForBoard(_student, _board, [old, other]);
    p.addMistake(old.paths, tappedId: old.id);
    expect(p.lastDraft!.id, old.id);
    await p.removeMistake(
      studentUid: _student, boardDocId: _board, mistakeId: other.id,
    );
    expect(p.currentMistakes, contains(other));
    await p.removeMistake(
      studentUid: _student, boardDocId: _board, mistakeId: old.id,
    );
    expect(p.currentMistakes, [old, other]);
    expect(p.sessionMistakesCount, 0);
    expect(p.lastDraft, isNull);
  });

  test('late snapshots preserve marks and approval saves the same colours',
      () async {
    final h = _Harness();
    addTearDown(h.close);
    final p = h.provider;
    h.markNewMistakes(1, severity: 0);
    final first = p.currentMistakes.single;
    p.updateLocalMistakesForBoard(_student, _board, []);
    expect(p.sessionMistakesCount, 1);
    expect(h.store.mistakes, isEmpty);
    await h.finish();
    expect(h.store.severityOf(first.id), 0);

    for (var level = 1; level <= 3; level++) {
      h.account = level.isOdd ? _accountB : _accountA;
      p.beginMistakeSession(Object(), sessionId: 'repeat-$level');
      p.setBoard(_board, studentUid: _student);
      final history = await h.store.readBoardMistakes(_student, _board);
      final previous = history.single.mistake;
      // New assistant taps before their device has received the first snapshot.
      p.addMistake(previous.paths, disableTimeMerge: true);
      p.updateLocalMistakesForBoard(_student, _board, [previous]);
      p.addMistake(previous.paths, tappedId: previous.id);
      expect(p.currentMistakes.single.severity, level);
      expect(p.sessionMistakesCount, 1);
      await h.finish(sessionId: 'repeat-$level');
      final student = await h.store.readBoardMistakes(_student, _board);
      p.updateLocalMistakesForBoard(_student, _board, [student.single.mistake]);
      expect(p.currentMistakes.single.severity, level);
      expect(student.single.mistake.id, first.id);
      expect(student.single.mistake.severity, level);
      expect(student.single.mistake.markCount, level + 1);
      final counts = h.store.evaluation['severityCounts'] as Map;
      expect(counts[['yellow', 'blue', 'brown', 'red'][level]], 1);
    }
  });

  test('approval before history arrives resolves repeats on the server copy',
      () async {
    final h = _Harness();
    addTearDown(h.close);
    final old = _stored('earlier', 1);
    h.store.seed(old);
    h.provider.setBoard(_board, studentUid: _student);
    h.provider.addMistake(old.paths);
    await h.finish();
    expect(h.store.mistakes.keys, [old.id]);
    expect(h.store.severityOf(old.id), 2);
  });

  test('online save gives the same evaluation as the legacy formula', () async {
    final h = _Harness();
    addTearDown(h.close);
    final previous = [
      _stored('p0', 0),
      _stored('p1', 1),
      _stored('p2', 2),
      _stored('p3', 3),
    ];
    previous.forEach(h.store.seed);
    h.markNewMistakes(2);
    final newMistakes = h.provider.currentMistakes.toList();

    await h.finish();

    // Legacy computation (the old batchSaveMistakes body).
    final legacy = HealingAlgorithm.applyHealing(
      previousMistakes: previous,
      currentMistakes: newMistakes,
    );
    final active = legacy.updatedPrevious.length + legacy.newMistakes.length;
    final status = BoardStatusCalculator.computeStatus(
      mistakes: legacy.updatedPrevious + legacy.newMistakes,
      recitationCount: 1,
    );
    final eval = h.store.evaluation;
    expect(eval['boardDocId'], _board);
    expect(eval['totalMistakes'], active);
    expect(eval['healedMistakes'], legacy.deletedIds.length);
    expect(
      eval['masteryPercent'],
      MasteryCalculator.calculate(
        totalMistakes: active,
        healedMistakes: legacy.deletedIds.length,
      ),
    );
    expect(eval['severityCounts'], status.severityCounts);
    expect(eval['status'], status.statusString);
    expect(eval['sessionCount'], 1);
    expect(eval['recitationCount'], 1);
    expect(eval['lastReadAt'], 'SERVER_TIMESTAMP');
    expect(eval['memorizationLifecycleVersion'], isNotNull);
    expect(eval['nextReviewAt'], isA<DateTime>());

    expect(legacy.deletedIds, ['p0']);
    expect(h.store.mistakes.containsKey('p0'), isFalse); // healed away
    expect(h.store.severityOf('p1'), 0);
    expect(h.store.severityOf('p2'), 1);
    expect(h.store.severityOf('p3'), 2);
    expect(newMistakes.map((m) => m.id).toSet().length, 2);
    for (final m in newMistakes) {
      expect(h.store.mistakes[m.id]!['sessionId'], _session);
      expect(h.store.mistakes[m.id]!['severity'], m.severity);
    }
    expect(h.store.markers.keys, ['${_session}_$_board']);
    expect(h.store.markers.values.single['obligations'], ['newMemorization']);
    expect(_queue(), isEmpty);
  });

  test('a board without obligations also gets one marker and one count', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.markNewMistakes(1);
    await h.finish(obligations: const {});
    await h.finish(obligations: const {});
    expect(h.store.evaluation['sessionCount'], 1);
    expect(h.store.evaluation.containsKey('memorizationLifecycleVersion'), isFalse);
    expect(h.store.markers.values.single['obligations'], isEmpty);
  });

  test('a retried finish never counts or heals twice', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p2', 2));
    h.store.seed(_stored('p3', 3));
    h.markNewMistakes(1);

    await h.finish();
    final readsAfterFirst = h.store.reads;
    await h.finish();

    expect(h.store.evaluation['sessionCount'], 1);
    expect(h.store.evaluation['recitationCount'], 1);
    expect(h.store.severityOf('p2'), 1);
    expect(h.store.severityOf('p3'), 2);
    expect(h.store.publishes, 1);
    // The retry only reads the marker.
    expect(h.store.reads - readsAfterFirst, 1);
    expect(_queue(), isEmpty);
  });

  test('a failed publish resumes without double healing', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p2', 2));
    h.store.seed(_stored('p3', 3));
    h.markNewMistakes(1);
    h.store.failPublishOnce = true;

    await expectLater(h.finish(), throwsStateError);
    expect(h.store.severityOf('p2'), 2); // marks land only with the publish
    expect(h.store.evaluation, isEmpty);
    expect(_queue().single.payload['plan'], isNotNull); // durable, resumable

    await h.finish(); // the user retries
    expect(h.store.severityOf('p2'), 1);
    expect(h.store.severityOf('p3'), 2);
    expect(h.store.evaluation['sessionCount'], 1);
    expect(_queue(), isEmpty);
  });

  test('two concurrent finishes count once', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p3', 3));
    h.markNewMistakes(1);
    h.store.publishGate = Completer<void>();

    final first = h.finish();
    final second = h.finish();
    await Future<void>.delayed(Duration.zero);
    h.store.publishGate!.complete();
    await Future.wait([first, second]);

    expect(h.store.evaluation['sessionCount'], 1);
    expect(h.store.severityOf('p3'), 2);
    expect(h.store.publishes, 1);
  });

  test('an independent second device run of the same session counts once', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p3', 3));
    h.markNewMistakes(1);
    // Device 1 wrote the mistakes and failed before publishing.
    h.store.failPublishOnce = true;
    await expectLater(h.finish(), throwsStateError);
    // Device 2 has no local plan: it re-plans from the server documents.
    await SyncQueueService().clearQueue();
    await h.finish();
    expect(h.store.severityOf('p3'), 2); // healed once (guarded per session)
    expect(h.store.evaluation['sessionCount'], 1);
  });

  const completion = SessionCompletion(
    totalMistakes: 2,
    criticalMistakes: 1,
    completedBoardDocIds: [_board],
    isRushed: true,
    isPerfect: false,
  );

  test('completion is durable before server writes and cleared after success', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.markNewMistakes(2);
    SyncQueueItem? atFirstWrite;
    h.store.onCommit = (_) {
      atFirstWrite ??= SyncQueueService().getItem('end|$_accountA|$_session');
    };
    await h.finish(completion: completion);
    expect(atFirstWrite?.action, SyncAction.completeSession);
    expect(atFirstWrite?.boardDocId, '');
    expect(atFirstWrite?.studentUid, _student);
    expect(atFirstWrite?.payload, {
      'sessionId': _session,
      'totalMistakes': 2,
      'criticalMistakes': 1,
      'completedBoardDocIds': [_board],
      'isRushed': true,
      'isPerfect': false,
    });
    await h.provider.clearSessionCompletion(_session);
    expect(_queue(), isEmpty);
  });

  test('reconnect completes once after the board has been published', () async {
    final completed = <String>[];
    late final _Harness h;
    h = _Harness(sessionCompleter: (item) async {
      completed.add(h.store.publishedSessions.single);
    });
    addTearDown(h.close);
    h.online = false;
    await h.finish(completion: completion);
    expect(_queue(), hasLength(2));
    expect(_queue().first.createdAt, _queue().last.createdAt);
    expect(completed, isEmpty);
    h.online = true;
    h.connectivity.add(ConnectionStatus.online);
    await Future<void>.delayed(Duration.zero);
    await h.provider.processSyncQueue();
    expect(completed, [_session]);
    expect(_queue(), isEmpty);
  });

  Future<SyncQueueItem> failedBoard(_Harness h) async {
    h.online = false;
    await h.finish(completion: completion);
    final job = _queue().singleWhere((i) => i.action == SyncAction.finalizeBoard);
    for (var i = 0; i < SyncQueueService.maxRetries; i++) {
      await SyncQueueService().recordFailure(job.id, StateError('failed'));
    }
    return h.provider.failedSyncItems.single;
  }

  test('discard persists the reduced completion and replay can finish', () async {
    final completed = <SyncQueueItem>[];
    final h = _Harness(sessionCompleter: (job) async => completed.add(job));
    addTearDown(h.close);
    final failed = await failedBoard(h);
    final end = _queue().singleWhere((i) => i.action == SyncAction.completeSession);
    await h.provider.discardSyncItem(failed.id);
    await Hive.box<Map>(HiveBoxes.syncQueue).close();
    await Hive.openBox<Map>(HiveBoxes.syncQueue);
    expect(_queue().single.payload, {
      ...end.payload,
      'completedBoardDocIds': <String>[],
    });
    h.online = true;
    await h.provider.processSyncQueue();
    expect(completed.single.payload['completedBoardDocIds'], isEmpty);
    expect(_queue(), isEmpty);
  });

  test('offline discard rechecks an unavailable marker before completing', () async {
    final completed = <SyncQueueItem>[];
    final h = _Harness(sessionCompleter: (job) async => completed.add(job));
    addTearDown(h.close);
    final failed = await failedBoard(h);
    h.store.markerUnavailable = true;
    await h.provider.discardSyncItem(failed.id);
    expect(_queue().single.payload['completedBoardDocIds'], isEmpty);
    h.store.markerUnavailable = false;
    h.store.markers['${_session}_$_board'] = {};
    h.online = true;
    await h.provider.processSyncQueue();
    expect(completed.single.payload['completedBoardDocIds'], [_board]);
    expect(_queue(), isEmpty);
  });

  test('discard preserves a board with a published marker', () async {
    final h = _Harness();
    addTearDown(h.close);
    final failed = await failedBoard(h);
    h.store.markers['${_session}_$_board'] = {};
    await h.provider.discardSyncItem(failed.id);
    expect(_queue().single.payload['completedBoardDocIds'], [_board]);
  });

  test('only another job for the same owner and session covers a board', () async {
    final h = _Harness();
    addTearDown(h.close);
    final failed = await failedBoard(h);
    for (final (id, owner, session) in [
      ('duplicate', _accountA, _session),
      ('other-owner', _accountB, _session),
      ('other-session', _accountA, 'other'),
    ]) {
      await SyncQueueService().addToQueue(SyncQueueItem(
        id: id,
        ownerUid: owner,
        studentUid: _student,
        boardDocId: _board,
        action: SyncAction.finalizeBoard,
        createdAt: failed.createdAt,
        payload: {...failed.payload, 'sessionId': session},
        status: SyncItemStatus.failed,
      ));
    }
    SyncQueueItem? end() => SyncQueueService().getItem('end|$_accountA|$_session');
    await h.provider.discardSyncItem(failed.id);
    expect(end()!.payload['completedBoardDocIds'], [_board]);
    await h.provider.discardSyncItem('duplicate');
    expect(end()!.payload['completedBoardDocIds'], isEmpty);
  });

  test('completion waits even when a board exhausts its retries', () async {
    var calls = 0;
    final h = _Harness(sessionCompleter: (_) async { calls++; });
    addTearDown(h.close);
    h.online = false;
    h.markNewMistakes(1);
    await h.finish(completion: completion);
    h.online = true;
    h.store.failReads = true;
    for (var i = 0; i <= SyncQueueService.maxRetries; i++) {
      await h.provider.processSyncQueue();
    }
    expect(calls, 0);
    final failed = _queue().singleWhere((item) => item.isFailed);
    expect(failed.action, SyncAction.finalizeBoard);
    h.store.failReads = false;
    await h.provider.retryFailedSyncItem(failed.id);
    expect(calls, 1);
    expect(_queue(), isEmpty);
  });

  test('cancelled session drops completion without retries', () async {
    var calls = 0;
    final h = _Harness(sessionCompleter: (_) async {
      calls++;
      throw const SessionCancelledException();
    });
    addTearDown(h.close);
    h.online = false;
    await h.finish(completion: completion);
    h.online = true;
    await h.provider.processSyncQueue();
    expect(calls, 1);
    expect(_queue(), isEmpty);
  });

  test('the session is locked only after all work is stored on the device', () async {
    final h = _Harness();
    addTearDown(h.close);
    final queuedAtLock = <int>[];
    h.store.onLock = () => queuedAtLock.add(_queue().length);
    await h.provider.saveAllSessionMistakes(
      studentUid: _student,
      sessionId: _session,
      allRecitedBoardDocIds: const [_board, 'other-board'],
      completion: completion,
    );
    // Two boards and the completion, then one board less.
    expect(queuedAtLock, [3, 2]);
  });

  test('offline finish keeps its boards queued', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.online = false;
    await h.provider.saveAllSessionMistakes(
      studentUid: _student,
      sessionId: _session,
      allRecitedBoardDocIds: const [_board],
      completion: completion,
    );
    expect(_queue(), hasLength(2));
    expect(h.provider.hasPendingBoardJobs(_session), isTrue);
    expect(h.provider.hasPendingBoardJobs('other'), isFalse);
  });

  test('a board queued during replay still blocks its completion', () async {
    final order = <String>[];
    late final _Harness h;
    h = _Harness(sessionCompleter: (item) async {
      final id = item.payload['sessionId'] as String;
      order.add(id);
      if (id == 'first') {
        h.online = false;
        await h.finish(sessionId: 'second');
        h.online = true;
      }
    });
    addTearDown(h.close);
    h.online = false;
    await h.finish(sessionId: 'first', completion: completion);
    await h.finish(sessionId: 'second', completion: completion);
    h.online = true;
    h.store.failReads = false;
    await h.provider.processSyncQueue();
    expect(order, ['first']);
    expect(h.provider.hasPendingBoardJobs('second'), isTrue);
    await h.provider.processSyncQueue();
    expect(order, ['first', 'second']);
  });

  test('a failed save keeps the completion and replay ends the session', () async {
    var calls = 0;
    final h = _Harness(sessionCompleter: (_) async { calls++; });
    addTearDown(h.close);
    h.markNewMistakes(1);
    h.store.failReads = true;
    await expectLater(h.finish(completion: completion), throwsStateError);
    expect(_queue(), hasLength(2));
    h.store.failReads = false;
    await h.provider.processSyncQueue();
    expect(calls, 1);
    expect(_queue(), isEmpty);
  });

  test('offline finish replays once when the connection returns', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p2', 2));
    h.markNewMistakes(2);
    h.online = false;

    await h.finish();
    expect(h.store.commitSizes, isEmpty);
    expect(h.store.evaluation, isEmpty);
    final queued = _queue().single;
    expect(queued.action, SyncAction.finalizeBoard);
    expect(queued.ownerUid, _accountA);
    expect((queued.payload['newMistakes'] as List).length, 2);
    expect(h.provider.pendingSyncCount, 1);

    h.online = true;
    h.connectivity.add(ConnectionStatus.online);
    await Future<void>.delayed(Duration.zero);
    await h.provider.processSyncQueue();

    expect(h.store.evaluation['sessionCount'], 1);
    expect(h.store.severityOf('p2'), 1);
    expect(
      h.store.mistakes.values.where((m) => m['sessionId'] == _session).length,
      2,
    );
    expect(_queue(), isEmpty);

    h.connectivity.add(ConnectionStatus.online);
    await Future<void>.delayed(Duration.zero);
    await h.provider.processSyncQueue();
    expect(h.store.evaluation['sessionCount'], 1);
    expect(h.store.severityOf('p2'), 1);
  });

  test('queued work of one account never replays under another', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.markNewMistakes(1);
    h.online = false;
    await h.finish();

    h.account = _accountB;
    h.online = true;
    h.accounts.add(_accountB);
    await Future<void>.delayed(Duration.zero);
    await h.provider.processSyncQueue();

    expect(h.store.evaluation, isEmpty);
    expect(h.store.commitSizes, isEmpty);
    expect(h.provider.pendingSyncCount, 0); // B sees none of A's work
    final kept = _queue().single;
    expect(kept.ownerUid, _accountA);
    expect(kept.retryCount, 0); // B never spent A's retries

    h.account = _accountA;
    h.accounts.add(_accountA);
    await Future<void>.delayed(Duration.zero);
    await h.provider.processSyncQueue();
    expect(h.store.evaluation['sessionCount'], 1);
    expect(_queue(), isEmpty);
  });

  test('legacy items without an owner are kept and not replayed', () async {
    final h = _Harness();
    addTearDown(h.close);
    await SyncQueueService().addToQueue(
      SyncQueueItem(
        id: 'batch_legacy',
        action: SyncAction.addMistake,
        studentUid: _student,
        boardDocId: _board,
        payload: const {'severity': 1},
        createdAt: DateTime(2026, 1, 1),
      ),
    );
    await h.provider.processSyncQueue();
    expect(_queue().single.id, 'batch_legacy');
    expect(h.store.commitSizes, isEmpty);
  });

  test('an item that fails 3 times stays as failed and visible', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.markNewMistakes(1);
    h.online = false;
    await h.finish();
    h.online = true;
    h.store.failReads = true;

    for (var i = 0; i < 5; i++) {
      await h.provider.processSyncQueue();
    }

    final item = _queue().single;
    expect(item.isFailed, isTrue);
    expect(item.retryCount, SyncQueueService.maxRetries);
    expect(item.lastError, contains('unavailable'));
    expect(h.provider.failedSyncCount, 1);
    expect(h.provider.pendingSyncCount, 1);

    h.store.failReads = false;
    await h.provider.processSyncQueue(); // failed items are not auto-retried
    expect(h.store.evaluation, isEmpty);

    await h.provider.retryFailedSyncItem(item.id);
    expect(h.store.evaluation['sessionCount'], 1);
    expect(_queue(), isEmpty);
  });

  test('a board with more than 500 mistakes commits in bounded, resumable chunks', () async {
    final h = _Harness();
    addTearDown(h.close);
    for (var i = 0; i < 600; i++) {
      h.store.seed(_stored('p$i', 2));
    }
    h.markNewMistakes(50);
    h.store.failCommitNumber = 2;

    await expectLater(h.finish(), throwsStateError);
    expect(h.store.commitSizes, [200]);
    expect(_queue().single.payload['cursor'], 1);

    await h.finish();
    expect(h.store.commitSizes, [200, 200, 200, 50]);
    expect(h.store.commitSizes.every((n) => n < 500), isTrue);
    for (var i = 0; i < 600; i++) {
      expect(h.store.severityOf('p$i'), 1, reason: 'p$i healed once');
    }
    expect(h.store.evaluation['totalMistakes'], 650);
    expect(h.store.evaluation['sessionCount'], 1);
    expect(_queue(), isEmpty);
  });

  test('competition save writes mistakes only, without counts or marker', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p2', 2));
    h.markNewMistakes(1);
    Future<void> save() => h.provider.saveAllSessionMistakes(
      studentUid: _student,
      sessionId: _session,
      allRecitedBoardDocIds: const [_board],
      updateEvaluationDoc: false,
    );
    await save();
    await save();
    expect(h.store.evaluation, isEmpty);
    expect(h.store.markers, isEmpty);
    expect(h.store.severityOf('p2'), 1); // healed once despite the retry
  });

  test('plan helper keeps every chunk under the limit', () {
    final ops = List.generate(
      1001,
      (i) => healing.BoardMistakeOp.delete('d$i'),
    );
    final chunks = HealingAlgorithm.chunkOps(ops);
    expect(chunks.map((c) => c.length), [200, 200, 200, 200, 200, 1]);
  });

  test('an account switch mid-job stops before the next write and keeps the job', () async {
    final h = _Harness();
    addTearDown(h.close);
    for (var i = 0; i < 450; i++) {
      h.store.seed(_stored('p$i', 2));
    }
    h.markNewMistakes(1);
    h.online = false;
    await h.finish();
    h.online = true;
    h.store.onCommit = (n) {
      if (n == 1) h.account = _accountB; // another user signs in
    };

    await h.provider.processSyncQueue();

    expect(h.store.commitSizes, [200]); // no write after the switch
    expect(h.store.evaluation, isEmpty);
    final kept = _queue().single;
    expect(kept.ownerUid, _accountA);
    expect(kept.retryCount, 0);
    expect(kept.isFailed, isFalse);

    h.store.onCommit = null;
    h.account = _accountA;
    await h.provider.processSyncQueue();
    expect(h.store.commitSizes, [200, 200, 51]);
    expect(h.store.evaluation['sessionCount'], 1);
    for (var i = 0; i < 450; i++) {
      expect(h.store.severityOf('p$i'), 1, reason: 'p$i healed once');
    }
  });

  test('an older queued session of the same board is finalized first', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p3', 3));
    h.markNewMistakes(1);
    h.online = false;
    await h.finish(sessionId: 'session-older');
    h.provider.clearSessionData();

    h.online = true;
    h.markNewMistakes(1);
    await h.finish(sessionId: 'session-newer');

    expect(h.store.publishedSessions, ['session-older', 'session-newer']);
    expect(h.store.evaluation['sessionCount'], 2);
    expect(h.store.severityOf('p3'), 1); // healed once per session, in order
    expect(_queue(), isEmpty);
  });

  test('an account switch inside the publish transaction writes nothing', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p2', 2));
    h.markNewMistakes(1);
    h.online = false;
    await h.finish();
    h.online = true;
    h.store.beforePublishWrites = () => h.account = _accountB;

    await h.provider.processSyncQueue();

    expect(h.store.evaluation, isEmpty);
    expect(h.store.markers, isEmpty);
    final kept = _queue().single;
    expect(kept.retryCount, 0);
    expect(kept.isFailed, isFalse);

    h.store.beforePublishWrites = null;
    h.account = _accountA;
    await h.provider.processSyncQueue();
    expect(h.store.evaluation['sessionCount'], 1);
    expect(h.store.severityOf('p2'), 1);
  });

  test('one finish of several boards belongs to one account', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.markNewMistakes(1);
    h.online = false;
    // The account changes right after it is read once.
    h.afterAccountRead = () => h.account = _accountB;
    await h.provider.saveAllSessionMistakes(
      studentUid: _student,
      sessionId: _session,
      allRecitedBoardDocIds: const [_board, 'board-8', 'board-9'],
    );
    final owners = _queue().map((i) => i.ownerUid).toSet();
    expect(_queue(), hasLength(3));
    expect(owners, {_accountA});
  });

  test('a newer save waits behind an older failed job of the same board', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p3', 3));
    h.markNewMistakes(1);
    h.online = false;
    await h.finish(sessionId: 'session-older');
    h.provider.clearSessionData();
    // The older job fails until it is marked failed.
    h.online = true;
    h.store.failReads = true;
    for (var i = 0; i < 3; i++) {
      await h.provider.processSyncQueue();
    }
    expect(_queue().single.isFailed, isTrue);
    h.store.failReads = false;

    h.markNewMistakes(1);
    await expectLater(
      h.finish(sessionId: 'session-newer'),
      throwsA(isA<BoardFinalizationBlocked>()),
    );
    expect(h.store.publishedSessions, isEmpty);
    expect(_queue(), hasLength(2)); // both kept, in order

    await h.provider.processSyncQueue(); // newer stays behind the failed one
    expect(h.store.publishedSessions, isEmpty);

    final older = _queue().firstWhere((i) => i.isFailed);
    await h.provider.retryFailedSyncItem(older.id);
    expect(h.store.publishedSessions, ['session-older', 'session-newer']);
    expect(h.store.evaluation['sessionCount'], 2);
    expect(h.store.severityOf('p3'), 1);
    expect(_queue(), isEmpty);
  });

  test('a delayed replay keeps the date of the recitation', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.markNewMistakes(1);
    h.online = false;
    await h.finish();
    final finishedAt =
        DateTime.parse(_queue().single.payload['finishedAt'] as String);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    h.online = true;
    await h.provider.processSyncQueue();
    expect(
      (h.store.evaluation['lastSessionAt'] as DateTime).millisecondsSinceEpoch,
      finishedAt.millisecondsSinceEpoch,
    );
  });

  test('retrying an older finish while offline keeps its place and time', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p3', 3));
    h.online = false;
    h.markNewMistakes(1);
    await h.finish(sessionId: 'session-a');
    final firstA = _queue().single;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await h.finish(sessionId: 'session-b');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await h.finish(sessionId: 'session-a'); // the user retries A

    final retriedA = _queue().firstWhere((i) => i.id == firstA.id);
    expect(retriedA.createdAt, firstA.createdAt);
    expect(retriedA.payload['finishedAt'], firstA.payload['finishedAt']);

    h.online = true;
    await h.provider.processSyncQueue();
    expect(h.store.publishedSessions, ['session-a', 'session-b']);
  });

  test('an older competition retry never heals work of a later session', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('p3', 3));
    Future<void> save(String sessionId) => h.provider.saveAllSessionMistakes(
      studentUid: _student,
      sessionId: sessionId,
      allRecitedBoardDocIds: const [_board],
      updateEvaluationDoc: false,
    );
    h.markNewMistakes(1);
    await save('comp-a');
    // A's job is kept as if its first run had been lost before the commit.
    // A late retry of A (its first run was lost before the commit).
    final aJob = SyncQueueItem(
      id: 'fin|$_accountA|$_student|comp-a|$_board',
      action: SyncAction.finalizeBoard,
      studentUid: _student,
      boardDocId: _board,
      payload: {
        'sessionId': 'comp-a',
        'updateEvaluationDoc': false,
        'obligations': <String>[],
        'finishedAt': DateTime.now()
            .subtract(const Duration(seconds: 1))
            .toUtc()
            .toIso8601String(),
        'newMistakes': <Map<String, dynamic>>[],
      },
      createdAt: DateTime.now(),
      ownerUid: _accountA,
    );
    h.provider.clearSessionData();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    h.markNewMistakes(1);
    await save('comp-b');
    final afterB = Map<String, Map<String, dynamic>>.from(
      h.store.mistakes.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v))),
    );

    await SyncQueueService().addToQueue(aJob);
    await h.provider.processSyncQueue();

    expect(h.store.mistakes.keys.toSet(), afterB.keys.toSet());
    for (final id in afterB.keys) {
      expect(h.store.mistakes[id]!['severity'], afterB[id]!['severity'],
          reason: '$id unchanged by the late retry of A');
    }
  });

  test('a stored mistake without a timestamp is healed as before', () async {
    final h = _Harness();
    addTearDown(h.close);
    h.store.seed(_stored('legacy', 2));
    h.store.mistakes['legacy']!.remove('timestamp');
    h.markNewMistakes(1);
    await h.finish();
    expect(h.store.severityOf('legacy'), 1);
  });

  test('saved mistake times are absolute instants', () {
    final m = _stored('t', 1);
    final json = BoardFinalizer.mistakeToJson(m);
    expect(json['timestamp'], endsWith('Z'));
    expect(
      BoardFinalizer.mistakeFromJson(json).timestamp.millisecondsSinceEpoch,
      m.timestamp.millisecondsSinceEpoch,
    );
  });

  test('queue order is stored as absolute instants', () {
    final item = SyncQueueItem(
      id: 'x',
      action: SyncAction.finalizeBoard,
      studentUid: _student,
      boardDocId: _board,
      payload: const {},
      createdAt: DateTime(2026, 12, 12, 9),
      ownerUid: _accountA,
    );
    final map = item.toMap();
    expect(map['createdAt'], endsWith('Z'));
    expect(
      SyncQueueItem.fromMap(map).createdAt.millisecondsSinceEpoch,
      item.createdAt.millisecondsSinceEpoch,
    );
  });
}
