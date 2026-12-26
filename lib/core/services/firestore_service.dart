import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/tadabbur_routine_cursor.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../models/models.dart';
import '../utils/reading_count_delta.dart';
import '../utils/plan_calendar.dart';
import 'plan_board_suggestion_service.dart';
import 'competition_service.dart';
import 'contended_transaction.dart';
import 'relationship_service.dart';
import 'board_parts_cache.dart';
import 'board_question_security_service.dart';
import 'study_plan_progress_calculator.dart';

typedef _StudyPlanBoardsByPart = Map<int, Map<String, StudyPlanBoard>>;

/// Session assignments and grades come from the session itself. A public
/// helper may see those even when neither personal plan is readable.
Future<StudyPlan?> loadSessionStudyPlan(
  String type,
  Future<StudyPlan?> Function(String) load, {
  bool tryOtherType = false,
}) async {
  try {
    final plan = await load(type);
    if (plan != null || !tryOtherType) return plan;
    return await load(type == 'reading' ? 'memorization' : 'reading');
  } on FirebaseException catch (error) {
    if (error.code != 'permission-denied') rethrow;
    return null;
  }
}

class RecitationClaimResult {
  final bool queued;
  final bool scheduled;
  final String studentUid;
  const RecitationClaimResult({
    required this.queued,
    required this.scheduled,
    required this.studentUid,
  });
}

class _StudyPlanBoardCache {
  _StudyPlanBoardCache(this.version);

  /// The catalog version these boards were read under. Null means the version
  /// doc is missing, so the cache lives for the session as before B1-18.
  final BoardCatalogVersion? version;
  final byPart = <int, Map<String, StudyPlanBoard>>{};
  final pendingByPart = <int, Future<_StudyPlanBoardsByPart>>{};
}

const appointmentEntryWindow = Duration(minutes: 5);

/// A confirmed appointment opens no session before the home banner offers
/// «دخول الغرفة» (5 minutes before its time).
DateTime? earlyAppointmentTime(Map<String, dynamic>? request, DateTime now) {
  if (request?['status'] != 'scheduled_accepted') return null;
  final at = request?['scheduledAt'];
  if (at is! Timestamp) return null;
  final time = at.toDate();
  return time.difference(now) > appointmentEntryWindow ? time : null;
}

bool recitationUnavailable(Map<String, dynamic> data, DateTime now) {
  if (const {'completed', 'expired', 'cancelled', 'rejected'}.contains(data['status'])) {
    return true;
  }
  final until = data['availableUntil'];
  final at = data['scheduledAt'];
  return (until is Timestamp && !until.toDate().isAfter(now)) ||
      (at is Timestamp && now.difference(at.toDate()) > const Duration(hours: 1));
}

bool currentAcceptance(Map<String, dynamic> data, String assistant, DateTime now) {
  if (recitationUnavailable(data, now)) return false;
  if (data['status'] == 'scheduled_accepted') {
    return data['claimedBy'] == assistant && data['scheduledAt'] is Timestamp;
  }
  final pending = data['pendingAcceptance'];
  if (data['status'] != 'open' || pending is! Map || pending['assistantUid'] != assistant) {
    return false;
  }
  final expires = pending['expiresAt'];
  return expires is Timestamp && expires.toDate().isAfter(now);
}

bool isReplaceableOpenRequest(Map<String, dynamic>? data) =>
    data?['status'] == 'open' && data?['pendingAcceptance'] == null;

void assertAppointmentOpen(Map<String, dynamic>? request, DateTime now) {
  if (request?['status'] == 'scheduled_accepted' &&
      request?['scheduledAt'] is! Timestamp) {
    throw Exception('تعذر التحقق من موعد التسميع. ألغِ الطلب وأنشئ طلبًا جديدًا.');
  }
  final early = earlyAppointmentTime(request, now);
  if (early != null) throw EarlyAppointmentException(early);
}

class RecitationRequestCancelledException implements Exception {
  const RecitationRequestCancelledException();

  @override
  String toString() => 'هذا الطلب لم يعد متاحاً';
}

void _checkRequestCancellation(Map<String, dynamic>? data) {
  if (data?['status'] == 'cancelled') {
    throw const RecitationRequestCancelledException();
  }
}

@visibleForTesting
Future<void> checkPlanRefreshResult(
  Future<void> write,
  Future<Map<String, dynamic>?> Function() readRequest,
) async {
  try {
    await write;
  } on FirebaseException catch (error) {
    if (error.code != 'permission-denied') rethrow;
    // Cancellation can invalidate the refresh before the transaction starts.
    Map<String, dynamic>? latest;
    try {
      latest = await readRequest();
    } catch (_) {
      // Keep the original write error if cancellation cannot be confirmed.
    }
    _checkRequestCancellation(latest);
    rethrow;
  }
}

class SessionCancelledException implements Exception {
  const SessionCancelledException();

  @override
  String toString() => 'أُلغيت الجلسة ولا يمكن إنهاؤها.';
}

class EarlyAppointmentException implements Exception {
  final DateTime time;

  const EarlyAppointmentException(this.time);

  @override
  String toString() {
    final local = time.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return 'موعد التسميع: ${local.day}/${local.month}/${local.year} - '
        '$hour:$minute. يظهر زر «دخول الغرفة» قبل الموعد بخمس دقائق.';
  }
}

class FirestoreService {
  FirestoreService({FirebaseFirestore? firestore})
    : db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore db;
  FirebaseFirestore get _db => db;

  // A write may complete before its listener callback reaches Dart.
  static int evaluationRevision = 0;

  static final _studyPlanBoardCaches = Expando<_StudyPlanBoardCache>();
  static final _studyPlanCompletedSessions =
      Expando<List<Map<String, dynamic>>>();

  late final _boardParts = BoardPartsCache(_db);

  static const int _readingStatsMigrationVersion = 1;
  static const String _verifiedSwipePageReadsField = 'verifiedSwipePageReads';
  static final Map<String, Future<void>> _readingStatsMigrations =
      <String, Future<void>>{};

  static DateTime? parseAcceptanceExpiry(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static RecitationRequest? selectStudentRecitationRequest(
    List<RecitationRequest> requests,
    DateTime now,
  ) {
    for (final request in requests) {
      final pending = request.pendingAcceptance;
      if (pending == null) continue;
      final expiry = parseAcceptanceExpiry(pending['expiresAt']);
      if (expiry != null && expiry.isAfter(now)) return request;
    }
    for (final request in requests) {
      if (request.status != 'claimed') return request;
    }
    return null;
  }

  static RecitationRequest? selectNextScheduledSession(
    List<RecitationRequest> list,
    DateTime now,
  ) {
    RecitationRequest? best;
    Duration? bestDifference;
    for (final request in list) {
      final scheduledAt = request.scheduledAt;
      if (scheduledAt == null) continue;
      final difference = scheduledAt.difference(now);
      if (difference < const Duration(minutes: -60) ||
          difference > appointmentEntryWindow) {
        continue;
      }
      final absolute = difference.abs();
      if (best == null ||
          absolute < bestDifference! ||
          (absolute == bestDifference &&
              scheduledAt.isBefore(best.scheduledAt!))) {
        best = request;
        bestDifference = absolute;
      }
    }
    return best;
  }

  Future<String> _getUserName(String uid) async {
    try {
      final doc = await _db.collection('publicProfiles').doc(uid).get();
      if (doc.exists) {
        final data = doc.data()!;
        return data['fullName'] ?? data['username'] ?? '';
      }
    } catch (e) {
      debugPrint('Handled error: $e');
    }
    return '';
  }

  DocumentReference<Map<String, dynamic>> _readingStatsRef(String studentUid) {
    return _db
        .collection('students')
        .doc(studentUid)
        .collection('readingStats')
        .doc('total');
  }

  /// Makes the historical counter available without changing any of the
  /// existing per-page evaluation counters.
  ///
  /// The migration intentionally imports only the values that are still
  /// stored in evaluations. A counter that a user previously reset cannot be
  /// reconstructed from the current evaluation document.
  Future<void> ensureVerifiedSwipePageReadsMigrated(String studentUid) {
    final existing = _readingStatsMigrations[studentUid];
    if (existing != null) return existing;

    final migration = _migrateVerifiedSwipePageReads(studentUid);
    _readingStatsMigrations[studentUid] = migration;
    migration.then(
      (_) {
        if (_readingStatsMigrations[studentUid] == migration) {
          _readingStatsMigrations.remove(studentUid);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (_readingStatsMigrations[studentUid] == migration) {
          _readingStatsMigrations.remove(studentUid);
        }
      },
    );
    return migration;
  }

  Future<void> _migrateVerifiedSwipePageReads(String studentUid) async {
    final statsRef = _readingStatsRef(studentUid);
    final currentStats = await statsRef.get();
    final currentVersion =
        (currentStats.data()?['migrationVersion'] as num?)?.toInt() ?? 0;
    if (currentStats.exists &&
        currentVersion >= _readingStatsMigrationVersion) {
      return;
    }

    final evaluations = await _db
        .collection('students')
        .doc(studentUid)
        .collection('evaluations')
        .get(const GetOptions(source: Source.server));
    var legacyTotal = 0;
    for (final evaluation in evaluations.docs) {
      legacyTotal += (evaluation.data()['readCount'] as num?)?.toInt() ?? 0;
    }

    await _db.runTransaction<void>((transaction) async {
      final latestStats = await transaction.get(statsRef);
      final latestData = latestStats.data();
      final latestVersion =
          (latestData?['migrationVersion'] as num?)?.toInt() ?? 0;
      if (latestStats.exists &&
          latestVersion >= _readingStatsMigrationVersion) {
        return;
      }

      final existingTotal =
          (latestData?[_verifiedSwipePageReadsField] as num?)?.toInt() ?? 0;
      transaction.set(statsRef, {
        _verifiedSwipePageReadsField: existingTotal + legacyTotal,
        'migrationVersion': _readingStatsMigrationVersion,
        'migratedAt': FieldValue.serverTimestamp(),
        'lastUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }

  Future<int> getVerifiedSwipePageReads(String studentUid) async {
    try {
      await ensureVerifiedSwipePageReadsMigrated(studentUid);
      final snapshot = await _readingStatsRef(studentUid).get();
      final storedTotal =
          (snapshot.data()?[_verifiedSwipePageReadsField] as num?)?.toInt() ??
          0;
      if (storedTotal > 0) return storedTotal;

      // Compatibility fallback for deployments where readingStats rules have
      // not been published yet, or where the stats document was initialized
      // before the existing evaluation counters were migrated.
      return await _getLegacyVerifiedSwipePageReads(studentUid);
    } catch (error) {
      debugPrint(
        'FirestoreService: verified swipe stats unavailable, '
        'using evaluation fallback: $error',
      );
      return _getLegacyVerifiedSwipePageReads(studentUid);
    }
  }

  Future<int> _getLegacyVerifiedSwipePageReads(String studentUid) async {
    try {
      final evaluations = await _db
          .collection('students')
          .doc(studentUid)
          .collection('evaluations')
          .get();
      return evaluations.docs.fold<int>(
        0,
        (total, evaluation) =>
            total + ((evaluation.data()['readCount'] as num?)?.toInt() ?? 0),
      );
    } catch (error) {
      debugPrint(
        'FirestoreService: evaluation fallback for verified swipe stats '
        'failed: $error',
      );
      return 0;
    }
  }

  Future<void> _createNotification({
    required String recipientUid,
    required String senderUid,
    required String senderName,
    required NotificationType type,
    required String title,
    required String body,
    String? referenceId,
  }) async {
    try {
      await FirebaseFunctions.instanceFor(
        region: 'us-central1',
      ).httpsCallable('sendUserNotifications').call(<String, dynamic>{
        'notifications': <Map<String, dynamic>>[
          <String, dynamic>{
            'recipientUid': recipientUid,
            'type': type.name,
            'title': title,
            'body': body,
            'referenceId': referenceId ?? '',
          },
        ],
      });
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'resource-exhausted') {
        debugPrint('Notification quota reached.');
        return;
      }
      rethrow;
    }
  }

  // ===== BOARDS =====

  Future<PartBoardsResult> loadBoardsForParts(Set<int> parts) =>
      _boardParts.load(parts);

  Stream<Map<int, PartInfo>> partsStatusStream() =>
      _boardParts.watchCatalog().map((catalog) {
        return {
          for (final entry in catalog.boardsByPart.entries)
            entry.key: PartInfo(
              partId: entry.key,
              status: entry.value.isEmpty
                  ? PartStatus.notReady
                  : entry.value.any((b) => b.title.contains('اللوح الأخير'))
                  ? PartStatus.completed
                  : PartStatus.inProgress,
              boardCount: entry.value.length,
            ),
        };
      }).handleError((Object error) {
        debugPrint('Error fetching boards for partsStatusStream: $error');
      });

  Stream<Map<int, PartInfo>> studentPartsStatusStream(String studentUid) {
    late StreamController<Map<int, PartInfo>> controller;
    StreamSubscription? evalsSub;
    StreamSubscription<PartBoardsResult>? catalogSub;
    Map<int, List<Board>> byPart = {};
    List<Evaluation> currentEvals = [];

    void update() {
      final Map<String, Evaluation> evalMap = {
        for (var e in currentEvals) e.boardDocId: e,
      };

      final Map<int, PartInfo> result = {};
      for (int partId = 1; partId <= 30; partId++) {
        final boards = byPart[partId];
        if (boards == null || boards.isEmpty) {
          result[partId] = PartInfo(
            partId: partId,
            status: PartStatus.notReady,
            boardCount: 0,
          );
        } else {
          int completed = 0;
          int inProgress = 0;

          for (var b in boards) {
            final eval = evalMap[b.id];
            if (eval != null) {
              final storedStatus = eval.statusRaw;
              bool isPerfect = false;
              bool isUnread = false;

              if (storedStatus != null) {
                isPerfect = (storedStatus == 'perfect');
                isUnread = (storedStatus == 'unread');
              } else {
                // Fallback for old data
                if (eval.sessionCount > 0) {
                  if (eval.totalMistakes == 0) {
                    isPerfect = true;
                  }
                } else if (eval.readCount == 0) {
                  isUnread = true;
                }
              }

              if (!isUnread) {
                if (isPerfect) {
                  completed++;
                } else {
                  inProgress++;
                }
              }
            }
          }

          final hasLastBoard = boards.any(
            (b) => b.title.contains('اللوح الأخير'),
          );
          result[partId] = PartInfo(
            partId: partId,
            status: hasLastBoard ? PartStatus.completed : PartStatus.inProgress,
            boardCount: boards.length,
            completedBoards: completed,
            inProgressBoards: inProgress,
          );
        }
      }
      if (!controller.isClosed) {
        controller.add(result);
      }
    }

    controller = StreamController<Map<int, PartInfo>>.broadcast(
      onListen: () {
        catalogSub = _boardParts.watchCatalog().listen(
          (catalog) {
            byPart = catalog.boardsByPart;
            update();
          },
          onError: (Object error) {
            debugPrint(
              'Error fetching boards for studentPartsStatusStream: $error',
            );
          },
        );

        evalsSub = _db
            .collection('students')
            .doc(studentUid)
            .collection('evaluations')
            .snapshots()
            .listen(
              (snap) {
                currentEvals = snap.docs
                    .map(
                      (doc) => Evaluation.fromFirestore(doc.id, doc.data(), []),
                    )
                    .toList();
                update();
              },
              onError: (e) {
                debugPrint("Error in evaluations stream: $e");
              },
            );
      },
      onCancel: () {
        catalogSub?.cancel();
        evalsSub?.cancel();
      },
    );

    return controller.stream;
  }

  Future<void> createBoard(Board board) async {
    await BoardQuestionSecurityService(firestore: _db).saveBoardData(
      data: {...board.toMap(), 'createdAt': FieldValue.serverTimestamp()},
    );
  }

  Future<void> updateBoard(String boardDocId, Map<String, dynamic> data) async {
    await BoardQuestionSecurityService(
      firestore: _db,
    ).saveBoardData(boardDocId: boardDocId, data: data, merge: true);
  }

  Future<void> deleteBoard(String boardDocId) async {
    await BoardQuestionSecurityService(
      firestore: _db,
    ).deleteBoardAndAnswerKeys(boardDocId);
  }

  // ===== SESSIONS =====

  Future<String> createSession({
    required String studentUid,
    required String assistantUid,
    String? boardDocId,
    int? partId,
    DateTime? proposedTime,
    String? message,
  }) async {
    var docRef = await _db.collection('sessions').add({
      'studentUid': studentUid,
      'assistantUid': assistantUid,
      'status': 'pending',
      'boardDocId': ?boardDocId,
      'partId': ?partId,
      'requestedAt': FieldValue.serverTimestamp(),
      'proposedTime': ?proposedTime,
      'message': ?message,
      'assistantResponse': 'none',
      'totalMistakes': 0,
      'criticalMistakes': 0,
    });

    final studentName = await _getUserName(studentUid);
    await _createNotification(
      recipientUid: assistantUid,
      senderUid: studentUid,
      senderName: studentName,
      type: NotificationType.sessionRequest,
      title: 'طلب تسميع جديد',
      body: message ?? 'لديك طلب تسميع جديد من $studentName',
      referenceId: docRef.id,
    );

    return docRef.id;
  }

  Future<void> acceptSession(String sessionId) async {
    final sessionDoc = await _db.collection('sessions').doc(sessionId).get();
    if (!sessionDoc.exists) return;
    final sessionData = sessionDoc.data()!;

    await _db.collection('sessions').doc(sessionId).update({
      'status': 'active',
      'assistantResponse': 'accepted',
      'startedAt': FieldValue.serverTimestamp(),
    });

    final assistantUid = (sessionData['assistantUid'] as String?) ?? '';
    final assistantName = await _getUserName(assistantUid);
    await _createNotification(
      recipientUid: sessionData['studentUid'] as String? ?? '',
      senderUid: assistantUid,
      senderName: assistantName,
      type: NotificationType.sessionAccepted,
      title: 'تم قبول طلب التسميع',
      body: 'قبل $assistantName طلب التسميع الخاص بك',
      referenceId: sessionId,
    );
  }

  Future<void> rejectSession(String sessionId) async {
    final sessionDoc = await _db.collection('sessions').doc(sessionId).get();
    if (!sessionDoc.exists) return;
    final sessionData = sessionDoc.data()!;

    await _db.collection('sessions').doc(sessionId).update({
      'status': 'rejected',
      'assistantResponse': 'rejected',
    });

    final assistantUid = (sessionData['assistantUid'] as String?) ?? '';
    final assistantName = await _getUserName(assistantUid);
    await _createNotification(
      recipientUid: sessionData['studentUid'] as String? ?? '',
      senderUid: assistantUid,
      senderName: assistantName,
      type: NotificationType.sessionRejected,
      title: 'تم رفض طلب التسميع',
      body: 'رفض $assistantName طلب التسميع الخاص بك',
      referenceId: sessionId,
    );
  }

  Future<void> cancelSession({
    required String sessionId,
    required String cancelledBy,
  }) async {
    final sessionDoc = await _db.collection('sessions').doc(sessionId).get();
    final sessionData = sessionDoc.data();

    await _db.collection('sessions').doc(sessionId).update({
      'status': 'cancelled',
      'cancelledBy': cancelledBy,
    });

    if (sessionData == null) return;

    final studentUid = sessionData['studentUid'] as String?;
    final assistantUid = sessionData['assistantUid'] as String?;
    if (cancelledBy != studentUid && cancelledBy != assistantUid) return;

    final recipientUid = cancelledBy == studentUid ? assistantUid : studentUid;
    if (recipientUid == null ||
        recipientUid.isEmpty ||
        recipientUid == cancelledBy) {
      return;
    }

    final senderName = await _getUserName(cancelledBy);
    await _createNotification(
      recipientUid: recipientUid,
      senderUid: cancelledBy,
      senderName: senderName,
      type: NotificationType.sessionEnded,
      title: 'تم إلغاء جلسة التسميع',
      body: 'ألغى $senderName جلسة التسميع',
      referenceId: sessionId,
    );
  }

  Future<void> rescheduleSession({
    required String sessionId,
    required DateTime proposedTime,
  }) async {
    final sessionDoc = await _db.collection('sessions').doc(sessionId).get();
    if (!sessionDoc.exists) return;
    final sessionData = sessionDoc.data()!;

    await _db.collection('sessions').doc(sessionId).update({
      'assistantResponse': 'rescheduled',
      'assistantProposedTime': proposedTime,
    });

    final assistantUid = (sessionData['assistantUid'] as String?) ?? '';
    final assistantName = await _getUserName(assistantUid);
    final formattedTime =
        '${proposedTime.day}/${proposedTime.month}/${proposedTime.year} - ${proposedTime.hour}:${proposedTime.minute.toString().padLeft(2, '0')}';
    await _createNotification(
      recipientUid: sessionData['studentUid'] as String? ?? '',
      senderUid: assistantUid,
      senderName: assistantName,
      type: NotificationType.sessionRescheduled,
      title: 'إعادة جدولة التسميع',
      body: 'اقترح $assistantName موعداً جديداً: $formattedTime',
      referenceId: sessionId,
    );
  }

  Future<void> studentAcceptReschedule(String sessionId) async {
    final sessionDoc = await _db.collection('sessions').doc(sessionId).get();
    if (!sessionDoc.exists) return;
    final sessionData = sessionDoc.data()!;

    await _db.collection('sessions').doc(sessionId).update({
      'proposedTime': FieldValue.delete(),
      'assistantProposedTime': FieldValue.delete(),
      'assistantResponse': 'accepted',
      'status': 'active',
      'startedAt': FieldValue.serverTimestamp(),
    });

    final studentUid = sessionData['studentUid'] as String? ?? '';
    final studentName = await _getUserName(studentUid);
    await _createNotification(
      recipientUid: sessionData['assistantUid'] as String,
      senderUid: studentUid,
      senderName: studentName,
      type: NotificationType.rescheduleAccepted,
      title: 'تم قبول الموعد الجديد',
      body: 'وافق $studentName على الموعد الجديد للتسميع',
      referenceId: sessionId,
    );
  }

  Future<bool> endSession({
    required String sessionId,
    String? notes,
    int totalMistakes = 0,
    int criticalMistakes = 0,
    List<String> completedBoardDocIds = const [],
  }) async {
    final ref = _db.collection('sessions').doc(sessionId);
    Map<String, dynamic>? sessionData;
    try {
      sessionData = await _db.runTransaction((transaction) async {
        final data = (await transaction.get(ref)).data();
        if (data?['status'] == 'cancelled') throw const SessionCancelledException();
        if (data?['status'] != 'completed') {
          transaction.update(ref, {
            'status': 'completed',
            'endedAt': FieldValue.serverTimestamp(),
            'notes': ?notes,
            'totalMistakes': totalMistakes,
            'criticalMistakes': criticalMistakes,
            'completedBoardDocIds': completedBoardDocIds,
          });
        }
        return data;
      });
    } on FirebaseException catch (e) {
      // The queued replay may have completed (or the student cancelled) the
      // session meanwhile; the rules then reject this write. The server decides.
      if (e.code != 'permission-denied') rethrow;
      sessionData =
          (await ref.get(const GetOptions(source: Source.server))).data();
      if (sessionData?['status'] == 'cancelled') {
        throw const SessionCancelledException();
      }
      if (sessionData?['status'] != 'completed') rethrow;
    }

    var recurringRenewed = true;
    if (sessionData != null) {
      final requestId = sessionData['requestId'] as String?;
      if (requestId != null) {
        // The session is already committed. A legacy request ID may belong
        // to studentRequests, or the original request may no longer be visible.
        DocumentSnapshot<Map<String, dynamic>>? reqDoc;
        try {
          reqDoc = await _probe(
            _db.collection('recitationRequests').doc(requestId),
          );
        } catch (_) {
          // Losing the connection here must not report a saved session as failed.
          recurringRenewed = false;
        }
        final reqData = reqDoc?.data();
        if (reqData != null) {
          final isRecurring = reqData['isRecurring'] == true;
          final scheduledAt = reqData['scheduledAt'] as Timestamp?;

          if (isRecurring && scheduledAt != null) {
            try {
              final renewal =
                  await FirebaseFunctions.instanceFor(region: 'us-central1')
                      .httpsCallable('renewRecurringRecitation')
                      .call({'requestId': requestId});
              final renewalData = renewal.data;
              recurringRenewed =
                  renewalData is Map &&
                  renewalData['success'] == true &&
                  renewalData['renewed'] == true &&
                  renewalData['requestId'] is String;
            } catch (_) {
              // The session is already saved. A Firestore trigger retries the
              // appointment creation, and the caller can show that status.
              recurringRenewed = false;
            }
          }
        }
      }
    }
    return recurringRenewed;
  }

  /// Persists extra achievements as idempotent, independently verifiable
  /// records. The deterministic document id prevents retries from inflating
  /// the count, and the read-back keeps callers from treating a failed write
  /// as a verified achievement.
  Future<List<ExtraAchievementRecord>> recordVerifiedExtraAchievements({
    required String studentUid,
    required String sessionId,
    required String planId,
    required String assistantUid,
    required List<ExtraAchievementRecord> records,
  }) async {
    if (studentUid.isEmpty ||
        sessionId.isEmpty ||
        planId.isEmpty ||
        assistantUid.isEmpty ||
        records.isEmpty) {
      return const <ExtraAchievementRecord>[];
    }

    final validRecordsById = <String, ExtraAchievementRecord>{};
    for (final record in records) {
      if (record.sessionId == sessionId &&
          record.planId == planId &&
          record.assistantUid == assistantUid &&
          record.boardDocId.isNotEmpty) {
        validRecordsById[record.documentId] = record;
      }
    }
    final validRecords = validRecordsById.values.toList();
    if (validRecords.isEmpty) return const <ExtraAchievementRecord>[];

    final achievements = _db
        .collection('students')
        .doc(studentUid)
        .collection('extraAchievements');
    final batch = _db.batch();
    final refs =
        <ExtraAchievementRecord, DocumentReference<Map<String, dynamic>>>{};
    for (final record in validRecords) {
      final ref = achievements.doc(record.documentId);
      refs[record] = ref;
      batch.set(ref, {
        ...record.toMap(),
        'verifiedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    await batch.commit();

    final verified = <ExtraAchievementRecord>[];
    for (final record in validRecords) {
      final snapshot = await refs[record]!.get();
      final data = snapshot.data();
      if (!snapshot.exists || data == null) continue;
      final isVerified =
          data['sessionId'] == record.sessionId &&
          data['planId'] == record.planId &&
          data['boardDocId'] == record.boardDocId &&
          data['assignmentSource'] == 'extra' &&
          data['verified'] == true &&
          data['isPerfect'] == true &&
          data['isRushed'] == false;
      if (isVerified) verified.add(record);
    }
    return verified;
  }

  Future<List<ExtraAchievementRecord>> getVerifiedExtraAchievements({
    required String studentUid,
    String? planId,
  }) async {
    if (studentUid.isEmpty) return const <ExtraAchievementRecord>[];
    final query = await _db
        .collection('students')
        .doc(studentUid)
        .collection('extraAchievements')
        .get();
    return query.docs
        .where((doc) {
          final data = doc.data();
          return data['assignmentSource'] == 'extra' &&
              data['verified'] == true &&
              data['isPerfect'] == true &&
              data['isRushed'] == false &&
              (planId == null || data['planId'] == planId);
        })
        .map((doc) {
          final data = doc.data();
          return ExtraAchievementRecord(
            sessionId: data['sessionId'] as String? ?? '',
            planId: data['planId'] as String? ?? '',
            boardDocId: data['boardDocId'] as String? ?? '',
            partId: (data['partId'] as num?)?.toInt() ?? 0,
            boardId: (data['boardId'] as num?)?.toInt() ?? 0,
            kind: data['kind'] as String? ?? 'unknown',
            assistantUid: data['assistantUid'] as String? ?? '',
            verifiedAt: data['verifiedAt'] is Timestamp
                ? (data['verifiedAt'] as Timestamp).toDate()
                : data['verifiedAt'] is DateTime
                ? data['verifiedAt'] as DateTime
                : null,
          );
        })
        .toList();
  }

  Stream<Session?> sessionStream(String sessionId) {
    return _db.collection('sessions').doc(sessionId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return Session.fromFirestore(doc.id, doc.data()!);
    });
  }

  // ===== EVALUATIONS =====

  Future<void> handleSessionQuality({
    required String sessionId,
    required String studentUid,
    required bool isRushed,
    required bool isPerfect,
  }) async {
    await FirebaseFunctions.instanceFor(
      region: 'us-central1',
    ).httpsCallable('recordSessionQuality').call({
      'sessionId': sessionId,
      'studentUid': studentUid,
      'isRushed': isRushed,
      'isPerfect': isPerfect,
    });
  }

  Future<void> addMistake({
    required String studentUid,
    required String boardDocId,
    required Mistake mistake,
  }) async {
    await _db
        .collection('students')
        .doc(studentUid)
        .collection('evaluations')
        .doc(boardDocId)
        .collection('mistakes')
        .doc(mistake.id)
        .set(mistake.toMap());
  }

  Stream<List<Mistake>> mistakesStream({
    required String studentUid,
    required String boardDocId,
  }) {
    return _db
        .collection('students')
        .doc(studentUid)
        .collection('evaluations')
        .doc(boardDocId)
        .collection('mistakes')
        // The device cache is shared by every account signed in on this device,
        // so only server-authorized rows are shown (offline uses Hive).
        .snapshots(includeMetadataChanges: true)
        .where((snapshot) => !snapshot.metadata.isFromCache)
        .map((snapshot) {
          return snapshot.docs.map((doc) {
            return Mistake.fromFirestore(doc.id, doc.data());
          }).toList();
        });
  }

  Future<void> updateEvaluationSummary({
    required String studentUid,
    required String boardDocId,
    required Evaluation evaluation,
  }) async {
    await _db
        .collection('students')
        .doc(studentUid)
        .collection('evaluations')
        .doc(boardDocId)
        .set(evaluation.toMap(), SetOptions(merge: true));
    evaluationRevision++;
  }

  Future<void> resetReadCount({
    required String studentUid,
    required String boardDocId,
  }) async {
    try {
      await _db
          .collection('students')
          .doc(studentUid)
          .collection('evaluations')
          .doc(boardDocId)
          .update({
            'readCount': 0,
            'vocalReadCount': 0,
            'silentReadCount': 0,
            'tilaawahReadCount': 0,
            'tilaawahVoiceCount': 0,
          });
      evaluationRevision++;
    } catch (_) {
      // evaluation doc may not exist yet
    }
  }

  DocumentReference<Map<String, dynamic>> _pageRef(
    String studentUid,
    String boardDocId,
  ) => _db
      .collection('students')
      .doc(studentUid)
      .collection('evaluations')
      .doc(boardDocId);

  String newSwipeId(String studentUid, String boardDocId) =>
      _pageRef(studentUid, boardDocId).collection('recitation_history').doc().id;

  /// An immutable history document is the receipt for both projections.
  /// A lost commit response can safely replay the same event, even after
  /// a page reset. Only the five allowed history fields leave the queue.
  Future<int> recordVerifiedSwipe({
    required String eventId,
    required String studentUid,
    required String boardDocId,
    required bool isVocalRead,
    required bool isTilaawahMode,
    required int elapsedSeconds,
    required String selectedPace,
    required int minRequiredTime,
    required void Function() checkOwner,
  }) async {
    final page = _pageRef(studentUid, boardDocId);
    final history = page.collection('recitation_history').doc(eventId);
    final stats = _readingStatsRef(studentUid);
    final delta = ReadingCountDelta.compute(
      isTilaawahMode: isTilaawahMode,
      isVocalRead: isVocalRead,
    );

    final Map<String, dynamic> updateData = {
      'readCount': FieldValue.increment(delta.readCount),
      if (delta.vocalReadCount > 0)
        'vocalReadCount': FieldValue.increment(delta.vocalReadCount),
      if (delta.silentReadCount > 0)
        'silentReadCount': FieldValue.increment(delta.silentReadCount),
      if (delta.tilaawahReadCount > 0)
        'tilaawahReadCount': FieldValue.increment(delta.tilaawahReadCount),
      if (delta.tilaawahVoiceCount > 0)
        'tilaawahVoiceCount': FieldValue.increment(delta.tilaawahVoiceCount),
      'lastReadAt': FieldValue.serverTimestamp(),
      if (delta.tilaawahReadCount > 0 || delta.tilaawahVoiceCount > 0)
        'lastTilaawahReadAt': FieldValue.serverTimestamp(),
    };

    Future<int?> commit(Transaction tx) async {
      checkOwner();
      final totals = (await tx.get(stats)).data();
      if (((totals?['migrationVersion'] as num?) ?? 0) <
          _readingStatsMigrationVersion) {
        return null;
      }
      final total =
          (totals?[_verifiedSwipePageReadsField] as num?)?.toInt() ?? 0;
      final receipt = await tx.get(history);
      checkOwner();
      if (receipt.exists) return total;
      tx.set(history, {
        'timestamp': FieldValue.serverTimestamp(),
        'elapsedSeconds': elapsedSeconds,
        'selectedPace': selectedPace,
        'minRequiredTime': minRequiredTime,
        'isVocalRead': isVocalRead,
      });
      tx.set(page, updateData, SetOptions(merge: true));
      tx.set(stats, {
        _verifiedSwipePageReadsField: FieldValue.increment(1),
        'lastUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return total + 1;
    }

    final total = await _db.runTransaction<int?>(commit);
    if (total != null) {
      evaluationRevision++;
      return total;
    }
    // The first transaction was read-only. Import legacy counts before
    // applying this swipe, never after its page increment.
    checkOwner();
    await ensureVerifiedSwipePageReadsMigrated(studentUid);
    final migratedTotal = await _db.runTransaction<int?>(commit);
    if (migratedTotal == null) throw StateError('Missing swipe baseline');
    evaluationRevision++;
    return migratedTotal;
  }

  Future<void> grantTadaburCrown({
    required String studentUid,
    required String boardDocId,
    required int timeSpent,
    required String crownSource,
  }) async {
    final Map<String, dynamic> updateData = {
      'hasTadaburCrown': true,
      'crownSource': crownSource,
      'tadaburReadCount': FieldValue.increment(1),
      'timeSpentOnExplanation': FieldValue.increment(timeSpent),
    };

    try {
      await _db
          .collection('students')
          .doc(studentUid)
          .collection('evaluations')
          .doc(boardDocId)
          .update(updateData);
    } catch (_) {
      // If doc doesn't exist, create it with defaults
      final Map<String, dynamic> createData = {
        'hasTadaburCrown': true,
        'crownSource': crownSource,
        'tadaburReadCount': 1,
        'timeSpentOnExplanation': timeSpent,
      };
      await _db
          .collection('students')
          .doc(studentUid)
          .collection('evaluations')
          .doc(boardDocId)
          .set(createData, SetOptions(merge: true));
    }
  }

  Future<int?> getNextTadabburRoutinePage({
    required String studentUid,
    required int startPage,
    required int endPage,
    required int currentPage,
    bool serverFresh = false,
  }) async {
    if (studentUid.isEmpty ||
        startPage < 1 ||
        endPage > 604 ||
        startPage > endPage) {
      throw ArgumentError('Invalid Tadabbur routine range');
    }

    final options = serverFresh
        ? const GetOptions(source: Source.server)
        : null;
    final results = await Future.wait([
      _db
          .collection('boards')
          .where('pageNumber', isGreaterThanOrEqualTo: startPage)
          .where('pageNumber', isLessThanOrEqualTo: endPage)
          .get(options),
      _db
          .collection('students')
          .doc(studentUid)
          .collection('evaluations')
          .where('hasTadaburCrown', isEqualTo: true)
          .get(options),
    ]);
    final boards = results[0];
    final crowns = results[1];

    final eligiblePages = <int>[];
    final pageByBoardId = <String, int>{};
    for (final doc in boards.docs) {
      final data = doc.data();
      final page =
          (data['pageNumber'] as num?)?.toInt() ??
          (data['boardId'] as num?)?.toInt();
      final hasText =
          (data['tadabburText'] as String?)?.trim().isNotEmpty == true;
      final hasVideo =
          (data['tadabburVideoUrl'] as String?)?.trim().isNotEmpty == true;
      final hasQuestions =
          (data['tadabburQuestions'] as List?)?.isNotEmpty == true ||
          (data['questions'] as List?)?.isNotEmpty == true;
      if (page == null ||
          !(data['hasTadabbur'] == true ||
              hasText ||
              hasVideo ||
              hasQuestions)) {
        continue;
      }
      eligiblePages.add(page);
      pageByBoardId[doc.id] = page;
    }

    final crownedPages = <int>{};
    for (final doc in crowns.docs) {
      final page = pageByBoardId[doc.id];
      if (page != null) crownedPages.add(page);
    }

    return nextTadabburRoutinePage(
      eligiblePages: eligiblePages,
      crownedPages: crownedPages,
      startPage: startPage,
      endPage: endPage,
      currentPage: currentPage,
    );
  }

  Stream<Evaluation?> evaluationStream({
    required String studentUid,
    required String boardDocId,
  }) {
    return _db
        .collection('students')
        .doc(studentUid)
        .collection('evaluations')
        .doc(boardDocId)
        .snapshots()
        .map((doc) {
          if (!doc.exists) return null;
          return Evaluation.fromFirestore(doc.id, doc.data()!, []);
        });
  }

  // ===== NOTIFICATIONS =====

  Stream<List<AppNotification>> notificationsStream(String userUid) {
    return _db
        .collection('notifications')
        .where('recipientUid', isEqualTo: userUid)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs.map((doc) {
            return AppNotification.fromFirestore(doc.id, doc.data());
          }).toList(),
        );
  }

  Future<void> markNotificationRead(String notificationId) async {
    await _db.collection('notifications').doc(notificationId).update({
      'status': 'read',
    });
  }

  Future<void> markAllNotificationsRead(String userUid) async {
    final snapshot = await _db
        .collection('notifications')
        .where('recipientUid', isEqualTo: userUid)
        .where('status', isEqualTo: 'unread')
        .get();

    final batch = _db.batch();
    for (final doc in snapshot.docs) {
      batch.update(doc.reference, {'status': 'read'});
    }
    await batch.commit();
  }

  Future<void> deleteNotification(String notificationId) async {
    await _db.collection('notifications').doc(notificationId).delete();
  }

  Future<void> deleteMultipleNotifications(List<String> notificationIds) async {
    if (notificationIds.isEmpty) return;
    final batch = _db.batch();
    for (final id in notificationIds) {
      batch.delete(_db.collection('notifications').doc(id));
    }
    await batch.commit();
  }

  Future<void> deleteAllNotifications(String userUid) async {
    final snapshot = await _db
        .collection('notifications')
        .where('recipientUid', isEqualTo: userUid)
        .get();

    if (snapshot.docs.isEmpty) return;

    final batch = _db.batch();
    for (final doc in snapshot.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }

  Future<void> _deleteNotificationsByReference(
    String referenceId, {
    required String actingUid,
  }) async {
    try {
      final snapshot = await _db
          .collection('notifications')
          .where('referenceId', isEqualTo: referenceId)
          .where('recipientUid', isEqualTo: actingUid)
          .get();

      if (snapshot.docs.isEmpty) return;

      final batch = _db.batch();
      for (final doc in snapshot.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (e) {
      debugPrint('Error deleting notifications for reference $referenceId: $e');
    }
  }

  // Only for optional lookups. Never mask a denied transaction or listener.
  static Future<DocumentSnapshot<Map<String, dynamic>>?> _probe(
    DocumentReference<Map<String, dynamic>> ref,
  ) async {
    try {
      return await ref.get();
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
      return null;
    }
  }

  static Future<DocumentSnapshot<Map<String, dynamic>>?> notificationRequest(
    FirebaseFirestore db,
    String id,
  ) async {
    final current = await _probe(db.collection('recitationRequests').doc(id));
    if (current != null && current.exists) return current;
    return _probe(db.collection('studentRequests').doc(id));
  }

  Future<bool> isRequestStale(String requestId, {String? recipient}) async {
    try {
      final doc = await notificationRequest(_db, requestId);
      final data = doc?.data();
      if (data == null) return true;

      final pending = data['pendingAcceptance'];
      final expires = pending is Map ? pending['expiresAt'] : null;
      return (expires is Timestamp && !expires.toDate().isAfter(DateTime.now())) ||
          (recipient != null && data['status'] == 'scheduled_accepted' &&
              data['claimedBy'] != recipient) ||
          data['status'] == 'claimed' ||
          data['status'] == 'accepted' ||
          recitationUnavailable(data, DateTime.now());
    } catch (e) {
      return false;
    }
  }

  Future<bool> isAcceptanceStale(String id, String assistant) async {
    if (id.startsWith('compSession:')) return isSessionStale(id);
    final request = await _probe(_db.collection('recitationRequests').doc(id));
    final data = request?.data();
    if (data != null) return !currentAcceptance(data, assistant, DateTime.now());
    // Older acceptance notices carry the session id itself.
    final session = await _probe(_db.collection('sessions').doc(id));
    return session?.data()?['status'] != 'active';
  }

  Future<bool> isSessionStale(String refId) async {
    try {
      // Handle competition session references: compSession:{compId}_{sessId}
      if (refId.startsWith('compSession:')) {
        final ids = refId.split(':')[1].split('_');
        if (ids.length >= 2) {
          final doc = await _db
              .collection('competitions')
              .doc(ids[0])
              .collection('sessions')
              .doc(ids.skip(1).join('_'))
              .get();
          if (doc.exists) {
            final status = doc.data()?['status'] as String?;
            if (status == 'pending' || status == 'active') return false;
            return true;
          }
        }
        return true; // malformed or missing -> treat as stale
      }
      // Normal session
      final doc = await _probe(_db.collection('sessions').doc(refId));
      if (doc != null && doc.exists) {
        final status = doc.data()?['status'] as String?;
        if (status == 'pending') return false;
        return true;
      }
      return await isRequestStale(refId);
    } on FirebaseException catch (error) {
      return error.code == 'permission-denied';
    } catch (e) {
      return false;
    }
  }

  Future<bool> isNotificationReferenceStale(
    NotificationType type,
    String referenceId,
  ) async {
    try {
      if (type == NotificationType.competitionSessionRequest) {
        if (referenceId.startsWith('compReq:')) {
          final afterPrefix = referenceId.replaceFirst('compReq:', '');
          final underscoreIndex = afterPrefix.indexOf('_');
          if (underscoreIndex == -1) return true;
          final compId = afterPrefix.substring(0, underscoreIndex);
          final sessionId = afterPrefix.substring(underscoreIndex + 1);

          final sessionDoc = await _db
              .collection('competitions')
              .doc(compId)
              .collection('sessions')
              .doc(sessionId)
              .get();
          if (sessionDoc.exists) {
            final sStatus = sessionDoc.data()?['status'] as String?;
            if (sStatus != 'pending') return true;
          } else {
            return true;
          }

          final compDoc = await _db
              .collection('competitions')
              .doc(compId)
              .get();
          if (!compDoc.exists) return true;
          final compData = compDoc.data();
          if (compData == null) return true;
          final endDate = (compData['endDate'] as Timestamp?)?.toDate();
          if (endDate != null && endDate.isBefore(DateTime.now())) return true;
          final status = compData['status'] as String?;
          if (status == 'completed' || status == 'cancelled') return true;
          return false;
        }
        return true;
      }

      // relationshipRequest, publicRequest
      if (type == NotificationType.relationshipRequest ||
          type == NotificationType.publicRequest) {
        final doc = await _probe(_db.collection('studentRequests').doc(referenceId));
        final data = doc?.data();
        if (data == null || data['status'] != 'pending') return true;
        final created = data['createdAt'];
        return type == NotificationType.publicRequest && created is Timestamp &&
            DateTime.now().difference(created.toDate()) >= RelationshipService.publicRequestWindow;
      }

      return await isRequestStale(referenceId);
    } on FirebaseException catch (error) {
      return error.code == 'permission-denied';
    } catch (e) {
      return false;
    }
  }

  // ===== STUDENT REQUESTS (Direct Tap-to-Request) =====

  Future<String> createRequest({
    required String studentUid,
    required String assistantUid,
    required String studentName,
  }) async {
    // Cancel any existing pending request from this student first
    final existing = await _db
        .collection('studentRequests')
        .where('studentUid', isEqualTo: studentUid)
        .where('status', isEqualTo: 'pending')
        .get();

    final batch = _db.batch();
    for (var doc in existing.docs) {
      final type = doc.data()['type'];
      // Only recitation requests; other types and type-less legacy rows
      // stay (the rules refuse the student's delete of those).
      if (type == 'recitation') {
        batch.delete(doc.reference);
      }
    }

    final newDocRef = _db.collection('studentRequests').doc();
    batch.set(newDocRef, {
      'studentUid': studentUid,
      'assistantUid': assistantUid,
      'studentName': studentName,
      'initiatorUid': studentUid,
      'type': 'recitation',
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();

    // Create notification for the assistant
    await _createNotification(
      recipientUid: assistantUid,
      senderUid: studentUid,
      senderName: studentName,
      type: NotificationType.directSessionRequest,
      title: 'طلب تسميع فوري',
      body: '$studentName يريد التسميع الآن',
      referenceId: newDocRef.id,
    );

    return newDocRef.id;
  }

  Future<String> acceptRequest({
    required String requestId,
    required String studentUid,
    required String assistantUid,
    required String assistantName,
    int? partId,
  }) async {
    final batch = _db.batch();
    // Create active session
    final sessionRef = _db.collection('sessions').doc();
    batch.update(_db.collection('studentRequests').doc(requestId), {
      'status': 'accepted',
      'sessionId': sessionRef.id,
    });
    batch.set(sessionRef, {
      'requestId': requestId,
      'studentUid': studentUid,
      'assistantUid': assistantUid,
      'status': 'active',
      ...?(partId != null ? {'partId': partId} : null),
      'assistantResponse': 'accepted',
      'startedAt': FieldValue.serverTimestamp(),
      'totalMistakes': 0,
      'criticalMistakes': 0,
    });

    await batch.commit();

    // Create notification for the student
    await _createNotification(
      recipientUid: studentUid,
      senderUid: assistantUid,
      senderName: assistantName,
      type: NotificationType.sessionAccepted,
      title: 'بدأت جلسة التسميع',
      body: 'بدأ $assistantName جلسة التسميع معك',
      referenceId: sessionRef.id,
    );

    // Delete the accepting assistant's own obsolete request notification
    await _deleteNotificationsByReference(requestId, actingUid: assistantUid);

    return sessionRef.id;
  }

  Future<void> cancelRequest(String requestId) async {
    await _db.collection('studentRequests').doc(requestId).delete();
  }

  Future<void> cancelRecitationRequest(String requestId) async {
    await _db.collection('recitationRequests').doc(requestId).update({
      'status': 'cancelled',
    });
  }

  Future<String?> findActiveRecitationRequest(String userId) async {
    try {
      final normalSnapshot = await _db
          .collection('recitationRequests')
          .where('studentUid', isEqualTo: userId)
          .where('status', isEqualTo: 'open')
          .limit(1)
          .get();
      if (normalSnapshot.docs.isNotEmpty) {
        return 'normal:${normalSnapshot.docs.first.id}';
      }

      final compsSnapshot = await _db
          .collection('competitions')
          .where('participants', arrayContains: userId)
          .get();
      // Include ended competitions, preserving hit and error order within each batch.
      final activeComps = compsSnapshot.docs;
      for (var start = 0; start < activeComps.length; start += 10) {
        final probes = await Future.wait(
          activeComps.skip(start).take(10).map(
            (compDoc) => _db
                .collection('competitions')
                .doc(compDoc.id)
                .collection('sessions')
                .where('studentId', isEqualTo: userId)
                .where('status', isEqualTo: 'pending')
                .limit(1)
                .get()
                .then<Object>((snapshot) => snapshot, onError: (Object e) => e),
          ),
        );
        for (var i = 0; i < probes.length; i++) {
          final probe = probes[i];
          if (probe is! QuerySnapshot<Map<String, dynamic>>) throw probe;
          if (probe.docs.isNotEmpty) {
            return 'competition:${activeComps[start + i].id}:${probe.docs.first.id}';
          }
        }
      }
      return null;
    } catch (e) {
      debugPrint('Error checking active request: $e');
      rethrow;
    }
  }

  Future<void> cancelActiveRecitationRequest(
    String token, {
    required String actingUid,
  }) async {
    final parts = token.split(':');
    if (parts[0] == 'normal') {
      await _db.collection('recitationRequests').doc(parts[1]).update({
        'status': 'cancelled',
        'cancelledAt': FieldValue.serverTimestamp(),
      });
      await _deleteNotificationsByReference(parts[1], actingUid: actingUid);
    } else if (parts[0] == 'competition') {
      final compId = parts[1];
      final sessionId = parts[2];
      await CompetitionService(firestore: _db).cancelSession(
        competitionId: compId,
        sessionId: sessionId,
        cancelledBy: actingUid,
      );
      await _deleteNotificationsByReference(sessionId, actingUid: actingUid);
    }
  }

  Stream<List<StudentRequest>> pendingRequestsForAssistant(
    String assistantUid,
  ) {
    return _db
        .collection('studentRequests')
        .where('assistantUid', isEqualTo: assistantUid)
        .where('status', isEqualTo: 'pending')
        .where('type', isEqualTo: 'recitation')
        .orderBy('createdAt', descending: true)
        .limit(20)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => StudentRequest.fromFirestore(doc.id, doc.data()))
              .toList();
        });
  }

  Stream<StudentRequest?> activeRequestForStudent(String studentUid) {
    return _db
        .collection('studentRequests')
        .where('studentUid', isEqualTo: studentUid)
        .where('status', isEqualTo: 'pending')
        .where('type', isEqualTo: 'recitation')
        .orderBy('createdAt', descending: true)
        .limit(1)
        .snapshots()
        .map((snapshot) {
          if (snapshot.docs.isEmpty) return null;
          return StudentRequest.fromFirestore(
            snapshot.docs.first.id,
            snapshot.docs.first.data(),
          );
        });
  }

  Stream<List<RecitationRequest>> upcomingScheduledSessionsForUser(
    String uid, {
    DateTime? from,
  }) {
    final lower = from ?? DateTime.now().subtract(const Duration(minutes: 60));
    // Cover the past hour, the 30-minute rebind interval and early entry.
    final upper = lower.add(const Duration(minutes: 90) + appointmentEntryWindow);
    return _db
        .collection('recitationRequests')
        .where('status', isEqualTo: 'scheduled_accepted')
        .where(
          Filter.or(
            Filter('studentUid', isEqualTo: uid),
            Filter('claimedBy', isEqualTo: uid),
          ),
        )
        .where(
          'scheduledAt',
          isGreaterThanOrEqualTo: Timestamp.fromDate(lower),
          isLessThanOrEqualTo: Timestamp.fromDate(upper),
        )
        .orderBy('scheduledAt')
        .limit(30)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => RecitationRequest.fromFirestore(doc.id, doc.data()))
              .toList();
        });
  }

  // ===== RECITATION REQUESTS (New Group Request Flow) =====

  Future<String> createRecitationRequest({
    required String studentUid,
    required String studentName,
    required List<RequestSegment> segments,
    required String sessionType,
    String? targetAssistantUid,
    int totalPages = 0,
    DateTime? availableUntil,
    DateTime? scheduledAt,
    bool isRecurring = false,
    List<int>? recurringDays,
    String? competitionId,
    bool planDerived = false,
    String? planId,
    String planType = 'memorization',
    String planSelectionMode = 'none',
  }) async {
    final userDoc = await _db.collection('users').doc(studentUid).get();
    final assistants = List<String>.from(
      (userDoc.data()?['assistants'] ?? []) as List,
    );
    if (assistants.isEmpty) {
      throw Exception('لا يوجد مساعدون مضافون');
    }

    // إلغاء أي طلبات قديمة مفتوحة بدون pendingAcceptance (عالقة من جلسات سابقة)
    try {
      final oldRequests = await _db
          .collection('recitationRequests')
          .where('studentUid', isEqualTo: studentUid)
          .where('status', isEqualTo: 'open')
          .get();
      for (final oldDoc in oldRequests.docs) {
        try {
          await _db.runTransaction((transaction) async {
            final current = await transaction.get(oldDoc.reference);
            if (!isReplaceableOpenRequest(current.data())) return;
            transaction.update(oldDoc.reference, {
              'status': 'cancelled',
              'cancelledAt': FieldValue.serverTimestamp(),
            });
          });
        } catch (e) {
          debugPrint('Could not replace open request: $e');
        }
      }
    } catch (_) {}

    final docRef = _db.collection('recitationRequests').doc();
    await docRef.set({
      'studentUid': studentUid,
      'studentName': studentName,
      'assistantUids': assistants,
      'targetAssistantUid': targetAssistantUid,
      'claimedBy': null,
      'status': 'open',
      'segments': segments.map((s) => s.toMap()).toList(),
      'sessionType': sessionType,
      'createdAt': FieldValue.serverTimestamp(),
      'totalPages': totalPages,
      if (availableUntil != null)
        'availableUntil': Timestamp.fromDate(availableUntil),
      if (scheduledAt != null) 'scheduledAt': Timestamp.fromDate(scheduledAt),
      'isRecurring': isRecurring,
      // ignore: use_null_aware_elements
      if (recurringDays != null) 'recurringDays': recurringDays,
      // ignore: use_null_aware_elements
      if (competitionId != null) 'competitionId': competitionId,
      'pendingAcceptance': null,
      'queuedAcceptances': [],
      // Plan-derived requests are refreshed when the assistant accepts them
      // so an immediate request cannot start with a stale daily snapshot.
      'needsPlanRefresh':
          (planDerived && planSelectionMode == 'scheduled') ||
          ((scheduledAt != null || isRecurring) &&
              planSelectionMode == 'scheduled'),
      ...?(planId == null ? null : {'planId': planId}),
      'planType': planType,
      'planSelectionMode': planSelectionMode,
    });

    return docRef.id;
  }

  Future<RecitationClaimResult> claimRecitationRequest({
    required String requestId,
    required String assistantUid,
    required String assistantName,
  }) async {
    final ref = _db.collection('recitationRequests').doc(requestId);
    String acceptanceState(Map<String, dynamic>? data) => [
      data?['status'],
      (data?['pendingAcceptance'] as Map?)?['assistantUid'],
      for (final entry in data?['queuedAcceptances'] as List? ?? const [])
        (entry as Map)['assistantUid'],
    ].join('|');
    String? seen;
    // Several assistants may accept at once: see runContendedTransaction.
    return runContendedTransaction<RecitationClaimResult>(_db, (
      transaction,
    ) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) throw Exception('الطلب غير موجود');

      final data = snapshot.data()!;
      seen = acceptanceState(data);
      final studentUid = data['studentUid'] as String? ?? '';
      final isScheduled = data['scheduledAt'] != null;
      _checkRequestCancellation(data);
      if (recitationUnavailable(data, DateTime.now())) {
        throw const RecitationRequestCancelledException();
      }
      if (data['status'] != 'open') {
        throw Exception('تم بدء الجلسة بالفعل أو تم إغلاق الطلب');
      }

      if (isScheduled) {
        transaction.update(ref, {
          'status': 'scheduled_accepted',
          'claimedBy': assistantUid,
          'assistantName': assistantName,
        });
        return RecitationClaimResult(
          queued: false,
          scheduled: true,
          studentUid: studentUid,
        );
      }

      final pending = data['pendingAcceptance'];
      final queued = List<Map<String, dynamic>>.from(
        data['queuedAcceptances'] ?? [],
      );

      if (pending != null && pending['assistantUid'] == assistantUid) {
        throw Exception(
          'لقد قمت بقبول الطلب مسبقاً، وهو قيد انتظار موافقة الطالب.',
        );
      }
      if (queued.any((q) => q['assistantUid'] == assistantUid)) {
        throw Exception('أنت في الطابور بالفعل.');
      }

      final acceptData = {
        'assistantUid': assistantUid,
        'assistantName': assistantName,
        'acceptedAt': Timestamp.now(),
      };

      if (pending == null) {
        acceptData['expiresAt'] = Timestamp.fromDate(
          DateTime.now().add(const Duration(minutes: 5)),
        );
        transaction.update(ref, {'pendingAcceptance': acceptData});
        return RecitationClaimResult(
          queued: false,
          scheduled: false,
          studentUid: studentUid,
        );
      } else {
        if (queued.length >= _maxWaitingAssistants) {
          throw Exception('اكتمل عدد المساعدين في قائمة الانتظار.');
        }
        queued.add(acceptData);
        transaction.update(ref, {'queuedAcceptances': queued});
        return RecitationClaimResult(
          queued: true,
          scheduled: false,
          studentUid: studentUid,
        );
      }
    }, contended: () async {
      final now = await ref.get(const GetOptions(source: Source.server));
      return acceptanceState(now.data()) != seen;
    });
  }

  Future<String> studentAcceptsHelper({
    required String requestId,
    required String studentUid,
    required String assistantUid,
  }) async {
    final requestRef = _db.collection('recitationRequests').doc(requestId);
    final requestBeforeStart = await requestRef.get();
    final requestBeforeStartData = requestBeforeStart.data();
    _checkRequestCancellation(requestBeforeStartData);
    assertAppointmentOpen(requestBeforeStartData, DateTime.now());
    if (requestBeforeStartData?['needsPlanRefresh'] == true ||
        requestBeforeStartData?['scheduledAt'] != null ||
        requestBeforeStartData?['isRecurring'] == true) {
      final planType =
          requestBeforeStartData?['planType'] as String? ?? 'memorization';
      final refreshed = await _buildCurrentPlanSegments(
        studentUid,
        planType: planType,
      );
      if (refreshed != null) {
        final existingSegments =
            (requestBeforeStartData?['segments'] as List?)
                ?.whereType<Map>()
                .map(
                  (segment) => RequestSegment.fromMap(
                    Map<String, dynamic>.from(segment),
                  ),
                )
                .toList() ??
            const <RequestSegment>[];
        final existingByPart = {
          for (final segment in existingSegments) segment.partId: segment,
        };
        final refreshedByPart = {
          for (final segment in refreshed) segment.partId: segment,
        };
        final partIds = <int>{...refreshedByPart.keys, ...existingByPart.keys};
        final refreshedWithExtras = partIds.map((partId) {
          final scheduled = refreshedByPart[partId];
          final existing = existingByPart[partId];
          return RequestSegment(
            partId: partId,
            boardIds: scheduled?.boardIds ?? const [],
            reviewBoardIds: scheduled?.reviewBoardIds ?? const [],
            nearReviewBoardIds: scheduled?.nearReviewBoardIds ?? const [],
            reinforcementBoardIds: scheduled?.reinforcementBoardIds ?? const [],
            extraNewBoardIds: existing?.extraNewBoardIds ?? const [],
            extraReviewBoardIds: existing?.extraReviewBoardIds ?? const [],
            extraReadingBoardIds: existing?.extraReadingBoardIds ?? const [],
          );
        }).toList();
        final hasRequestedBoards = refreshedWithExtras.any(
          (segment) => segment.allRequestedBoardIds.isNotEmpty,
        );
        if (!hasRequestedBoards) {
          throw Exception(
            planType == 'reading'
                ? 'لا توجد صفحات تلاوة مستحقة أو إضافية في الطلب. افتح خطة التلاوة لمراجعتها قبل بدء الجلسة.'
                : 'لا يوجد مقرر أو صفحات إضافية في الطلب. افتح خطة الحفظ لمراجعتها قبل بدء الجلسة.',
          );
        }
        final totalPages = refreshedWithExtras
            .expand(
              (segment) => segment.allRequestedBoardIds.map(
                (id) => '${segment.partId}-$id',
              ),
            )
            .toSet()
            .length;
        final refresh = requestRef.update({
          'segments': refreshedWithExtras
              .map((segment) => segment.toMap())
              .toList(),
          'totalPages': totalPages,
          'needsPlanRefresh': false,
          'planRefreshedAt': FieldValue.serverTimestamp(),
        });
        await checkPlanRefreshResult(
          refresh,
          () async => (await requestRef.get()).data(),
        );
      }
    }

    final sessionId = await _db.runTransaction<String>((transaction) async {
      final ref = _db.collection('recitationRequests').doc(requestId);
      final snapshot = await transaction.get(ref);
      _checkRequestCancellation(snapshot.data());
      if (snapshot.exists && recitationUnavailable(snapshot.data()!, DateTime.now())) {
        throw const RecitationRequestCancelledException();
      }
      assertAppointmentOpen(snapshot.data(), DateTime.now());
      if (!snapshot.exists) throw Exception('الطلب غير موجود');

      final data = snapshot.data()!;
      if (data['status'] != 'open' && data['status'] != 'scheduled_accepted') {
        throw Exception('تم قبول الطلب مسبقاً');
      }

      if (data['status'] == 'scheduled_accepted') {
        if (data['claimedBy'] != assistantUid) {
          throw Exception('هذا الموعد محجوز لمساعد آخر');
        }
      }

      // Create the session first
      final sessionRef = _db.collection('sessions').doc();
      transaction.set(sessionRef, {
        'studentUid': data['studentUid'],
        'assistantUid': assistantUid,
        'status': 'active',
        'boardDocId': null,
        'partId': (data['segments'] as List).isNotEmpty
            ? (data['segments'] as List).first['partId']
            : null,
        'requestedAt': FieldValue.serverTimestamp(),
        'startedAt': FieldValue.serverTimestamp(),
        'assistantResponse': 'accepted',
        'totalMistakes': 0,
        'criticalMistakes': 0,
        'segments': data['segments'],
        'planId': data['planId'],
        'planType': data['planType'] ?? 'memorization',
        'planSelectionMode': data['planSelectionMode'] ?? 'none',
        'requestId': requestId,
      });

      // Update the request with sessionId
      transaction.update(ref, {
        'status': 'claimed',
        'claimedBy': assistantUid,
        'sessionId': sessionRef.id,
        'pendingAcceptance': null,
      });

      return sessionRef.id;
    });

    return sessionId;
  }

  Future<List<RequestSegment>?> _buildCurrentPlanSegments(
    String studentUid, {
    String planType = 'memorization',
  }) async {
    final plan = await getStudyPlan(
      studentUid,
      planType: planType,
      recalculateProgress: false,
    );
    if (plan == null || plan.positions.isEmpty) return null;

    final partIds = plan.orderedRouteParts.toSet().toList();
    if (partIds.isEmpty) return null;
    final boardsFuture = _db
        .collection('boards')
        .where('partId', whereIn: partIds)
        .get();
    final evalsFuture = _db
        .collection('students')
        .doc(studentUid)
        .collection('evaluations')
        .get();
    final sessionsFuture = planType == 'reading'
        ? _db
              .collection('sessions')
              .where('studentUid', isEqualTo: studentUid)
              .where('status', isEqualTo: 'completed')
              .get()
        : null;
    final snapshots = await Future.wait([
      boardsFuture,
      evalsFuture,
      ?sessionsFuture,
    ]);
    final boardsSnapshot = snapshots[0];
    final evals = snapshots[1];
    final sessions = sessionsFuture == null ? null : snapshots[2];
    final sessionDocs = sessions?.docs ?? <QueryDocumentSnapshot>[];
    final boardsByPart = <int, Map<int, Board>>{};
    final allIdsByPart = <int, List<int>>{};
    final boardIdByDocIdByPart = <int, Map<String, int>>{};
    for (final doc in boardsSnapshot.docs) {
      final board = Board.fromFirestore(doc.id, doc.data());
      boardsByPart.putIfAbsent(
        board.partId,
        () => <int, Board>{},
      )[board.boardId] = board;
      allIdsByPart.putIfAbsent(board.partId, () => <int>[]).add(board.boardId);
      boardIdByDocIdByPart.putIfAbsent(
        board.partId,
        () => <String, int>{},
      )[doc.id] = board.boardId;
    }
    for (final ids in allIdsByPart.values) {
      ids.sort();
    }
    final effectiveDate = PlanBoardSuggestionService.effectivePlanScheduleDate(
      plan,
    );
    final segments = <RequestSegment>[];
    final assignmentUpdates = <String, MemorizationPosition>{};

    String keyFor(int partId, int boardId) => '$partId:$boardId';
    (int, int)? parseKey(String key) {
      final parts = key.split(':');
      if (parts.length != 2) return null;
      final part = int.tryParse(parts[0]);
      final board = int.tryParse(parts[1]);
      return part == null || board == null ? null : (part, board);
    }

    List<int> idsForPart(Iterable<String> keys, int partId) {
      final ids = <int>[];
      for (final key in keys) {
        final parsed = parseKey(key);
        if (parsed != null && parsed.$1 == partId) ids.add(parsed.$2);
      }
      return ids;
    }

    for (final position in plan.routeOrderedPositions) {
      final ownedParts = plan.partsForPosition(position);
      final completedReadingByPart = <int, Set<int>>{};
      if (planType == 'reading') {
        for (final partId in ownedParts) {
          final partIdsForBoard = allIdsByPart[partId] ?? const <int>[];
          final firstId = partIdsForBoard.isEmpty ? 1 : partIdsForBoard.first;
          final localPosition = MemorizationPosition(
            id: position.id,
            partId: partId,
            startBoardId: partId == position.partId
                ? position.startBoardId
                : firstId,
            schedule: position.schedule,
          );
          completedReadingByPart[partId] =
              PlanBoardSuggestionService.completedReadingBoardIdsForPosition(
                plan: plan,
                position: localPosition,
                boardIdByDocId:
                    boardIdByDocIdByPart[partId] ?? const <String, int>{},
                evalDocs: evals.docs,
                sessionDocs: sessionDocs,
              );
        }
      }

      var newKeys = position.pendingNewBoardKeys;
      if (newKeys.isEmpty && position.pendingNewBoardIds.isNotEmpty) {
        newKeys = position.pendingNewBoardIds
            .map((id) => keyFor(position.partId, id))
            .toList();
      }
      var reviewKeys = position.pendingReviewBoardKeys;
      if (reviewKeys.isEmpty && position.pendingReviewBoardIds.isNotEmpty) {
        reviewKeys = position.pendingReviewBoardIds
            .map((id) => keyFor(position.partId, id))
            .toList();
      }
      var nearKeys = position.pendingNearReviewBoardKeys;
      if (nearKeys.isEmpty && position.pendingNearReviewBoardIds.isNotEmpty) {
        nearKeys = position.pendingNearReviewBoardIds
            .map((id) => keyFor(position.partId, id))
            .toList();
      }
      var reinforcementKeys = position.pendingReinforcementBoardKeys;
      if (reinforcementKeys.isEmpty &&
          position.pendingReinforcementBoardIds.isNotEmpty) {
        reinforcementKeys = position.pendingReinforcementBoardIds
            .map((id) => keyFor(position.partId, id))
            .toList();
      }

      var updatedPosition = position;
      var assignmentChanged = false;
      if (planType == 'reading' &&
          effectiveDate != null &&
          newKeys.isNotEmpty) {
        final stored = position.nextNewScheduleDate;
        final later =
            stored == null ||
            DateTime(stored.year, stored.month, stored.day).isBefore(
              DateTime(
                effectiveDate.year,
                effectiveDate.month,
                effectiveDate.day,
              ),
            );
        final complete = newKeys.every((key) {
          final parsed = parseKey(key);
          return parsed != null &&
              (completedReadingByPart[parsed.$1] ?? const <int>{}).contains(
                parsed.$2,
              );
        });
        if (later && complete) {
          newKeys = const [];
          updatedPosition = updatedPosition.copyWith(
            pendingNewBoardIds: const [],
            pendingNewBoardKeys: const [],
            clearNextNewScheduleDate: true,
          );
          assignmentChanged = true;
        }
      }

      final daySchedule = effectiveDate == null
          ? null
          : position.getScheduleForDate(effectiveDate);
      var remainingNew = newKeys.isEmpty
          ? (daySchedule?.newBoardsCount ?? 0)
          : 0;
      var remainingReview = reviewKeys.isEmpty
          ? (daySchedule?.reviewBoardsCount ?? 0)
          : 0;
      final routeResults = <ScheduledBoardsResult>[];
      for (final partId in ownedParts) {
        final allIds = allIdsByPart[partId] ?? <int>[];
        final allBoards = boardsByPart[partId] ?? <int, Board>{};
        final firstId = allIds.isEmpty ? 1 : allIds.first;
        final newPartIds = idsForPart(newKeys, partId);
        final reviewPartIds = idsForPart(reviewKeys, partId);
        final nearPartIds = idsForPart(nearKeys, partId);
        final reinforcementPartIds = idsForPart(reinforcementKeys, partId);
        final lastRotation = parseKey(position.lastRotatedBoardKey ?? '');
        final localPosition = MemorizationPosition(
          id: position.id,
          partId: partId,
          startBoardId: partId == position.partId
              ? position.startBoardId
              : firstId,
          currentBoardId: partId == position.partId
              ? position.currentBoardId
              : firstId,
          perfectBoardsCount: position.perfectBoardsCount,
          readBoardsCount: position.readBoardsCount,
          schedule: position.schedule,
          lastRotatedBoardId: partId == position.partId
              ? (position.lastRotatedBoardId ??
                    (lastRotation != null && lastRotation.$1 == partId
                        ? lastRotation.$2
                        : null))
              : (lastRotation != null && lastRotation.$1 == partId
                    ? lastRotation.$2
                    : null),
          pendingNewBoardIds: newPartIds.isNotEmpty
              ? newPartIds
              : (partId == position.partId && newKeys.isEmpty
                    ? position.pendingNewBoardIds
                    : const []),
          pendingReviewBoardIds: reviewPartIds.isNotEmpty
              ? reviewPartIds
              : (partId == position.partId && reviewKeys.isEmpty
                    ? position.pendingReviewBoardIds
                    : const []),
          pendingNearReviewBoardIds: nearPartIds.isNotEmpty
              ? nearPartIds
              : (partId == position.partId && nearKeys.isEmpty
                    ? position.pendingNearReviewBoardIds
                    : const []),
          pendingReinforcementBoardIds: reinforcementPartIds.isNotEmpty
              ? reinforcementPartIds
              : (partId == position.partId && reinforcementKeys.isEmpty
                    ? position.pendingReinforcementBoardIds
                    : const []),
          nextNewScheduleDate: position.nextNewScheduleDate,
          nextReviewScheduleDate: position.nextReviewScheduleDate,
          nextNearReviewScheduleDate: position.nextNearReviewScheduleDate,
          nextReinforcementScheduleDate: position.nextReinforcementScheduleDate,
        );
        final completedReadingIds =
            completedReadingByPart[partId] ?? const <int>{};
        final positionForSuggestion = planType == 'reading'
            ? PlanBoardSuggestionService.positionForReadingSchedule(
                position: localPosition,
                completedBoardIds: completedReadingIds,
                effectiveScheduleDate: effectiveDate,
              )
            : localPosition;
        final result = await PlanBoardSuggestionService.suggestForPosition(
          studentUid: studentUid,
          plan: plan,
          position: positionForSuggestion,
          allBoards: allBoards,
          allIds: allIds,
          boardIdByDocId: boardIdByDocIdByPart[partId] ?? const <String, int>{},
          evalsSnapshot: evals,
          sessionDocs: sessionDocs,
          effectiveScheduleDate: effectiveDate,
          newBoardCountOverride: newKeys.isEmpty ? remainingNew : 0,
          reviewBoardCountOverride: reviewKeys.isEmpty ? remainingReview : 0,
        );
        if (newKeys.isEmpty) remainingNew -= result.newBoards.length;
        if (reviewKeys.isEmpty) remainingReview -= result.reviewBoards.length;
        routeResults.add(
          ScheduledBoardsResult(
            newBoards: result.newBoards,
            reviewBoards: result.reviewBoards,
            nearReviewBoards: result.nearReviewBoards,
            reinforcementBoards: result.reinforcementBoards,
          ),
        );
        final requestNewBoards = planType == 'reading'
            ? result.newBoards
                  .where(
                    (board) => !completedReadingIds.contains(board.boardId),
                  )
                  .toList()
            : result.newBoards;
        final hasRequestableBoards =
            requestNewBoards.isNotEmpty ||
            (planType == 'memorization' &&
                (result.reviewBoards.isNotEmpty ||
                    result.nearReviewBoards.isNotEmpty ||
                    result.reinforcementBoards.isNotEmpty));
        if (hasRequestableBoards) {
          segments.add(
            RequestSegment(
              partId: partId,
              boardIds: requestNewBoards.map((board) => board.boardId).toList(),
              reviewBoardIds: planType == 'memorization'
                  ? result.reviewBoards.map((board) => board.boardId).toList()
                  : const [],
              nearReviewBoardIds: planType == 'memorization'
                  ? result.nearReviewBoards
                        .map((board) => board.boardId)
                        .toList()
                  : const [],
              reinforcementBoardIds: planType == 'memorization'
                  ? result.reinforcementBoards
                        .map((board) => board.boardId)
                        .toList()
                  : const [],
            ),
          );
        }
      }

      final combined = ScheduledBoardsResult(
        newBoards: routeResults.expand((result) => result.newBoards).toList(),
        reviewBoards: routeResults
            .expand((result) => result.reviewBoards)
            .toList(),
        nearReviewBoards: routeResults
            .expand((result) => result.nearReviewBoards)
            .toList(),
        reinforcementBoards: routeResults
            .expand((result) => result.reinforcementBoards)
            .toList(),
      );
      if (effectiveDate != null &&
          newKeys.isEmpty &&
          combined.newBoards.isNotEmpty) {
        newKeys = combined.newBoards
            .map((board) => keyFor(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingNewBoardIds: const [],
          pendingNewBoardKeys: newKeys,
          nextNewScheduleDate: effectiveDate,
        );
        assignmentChanged = true;
      }
      if (planType == 'memorization' &&
          effectiveDate != null &&
          reviewKeys.isEmpty &&
          combined.reviewBoards.isNotEmpty) {
        final last = combined.reviewBoards.last;
        reviewKeys = combined.reviewBoards
            .map((board) => keyFor(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingReviewBoardIds: const [],
          pendingReviewBoardKeys: reviewKeys,
          nextReviewScheduleDate: effectiveDate,
          pendingReviewRotationEndBoardId: last.boardId,
          pendingReviewRotationEndBoardKey: keyFor(last.partId, last.boardId),
        );
        assignmentChanged = true;
      }
      if (planType == 'memorization' &&
          effectiveDate != null &&
          nearKeys.isEmpty &&
          combined.nearReviewBoards.isNotEmpty) {
        nearKeys = combined.nearReviewBoards
            .map((board) => keyFor(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingNearReviewBoardIds: const [],
          pendingNearReviewBoardKeys: nearKeys,
          nextNearReviewScheduleDate: effectiveDate,
        );
        assignmentChanged = true;
      }
      if (planType == 'memorization' &&
          effectiveDate != null &&
          reinforcementKeys.isEmpty &&
          combined.reinforcementBoards.isNotEmpty) {
        reinforcementKeys = combined.reinforcementBoards
            .map((board) => keyFor(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingReinforcementBoardIds: const [],
          pendingReinforcementBoardKeys: reinforcementKeys,
          nextReinforcementScheduleDate: effectiveDate,
        );
        assignmentChanged = true;
      }
      if (assignmentChanged) {
        assignmentUpdates[position.id] = updatedPosition;
      }
    }
    if (assignmentUpdates.isNotEmpty) {
      await commitPendingStudyPlanAssignments(
        planId: plan.id,
        assignments: assignmentUpdates,
      );
    }
    return segments;
  }

  static const _maxWaitingAssistants = 5;

  // Mirror the rules in the transaction so roster changes trigger a retry.
  Future<Map<String, dynamic>> _releaseAcceptance(
    Transaction transaction,
    Map<String, dynamic> data,
    String outgoingUid,
  ) async {
    final queue = data['queuedAcceptances'] as List? ?? const [];
    if (queue.length > _maxWaitingAssistants) {
      throw StateError('Legacy acceptance queue exceeds the waiting limit');
    }
    final eligible = <Map<String, dynamic>>[];
    if (queue.isNotEmpty) {
      final studentUid = data['studentUid'] as String;
      final student = await transaction.get(
        _db.collection('users').doc(studentUid),
      );
      final roster = student.data()?['assistants'] as List? ?? const [];
      final requested = data['assistantUids'] as List? ?? const [];
      final target = data['targetAssistantUid'];
      final seen = {outgoingUid, studentUid};
      for (final entry in queue.whereType<Map>()) {
        final uid = entry['assistantUid'];
        if (uid is String &&
            uid.isNotEmpty &&
            uid.length <= 128 &&
            entry.length == 3 &&
            entry['assistantName'] is String &&
            entry['acceptedAt'] is Timestamp &&
            requested.contains(uid) &&
            roster.contains(uid) &&
            (target == null || target == '' || target == uid) &&
            seen.add(uid)) {
          eligible.add(Map<String, dynamic>.from(entry));
        }
      }
    }
    final next = eligible.isEmpty ? null : eligible.removeAt(0);
    next?['expiresAt'] = Timestamp.fromDate(
      DateTime.now().add(const Duration(minutes: 5)),
    );
    return {'pendingAcceptance': next, 'queuedAcceptances': eligible};
  }

  Future<void> studentRejectsHelper({
    required String requestId,
    required String rejectedAssistantUid,
  }) async {
    // قراءة البيانات قبل الـ Transaction للإشعار
    final preDoc = await _db
        .collection('recitationRequests')
        .doc(requestId)
        .get();
    String studentName = '';
    String? studentUid;
    String? rejectedAssistantName;
    bool hadPending = false;
    if (preDoc.exists) {
      final preData = preDoc.data()!;
      final pending = preData['pendingAcceptance'];
      if (pending != null && pending['assistantUid'] == rejectedAssistantUid) {
        hadPending = true;
        rejectedAssistantName = pending['assistantName'] as String?;
      }
      studentName = preData['studentName'] as String? ?? '';
      studentUid = preData['studentUid'] as String? ?? '';
    }

    await _db.runTransaction((transaction) async {
      final ref = _db.collection('recitationRequests').doc(requestId);
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) return;

      final data = snapshot.data()!;
      if (data['status'] != 'open') return;

      final currentPending = data['pendingAcceptance'];
      if (currentPending == null ||
          currentPending['assistantUid'] != rejectedAssistantUid) {
        return;
      }

      transaction.update(
        ref,
        await _releaseAcceptance(transaction, data, rejectedAssistantUid),
      );
    });

    // إذا كان هناك قبول معلق: زيادة عدم الالتزام + إشعار المساعد
    if (hadPending && studentUid != null && rejectedAssistantName != null) {
      await _db.collection('users').doc(studentUid).update({
        'nonComplianceCount': FieldValue.increment(1),
      });
      await _createNotification(
        recipientUid: rejectedAssistantUid,
        senderUid: studentUid,
        senderName: studentName,
        type: NotificationType.system,
        title: 'إلغاء طلب التسميع',
        body:
            'طالب التسميع $studentName ألغى الطلب. سيتم احتساب ذلك في رصيد حالات عدم الالتزام الخاصة به.',
        referenceId: requestId,
      );
    }
  }

  Future<void> assistantRejectsHelper({
    required String requestId,
    required String assistantUid,
  }) async {
    // قراءة البيانات قبل الـ Transaction للإشعار
    final preDoc = await _db
        .collection('recitationRequests')
        .doc(requestId)
        .get();
    String? studentUid;
    String assistantName = '';
    if (preDoc.exists) {
      final preData = preDoc.data()!;
      final pending = preData['pendingAcceptance'];
      if (pending != null && pending['assistantUid'] == assistantUid) {
        assistantName = pending['assistantName'] as String? ?? '';
      }
      studentUid = preData['studentUid'] as String? ?? '';
    }

    await _db.runTransaction((transaction) async {
      final ref = _db.collection('recitationRequests').doc(requestId);
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) return;

      final data = snapshot.data()!;
      if (data['status'] != 'open') return;

      final pending = data['pendingAcceptance'];
      if (pending == null || pending['assistantUid'] != assistantUid) return;

      transaction.update(
        ref,
        await _releaseAcceptance(transaction, data, assistantUid),
      );
    });

    // إشعار الطالب بإلغاء المساعد
    if (studentUid != null && assistantName.isNotEmpty) {
      await _createNotification(
        recipientUid: studentUid,
        senderUid: assistantUid,
        senderName: assistantName,
        type: NotificationType.sessionRejected,
        title: 'إلغاء القبول',
        body: 'ألغى المساعد $assistantName قبوله لطلب التسميع.',
        referenceId: requestId,
      );
    }
  }

  Future<void> liftSuspension(String userUid) async {
    await _db.collection('users').doc(userUid).update({
      'isSuspended': false,
      'warningCount': 0,
    });
  }

  static List<RecitationRequest> mergeStudentRequests(
    List<RecitationRequest> newest,
    List<RecitationRequest> pending,
  ) {
    final ids = newest.map((row) => row.id).toSet();
    return [...newest, ...pending.where((row) => ids.add(row.id))];
  }

  Stream<List<RecitationRequest>> openRecitationRequestsForStudent(
    String studentUid,
  ) {
    final open = _db.collection('recitationRequests')
        .where('studentUid', isEqualTo: studentUid)
        .where('status', isEqualTo: 'open');
    Stream<List<RecitationRequest>> rows(Query<Map<String, dynamic>> query) =>
        query.limit(10).snapshots().map((snapshot) => snapshot.docs
            .map((d) => RecitationRequest.fromFirestore(d.id, d.data()))
            .toList());

    return Stream.multi((controller) {
      List<RecitationRequest>? newest;
      var pending = <RecitationRequest>[];
      void emit() {
        final current = newest;
        if (current != null) controller.add(mergeStudentRequests(current, pending));
      }

      final recentSub = rows(open.orderBy('createdAt', descending: true)).listen(
        (value) {
          newest = value;
          emit();
        },
        onError: controller.addError,
      );
      final pendingSub = rows(open
          .where('pendingAcceptance.expiresAt', isGreaterThan: Timestamp.now())
          .orderBy('pendingAcceptance.expiresAt')).listen(
        (value) {
          pending = value;
          emit();
        },
        onError: (Object e) => debugPrint('Pending acceptance query failed: $e'),
      );
      controller.onCancel = () async {
        await Future.wait([recentSub.cancel(), pendingSub.cancel()]);
      };
    });
  }

  Stream<RecitationRequest?> recitationRequestForStudent(String studentUid) =>
      openRecitationRequestsForStudent(studentUid).map(
        (list) => selectStudentRecitationRequest(list, DateTime.now()),
      );

  // ===== STUDY PLANS =====

  Future<Map<String, dynamic>> _ensurePlanCalendarMetadata(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) async {
    final original = snapshot.data();
    if (original == null) return const <String, dynamic>{};

    String? timezoneId = original['calendarTimeZoneId'] as String?;
    if (timezoneId == null || timezoneId.isEmpty) {
      try {
        timezoneId = await PlanCalendar.getDeviceTimezoneId(refresh: true);
      } catch (error) {
        debugPrint('Study plan timezone migration skipped: $error');
        return original;
      }
    }

    bool hasDateKey(dynamic key, dynamic legacyDate) =>
        legacyDate == null ||
        (key is String && PlanCalendar.parseDateKey(key) != null);

    final originalPositions = original['positions'] as List?;
    final hasPositionDateKeys =
        originalPositions == null ||
        originalPositions.every((rawPosition) {
          if (rawPosition is! Map) return true;
          return const [
            'nextNewScheduleDate',
            'nextReviewScheduleDate',
            'nextNearReviewScheduleDate',
            'nextReinforcementScheduleDate',
          ].every(
            (field) =>
                hasDateKey(rawPosition['${field}Key'], rawPosition[field]),
          );
        });
    if (original['calendarTimeZoneId'] == timezoneId &&
        hasDateKey(original['startDateKey'], original['startDate']) &&
        hasPositionDateKeys) {
      return original;
    }

    String? legacyDateKey(
      dynamic dateKey,
      dynamic legacyDate, [
      String? calendarZoneId,
    ]) {
      if (dateKey is String && PlanCalendar.parseDateKey(dateKey) != null) {
        return dateKey;
      }
      DateTime? instant;
      if (legacyDate is Timestamp) instant = legacyDate.toDate();
      if (legacyDate is DateTime) instant = legacyDate;
      if (legacyDate is String) {
        instant =
            PlanCalendar.parseDateKey(legacyDate) ??
            DateTime.tryParse(legacyDate);
      }
      return instant == null
          ? null
          : PlanCalendar.dateKey(
              PlanCalendar.dayForInstant(instant, calendarZoneId ?? timezoneId),
            );
    }

    try {
      return await _db.runTransaction<Map<String, dynamic>>((
        transaction,
      ) async {
        final fresh = await transaction.get(snapshot.reference);
        if (!fresh.exists || fresh.data() == null) return original;
        final current = fresh.data()!;
        final savedTimezone = current['calendarTimeZoneId'] as String?;
        final effectiveTimezone = savedTimezone == null || savedTimezone.isEmpty
            ? timezoneId!
            : savedTimezone;
        final updates = <String, dynamic>{};
        if (savedTimezone == null || savedTimezone.isEmpty) {
          updates['calendarTimeZoneId'] = effectiveTimezone;
        }

        final startKey = legacyDateKey(
          current['startDateKey'],
          current['startDate'],
          effectiveTimezone,
        );
        if (startKey != null && current['startDateKey'] != startKey) {
          updates['startDateKey'] = startKey;
        }

        final rawPositions = current['positions'] as List?;
        if (rawPositions != null) {
          var changedPositions = false;
          final positions = rawPositions.map((rawPosition) {
            if (rawPosition is! Map) return rawPosition;
            final position = Map<String, dynamic>.from(rawPosition);
            for (final field in const [
              'nextNewScheduleDate',
              'nextReviewScheduleDate',
              'nextNearReviewScheduleDate',
              'nextReinforcementScheduleDate',
            ]) {
              final keyField = '${field}Key';
              final key = legacyDateKey(
                position[keyField],
                position[field],
                effectiveTimezone,
              );
              if (key != null && position[keyField] != key) {
                position[keyField] = key;
                changedPositions = true;
              }
            }
            return position;
          }).toList();
          if (changedPositions) updates['positions'] = positions;
        }

        if (updates.isNotEmpty) transaction.update(snapshot.reference, updates);
        return <String, dynamic>{...current, ...updates};
      });
    } catch (error) {
      debugPrint('Study plan calendar metadata migration failed: $error');
      return original;
    }
  }

  Future<StudyPlan?> getSessionStudyPlan(
    String studentUid, {
    required String planType,
    bool tryOtherType = false,
  }) => loadSessionStudyPlan(
    planType,
    (type) => getStudyPlan(studentUid, planType: type),
    tryOtherType: tryOtherType,
  );

  Future<StudyPlan?> getStudyPlan(
    String studentUid, {
    String planType = 'memorization',
    bool recalculateProgress = true,
    StudyPlanEvaluations? evaluations,
    bool Function()? canWriteProgress,
  }) async {
    final snapshot = await _db
        .collection('studyPlans')
        .where('studentUid', isEqualTo: studentUid)
        .where('isActive', isEqualTo: true)
        .where('planType', isEqualTo: planType)
        .orderBy('createdAt', descending: true)
        .limit(1)
        .get();
    if (snapshot.docs.isEmpty) return null;
    final planData = await _ensurePlanCalendarMetadata(snapshot.docs.first);
    final plan = StudyPlan.fromFirestore(snapshot.docs.first.id, planData);
    if (!recalculateProgress) return plan;
    return _recalculateStudyPlanProgress(
      plan,
      evaluations: evaluations,
      canWriteProgress: canWriteProgress,
    );
  }

  static StudyPlanEvaluations studyPlanEvaluationData(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) => {
    for (final doc in snapshot.docs)
      doc.id: _studyPlanActivityData(doc, const [
        'lastTilaawahReadAt',
        'lastReadAt',
      ]),
  };

  static Map<String, dynamic> studyPlanSessionData(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) => _studyPlanActivityData(doc, const [
    'endedAt',
    'completedAt',
    'requestedAt',
  ]);

  static Map<String, dynamic> _studyPlanActivityData(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
    List<String> dateFields,
  ) {
    final data = Map<String, dynamic>.of(doc.data());
    for (final field in dateFields) {
      final value = data[field];
      if (value is Timestamp) data[field] = value.toDate();
    }
    return data;
  }

  Map<String, StudyPlanBoard>? cachedStudyPlanProgressBoards(StudyPlan plan) {
    final parts = plan.orderedRouteParts.toSet();
    if (parts.isEmpty) return {};
    final cache = _studyPlanBoardCaches[_db];
    if (cache == null) return null;
    final cached = cache.byPart;
    if (!parts.every(cached.containsKey)) return null;
    return {for (final part in parts) ...cached[part]!};
  }

  /// Returns session evidence from the explicit load that produced [plan].
  List<Map<String, dynamic>>? completedSessionsForStudyPlan(StudyPlan plan) =>
      _studyPlanCompletedSessions[plan];

  Future<Map<String, StudyPlanBoard>> _loadStudyPlanBoards(
    Set<int> parts,
  ) async {
    final version = await _boardParts.readVersion();
    final previousCache = _studyPlanBoardCaches[_db];
    final cache =
        previousCache != null &&
            BoardCatalogVersion.same(previousCache.version, version)
        ? previousCache
        : _studyPlanBoardCaches[_db] = _StudyPlanBoardCache(version);
    final boards = <String, StudyPlanBoard>{};
    final missing = <int>[];
    final requests = <Future<_StudyPlanBoardsByPart>>{};
    for (final part in parts) {
      final cached = cache.byPart[part];
      final pending = cache.pendingByPart[part];
      if (cached != null) {
        boards.addAll(cached);
      } else if (pending != null) {
        requests.add(pending);
      } else {
        missing.add(part);
      }
    }
    if (missing.isNotEmpty) {
      final request = Future<_StudyPlanBoardsByPart>.microtask(
        () => _readStudyPlanBoards(missing, cache),
      );
      for (final part in missing) {
        cache.pendingByPart[part] = request;
      }
      requests.add(request);
    }
    for (final result in await Future.wait(requests)) {
      for (final part in parts) {
        final partBoards = result[part];
        if (partBoards != null) boards.addAll(partBoards);
      }
    }
    return boards;
  }

  Future<_StudyPlanBoardsByPart> _readStudyPlanBoards(
    List<int> parts,
    _StudyPlanBoardCache cache,
  ) async {
    try {
      final result = await loadBoardsForParts(parts.toSet());
      final boards = {
        for (final entry in result.boardsByPart.entries)
          entry.key: {
            for (final board in entry.value)
              board.id!: (partId: board.partId, boardId: board.boardId),
          },
      };
      if (result.trusted) cache.byPart.addAll(boards);
      return boards;
    } finally {
      for (final part in parts) {
        cache.pendingByPart.remove(part);
      }
    }
  }

  Future<StudyPlan> _recalculateStudyPlanProgress(
    StudyPlan plan, {
    StudyPlanEvaluations? evaluations,
    bool Function()? canWriteProgress,
  }) async {
    try {
      final parts = plan.orderedRouteParts.toSet();
      if (parts.isEmpty) return plan;
      final boards = await _loadStudyPlanBoards(parts);
      final evaluationData =
          evaluations ??
          studyPlanEvaluationData(
            await _db
                .collection('students')
                .doc(plan.studentUid)
                .collection('evaluations')
                .get(),
          );

      // Only reading plans use evidence from completed sessions.
      final completedSessions = <Map<String, dynamic>>[];
      if (plan.planType != 'memorization') {
        final snapshot = await _db
            .collection('sessions')
            .where('studentUid', isEqualTo: plan.studentUid)
            .where('status', isEqualTo: 'completed')
            .get();
        completedSessions.addAll(snapshot.docs.map(studyPlanSessionData));
      }
      if (canWriteProgress?.call() == false) return plan;
      final updatedPlan = await updateStudyPlanProgressFromData(
        plan,
        boards: boards,
        evaluations: evaluationData,
        completedSessions: completedSessions,
      );
      if (plan.planType == 'reading') {
        _studyPlanCompletedSessions[updatedPlan] = completedSessions;
      }
      return updatedPlan;
    } catch (e) {
      debugPrint('Error recalculating study plan progress: $e');
      return plan;
    }
  }

  // A locally displayed offline count is not a persisted baseline. Retain
  // the original for the next refresh, even if the count hasn't changed.
  static final _offlineProgressBase = Expando<StudyPlan>();

  Future<StudyPlan> updateStudyPlanProgressFromData(
    StudyPlan plan, {
    required Map<String, StudyPlanBoard> boards,
    required StudyPlanEvaluations evaluations,
    required Iterable<Map<String, dynamic>> completedSessions,
  }) async {
    try {
      final base = _offlineProgressBase[plan] ?? plan;
      final result = calculateStudyPlanProgress(
        plan: base,
        boards: boards,
        evaluations: evaluations,
        completedSessions: completedSessions,
      );
      if (!result.needsUpdate) return base;

      final ref = _db.collection('studyPlans').doc(base.id);
      final reading = base.planType == 'reading';
      final field = reading ? 'readBoardsCount' : 'perfectBoardsCount';
      int count(MemorizationPosition p) =>
          reading ? p.readBoardsCount : p.perfectBoardsCount;
      final original = {for (final p in base.positions) p.id: p};
      final calculated = {for (final p in result.positions) p.id: count(p)};
      if (original.length != base.positions.length) return base;
      try {
        return await _db.runTransaction<StudyPlan>((tx) async {
          final snapshot = await tx.get(ref);
          if (!snapshot.exists) return base;
          final data = snapshot.data()!;
          final current = StudyPlan.fromFirestore(ref.id, data);
          if (current.studentUid != base.studentUid ||
              current.planType != base.planType) {
            return base;
          }
          if (!current.isActive ||
              current.isActive != base.isActive ||
              current.createdAt != base.createdAt ||
              current.startDate != base.startDate ||
              current.calendarTimeZoneId != base.calendarTimeZoneId ||
              current.positions.isEmpty ||
              current.positions.length > 64 ||
              current.positions.map((p) => p.id).toSet().length !=
                  current.positions.length) {
            return current;
          }

          // Patch raw maps so pending work, edits and unknown fields survive.
          // Another anchor can change the parts owned by this position.
          final positions = List.of(data['positions'] as List);
          var changed = false;
          for (final (index, p) in current.positions.indexed) {
            final before = original[p.id];
            if (before == null ||
                p.id.isEmpty ||
                count(p) != count(before) ||
                count(p) == calculated[p.id] ||
                p.partId != before.partId ||
                p.startBoardId != before.startBoardId ||
                !listEquals(
                  current.partsForPosition(p),
                  base.partsForPosition(before),
                )) {
              continue;
            }
            positions[index] = <String, dynamic>{
              ...positions[index] as Map<String, dynamic>,
              field: calculated[p.id]!,
            };
            changed = true;
          }
          if (!changed) return current;
          tx.update(ref, {
            'positions': positions,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          return StudyPlan.fromFirestore(ref.id, {
            ...data,
            'positions': positions,
            'updatedAt': Timestamp.now(),
          });
        });
      } on FirebaseException catch (error) {
        if (error.code != 'unavailable' && error.code != 'deadline-exceeded') {
          rethrow;
        }
        // Transactions require a server. Never enqueue a stale array update.
        final local = StudyPlan(
          id: base.id,
          studentUid: base.studentUid,
          createdAt: base.createdAt,
          updatedAt: base.updatedAt,
          positions: result.positions,
          isActive: base.isActive,
          notes: base.notes,
          startDate: base.startDate,
          calendarTimeZoneId: base.calendarTimeZoneId,
          targetParts: base.targetParts,
          planType: base.planType,
        );
        _offlineProgressBase[local] = base;
        return local;
      }
    } catch (e) {
      debugPrint('Error recalculating study plan progress: $e');
      return plan;
    }
  }

  Future<String> createStudyPlan({
    required String studentUid,
    required List<MemorizationPosition> positions,
    String? notes,
    DateTime? startDate,
    List<int>? targetParts,
    required String calendarTimeZoneId,
    String planType = 'memorization',
  }) async {
    final docRef = _db.collection('studyPlans').doc();
    await docRef.set({
      'studentUid': studentUid,
      'positions': positions.map((p) => p.toMap()).toList(),
      'notes': notes,
      'isActive': true,
      'calendarTimeZoneId': calendarTimeZoneId,
      if (startDate != null) ...{
        'startDateKey': PlanCalendar.dateKey(startDate),
        'startDate': Timestamp.fromDate(
          PlanCalendar.legacyTimestamp(startDate),
        ),
      },
      'targetParts': targetParts,
      'planType': planType,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return docRef.id;
  }

  Future<void> updateStudyPlan({
    required String planId,
    List<MemorizationPosition>? positions,
    bool? isActive,
    String? notes,
    DateTime? startDate,
    List<int>? targetParts,
    String? calendarTimeZoneId,
  }) async {
    final Map<String, dynamic> data = {
      'updatedAt': FieldValue.serverTimestamp(),
      if (positions != null)
        'positions': positions.map((p) => p.toMap()).toList(),
      'isActive': ?isActive,
      'notes': ?notes,
      'calendarTimeZoneId': ?calendarTimeZoneId,
      if (startDate != null) ...{
        'startDateKey': PlanCalendar.dateKey(startDate),
        'startDate': Timestamp.fromDate(
          PlanCalendar.legacyTimestamp(startDate),
        ),
      },
      'targetParts': ?targetParts,
    };
    await _db.collection('studyPlans').doc(planId).update(data);
  }

  /// Updates an active plan in place so a failed edit can never deactivate the
  /// user's current plan or replace its identity and linked progress records.
  Future<void> updateActiveStudyPlan({
    required String planId,
    required String studentUid,
    required String planType,
    required List<MemorizationPosition> positions,
    required DateTime startDate,
    required List<int> targetParts,
    required String calendarTimeZoneId,
    String? notes,
    bool clearNotes = false,
  }) async {
    final planRef = _db.collection('studyPlans').doc(planId);
    await _db.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(planRef);
      if (!snapshot.exists) throw Exception('الخطة لم تعد موجودة');

      final data = snapshot.data()!;
      final savedPlanType = data['planType'] ?? 'memorization';
      if (data['studentUid'] != studentUid ||
          savedPlanType != planType ||
          data['isActive'] != true) {
        throw Exception('الخطة لم تعد نشطة. حدّث الصفحة وحاول مرة أخرى.');
      }

      transaction.update(planRef, {
        'positions': positions.map((position) => position.toMap()).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
        'notes': clearNotes ? FieldValue.delete() : notes,
        'calendarTimeZoneId': calendarTimeZoneId,
        'startDateKey': PlanCalendar.dateKey(startDate),
        'startDate': Timestamp.fromDate(
          PlanCalendar.legacyTimestamp(startDate),
        ),
        'targetParts': targetParts,
      });
    });
  }

  DocumentReference<Map<String, dynamic>> _readingPlanExtraProgressRef({
    required String studentUid,
    required String planId,
    required String dateKey,
  }) {
    return _db
        .collection('students')
        .doc(studentUid)
        .collection('readingPlanExtraProgress')
        .doc('${planId}_$dateKey');
  }

  Future<Set<String>> getReadingPlanExtraBoardKeys({
    required String studentUid,
    required String planId,
    required String dateKey,
  }) async {
    final snapshot = await _readingPlanExtraProgressRef(
      studentUid: studentUid,
      planId: planId,
      dateKey: dateKey,
    ).get();
    final boardKeys = snapshot.data()?['boardKeys'];
    if (boardKeys is! List) return <String>{};
    return boardKeys.whereType<String>().toSet();
  }

  /// Merges daily extra-reading pages so progress recorded on one device is
  /// visible on the student's other devices without overwriting concurrent
  /// additions.
  Future<void> mergeReadingPlanExtraBoardKeys({
    required String studentUid,
    required String planId,
    required String dateKey,
    required Iterable<String> boardKeys,
  }) async {
    final additions = boardKeys.toSet();
    if (additions.isEmpty) return;

    final progressRef = _readingPlanExtraProgressRef(
      studentUid: studentUid,
      planId: planId,
      dateKey: dateKey,
    );
    await _db.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(progressRef);
      final existing = snapshot.data()?['boardKeys'];
      final merged = <String>{
        if (existing is List) ...existing.whereType<String>(),
        ...additions,
      }.toList()..sort();

      transaction.set(progressRef, {
        'planId': planId,
        'dateKey': dateKey,
        'boardKeys': merged,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Commits only still-empty pending assignment slots. Reading the plan and
  /// writing the complete positions array outside a transaction allowed a
  /// concurrent session-completion update to be overwritten by a stale
  /// preparation request.
  Future<void> commitPendingStudyPlanAssignments({
    required String planId,
    required Map<String, MemorizationPosition> assignments,
  }) async {
    if (assignments.isEmpty) return;
    final planRef = _db.collection('studyPlans').doc(planId);
    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(planRef);
      if (!snapshot.exists) throw Exception('خطة الحفظ غير موجودة');

      final currentPlan = StudyPlan.fromFirestore(planRef.id, snapshot.data()!);
      var changed = false;
      bool isLater(DateTime? proposed, DateTime? current) {
        if (proposed == null) return false;
        if (current == null) return true;
        return DateTime(
          proposed.year,
          proposed.month,
          proposed.day,
        ).isAfter(DateTime(current.year, current.month, current.day));
      }

      final updatedPositions = currentPlan.positions.map((current) {
        final proposed = assignments[current.id];
        if (proposed == null) return current;

        final addNew =
            ((current.pendingNewBoardIds.isEmpty &&
                    current.pendingNewBoardKeys.isEmpty) ||
                (isLater(
                      proposed.nextNewScheduleDate,
                      current.nextNewScheduleDate,
                    ) &&
                    proposed.pendingNewBoardKeys.isNotEmpty)) &&
            (proposed.pendingNewBoardIds.isNotEmpty ||
                proposed.pendingNewBoardKeys.isNotEmpty);
        final addReview =
            current.pendingReviewBoardIds.isEmpty &&
            current.pendingReviewBoardKeys.isEmpty &&
            (proposed.pendingReviewBoardIds.isNotEmpty ||
                proposed.pendingReviewBoardKeys.isNotEmpty);
        final addNear =
            current.pendingNearReviewBoardIds.isEmpty &&
            current.pendingNearReviewBoardKeys.isEmpty &&
            (proposed.pendingNearReviewBoardIds.isNotEmpty ||
                proposed.pendingNearReviewBoardKeys.isNotEmpty);
        final addReinforcement =
            current.pendingReinforcementBoardIds.isEmpty &&
            current.pendingReinforcementBoardKeys.isEmpty &&
            (proposed.pendingReinforcementBoardIds.isNotEmpty ||
                proposed.pendingReinforcementBoardKeys.isNotEmpty);
        if (!addNew && !addReview && !addNear && !addReinforcement) {
          return current;
        }

        changed = true;
        return current.copyWith(
          pendingNewBoardIds: addNew ? proposed.pendingNewBoardIds : null,
          pendingNewBoardKeys: addNew ? proposed.pendingNewBoardKeys : null,
          pendingReviewBoardIds: addReview
              ? proposed.pendingReviewBoardIds
              : null,
          pendingReviewBoardKeys: addReview
              ? proposed.pendingReviewBoardKeys
              : null,
          pendingNearReviewBoardIds: addNear
              ? proposed.pendingNearReviewBoardIds
              : null,
          pendingNearReviewBoardKeys: addNear
              ? proposed.pendingNearReviewBoardKeys
              : null,
          pendingReinforcementBoardIds: addReinforcement
              ? proposed.pendingReinforcementBoardIds
              : null,
          pendingReinforcementBoardKeys: addReinforcement
              ? proposed.pendingReinforcementBoardKeys
              : null,
          nextNewScheduleDate: addNew ? proposed.nextNewScheduleDate : null,
          nextReviewScheduleDate: addReview
              ? proposed.nextReviewScheduleDate
              : null,
          nextNearReviewScheduleDate: addNear
              ? proposed.nextNearReviewScheduleDate
              : null,
          nextReinforcementScheduleDate: addReinforcement
              ? proposed.nextReinforcementScheduleDate
              : null,
          pendingReviewRotationEndBoardId: addReview
              ? proposed.pendingReviewRotationEndBoardId
              : null,
          pendingReviewRotationEndBoardKey: addReview
              ? proposed.pendingReviewRotationEndBoardKey
              : null,
        );
      }).toList();

      if (changed) {
        transaction.update(planRef, {
          'positions': updatedPositions.map((p) => p.toMap()).toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  /// Removes completed daily snapshot items without allowing a stale caller
  /// to overwrite newer progress or assignments.
  Future<void> advancePendingStudyPlanAssignments({
    required String planId,
    required Map<int, Set<int>> completedBoardIdsByPart,
    required Map<int, Set<int>> perfectBoardIdsByPart,
    DateTime? referenceDate,
  }) async {
    if (completedBoardIdsByPart.isEmpty) return;
    final planRef = _db.collection('studyPlans').doc(planId);
    final referenceInstant = referenceDate ?? DateTime.now();
    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(planRef);
      if (!snapshot.exists) return;

      final currentPlan = StudyPlan.fromFirestore(planRef.id, snapshot.data()!);
      final today = PlanCalendar.today(
        currentPlan.calendarTimeZoneId,
        instant: referenceInstant,
      );
      var changed = false;
      final updatedPositions = currentPlan.positions.map((position) {
        final routeParts = currentPlan.partsForPosition(position).toSet();
        final completed = <int>{
          for (final part in routeParts)
            ...(completedBoardIdsByPart[part] ?? const <int>{}),
        };
        final perfect = <int>{
          for (final part in routeParts)
            ...(perfectBoardIdsByPart[part] ?? const <int>{}),
        };
        final completedKeys = <String>{
          for (final entry in completedBoardIdsByPart.entries)
            for (final id in entry.value) '${entry.key}:$id',
        };
        final perfectKeys = <String>{
          for (final entry in perfectBoardIdsByPart.entries)
            for (final id in entry.value) '${entry.key}:$id',
        };
        if (completed.isEmpty && perfect.isEmpty) return position;

        final remainingNew = position.pendingNewBoardIds
            .where(
              (id) => !(perfectBoardIdsByPart[position.partId] ?? const {})
                  .contains(id),
            )
            .toList();
        final remainingReview = position.pendingReviewBoardIds
            .where(
              (id) => !(completedBoardIdsByPart[position.partId] ?? const {})
                  .contains(id),
            )
            .toList();
        final remainingNear = position.pendingNearReviewBoardIds
            .where(
              (id) => !(completedBoardIdsByPart[position.partId] ?? const {})
                  .contains(id),
            )
            .toList();
        final remainingReinforcement = position.pendingReinforcementBoardIds
            .where(
              (id) => !(completedBoardIdsByPart[position.partId] ?? const {})
                  .contains(id),
            )
            .toList();
        final remainingNewKeys = position.pendingNewBoardKeys
            .where((key) => !perfectKeys.contains(key))
            .toList();
        final remainingReviewKeys = position.pendingReviewBoardKeys
            .where((key) => !completedKeys.contains(key))
            .toList();
        final remainingNearKeys = position.pendingNearReviewBoardKeys
            .where((key) => !completedKeys.contains(key))
            .toList();
        final remainingReinforcementKeys = position
            .pendingReinforcementBoardKeys
            .where((key) => !completedKeys.contains(key))
            .toList();

        var nextNewDate = position.nextNewScheduleDate;
        var nextReviewDate = position.nextReviewScheduleDate;
        var nextNearDate = position.nextNearReviewScheduleDate;
        var nextReinforcementDate = position.nextReinforcementScheduleDate;
        var lastRotated = position.lastRotatedBoardId;

        if ((position.pendingNewBoardIds.isNotEmpty && remainingNew.isEmpty) ||
            (position.pendingNewBoardKeys.isNotEmpty &&
                remainingNewKeys.isEmpty)) {
          final nominal = position.nextNewScheduleDate ?? today;
          final after = nominal.isAfter(today) ? nominal : today;
          nextNewDate = position.nextEnabledTrackDate(
            after,
            forNewMemorization: true,
          );
        }
        if ((position.pendingReviewBoardIds.isNotEmpty &&
                remainingReview.isEmpty) ||
            (position.pendingReviewBoardKeys.isNotEmpty &&
                remainingReviewKeys.isEmpty)) {
          lastRotated =
              position.pendingReviewRotationEndBoardId ??
              position.pendingReviewBoardIds.lastOrNull ??
              int.tryParse(
                position.pendingReviewRotationEndBoardKey?.split(':').last ??
                    '',
              );
          final nominal = position.nextReviewScheduleDate ?? today;
          final after = nominal.isAfter(today) ? nominal : today;
          nextReviewDate = position.nextEnabledTrackDate(
            after,
            forNewMemorization: false,
          );
        }
        if (remainingNear.isEmpty &&
            remainingNearKeys.isEmpty &&
            (position.pendingNearReviewBoardIds.isNotEmpty ||
                position.pendingNearReviewBoardKeys.isNotEmpty)) {
          nextNearDate = null;
        }
        if (remainingReinforcement.isEmpty &&
            remainingReinforcementKeys.isEmpty &&
            (position.pendingReinforcementBoardIds.isNotEmpty ||
                position.pendingReinforcementBoardKeys.isNotEmpty)) {
          nextReinforcementDate = null;
        }

        final positionChanged =
            remainingNew.length != position.pendingNewBoardIds.length ||
            remainingReview.length != position.pendingReviewBoardIds.length ||
            remainingNear.length != position.pendingNearReviewBoardIds.length ||
            remainingReinforcement.length !=
                position.pendingReinforcementBoardIds.length ||
            remainingNewKeys.length != position.pendingNewBoardKeys.length ||
            remainingReviewKeys.length !=
                position.pendingReviewBoardKeys.length ||
            remainingNearKeys.length !=
                position.pendingNearReviewBoardKeys.length ||
            remainingReinforcementKeys.length !=
                position.pendingReinforcementBoardKeys.length;
        if (!positionChanged) return position;
        changed = true;
        return position.copyWith(
          pendingNewBoardIds: remainingNew,
          pendingNewBoardKeys: remainingNewKeys,
          pendingReviewBoardIds: remainingReview,
          pendingReviewBoardKeys: remainingReviewKeys,
          pendingNearReviewBoardIds: remainingNear,
          pendingNearReviewBoardKeys: remainingNearKeys,
          pendingReinforcementBoardIds: remainingReinforcement,
          pendingReinforcementBoardKeys: remainingReinforcementKeys,
          nextNewScheduleDate: nextNewDate,
          nextReviewScheduleDate: nextReviewDate,
          nextNearReviewScheduleDate: nextNearDate,
          nextReinforcementScheduleDate: nextReinforcementDate,
          clearNextNewScheduleDate: nextNewDate == null,
          clearNextReviewScheduleDate: nextReviewDate == null,
          clearNextNearReviewScheduleDate: nextNearDate == null,
          clearNextReinforcementScheduleDate: nextReinforcementDate == null,
          lastRotatedBoardId: lastRotated,
          lastRotatedBoardKey: remainingReviewKeys.isEmpty
              ? position.pendingReviewRotationEndBoardKey
              : null,
          clearPendingReviewRotationEndBoardId:
              remainingReview.isEmpty && remainingReviewKeys.isEmpty,
        );
      }).toList();

      if (changed) {
        transaction.update(planRef, {
          'positions': updatedPositions.map((p) => p.toMap()).toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  Future<void> deactivateStudyPlan(String planId) async {
    await _db.collection('studyPlans').doc(planId).update({
      'isActive': false,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<List<StudyPlan>> getStudyPlanHistory(String studentUid) async {
    final snapshot = await _db
        .collection('studyPlans')
        .where('studentUid', isEqualTo: studentUid)
        .orderBy('createdAt', descending: true)
        .get();
    return snapshot.docs
        .map((doc) => StudyPlan.fromFirestore(doc.id, doc.data()))
        .toList();
  }

  // --- App Settings / Advice ---

  Future<String?> getAppAdvice() async {
    try {
      final doc = await _db.collection('settings').doc('general').get();
      if (doc.exists) {
        return doc.data()?['memorizationAdviceText'] as String?;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<void> updateAppAdvice(String adviceText) async {
    await _db.collection('settings').doc('general').set({
      'memorizationAdviceText': adviceText,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // ===== ADMIN STATISTICS =====

  Future<T?> _readAdminStatistic<T>(
    String name,
    List<String> errors,
    Future<T> Function() read,
  ) async {
    try {
      return await read();
    } catch (e) {
      errors.add(name);
      debugPrint('Error fetching admin statistic $name: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>> getAdminStatistics() async {
    final errors = <String>[];

    // Read users once. This also lets the helper and rushed-session metrics
    // follow the current relationship model without a second query.
    final usersSnap = await _readAdminStatistic(
      'users',
      errors,
      () => _db.collection('users').get(),
    );
    final userDocs =
        usersSnap?.docs ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    final userIds = userDocs.map((doc) => doc.id).toSet();

    // A helper is identified by the reverse users/{student}.assistants link;
    // retain legacy/public flags for older accounts until they are migrated.
    final helperIds = <String>{};
    for (final doc in userDocs) {
      final data = doc.data();
      if (data['isPublicAssistant'] == true) {
        helperIds.add(doc.id);
      }
      final assistants = data['assistants'];
      if (assistants is List) {
        for (final assistantId in assistants.whereType<String>()) {
          if (userIds.contains(assistantId)) helperIds.add(assistantId);
        }
      }
    }

    // Evaluation documents are stored under students/{uid}/evaluations. Use
    // the collection-group query when available, but fall back to those direct
    // paths because collection-group rules/indexes may not be present yet.
    List<QueryDocumentSnapshot<Map<String, dynamic>>> evaluationDocs = [];
    QuerySnapshot<Map<String, dynamic>>? groupDocs;
    try {
      groupDocs = await _db.collectionGroup('evaluations').get();
    } catch (e) {
      // This expected fallback must not itself mark the metric as failed.
      debugPrint(
        'Collection-group evaluations unavailable; using direct paths: $e',
      );
    }
    if (groupDocs != null) {
      evaluationDocs = groupDocs.docs;
    } else {
      for (final uid in userIds) {
        final directDocs = await _readAdminStatistic(
          'evaluations/$uid',
          errors,
          () => _db
              .collection('students')
              .doc(uid)
              .collection('evaluations')
              .get(),
        );
        if (directDocs != null) evaluationDocs.addAll(directDocs.docs);
      }
    }

    int totalAudioCrowns = 0;
    int totalTextCrowns = 0;
    int totalPerfectBoards = 0;
    int totalReadCount = 0;
    int totalVocalReadCount = 0;
    int totalSilentReadCount = 0;
    for (final doc in evaluationDocs) {
      final data = doc.data();
      int count(String key) => (data[key] as num?)?.toInt() ?? 0;

      totalReadCount += count('readCount');
      totalVocalReadCount += count('vocalReadCount');
      totalSilentReadCount += count('silentReadCount');
      if (data['hasTadaburCrown'] == true) {
        final source = data['crownSource'];
        if (source == 'audio' || source == 'both') totalAudioCrowns++;
        if (source == 'text' || source == 'both' || source == null) {
          totalTextCrowns++;
        }
      }
      if (data['status'] == 'perfect' ||
          data['status'] == 'BoardStatus.perfect') {
        totalPerfectBoards++;
      }
    }

    final pendingRequestsSnap = await _readAdminStatistic(
      'pendingRequests',
      errors,
      () => _db
          .collection('studentRequests')
          .where('status', isEqualTo: 'pending')
          .get(),
    );
    final completedSessionsSnap = await _readAdminStatistic(
      'completedSessions',
      errors,
      () => _db
          .collection('sessions')
          .where('status', isEqualTo: 'completed')
          .get(),
    );

    int totalRushedSessions = 0;
    for (final doc in userDocs) {
      totalRushedSessions +=
          (doc.data()['rushedSessionsCount'] as num?)?.toInt() ?? 0;
    }

    return {
      'totalUsers': usersSnap?.docs.length ?? 0,
      'helpersCount': helperIds.length,
      'totalAudioCrowns': totalAudioCrowns,
      'totalTextCrowns': totalTextCrowns,
      'totalPerfectBoards': totalPerfectBoards,
      'totalEvaluations': evaluationDocs.length,
      'totalReadCount': totalReadCount,
      'totalVocalReadCount': totalVocalReadCount,
      'totalSilentReadCount': totalSilentReadCount,
      'pendingRequests': pendingRequestsSnap?.docs.length ?? 0,
      'completedSessions': completedSessionsSnap?.docs.length ?? 0,
      'totalRushedSessions': totalRushedSessions,
      '_errors': errors,
    };
  }

  // ===== ADMIN USER MANAGEMENT =====

  Future<List<AppUser>> searchUsers(String query) async {
    final lowerQuery = query.toLowerCase();

    try {
      if (lowerQuery.isEmpty) {
        final snap = await _db.collection('users').limit(50).get();
        return snap.docs
            .map((d) => AppUser.fromFirestore(d.id, d.data()))
            .toList();
      }

      // Firestore prefix search (only works well on a single field, we'll use username)
      // For a robust search across multiple fields (email, name), Algolia is required.
      // We will search by username prefix to save reads.
      final snap = await _db
          .collection('users')
          .orderBy('username')
          .startAt([lowerQuery])
          .endAt(['$lowerQuery\uf8ff'])
          .limit(20)
          .get();

      return snap.docs
          .map((d) => AppUser.fromFirestore(d.id, d.data()))
          .toList();
    } catch (e) {
      debugPrint('Error searching users: $e');
      return [];
    }
  }

  Future<void> updateUserRole(String uid, String newRole) async {
    try {
      final callable = FirebaseFunctions.instanceFor(
        region: 'us-central1',
      ).httpsCallable('setUserRole');
      final result = await callable.call({'uid': uid, 'role': newRole});
      if (result.data is! Map || result.data['success'] != true) {
        throw StateError(
          'The role update callable returned no success result.',
        );
      }
    } catch (e) {
      debugPrint('Error updating user role: $e');
      rethrow;
    }
  }

  // ===== GENERAL SETTINGS =====

  Stream<GeneralSettings> generalSettingsStream() {
    return _db.collection('settings').doc('general').snapshots().map((doc) {
      if (!doc.exists) return GeneralSettings.defaultSettings();
      return GeneralSettings.fromFirestore(doc.data());
    });
  }

  Future<GeneralSettings> getGeneralSettings() async {
    try {
      final doc = await _db.collection('settings').doc('general').get();
      if (!doc.exists) return GeneralSettings.defaultSettings();
      return GeneralSettings.fromFirestore(doc.data());
    } catch (e) {
      debugPrint('Error getting general settings: $e');
      return GeneralSettings.defaultSettings();
    }
  }

  Future<void> updateGeneralSettings(GeneralSettings settings) async {
    try {
      // Retired from the app, but older versions still read the stored links.
      final data = settings.toMap()
        ..remove('screenGuides')
        ..remove('appYoutubeChannelUrl');
      await _db
          .collection('settings')
          .doc('general')
          .set(data, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Error updating general settings: $e');
      rethrow;
    }
  }
  // ===== APPEALS =====

  Future<Appeal> submitAppeal(Appeal appeal) async {
    // Pre-lock appeals are only discoverable through the original query.
    final pending = await getPendingAppealForUser(appeal.studentUid);
    if (pending != null) return pending;

    final reason = appeal.reason.trim();
    if (reason.isEmpty || reason.runes.length > 1000) {
      throw ArgumentError('Invalid appeal reason');
    }
    final docRef = _db.collection('appeals').doc();
    final batch = _db.batch();
    batch.set(docRef, {
      'studentUid': appeal.studentUid,
      'studentName': appeal.studentName,
      'reason': reason,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.set(_db.collection('appealLocks').doc(appeal.studentUid), {
      'appealId': docRef.id,
    });
    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
      // Another device may have acquired the lock after our query.
      final winner = await getPendingAppealForUser(appeal.studentUid);
      if (winner == null) rethrow;
      return winner;
    }
    return Appeal(
      id: docRef.id,
      studentUid: appeal.studentUid,
      studentName: appeal.studentName,
      reason: reason,
      status: 'pending',
      createdAt: DateTime.now(),
    );
  }

  Future<Appeal?> getPendingAppealForUser(String studentUid) async {
    final snap = await _db
        .collection('appeals')
        .where('studentUid', isEqualTo: studentUid)
        .where('status', isEqualTo: 'pending')
        .limit(1)
        .get(const GetOptions(source: Source.server));

    if (snap.docs.isEmpty) return null;
    return Appeal.fromFirestore(snap.docs.first.id, snap.docs.first.data());
  }

  Stream<List<Appeal>> pendingAppealsStream() {
    return _db
        .collection('appeals')
        .where('status', isEqualTo: 'pending')
        .orderBy('createdAt', descending: false)
        .limit(50)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => Appeal.fromFirestore(doc.id, doc.data()))
              .toList(),
        );
  }

  Future<bool> resolveAppeal({
    required String appealId,
    required bool approve,
    required String adminUid,
  }) {
    final appealRef = _db.collection('appeals').doc(appealId);
    return _db.runTransaction<bool>((transaction) async {
      final data = (await transaction.get(appealRef)).data();
      if (data == null || data['status'] != 'pending') return false;
      if (approve) {
        final uid = data['studentUid'];
        if (uid is! String || uid.trim().isEmpty || uid.contains('/')) {
          throw StateError('Invalid appeal student');
        }
        transaction.update(_db.collection('users').doc(uid), {
          'isSuspended': false,
          'warningCount': 0,
        });
      }
      transaction.update(appealRef, {
        'status': approve ? 'approved' : 'rejected',
        'resolvedAt': FieldValue.serverTimestamp(),
        'resolvedBy': adminUid,
      });
      return true;
    });
  }
}
