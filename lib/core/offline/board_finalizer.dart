import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/board_category.dart';
import '../models/memorization_lifecycle.dart';
import '../models/mistake.dart';
import '../utils/board_status_calculator.dart';
import '../utils/healing_algorithm.dart';
import '../utils/mastery_calculator.dart';
import '../utils/spaced_repetition.dart';
import 'sync_queue_service.dart';

/// A stored mistake with the session that last healed it (if any).
class StoredBoardMistake {
  final Mistake mistake;
  final String? healedInSessionId;

  /// The stored timestamp, or null when the document has none (legacy).
  final DateTime? recordedAt;
  const StoredBoardMistake(
    this.mistake,
    this.healedInSessionId, {
    this.recordedAt,
  });
}

/// The persistence a board finalization needs. [FirestoreBoardFinalizationStore]
/// is the production implementation; tests use an in-memory one.
abstract class BoardFinalizationStore {
  Future<bool> markerExists(String studentUid, String markerId);

  /// Moves an active session to `finalizing`, after which it cannot be
  /// cancelled. Runs before the first write. False if cancellation won.
  Future<bool> lockForApproval({
    required String studentUid,
    required String sessionId,
  });

  /// Authoritative (server) read of the board's mistakes. Must throw instead
  /// of returning a possibly incomplete cache.
  Future<List<StoredBoardMistake>> readBoardMistakes(
    String studentUid,
    String boardDocId,
  );

  /// False if cancellation won the race with this chunk (including replay).
  Future<bool> commitOps({
    required bool checkSession,
    required String studentUid,
    required String boardDocId,
    required String sessionId,
    required List<BoardMistakeOp> ops,
  });

  /// Atomically applies [ops], merges the evaluation and creates the marker.
  /// An existing marker or cancelled session leaves everything unchanged.
  /// [checkpoint] runs after all reads and before any writes.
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
  });
}

enum BoardFinalizationOutcome { published, alreadyFinalized, mistakesOnly, cancelled }

/// Thrown when the job must stop before its next write (for example the
/// signed-in account changed). It is not a failure of the job: the job stays
/// queued with its retry budget intact.
class BoardFinalizationInterrupted implements Exception {
  const BoardFinalizationInterrupted(this.reason);
  final String reason;
  @override
  String toString() => 'BoardFinalizationInterrupted: $reason';
}

/// Runs one durable `finalizeBoard` job. Every step is idempotent: a crash or
/// failure anywhere can be resumed by running the same job again, and the
/// evaluation counts and lifecycle are published at most once per
/// (session, board) because of the create-only marker.
class BoardFinalizer {
  BoardFinalizer(this.store, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final BoardFinalizationStore store;
  final DateTime Function() _clock;

  static const int maxOpsPerCommit = 200;

  static String jobId({
    required String ownerUid,
    required String studentUid,
    required String sessionId,
    required String boardDocId,
  }) => 'fin|$ownerUid|$studentUid|$sessionId|$boardDocId';

  static Map<String, dynamic> buildPayload({
    required String sessionId,
    required List<Mistake> newMistakes,
    required bool updateEvaluationDoc,
    required Set<BoardCategory> obligations,
    String? calendarTimeZoneId,
    DateTime? finishedAt,
    int? pageNumber,
  }) => {
    'sessionId': sessionId,
    // Only for naming a failed item on screen.
    'pageNumber': ?pageNumber,
    'finishedAt': (finishedAt ?? DateTime.now()).toUtc().toIso8601String(),
    'updateEvaluationDoc': updateEvaluationDoc,
    'obligations': obligations.map((e) => e.name).toList(),
    'calendarTimeZoneId': calendarTimeZoneId,
    'newMistakes': newMistakes.map(mistakeToJson).toList(),
  };

  static String? markerIdFor({
    required String sessionId,
    required String boardDocId,
    required bool updateEvaluationDoc,
    required bool hasObligations,
  }) {
    if (!updateEvaluationDoc) return null;
    // Legacy behaviour for a missing session id without obligations: no
    // marker, so each save counts (as before).
    if (sessionId.isEmpty && !hasObligations) return null;
    return '${sessionId}_$boardDocId';
  }

  Future<BoardFinalizationOutcome> run(
    SyncQueueItem job, {
    required Future<void> Function(Map<String, dynamic> payload) saveProgress,
    bool Function()? canContinue,
  }) async {
    void checkpoint() {
      if (canContinue != null && !canContinue()) {
        throw const BoardFinalizationInterrupted('account changed');
      }
    }

    final payload = Map<String, dynamic>.from(job.payload);
    final studentUid = job.studentUid;
    final boardDocId = job.boardDocId;
    final sessionId = payload['sessionId'] as String? ?? '';
    final updateEvaluationDoc = payload['updateEvaluationDoc'] != false;
    final obligations = ((payload['obligations'] as List?) ?? const [])
        .map(
          (name) => BoardCategory.values.where((c) => c.name == name).firstOrNull,
        )
        .whereType<BoardCategory>()
        .toSet();
    final calendarTimeZoneId = payload['calendarTimeZoneId'] as String?;
    // Dates come from the moment the recitation finished, not from the
    // (possibly much later) replay.
    final finishedAt =
        DateTime.tryParse(payload['finishedAt'] as String? ?? '')?.toLocal() ??
        _clock();
    final markerId = markerIdFor(
      sessionId: sessionId,
      boardDocId: boardDocId,
      updateEvaluationDoc: updateEvaluationDoc,
      hasObligations: obligations.isNotEmpty,
    );

    checkpoint();
    if (markerId != null && await store.markerExists(studentUid, markerId)) {
      return BoardFinalizationOutcome.alreadyFinalized;
    }

    if (updateEvaluationDoc &&
        sessionId.isNotEmpty &&
        !await store.lockForApproval(
          studentUid: studentUid,
          sessionId: sessionId,
        )) {
      return BoardFinalizationOutcome.cancelled;
    }

    var plan = payload['plan'] as Map<String, dynamic>?;
    if (plan == null) {
      final newMistakes = ((payload['newMistakes'] as List?) ?? const [])
          .map((m) => mistakeFromJson(Map<String, dynamic>.from(m as Map)))
          .toList();
      final stored = await store.readBoardMistakes(studentUid, boardDocId);
      final healing = HealingAlgorithm.planSessionHealing(
        existing: stored.map((s) => s.mistake).toList(),
        healedInSessionOf: {
          for (final s in stored) s.mistake.id: s.healedInSessionId,
        },
        newMistakes: HealingAlgorithm.reconcileDrafts(
          newMistakes,
          stored.where((s) =>
              s.mistake.sessionId != sessionId &&
              s.healedInSessionId != sessionId &&
              !(s.recordedAt?.isAfter(finishedAt) ?? false),
          ).map((s) => s.mistake),
        ),
        sessionId: sessionId,
        boardDocId: boardDocId,
        finishedAt: finishedAt,
        recordedAtOf: {for (final s in stored) s.mistake.id: s.recordedAt},
      );
      plan = {
        'ops': healing.ops.map(_opToJson).toList(),
        'summary': _summaryFor(healing, finishedAt),
      };
      payload['plan'] = plan;
      payload['cursor'] = 0;
      await saveProgress(payload);
    }

    final ops = ((plan['ops'] as List?) ?? const [])
        .map((o) => _opFromJson(Map<String, dynamic>.from(o as Map)))
        .toList();
    final chunks = HealingAlgorithm.chunkOps(ops, maxOps: maxOpsPerCommit);
    var cursor = (payload['cursor'] as num?)?.toInt() ?? 0;
    final separateChunks = updateEvaluationDoc ? chunks.length - 1 : chunks.length;
    while (cursor < separateChunks) {
      checkpoint();
      final committed = await store.commitOps(
        checkSession: updateEvaluationDoc && sessionId.isNotEmpty,
        studentUid: studentUid,
        boardDocId: boardDocId,
        sessionId: sessionId,
        ops: chunks[cursor],
      );
      if (!committed) return BoardFinalizationOutcome.cancelled;
      cursor++;
      payload['cursor'] = cursor;
      await saveProgress(payload);
    }

    if (!updateEvaluationDoc) return BoardFinalizationOutcome.mistakesOnly;

    final summary = Map<String, dynamic>.from(plan['summary'] as Map);
    final status = summary['status'] as String?;
    final isPerfect = status == 'perfect';
    checkpoint();
    return store.publish(
      sessionId: sessionId,
      // Older jobs may already have committed every chunk.
      ops: cursor < chunks.length ? chunks[cursor] : const [],
      studentUid: studentUid,
      boardDocId: boardDocId,
      markerId: markerId,
      increments: const {'sessionCount': 1, 'recitationCount': 1},
      serverTimestampFields: const ['lastReadAt'],
      buildEval: (current) {
        final fields = <String, dynamic>{
          'boardDocId': boardDocId,
          'totalMistakes': summary['totalMistakes'],
          'healedMistakes': summary['healedMistakes'],
          'masteryPercent': (summary['masteryPercent'] as num).toDouble(),
          'lastSessionAt': DateTime.parse(
            summary['lastSessionAt'] as String,
          ).toLocal(),
          'nextReviewAt': DateTime.parse(
            summary['nextReviewAt'] as String,
          ).toLocal(),
          'severityCounts': Map<String, int>.from(
            (summary['severityCounts'] as Map).map(
              (k, v) => MapEntry(k.toString(), (v as num).toInt()),
            ),
          ),
          'status': status,
        };
        if (obligations.isNotEmpty) {
          final merged = {...current, ...fields};
          final lifecycle = MemorizationLifecycle.fromMap(
            merged,
            calendarTimeZoneId: calendarTimeZoneId,
          );
          final updated = lifecycle.applyResult(
            completedAt: finishedAt,
            isPerfect: isPerfect,
            wasNewObligation: obligations.contains(
              BoardCategory.newMemorization,
            ),
            wasNearReviewObligation: obligations.contains(
              BoardCategory.nearReview,
            ),
            calendarTimeZoneId: calendarTimeZoneId,
          );
          fields.addAll(updated.toMap());
        }
        return fields;
      },
      checkpoint: checkpoint,
      markerData: {
        'studentUid': studentUid,
        'boardDocId': boardDocId,
        'sessionId': sessionId,
        'obligations': obligations.map((e) => e.name).toList(),
        'isPerfect': isPerfect,
      },
    );
  }

  Map<String, dynamic> _summaryFor(BoardHealingPlan healing, DateTime now) {
    final active = healing.activeMistakes.length;
    final mastery = MasteryCalculator.calculate(
      totalMistakes: active,
      healedMistakes: healing.healedCount,
    );
    final status = BoardStatusCalculator.computeStatus(
      mistakes: healing.activeMistakes,
      recitationCount: 1, // A formal recitation session.
    );
    return {
      'totalMistakes': active,
      'healedMistakes': healing.healedCount,
      'masteryPercent': mastery,
      'lastSessionAt': now.toUtc().toIso8601String(),
      'nextReviewAt': SpacedRepetition.calculateNextReview(
        lastSession: now,
        errorCount: healing.newCount,
        masteryPercent: mastery,
      ).toUtc().toIso8601String(),
      'severityCounts': status.severityCounts,
      'status': status.statusString,
    };
  }

  static Map<String, dynamic> _opToJson(BoardMistakeOp op) => {
    'id': op.id,
    'delete': op.isDelete,
    if (!op.isDelete) 'mistake': mistakeToJson(op.mistake!),
    'healed': op.markHealedInSession,
  };

  static BoardMistakeOp _opFromJson(Map<String, dynamic> map) {
    final id = map['id'] as String;
    if (map['delete'] == true) return BoardMistakeOp.delete(id);
    return BoardMistakeOp.set(
      id,
      mistakeFromJson(Map<String, dynamic>.from(map['mistake'] as Map)),
      markHealedInSession: map['healed'] == true,
    );
  }

  /// JSON-safe (Hive-safe) form of a mistake, including its id.
  static Map<String, dynamic> mistakeToJson(Mistake m) => {
    'id': m.id,
    'sessionId': m.sessionId,
    'boardDocId': m.boardDocId,
    'boardNumber': m.boardNumber,
    'pageNumber': m.pageNumber,
    'severity': m.severity,
    'paths': m.paths
        .map((path) => path.map((p) => Map<String, double>.from(p)).toList())
        .toList(),
    'timestamp': m.timestamp.toUtc().toIso8601String(),
    'healedFrom': m.healedFrom,
    'markCount': m.markCount,
  };

  static Mistake mistakeFromJson(Map<String, dynamic> map) => Mistake(
    id: map['id'] as String,
    sessionId: map['sessionId'] as String? ?? '',
    boardDocId: map['boardDocId'] as String? ?? '',
    boardNumber: (map['boardNumber'] as num?)?.toInt() ?? 1,
    pageNumber: (map['pageNumber'] as num?)?.toInt() ?? 1,
    severity: (map['severity'] as num?)?.toInt() ?? 0,
    paths: ((map['paths'] as List?) ?? const [])
        .map(
          (path) => (path as List)
              .map(
                (p) => (p as Map).map(
                  (k, v) => MapEntry(k.toString(), (v as num).toDouble()),
                ),
              )
              .toList(),
        )
        .toList(),
    timestamp:
        DateTime.tryParse(map['timestamp'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
    healedFrom: map['healedFrom'] as String?,
    markCount: (map['markCount'] as num?)?.toInt() ?? 1,
  );
}

/// Production store on Cloud Firestore. Paths and fields are the ones the
/// online save already used; the current rules allow every write.
class FirestoreBoardFinalizationStore implements BoardFinalizationStore {
  FirestoreBoardFinalizationStore([FirebaseFirestore? db])
    : _dbOverride = db;

  final FirebaseFirestore? _dbOverride;
  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _student(String uid) =>
      _db.collection('students').doc(uid);

  DocumentReference<Map<String, dynamic>> _eval(String uid, String board) =>
      _student(uid).collection('evaluations').doc(board);

  DocumentReference<Map<String, dynamic>> _marker(String uid, String id) =>
      _student(uid).collection('memorizationProgressEvents').doc(id);

  @override
  Future<bool> markerExists(String studentUid, String markerId) async {
    final snap = await _marker(studentUid, markerId).get();
    return snap.exists;
  }

  @override
  Future<List<StoredBoardMistake>> readBoardMistakes(
    String studentUid,
    String boardDocId,
  ) async {
    final snap = await _eval(
      studentUid,
      boardDocId,
    ).collection('mistakes').get(const GetOptions(source: Source.server));
    return snap.docs
        .map(
          (doc) => StoredBoardMistake(
            Mistake.fromFirestore(doc.id, doc.data()),
            doc.data()['healedInSessionId'] as String?,
            recordedAt: _recordedAt(doc.data()['timestamp']),
          ),
        )
        .toList();
  }

  static DateTime? _recordedAt(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  bool _sessionAllowsSave(Map<String, dynamic>? data, String studentUid) {
    if (data?['status'] == 'cancelled') return false;
    if (data?['studentUid'] != studentUid ||
        !const {'active', 'finalizing', 'completed'}.contains(data?['status'])) {
      throw StateError('Invalid recitation session for mistake save');
    }
    return true;
  }

  void _writeOps(
    CollectionReference<Map<String, dynamic>> mistakesRef,
    String sessionId,
    List<BoardMistakeOp> ops,
    void Function(DocumentReference<Map<String, dynamic>>) remove,
    void Function(DocumentReference<Map<String, dynamic>>, Map<String, dynamic>) put,
  ) {
    for (final op in ops) {
      final ref = mistakesRef.doc(op.id);
      if (op.isDelete) {
        remove(ref);
      } else {
        put(ref, {
          ...op.mistake!.toMap(),
          if (op.markHealedInSession) 'healedInSessionId': sessionId,
        });
      }
    }
  }

  @override
  Future<bool> lockForApproval({
    required String studentUid,
    required String sessionId,
  }) async {
    final ref = _db.collection('sessions').doc(sessionId);
    try {
      return await _db.runTransaction<bool>((tx) async {
        final data = (await tx.get(ref)).data();
        if (!_sessionAllowsSave(data, studentUid)) return false;
        if (data!['status'] == 'active') {
          tx.update(ref, {
            'status': 'finalizing',
            'finalizingAt': FieldValue.serverTimestamp(),
          });
        }
        return true;
      });
    } on FirebaseException catch (e) {
      // The rules reject a write that lost a race (locked or cancelled
      // meanwhile) before Firestore can ask for a retry. The server decides.
      if (e.code != 'permission-denied') rethrow;
      final data =
          (await ref.get(const GetOptions(source: Source.server))).data();
      if (!_sessionAllowsSave(data, studentUid)) return false;
      if (data!['status'] == 'active') rethrow;
      return true;
    }
  }

  @override
  Future<bool> commitOps({
    required bool checkSession,
    required String studentUid,
    required String boardDocId,
    required String sessionId,
    required List<BoardMistakeOp> ops,
  }) async {
    if (ops.isEmpty) return true;
    final mistakesRef = _eval(studentUid, boardDocId).collection('mistakes');
    if (checkSession) {
      return _db.runTransaction<bool>((tx) async {
        final session = await tx.get(_db.collection('sessions').doc(sessionId));
        if (!_sessionAllowsSave(session.data(), studentUid)) return false;
        _writeOps(mistakesRef, sessionId, ops, tx.delete, (r, v) => tx.set(r, v));
        return true;
      });
    }
    final batch = _db.batch();
    _writeOps(mistakesRef, sessionId, ops, batch.delete, (r, v) => batch.set(r, v));
    await batch.commit();
    return true;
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
    final evalRef = _eval(studentUid, boardDocId);
    final markerRef = markerId == null ? null : _marker(studentUid, markerId);
    try {
      return await _db.runTransaction<BoardFinalizationOutcome>((tx) async {
        if (markerRef != null) {
          final marker = await tx.get(markerRef);
          if (marker.exists) return BoardFinalizationOutcome.alreadyFinalized;
        }
        if (sessionId.isNotEmpty) {
          final session = await tx.get(_db.collection('sessions').doc(sessionId));
          if (!_sessionAllowsSave(session.data(), studentUid)) {
            return BoardFinalizationOutcome.cancelled;
          }
        }
        final current = await tx.get(evalRef);
        checkpoint?.call();
        final fields = buildEval(current.data() ?? <String, dynamic>{});
        _writeOps(
          evalRef.collection('mistakes'),
          sessionId,
          ops,
          tx.delete,
          (r, v) => tx.set(r, v),
        );
        tx.set(evalRef, {
          ...fields,
          for (final e in increments.entries) e.key: FieldValue.increment(e.value),
          for (final f in serverTimestampFields) f: FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        if (markerRef != null) {
          tx.set(markerRef, {
            ...markerData,
            'appliedAt': FieldValue.serverTimestamp(),
          });
        }
        return BoardFinalizationOutcome.published;
      });
    } on FirebaseException catch (e) {
      // Another tab or device of the assistant published this board first.
      if (e.code != 'permission-denied' || markerRef == null) rethrow;
      final marker =
          await markerRef.get(const GetOptions(source: Source.server));
      if (!marker.exists) rethrow;
      return BoardFinalizationOutcome.alreadyFinalized;
    }
  }
}
