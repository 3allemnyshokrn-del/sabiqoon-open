import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../models/competition.dart';
import '../models/board.dart';
import '../models/recitation_competition_launch_context.dart';
import '../models/tadabbur_competition_launch_context.dart';
import '../utils/env.dart';
import 'competition_completion_gateway.dart';
import 'competition_notification_gateway.dart';
import 'contended_transaction.dart';

typedef CompetitionHistoryCursor = ({Timestamp endDate, String id});
typedef CompetitionHistoryPage = ({
  List<Competition> competitions,
  CompetitionHistoryCursor? nextCursor,
});

Future<Object?> _callAndroidDemoFunctionsEmulator(
  String functionName,
  Map<String, dynamic> data,
) async {
  const localProjectId = 'demo-alsheikh-hifz';
  final app = Firebase.app();
  if (app.options.projectId != localProjectId) {
    throw StateError('رفض إرسال طلب محاكي الدوال لمشروع Firebase غير محلي.');
  }

  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    throw FirebaseFunctionsException(
      code: 'unauthenticated',
      message: 'يجب تسجيل الدخول قبل تنفيذ العملية.',
    );
  }
  final idToken = await user.getIdToken();
  if (idToken == null || idToken.isEmpty) {
    throw FirebaseFunctionsException(
      code: 'unauthenticated',
      message: 'تعذر الحصول على جلسة حساب الاختبار المحلي.',
    );
  }

  // Android's Functions plugin requests a Firebase Installations token before
  // calling even a local emulator. Demo options intentionally have no live API
  // key, so send the documented callable envelope straight to the fixed,
  // reverse-mapped local emulator instead of contacting a Firebase service.
  final response = await http
      .post(
        Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: 15001,
          path: '$localProjectId/us-central1/$functionName',
        ),
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode(<String, dynamic>{'data': data}),
      )
      .timeout(const Duration(seconds: 185));

  final decoded = jsonDecode(response.body);
  if (decoded is! Map<String, dynamic>) {
    throw FirebaseFunctionsException(
      code: 'internal',
      message: 'أعاد محاكي الدوال استجابة غير مفهومة.',
    );
  }
  final callError = decoded['error'];
  if (callError is Map) {
    final rawCode = callError['status']?.toString() ?? 'INTERNAL';
    throw FirebaseFunctionsException(
      code: rawCode.toLowerCase().replaceAll('_', '-'),
      message: callError['message']?.toString() ?? 'فشل تنفيذ الدالة المحلية.',
      details: callError['details'],
    );
  }
  if (response.statusCode < 200 ||
      response.statusCode >= 300 ||
      !decoded.containsKey('result')) {
    throw FirebaseFunctionsException(
      code: 'internal',
      message: 'تعذر إكمال الطلب على محاكي Firebase المحلي.',
      details: <String, Object?>{
        'httpStatus': response.statusCode,
        'response': response.body,
      },
    );
  }
  return decoded['result'];
}

Future<Object?> _callCompetitionCallable(
  String functionName,
  Map<String, dynamic> data,
) async {
  final useLocalAndroidCallable =
      Env.useFirebaseEmulators &&
      kDebugMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;
  if (useLocalAndroidCallable) {
    return _callAndroidDemoFunctionsEmulator(functionName, data);
  }

  final result = await FirebaseFunctions.instanceFor(
    region: 'us-central1',
  ).httpsCallable(functionName).call(data);
  return result.data;
}

class NoRecitationPagesRemaining implements Exception {
  final String message;
  const NoRecitationPagesRemaining([
    this.message = 'لا توجد صفحات متبقية في هذه المنافسة',
  ]);

  @override
  String toString() => message;
}

class NoTadabburPagesRemaining implements Exception {
  final String message;
  const NoTadabburPagesRemaining([
    this.message = 'أنجزت كل الصفحات المؤهلة في هذه المنافسة',
  ]);

  @override
  String toString() => message;
}

class _CompetitionProgressCycleMismatch implements Exception {
  const _CompetitionProgressCycleMismatch(this.cycleId);
  final String cycleId;
}

bool isCompetitionProgressReviewRequired(Object error) {
  return error is FirebaseFunctionsException &&
      error.code == 'failed-precondition' &&
      error.details is Map &&
      (error.details as Map)['reason'] == 'ambiguous_progress_cycle';
}

class CompetitionRankingNeedsReview implements Exception {
  const CompetitionRankingNeedsReview();

  @override
  String toString() => 'تحتاج بعض سجلات التقدم إلى مراجعة قبل اعتماد النتائج.';
}

class _TadabburManifestPageRef {
  final int pageNumber;
  final String boardDocId;
  final String docId;
  final Map<String, dynamic> data;

  const _TadabburManifestPageRef({
    required this.pageNumber,
    required this.boardDocId,
    required this.docId,
    required this.data,
  });
}

/// One session scan of a cycle manifest from a starting page.
///
/// The page list, cursor and exhausted flag live together so a launch only
/// ever advances the scan it started with; a reset swaps in a new object
/// instead of clearing state an in-flight launch is still writing.
class _TadabburManifestScan {
  _TadabburManifestScan(this.start);

  /// The page the manifest query started from; the scan holds every manifest
  /// page from here up to [cursor], so it serves any first open page >= it.
  final int start;
  final List<_TadabburManifestPageRef> pages = [];
  QueryDocumentSnapshot<Map<String, dynamic>>? cursor;
  bool exhausted = false;

  /// True while every query on this scan was served by the server.
  bool fromServer = true;
}

bool isRecitationCompetitionLaunchable({
  required Object? rawStatus,
  required bool hasStoredStatus,
  required DateTime? endDate,
  required DateTime now,
}) {
  if (endDate == null || now.isAfter(endDate)) return false;
  if (!hasStoredStatus || rawStatus == null) return true;
  return rawStatus is String && rawStatus == 'active';
}

class RecitationRequestTarget {
  final int pageToStart;
  final List<int> missingPages;
  const RecitationRequestTarget({
    required this.pageToStart,
    required this.missingPages,
  });
}

class CompetitionService {
  final FirebaseFirestore _db;
  final FirebaseAuth? _authOverride;
  final CompetitionCompletionGateway? _completionGatewayOverride;
  CompetitionCompletionGateway? _resolvedCompletionGateway;
  final CompetitionNotificationGateway? _notificationGatewayOverride;
  final Future<Object?> Function(String, Map<String, dynamic>)
  _competitionCreateCallable;
  CompetitionNotificationGateway? _resolvedNotificationGateway;
  final Map<String, _TadabburManifestScan> _tadabburManifestScans = {};

  CompetitionService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    CompetitionCompletionGateway? completionGateway,
    CompetitionNotificationGateway? notificationGateway,
    Future<Object?> Function(String, Map<String, dynamic>)? createCallable,
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _authOverride = auth,
       _completionGatewayOverride = completionGateway,
       _notificationGatewayOverride = notificationGateway,
       _competitionCreateCallable = createCallable ?? _callCompetitionCallable;

  /// Resolved lazily so normal direct completion never touches the Functions
  /// SDK; the callable gateway is created only on a rules-denied fallback.
  CompetitionCompletionGateway get _completionGateway =>
      _completionGatewayOverride ??
      (_resolvedCompletionGateway ??= FirebaseCompetitionCompletionGateway());

  CompetitionNotificationGateway get _notificationGateway =>
      _notificationGatewayOverride ??
      (_resolvedNotificationGateway ??=
          FirebaseCompetitionNotificationGateway());

  /// Returns the inclusive end-of-day for a competition duration.
  /// A one-day duration therefore starts and ends on the same calendar day.
  static DateTime inclusiveEndDate({
    required DateTime startDate,
    required int durationDays,
  }) {
    if (durationDays < 1) {
      throw ArgumentError.value(
        durationDays,
        'durationDays',
        'must be positive',
      );
    }
    return DateTime(startDate.year, startDate.month, startDate.day)
        .add(Duration(days: durationDays - 1))
        .add(const Duration(hours: 23, minutes: 59, seconds: 59));
  }

  /// The UTC Monday that starts the ISO week containing [date]. This broad
  /// server envelope covers every participant's local Friday solar window.
  static DateTime weeklyFridayStartDate(DateTime date) {
    final day = DateTime.utc(date.year, date.month, date.day);
    return day.subtract(Duration(days: day.weekday - DateTime.monday));
  }

  static String weeklyFridayCycleKey(DateTime date) {
    final monday = weeklyFridayStartDate(date);
    final thursday = monday.add(const Duration(days: 3));
    final isoYear = thursday.year;
    final jan4 = DateTime.utc(isoYear, 1, 4);
    final firstMonday = jan4.subtract(Duration(days: jan4.weekday - 1));
    final week = monday.difference(firstMonday).inDays ~/ 7 + 1;
    return '${isoYear.toString().padLeft(4, '0')}-W${week.toString().padLeft(2, '0')}';
  }

  /// Normalizes the requested roster and always keeps the creator first.
  static List<String> buildParticipantRoster({
    required String creatorId,
    Iterable<String> selectedIds = const <String>[],
  }) {
    final creator = creatorId.trim();
    if (creator.isEmpty) {
      throw ArgumentError.value(creatorId, 'creatorId', 'must not be empty');
    }
    final roster = <String>[creator];
    for (final rawId in selectedIds) {
      final id = rawId.trim();
      if (id.isNotEmpty && id != creator && !roster.contains(id)) {
        roster.add(id);
      }
    }
    return roster;
  }

  /// Admins may delete any competition; normal users may delete only theirs.
  static bool canDeleteCompetition({
    required bool isAdmin,
    required String? userId,
    required String creatorId,
  }) {
    if (isAdmin) return true;
    final uid = userId?.trim();
    return uid != null && uid.isNotEmpty && uid == creatorId;
  }

  static ({Board startBoard, int index, List<Board> sortedBoards})
  selectStartBoard({
    required List<Board> boards,
    required int startPage,
    required int endPage,
    required List<dynamic> rawCompletedPages,
  }) {
    if (startPage < 1 || endPage > 604 || startPage > endPage) {
      throw FormatException('مدى المنافسة غير صالح: $startPage..$endPage');
    }

    final sortedBoards = _filterAndSortBoards(boards, startPage, endPage);
    final completedPages = _normalizeCompletedPages(rawCompletedPages);

    final firstMissingIndex = sortedBoards.indexWhere(
      (board) => !completedPages.contains(board.pageNumber),
    );
    final index = firstMissingIndex >= 0
        ? firstMissingIndex
        : sortedBoards.length - 1;

    return (
      startBoard: sortedBoards[index],
      index: index,
      sortedBoards: List<Board>.unmodifiable(sortedBoards),
    );
  }

  static List<Board> buildPendingRecitationBoards({
    required List<Board> boards,
    required int startPage,
    required int endPage,
    required List<dynamic> rawCompletedPages,
  }) {
    if (startPage < 1 || endPage > 604 || startPage > endPage) {
      throw FormatException('مدى المنافسة غير صالح: $startPage..$endPage');
    }

    final sortedBoards = _filterAndSortBoards(boards, startPage, endPage);
    final completedPages = _normalizeCompletedPages(rawCompletedPages);

    final pending = sortedBoards
        .where((board) => !completedPages.contains(board.pageNumber))
        .toList();

    if (pending.isEmpty) {
      throw const NoRecitationPagesRemaining();
    }

    return List<Board>.unmodifiable(pending);
  }

  /// Builds a queue of uncompleted boards for a hifz competition.
  /// Returns null when no pending boards remain.
  static List<Board>? buildPendingHifzBoards({
    required List<Board> boards,
    required int startPage,
    required int endPage,
    required List<dynamic> rawCompletedPages,
  }) {
    if (startPage < 1 || endPage > 604 || startPage > endPage) {
      throw FormatException('مدى المنافسة غير صالح: $startPage..$endPage');
    }

    final sortedBoards = _filterAndSortBoards(boards, startPage, endPage);
    final completedPages = _normalizeCompletedPages(rawCompletedPages);

    final pending = sortedBoards
        .where((board) => !completedPages.contains(board.pageNumber))
        .toList();

    if (pending.isEmpty) return null;

    return List<Board>.unmodifiable(pending);
  }

  static List<Board> _filterAndSortBoards(
    List<Board> boards,
    int startPage,
    int endPage,
  ) {
    final filtered =
        boards
            .where(
              (board) =>
                  board.pageNumber != null &&
                  board.pageNumber! >= startPage &&
                  board.pageNumber! <= endPage,
            )
            .toList()
          ..sort((a, b) {
            final pageComparison = a.pageNumber!.compareTo(b.pageNumber!);
            return pageComparison != 0
                ? pageComparison
                : a.boardId.compareTo(b.boardId);
          });

    if (filtered.isEmpty) {
      throw FormatException('لا توجد صفحات صالحة في مدى المنافسة');
    }
    return filtered;
  }

  static Set<int> _normalizeCompletedPages(List<dynamic> rawCompletedPages) {
    final completedPages = <int>{};
    for (final value in rawCompletedPages) {
      if (value is int) {
        completedPages.add(value);
      } else if (value is num &&
          value.isFinite &&
          value.toDouble() == value.toInt().toDouble()) {
        completedPages.add(value.toInt());
      }
    }
    return completedPages;
  }

  // Mirrors the server's competition_progress_cycle policy. An unstamped
  // legacy row is usable only in the original, unrenewed competition cycle.
  static List<dynamic> _completedPagesInCurrentCycle(
    String competitionId,
    Map<String, dynamic> competition,
    Map<String, dynamic>? progress,
  ) {
    if (progress == null) return const [];
    final storedCycleId = competition['cycleId'];
    final activeCycleId = storedCycleId is String ? storedCycleId.trim() : null;
    final cycleId = activeCycleId == null || activeCycleId.isEmpty
        ? competitionId
        : activeCycleId;
    final progressCycleId = progress['cycleId'];
    if (progressCycleId == null || progressCycleId == '') {
      if (cycleId != competitionId ||
          (competition['cycleNumber'] != null &&
              competition['cycleNumber'] != 1)) {
        return const [];
      }
    } else if (progressCycleId != cycleId) {
      return const [];
    }
    final pages = progress['completedPages'];
    return pages is List ? pages : const [];
  }

  Future<RecitationCompetitionLaunchContext> resolveRecitationCompetitionStart({
    required String competitionId,
    required String studentId,
    bool serverFresh = false,
  }) => _resolvePageCompetitionStart(
    competitionId: competitionId,
    studentId: studentId,
    type: 'recitation',
    serverFresh: serverFresh,
  );

  Future<RecitationCompetitionLaunchContext> resolveHifzCompetitionStart({
    required String competitionId,
    required String studentId,
    bool serverFresh = false,
  }) => _resolvePageCompetitionStart(
    competitionId: competitionId,
    studentId: studentId,
    type: 'hifz',
    serverFresh: serverFresh,
  );

  Future<RecitationCompetitionLaunchContext> _resolvePageCompetitionStart({
    required String competitionId,
    required String studentId,
    required String type,
    required bool serverFresh,
  }) async {
    final cleanCompetitionId = competitionId.trim();
    final cleanStudentId = studentId.trim();
    if (cleanCompetitionId.isEmpty || cleanStudentId.isEmpty) {
      throw ArgumentError('competitionId and studentId must not be empty');
    }

    final competitionRef = _db
        .collection('competitions')
        .doc(cleanCompetitionId);
    final progressRef = competitionRef
        .collection('progress')
        .doc(cleanStudentId);
    // On an explicit refresh, read competition and progress from the same
    // server snapshot so a renewal cannot mix states between the two reads.
    final (competitionData, progressData) = serverFresh
        ? await _db.runTransaction((transaction) async {
            final competition = await transaction.get(competitionRef);
            final progress = await transaction.get(progressRef);
            return (
              competition.exists ? competition.data() : null,
              progress.exists ? progress.data() : null,
            );
          })
        : await Future.wait([competitionRef.get(), progressRef.get()]).then(
            (snapshots) => (
              snapshots.first.exists ? snapshots.first.data() : null,
              snapshots.last.exists ? snapshots.last.data() : null,
            ),
          );
    if (competitionData == null) {
      throw StateError('المنافسة غير موجودة');
    }
    if (competitionData['type'] != type) {
      throw StateError(
        type == 'hifz' ? 'هذه ليست منافسة حفظ' : 'هذه ليست منافسة تلاوة',
      );
    }

    final endDate = _strictDate(competitionData['endDate']);
    if (endDate == null) {
      throw const FormatException('تاريخ انتهاء المنافسة غير صالح');
    }
    if (competitionData['renewalState'] != null ||
        !isRecitationCompetitionLaunchable(
          rawStatus: competitionData['status'],
          hasStoredStatus: competitionData.containsKey('status'),
          endDate: endDate,
          now: DateTime.now(),
        )) {
      throw StateError('المنافسة غير نشطة');
    }

    final startPage = _strictIntegralInt(competitionData['startPage']);
    final endPage = _strictIntegralInt(competitionData['endPage']);
    if (startPage == null ||
        endPage == null ||
        startPage < 1 ||
        endPage > 604 ||
        startPage > endPage) {
      throw const FormatException('مدى صفحات المنافسة غير صالح');
    }

    final boardsSnapshot = await _db
        .collection('boards')
        .where('pageNumber', isGreaterThanOrEqualTo: startPage)
        .where('pageNumber', isLessThanOrEqualTo: endPage)
        .get();
    final boards = <Board>[];
    for (final doc in boardsSnapshot.docs) {
      try {
        boards.add(Board.fromFirestore(doc.id, doc.data()));
      } catch (_) {
        throw FormatException('بيانات الصفحة غير صالحة: ${doc.id}');
      }
    }

    final completedPages = _completedPagesInCurrentCycle(
      cleanCompetitionId,
      competitionData,
      progressData,
    );

    final pendingBoards = buildPendingRecitationBoards(
      boards: boards,
      startPage: startPage,
      endPage: endPage,
      rawCompletedPages: completedPages,
    );
    return RecitationCompetitionLaunchContext(
      competitionId: cleanCompetitionId,
      studentId: cleanStudentId,
      orderedBoards: pendingBoards,
      currentBoardIndex: 0,
    );
  }

  static Future<RecitationRequestTarget> resolveRecitationRequestTarget({
    required Competition comp,
    required String studentId,
    required FirebaseFirestore firestore,
  }) async {
    int pageToStart = comp.startPage;
    final missingPages = <int>[];

    try {
      final progressDoc = await firestore
          .collection('competitions')
          .doc(comp.id)
          .collection('progress')
          .doc(studentId)
          .get();

      if (progressDoc.exists) {
        final pData = progressDoc.data()!;
        final progressCycleId = (pData['cycleId'] as String?)?.trim();
        List<int> completedPages = [];
        List<int>? pendingPages;
        bool hasPendingRecitationPagesField = false;

        if (comp.cycleId.isEmpty ||
            progressCycleId == null ||
            progressCycleId.isEmpty ||
            progressCycleId == comp.cycleId) {
          completedPages = List<int>.from(pData['completedPages'] ?? []);
          if (pData.containsKey('pendingRecitationPages') &&
              pData['pendingRecitationPages'] is List) {
            hasPendingRecitationPagesField = true;
            pendingPages = List<int>.from(pData['pendingRecitationPages']);
          }
        }

        // Direct Ground Truth: Use pendingRecitationPages from progress doc when present
        if (hasPendingRecitationPagesField && pendingPages != null) {
          final uncompletedPending =
              pendingPages
                  .where(
                    (p) =>
                        !completedPages.contains(p) &&
                        p >= comp.startPage &&
                        p <= comp.endPage,
                  )
                  .toSet()
                  .toList()
                ..sort();
          missingPages.addAll(uncompletedPending);
        }

        int? maxCompleted;
        if (completedPages.isNotEmpty) {
          maxCompleted = completedPages.reduce((a, b) => a > b ? a : b);
          for (int p = comp.startPage; p < maxCompleted; p++) {
            if (!completedPages.contains(p)) {
              missingPages.add(p);
            }
          }
        }

        // Fallback strictly for legacy documents lacking the pendingRecitationPages field
        if (!hasPendingRecitationPagesField) {
          try {
            final lastSessionSnap = await firestore
                .collection('competitions')
                .doc(comp.id)
                .collection('sessions')
                .where('studentId', isEqualTo: studentId)
                .where('status', isEqualTo: 'completed')
                .orderBy('endedAt', descending: true)
                .limit(1)
                .get();
            if (lastSessionSnap.docs.isNotEmpty) {
              final lastData = lastSessionSnap.docs.first.data();
              final sessionCycleId = (lastData['cycleId'] as String?)?.trim();
              final isSessionCycleMatch =
                  comp.cycleId.isEmpty ||
                  sessionCycleId == null ||
                  sessionCycleId.isEmpty ||
                  sessionCycleId == comp.cycleId;

              if (isSessionCycleMatch) {
                final List<int> requestedPages = [];
                if (lastData['requiredPages'] is List) {
                  requestedPages.addAll(
                    List<int>.from(
                      lastData['requiredPages'],
                    ).where((p) => p >= comp.startPage && p <= comp.endPage),
                  );
                } else {
                  final sStart =
                      (lastData['startPage'] as num?)?.toInt() ??
                      comp.startPage;
                  final sEnd =
                      (lastData['endPage'] as num?)?.toInt() ?? comp.endPage;
                  final clampedStart = sStart < comp.startPage
                      ? comp.startPage
                      : sStart;
                  final clampedEnd = sEnd > comp.endPage ? comp.endPage : sEnd;
                  for (int p = clampedStart; p <= clampedEnd; p++) {
                    requestedPages.add(p);
                  }
                }

                final lastAccredited = List<int>.from(
                  lastData['completedPages'] as List? ?? [],
                );
                for (final p in requestedPages) {
                  if (!completedPages.contains(p) &&
                      !lastAccredited.contains(p)) {
                    missingPages.add(p);
                  }
                }
              }
            }
          } catch (_) {}
        }

        final uniqueMissing = missingPages.toSet().toList()..sort();
        missingPages
          ..clear()
          ..addAll(uniqueMissing);

        if (missingPages.isNotEmpty) {
          pageToStart = missingPages.first;
        } else if (maxCompleted != null) {
          if (maxCompleted >= comp.startPage && maxCompleted < comp.endPage) {
            pageToStart = maxCompleted + 1;
          } else if (maxCompleted == comp.endPage) {
            pageToStart = comp.endPage;
          }
        } else {
          pageToStart = comp.startPage;
        }
      }
    } catch (_) {}

    return RecitationRequestTarget(
      pageToStart: pageToStart,
      missingPages: missingPages,
    );
  }

  // 1. إنشاء منافسة جديدة والانضمام إليها تلقائياً
  Future<String> createCompetition({
    required String title,
    required String type, // "hifz" | "recitation" | "tadabbur"
    required String verificationType, // "designated" | "peer"
    String? designatedAssistantId,
    String? defaultVerificationRoute, // "assistants" | "peers"
    required int startPage,
    required int endPage,
    required DateTime startDate,
    required DateTime endDate,
    required String creatorId,
    required bool isAdmin,
    required bool isAssistant,
    bool isGlobal = true,
    bool autoExtend = false,
    int durationDays = 7,
    List<String>? participantIds,
    String? recurrenceType,
    String? recurrenceTimeZone,
    String? requestId,
    ValueChanged<int>? onExcludedParticipants,
  }) async {
    if (type == 'tadabbur') {
      final cleanRequestId = requestId?.trim() ?? '';
      if (!RegExp(r'^[A-Za-z0-9_-]{16,128}$').hasMatch(cleanRequestId)) {
        throw ArgumentError.value(
          requestId,
          'requestId',
          'A stable Tadabbur request id is required.',
        );
      }
      final requestData = <String, dynamic>{
        'title': title.trim(),
        'startPage': startPage,
        'endPage': endPage,
        'startDateMillis': startDate.millisecondsSinceEpoch,
        'endDateMillis': endDate.millisecondsSinceEpoch,
        'durationDays': durationDays,
        'isGlobal': isGlobal,
        'participantIds': participantIds ?? const <String>[],
        'requestId': cleanRequestId,
      };
      final data = await _competitionCreateCallable(
        'createTadabburCompetition',
        requestData,
      );
      if (data is! Map ||
          data['success'] != true ||
          data['competitionId'] is! String ||
          (data['competitionId'] as String).trim().isEmpty) {
        throw StateError('تعذر تأكيد إنشاء منافسة التدبر من الخادم');
      }
      final excludedCount = data['excludedCount'];
      if (excludedCount is int) onExcludedParticipants?.call(excludedCount);
      return (data['competitionId'] as String).trim();
    }

    if (type != 'hifz' && type != 'recitation') {
      throw ArgumentError.value(type, 'type', 'Unsupported competition type.');
    }
    // Automatic weekly renewal was cancelled (owner decision 2026-12-11):
    // a weekly contest is a new competition each Friday. Existing weekly
    // competitions stay readable; new ones cannot be created.
    if (recurrenceType == 'weekly_friday') {
      throw Exception(
        'التجديد الأسبوعي التلقائي أُلغي؛ أنشئ منافسة جديدة لكل أسبوع',
      );
    }

    if (creatorId.trim().isEmpty) {
      throw Exception('يجب تسجيل الدخول لإنشاء المنافسات');
    }

    final participantList = buildParticipantRoster(
      creatorId: creatorId,
      selectedIds: participantIds ?? const <String>[],
    );
    if (participantList.length > 400) {
      throw StateError('الحد الأقصى للمنافسة هو 400 مشارك');
    }
    if (!isAdmin || !isGlobal) {
      final createRequestId =
          requestId?.trim() ?? _db.collection('competitions').doc().id;
      final data = await _competitionCreateCallable(
        'createPrivateCompetition',
        <String, dynamic>{
          'title': title.trim(),
          'type': type,
          'verificationType': verificationType,
          'designatedAssistantId': designatedAssistantId,
          'defaultVerificationRoute': defaultVerificationRoute,
          'startPage': startPage,
          'endPage': endPage,
          'startDateMillis': startDate.millisecondsSinceEpoch,
          'endDateMillis': endDate.millisecondsSinceEpoch,
          'durationDays': durationDays,
          'participantIds': participantList.skip(1).toList(),
          'requestId': createRequestId,
        },
      );
      if (data is! Map ||
          data['success'] != true ||
          data['competitionId'] is! String ||
          (data['competitionId'] as String).trim().isEmpty) {
        throw StateError('تعذر تأكيد إنشاء المنافسة من الخادم');
      }
      final excludedCount = data['excludedCount'];
      if (excludedCount is int) onExcludedParticipants?.call(excludedCount);
      return (data['competitionId'] as String).trim();
    }
    final compRef = _db.collection('competitions').doc();
    final effectiveStartDate = startDate;
    final effectiveEndDate = endDate;
    final initialCycleId = compRef.id;
    final effectiveVerificationType = (verificationType == 'peers')
        ? 'peer'
        : verificationType;
    final competition = Competition(
      id: compRef.id,
      title: title,
      creatorId: creatorId,
      creatorRole: isAdmin ? 'admin' : (isAssistant ? 'assistant' : 'student'),
      type: type,
      verificationType: effectiveVerificationType,
      designatedAssistantId: designatedAssistantId,
      defaultVerificationRoute: defaultVerificationRoute,
      startPage: startPage,
      endPage: endPage,
      startDate: effectiveStartDate,
      endDate: effectiveEndDate,
      participantsCount: participantList.length,
      participants: participantList,
      isGlobal: isAdmin && isGlobal,
      autoExtend: false,
      durationDays: durationDays,
      recurrenceType: recurrenceType,
      recurrenceTimeZone: recurrenceTimeZone,
      cycleId: initialCycleId,
    );

    final batch = _db.batch();
    batch.set(compRef, competition.toFirestore());

    // إنشاء مستند تقدم مستقل لكل مشارك، مع ضم المنشئ دائمًا.
    for (var i = 0; i < participantList.length; i++) {
      final studentId = participantList[i];
      final progressRef = compRef.collection('progress').doc(studentId);
      final progress = CompetitionProgress(
        studentId: studentId,
        completedPages: const [],
        progressPercent: 0.0,
        lastUpdated: DateTime.now(),
        rank: i + 1,
      );
      batch.set(progressRef, {
        ...progress.toFirestore(),
        'studentId': studentId,
        'rankScore': 0.0,
        'completedCount': 0,
        'rankTieAt': FieldValue.serverTimestamp(),
        'cycleId': competition.cycleId,
      });
    }

    await batch.commit();
    return compRef.id;
  }

  Future<Map<String, dynamic>> beginTadabburCompetitionPage({
    required String competitionId,
    required String cycleId,
    required int pageNumber,
  }) async {
    final data = await _callCompetitionCallable(
      'beginTadabburCompetitionPage',
      <String, dynamic>{
        'competitionId': competitionId,
        'cycleId': cycleId,
        'pageNumber': pageNumber,
      },
    );
    if (data is! Map) {
      throw StateError('استجابة بدء محاولة التدبر غير صالحة');
    }
    return Map<String, dynamic>.from(data);
  }

  /// Resolves the first unfinished eligible page by scanning from the
  /// smallest unfinished page in the competition range.
  ///
  /// This reads only the current competition, the member's own progress, the
  /// cycle, and manifest chunks until the next unfinished page is found. It
  /// never scans other competitions or participants. The server revalidates
  /// membership, cycle, timing, and manifest when the member answers.
  Future<TadabburCompetitionLaunchContext> resolveTadabburCompetitionStart({
    required String competitionId,
    required String studentId,
    bool serverFresh = false,
  }) async {
    const manifestPageSize = 32;
    final cleanUserId = studentId.trim();
    final authUid =
        (_authOverride ?? FirebaseAuth.instance).currentUser?.uid.trim() ?? '';
    if (cleanUserId.isEmpty || cleanUserId != authUid) {
      throw StateError('تعذر مطابقة حسابك الحالي');
    }

    final competitionRef = _db.collection('competitions').doc(competitionId);
    final progressRef = competitionRef.collection('progress').doc(cleanUserId);

    Future<
      (
        Competition,
        Map<String, dynamic>,
        DocumentSnapshot<Map<String, dynamic>>,
        DocumentSnapshot<Map<String, dynamic>>,
      )
    >
    readLaunchState(
      Future<DocumentSnapshot<Map<String, dynamic>>> Function(
        DocumentReference<Map<String, dynamic>>,
      )
      read,
    ) async {
      final snapshot = await read(competitionRef);
      if (!snapshot.exists) throw StateError('المنافسة غير موجودة');
      final data = snapshot.data()!;
      final competition = Competition.fromFirestore(snapshot.id, data);
      final now = DateTime.now();
      if (competition.type != 'tadabbur' ||
          competition.status != 'active' ||
          competition.isRenewing ||
          now.isBefore(competition.startDate) ||
          now.isAfter(competition.endDate) ||
          !competition.participants.contains(cleanUserId)) {
        throw StateError('لا يمكن بدء التدبر في هذه المنافسة الآن');
      }
      final cycle = await read(
        competitionRef.collection('tadabburCycles').doc(competition.cycleId),
      );
      final progress = await read(progressRef);
      return (competition, data, cycle, progress);
    }

    final (
      competition,
      competitionData,
      cycleSnapshot,
      progressSnapshot,
    ) = serverFresh
        ? await _db.runTransaction(
            (transaction) => readLaunchState(transaction.get),
          )
        : await readLaunchState((ref) => ref.get());
    final cycleRef = competitionRef
        .collection('tadabburCycles')
        .doc(competition.cycleId);
    if (!cycleSnapshot.exists || !progressSnapshot.exists) {
      throw StateError('بيانات دورة التدبر أو تقدمك غير مكتملة');
    }

    final cycleData = cycleSnapshot.data()!;
    final progressData = progressSnapshot.data()!;
    final totalEligiblePages = (cycleData['totalEligiblePages'] as num?)
        ?.toInt();
    final progressCycleId = (progressData['cycleId'] as String?)?.trim();
    if (competitionData['manifestState'] != 'ready' ||
        cycleData['status'] != 'ready' ||
        cycleData['manifestHash'] != competitionData['manifestHash'] ||
        totalEligiblePages == null ||
        totalEligiblePages < 1 ||
        progressCycleId != competition.cycleId) {
      throw StateError('قائمة صفحات المنافسة غير جاهزة أو لا تطابق دورتها');
    }

    final rawCompleted = progressData['completedPages'];
    final completedPages = rawCompleted is List
        ? _normalizeCompletedPages(rawCompleted)
        : <int>{};
    int? firstOpen;
    for (
      var page = competition.startPage;
      page <= competition.endPage;
      page++
    ) {
      if (!completedPages.contains(page)) {
        firstOpen = page;
        break;
      }
    }
    if (firstOpen == null) throw const NoTadabburPagesRemaining();
    final openFrom = firstOpen;

    final manifest = cycleRef.collection('manifest');
    final cacheKey = '${competition.id}:${competition.cycleId}';
    _TadabburManifestPageRef? pick(_TadabburManifestScan scan) =>
        scan.pages.cast<_TadabburManifestPageRef?>().firstWhere(
          (page) =>
              page != null &&
              page.pageNumber >= openFrom &&
              page.pageNumber <= competition.endPage &&
              !completedPages.contains(page.pageNumber),
          orElse: () => null,
        );
    // A scan that started after the first open page could skip it: drop it.
    var sharedScan = _tadabburManifestScans[cacheKey];
    if (sharedScan != null && sharedScan.start > openFrom) {
      _tadabburManifestScans.remove(cacheKey);
      sharedScan = null;
    }
    // A candidate in the shared scan needs no query; a server-fresh launch
    // confirms it below with the former direct read of manifest/{page}.
    // A server-fresh launch trusts only a scan built from server snapshots.
    final cachedCandidate =
        sharedScan == null || (serverFresh && !sharedScan.fromServer)
        ? null
        : pick(sharedScan);
    // With no candidate, resume the shared scan's cursor only while the first
    // open page lies inside what it covers (pages before it are then absent
    // from the manifest). A server-fresh launch resumes only a scan built
    // from the server, in a private copy, so no cache-sourced launch can
    // advance or exhaust it. Otherwise start a new scan at the first open page.
    final coveredTo = sharedScan == null || sharedScan.pages.isEmpty
        ? null
        : sharedScan.pages
              .map((page) => page.pageNumber)
              .reduce((a, b) => a > b ? a : b);
    // An exhausted scan already covers every page from its start onwards.
    final canResume =
        sharedScan != null &&
        (!serverFresh || sharedScan.fromServer) &&
        (sharedScan.exhausted || (coveredTo != null && coveredTo >= openFrom));
    final _TadabburManifestScan scan;
    if (cachedCandidate != null) {
      scan = sharedScan!;
    } else if (canResume) {
      scan = serverFresh
          ? (_TadabburManifestScan(sharedScan.start)
              ..pages.addAll(sharedScan.pages)
              ..cursor = sharedScan.cursor
              ..exhausted = sharedScan.exhausted
              ..fromServer = true)
          : sharedScan;
    } else {
      scan = _TadabburManifestScan(openFrom);
      if (!serverFresh) _tadabburManifestScans[cacheKey] = scan;
    }
    final scanStart = scan.start;
    final pageRefs = scan.pages;
    _TadabburManifestPageRef? selectedPageRef = cachedCandidate;
    while (selectedPageRef == null) {
      selectedPageRef = pick(scan);
      if (selectedPageRef != null || scan.exhausted) {
        break;
      }

      Query<Map<String, dynamic>> query = manifest
          .where('pageNumber', isGreaterThanOrEqualTo: scanStart)
          // Exclusive bound: stored numbers are truncated below, as before.
          .where('pageNumber', isLessThan: competition.endPage + 1)
          .orderBy('pageNumber')
          .limit(manifestPageSize);
      final cursor = scan.cursor;
      if (cursor != null) query = query.startAfterDocument(cursor);
      final pageSnapshot = serverFresh
          ? await query.get(const GetOptions(source: Source.server))
          : await query.get();
      // Before any exit: an empty cache answer must not count as the server's.
      if (pageSnapshot.metadata.isFromCache) scan.fromServer = false;
      if (pageSnapshot.docs.isEmpty) {
        scan.exhausted = true;
        break;
      }
      for (final document in pageSnapshot.docs) {
        final data = Map<String, dynamic>.from(document.data());
        final pageNumber = (data['pageNumber'] as num?)?.toInt();
        final boardDocId = (data['boardDocId'] as String?)?.trim() ?? '';
        if (pageNumber != null &&
            pageNumber >= scanStart &&
            pageNumber <= competition.endPage &&
            boardDocId.isNotEmpty) {
          // Index the whole batch: the cursor below moves past its last doc,
          // so a reused cache must already hold every page before it.
          pageRefs.add(
            _TadabburManifestPageRef(
              pageNumber: pageNumber,
              boardDocId: boardDocId,
              docId: document.id,
              data: data,
            ),
          );
        }
      }
      scan.cursor = pageSnapshot.docs.last;
      if (pageSnapshot.docs.length < manifestPageSize) {
        scan.exhausted = true;
      }
    }

    if (serverFresh && cachedCandidate == null && scan.fromServer) {
      _tadabburManifestScans[cacheKey] = scan;
    }
    final selectedRef = selectedPageRef;
    if (selectedRef == null) throw const NoTadabburPagesRemaining();
    final pageNumber = selectedRef.pageNumber;
    final boardRef = _db.collection('boards').doc(selectedRef.boardDocId);
    // The server starts attempts from manifest/{pageNumber}. A cached
    // candidate, or a query hit filed under another id, is confirmed with the
    // former direct read of that doc, alongside the board read.
    final readManifestPage =
        (serverFresh && cachedCandidate != null) ||
        selectedRef.docId != '$pageNumber';
    final options = serverFresh
        ? const GetOptions(source: Source.server)
        : const GetOptions();
    final reads = await Future.wait([
      boardRef.get(options),
      if (readManifestPage) manifest.doc('$pageNumber').get(options),
    ]);
    final boardSnapshot = reads[0];
    var selectedPage = selectedRef.data;
    if (readManifestPage) {
      final manifestPageSnapshot = reads[1];
      if (!manifestPageSnapshot.exists) {
        throw StateError('صفحة التدبر المثبتة غير موجودة');
      }
      selectedPage = manifestPageSnapshot.data()!;
    }
    final boardDocId = (selectedPage['boardDocId'] as String?)?.trim() ?? '';
    if (boardDocId != selectedRef.boardDocId) {
      throw StateError('مرجع صفحة التدبر لا يطابق فهرس الدورة');
    }
    final rawQuestions = selectedPage['questions'];
    if (boardDocId.isEmpty || rawQuestions is! List || rawQuestions.isEmpty) {
      throw StateError('بيانات الصفحة المؤهلة غير مكتملة');
    }
    if (!boardSnapshot.exists) throw StateError('تعذر تحميل صفحة المصحف');
    final boardData = Map<String, dynamic>.from(boardSnapshot.data()!);
    final boardPageNumber =
        (boardData['pageNumber'] as num?)?.toInt() ??
        (boardData['boardId'] as num?)?.toInt();
    if (boardPageNumber != pageNumber) {
      throw StateError('صفحة المصحف لا تطابق الصفحة المثبتة للمنافسة');
    }

    final frozenQuestions = rawQuestions
        .map((rawQuestion) {
          if (rawQuestion is! Map) {
            throw StateError('سؤال التدبر في manifest غير صالح');
          }
          return <String, dynamic>{
            ...Map<String, dynamic>.from(rawQuestion),
            // The client never evaluates this placeholder; answers go to Functions.
            'correctIndex': 0,
          };
        })
        .toList(growable: false);
    boardData['tadabburText'] = selectedPage['tadabburText'];
    boardData['questions'] = frozenQuestions;
    boardData['tadabburQuestions'] = frozenQuestions;
    final board = Board.fromFirestore(boardSnapshot.id, boardData);

    return TadabburCompetitionLaunchContext(
      competitionId: competition.id,
      cycleId: competition.cycleId,
      pageNumber: pageNumber,
      board: board,
      explanationAudioUrl: selectedPage['explanationAudioUrl'] as String?,
      completedCount: completedPages.length,
      totalEligiblePages: totalEligiblePages,
      startDate: competition.startDate,
      durationDays: competition.durationDays,
    );
  }

  /// Submits every choice of one page; the server grades the page once.
  Future<Map<String, dynamic>> submitTadabburCompetitionPage({
    required String competitionId,
    required String cycleId,
    required int pageNumber,
    required String attemptId,
    required Map<String, int> answers,
  }) async {
    final data = await _competitionCreateCallable(
      'submitTadabburCompetitionPage',
      <String, dynamic>{
        'competitionId': competitionId,
        'cycleId': cycleId,
        'pageNumber': pageNumber,
        'attemptId': attemptId,
        'answers': answers,
      },
    );
    if (data is! Map) {
      throw StateError('استجابة تسليم صفحة التدبر غير صالحة');
    }
    return Map<String, dynamic>.from(data);
  }

  Future<int> getActiveCompetitionsCount(String creatorId) async {
    final snap = await _db
        .collection('competitions')
        .where('creatorId', isEqualTo: creatorId)
        .where('status', isEqualTo: 'active')
        .get();
    return snap.docs.length;
  }

  // 2. الانضمام إلى منافسة موجودة
  Future<void> joinCompetition({
    required String competitionId,
    required String studentId,
  }) async {
    final compRef = _db.collection('competitions').doc(competitionId);
    var seenMembers = <String>[];

    // Everyone joining writes the same document: see runContendedTransaction.
    await runContendedTransaction<void>(_db, (transaction) async {
      final compSnap = await transaction.get(compRef);
      if (!compSnap.exists) {
        throw Exception('المنافسة غير موجودة');
      }

      final data = compSnap.data()!;
      final cycleId = data['cycleId'] as String? ?? competitionId;
      final participants = List<String>.from(data['participants'] ?? []);
      seenMembers = List.of(participants);

      if (participants.contains(studentId)) {
        return; // مشترك بالفعل
      }
      if (participants.length >= 400) {
        throw StateError('اكتمل عدد المشاركين في هذه المنافسة (400 مشارك)');
      }

      participants.add(studentId);
      final count = participants.length;

      transaction.update(compRef, {
        'participants': participants,
        'participantsCount': count,
      });

      final progressRef = compRef.collection('progress').doc(studentId);
      final progress = CompetitionProgress(
        studentId: studentId,
        completedPages: const [],
        progressPercent: 0.0,
        lastUpdated: DateTime.now(),
        rank: count, // مبدئياً الترتيب الأخير
      );

      transaction.set(progressRef, {
        ...progress.toFirestore(),
        'studentId': studentId,
        'rankScore': 0.0,
        'completedCount': 0,
        'rankTieAt': FieldValue.serverTimestamp(),
        'cycleId': cycleId,
      });
    }, contended: () async {
      final now = await compRef.get(const GetOptions(source: Source.server));
      final members = List<String>.from(now.data()?['participants'] ?? []);
      return !listEquals(members, seenMembers);
    });

    // No rank fan-out here. The new participant is seeded at the last rank
    // inside the transaction above; rewriting every participant's rank after
    // a committed join would let a permission failure turn a successful
    // membership into a reported join error.
  }

  List<Query<Map<String, dynamic>>> _competitionCatalogScopes(
    String userId,
    List<String> assistantIds, {
    required bool isAdmin,
  }) {
    final competitions = _db.collection('competitions');
    if (isAdmin) return [competitions];

    final creators = {userId, ...assistantIds}.toList();
    return [
      competitions.where('isGlobal', isEqualTo: true),
      for (var offset = 0; offset < creators.length; offset += 10)
        competitions.where(
          'creatorId',
          whereIn: creators.skip(offset).take(10).toList(),
        ),
    ];
  }

  Stream<List<Competition>> getCompetitionsStream(
    String userId, {
    required List<String> assistantIds,
    required bool isAdmin,
  }) {
    final scopes = _competitionCatalogScopes(
      userId,
      assistantIds,
      isAdmin: isAdmin,
    );
    return Stream.multi((controller) {
      final results = <int, List<Competition>>{};
      final subscriptions = [
        for (final (index, scope) in scopes.indexed)
          scope
              .orderBy('endDate', descending: true)
              .limit(50)
              .snapshots()
              .map(
                (snapshot) => snapshot.docs
                    .map((doc) => Competition.fromFirestore(doc.id, doc.data()))
                    .toList(),
              )
              .listen((competitions) {
                results[index] = competitions;
                if (results.length != scopes.length) return;
                final merged = {
                  for (final result in results.values)
                    for (final competition in result)
                      competition.id: competition,
                }.values.toList();
                merged.sort((a, b) {
                  final byEnd = b.endDate.compareTo(a.endDate);
                  return byEnd == 0 ? b.id.compareTo(a.id) : byEnd;
                });
                controller.add(merged);
              }, onError: controller.addError),
      ];
      controller.onCancel = () => Future.wait(
        subscriptions.map((subscription) => subscription.cancel()),
      );
    });
  }

  // 4. جلب مجرى منافسات مستخدم معين
  Stream<List<Competition>> getUserCompetitionsStream(String userId) {
    return _db
        .collection('competitions')
        .where('participants', arrayContains: userId)
        .where('endDate', isGreaterThanOrEqualTo: Timestamp.now())
        .orderBy('endDate')
        .limit(50)
        .snapshots()
        .map((snapshot) {
          final now = DateTime.now();
          return snapshot.docs
              .map((doc) => Competition.fromFirestore(doc.id, doc.data()))
              .where(
                (competition) =>
                    competition.status == 'active' &&
                    !competition.endDate.isBefore(now),
              )
              .toList();
        });
  }

  Future<CompetitionHistoryPage> loadCompetitionHistory(
    String userId, {
    required List<String> assistantIds,
    required bool isAdmin,
    required bool membershipsOnly,
    required DateTime before,
    CompetitionHistoryCursor? after,
  }) async {
    const pageSize = 20;
    final membership = _db
        .collection('competitions')
        .where('participants', arrayContains: userId);
    final scopes = membershipsOnly
        ? [membership]
        : [
            ..._competitionCatalogScopes(
              userId,
              assistantIds,
              isAdmin: isAdmin,
            ),
            if (!isAdmin) membership,
          ];
    final snapshots = await Future.wait(
      scopes.map((scope) {
        var query = scope
            .where('endDate', isLessThan: Timestamp.fromDate(before))
            .orderBy('endDate', descending: true)
            .orderBy(FieldPath.documentId, descending: true)
            .limit(pageSize + 1);
        if (after != null) query = query.startAfter([after.endDate, after.id]);
        return query.get();
      }),
    );
    final documents = {
      for (final snapshot in snapshots)
        for (final doc in snapshot.docs) doc.id: doc,
    }.values.toList();
    documents.sort((a, b) {
      final byEnd = (b.data()['endDate'] as Timestamp).compareTo(
        a.data()['endDate'] as Timestamp,
      );
      return byEnd == 0 ? b.id.compareTo(a.id) : byEnd;
    });

    final page = documents.take(pageSize).toList();
    return (
      competitions: [
        for (final doc in page) Competition.fromFirestore(doc.id, doc.data()),
      ],
      nextCursor: documents.length > pageSize
          ? (
              endDate: page.last.data()['endDate'] as Timestamp,
              id: page.last.id,
            )
          : null,
    );
  }

  // 5. جلب مجرى تقدم المشتركين في المنافسة (لوحة الصدارة)
  Stream<List<CompetitionProgress>> getLeaderboardStream(String competitionId) {
    final competitionRef = _db.collection('competitions').doc(competitionId);
    return competitionRef.snapshots().asyncExpand((competitionSnapshot) {
      if (!competitionSnapshot.exists) {
        return Stream.value(const <CompetitionProgress>[]);
      }
      final cycleId =
          (competitionSnapshot.data()?['cycleId'] as String?) ?? competitionId;
      return competitionRef
          .collection('progress')
          .where('cycleId', isEqualTo: cycleId)
          .orderBy('rankScore', descending: true)
          .orderBy('completedCount', descending: true)
          .orderBy('rankTieAt')
          .snapshots()
          .map(
            (snapshot) => snapshot.docs
                .map(
                  (doc) =>
                      CompetitionProgress.fromFirestore(doc.id, doc.data()),
                )
                .toList(),
          );
    });
  }

  // 6. طلب جلسة تسميع للمنافسة
  Future<String> requestSession({
    required String competitionId,
    required String studentId,
    required int startPage,
    required int endPage,
    List<int>? requiredPages,
    String? verificationRoute, // "assistants" | "peers" for new-route sessions
    String? targetAssistantUid, // Optional: specific assistant UID
    String? targetPeerUid, // Optional: specific peer/competitor UID
  }) async {
    final sessionRef = _db
        .collection('competitions')
        .doc(competitionId)
        .collection('sessions')
        .doc();

    // Build session data
    final Map<String, dynamic> sessionData = {
      'studentId': studentId,
      'verifierId': '',
      'isPeerSession': false,
      'status': 'pending',
      'requestedAt': FieldValue.serverTimestamp(),
      'startPage': startPage,
      'endPage': endPage,
      'mistakes': {},
      'studentJoinTrackingEnabled': true,
    };
    if (requiredPages != null) {
      sessionData['requiredPages'] = requiredPages;
    }
    final cleanTargetAssistant = targetAssistantUid?.trim();
    if (cleanTargetAssistant != null && cleanTargetAssistant.isNotEmpty) {
      sessionData['targetAssistantUid'] = cleanTargetAssistant;
    }
    final cleanTargetPeer = targetPeerUid?.trim();
    if (cleanTargetPeer != null && cleanTargetPeer.isNotEmpty) {
      sessionData['targetPeerUid'] = cleanTargetPeer;
    }

    // جلب معلومات المنافسة لتحديد مسار التوجيه
    final compDoc = await _db
        .collection('competitions')
        .doc(competitionId)
        .get();
    if (!compDoc.exists) {
      throw StateError('المنافسة غير موجودة');
    }
    final compData = compDoc.data()!;
    final type = compData['type'];
    if (type == 'recitation' || type == 'hifz') {
      sessionData['competitionType'] = type;
    }
    final activeCycleId = (compData['cycleId'] as String?)?.trim();
    if (activeCycleId != null && activeCycleId.isNotEmpty) {
      // Bind the session to the cycle it was requested in. Completion can
      // then reject a stale session after an automatic renewal.
      sessionData['cycleId'] = activeCycleId;
    }
    final compDefaultRoute = compData['defaultVerificationRoute'] as String?;
    final hasDefaultRoute = compDefaultRoute != null;

    if (hasDefaultRoute) {
      // New-route session: verificationRoute is required
      if (verificationRoute == null ||
          !['assistants', 'peers'].contains(verificationRoute)) {
        throw ArgumentError('يجب تحديد مسار التوجيه للتحديثات الجديدة');
      }
      sessionData['verificationRoute'] = verificationRoute;
    }

    final rawTitle = compData['title'];
    final normalizedTitle = Competition.normalizeDisplayTitle(
      rawTitle is String ? rawTitle : null,
    );
    final title = normalizedTitle.isEmpty ? 'منافسة' : normalizedTitle;

    final studentProfileDoc = await _db
        .collection('publicProfiles')
        .doc(studentId)
        .get();
    final studentName =
        studentProfileDoc.data()?['fullName'] ??
        studentProfileDoc.data()?['username'] ??
        'مشارك';

    final participants = List<String>.from(compData['participants'] ?? []);
    // assistants is private: read the student's own users doc (allowed by rules).
    final studentDoc = await _db.collection('users').doc(studentId).get();
    final assistants = List<String>.from(
      studentDoc.data()?['assistants'] ?? [],
    );
    final hasAssistantTarget =
        cleanTargetAssistant != null && cleanTargetAssistant.isNotEmpty;
    final hasPeerTarget = cleanTargetPeer != null && cleanTargetPeer.isNotEmpty;
    if (!participants.contains(studentId)) {
      throw StateError('لا يمكن إرسال الطلب: لم تعد مشاركاً في هذه المنافسة');
    }
    if (hasAssistantTarget && hasPeerTarget) {
      throw ArgumentError('يجب اختيار مستلم من فئة واحدة فقط');
    }
    if (!hasDefaultRoute && (hasAssistantTarget || hasPeerTarget)) {
      throw ArgumentError(
        'هذه المنافسة القديمة تستخدم طريقة التسميع المعتمدة لها',
      );
    }
    if (hasDefaultRoute) {
      if (verificationRoute == 'assistants') {
        if (hasPeerTarget) {
          throw ArgumentError('المستلم لا يطابق فئة المساعدين');
        }
        if (hasAssistantTarget &&
            (cleanTargetAssistant == studentId ||
                !assistants.contains(cleanTargetAssistant))) {
          throw StateError(
            'المساعد المحدد لم يعد مرتبطاً بك. اختر مساعداً آخر',
          );
        }
      } else {
        if (hasAssistantTarget) {
          throw ArgumentError('المستلم لا يطابق فئة المتنافسين');
        }
        if (hasPeerTarget &&
            (cleanTargetPeer == studentId ||
                !participants.contains(cleanTargetPeer))) {
          throw StateError('المتنافس المحدد لم يعد مشاركاً في المنافسة');
        }
      }
    }

    List<String> targetUids = [];
    if (hasDefaultRoute) {
      // New-route: route-based notification targeting
      if (verificationRoute == 'assistants') {
        if (cleanTargetAssistant != null && cleanTargetAssistant.isNotEmpty) {
          targetUids = [cleanTargetAssistant];
        } else {
          targetUids = assistants.where((id) => id != studentId).toList();
        }
      } else {
        // verificationRoute == 'peers'
        if (cleanTargetPeer != null && cleanTargetPeer.isNotEmpty) {
          targetUids = [cleanTargetPeer];
        } else {
          targetUids = participants.where((id) => id != studentId).toList();
        }
      }
    } else {
      // Legacy: use verificationType
      final verificationType = compData['verificationType'] ?? 'peer';
      if (verificationType == 'designated') {
        final assistantId = compData['designatedAssistantId'] as String?;
        if (assistantId != null && assistantId != studentId) {
          targetUids.add(assistantId);
        }
      } else {
        targetUids = participants.where((id) => id != studentId).toList();
      }
    }

    // Deduplicate
    targetUids = targetUids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty && id != studentId)
        .toSet()
        .toList();

    if (targetUids.isEmpty) {
      throw StateError('لا يمكن إرسال الطلب: لا يوجد مستلمون متاحون');
    }

    Future<void> createRequest() {
      final batch = _db.batch();
      batch.set(sessionRef, sessionData);
      return batch.commit();
    }

    try {
      await createRequest();
    } on FirebaseException catch (error) {
      // Hosting may precede the rules that allow this optional field.
      if (error.code != 'permission-denied' ||
          !sessionData.containsKey('competitionType')) {
        rethrow;
      }
      sessionData.remove('competitionType');
      await createRequest();
    }

    for (var start = 0; start < targetUids.length; start += 50) {
      final recipients = targetUids.skip(start).take(50);
      final notificationTitle = 'طلب تسميع منافسة - $title';
      final notifications = recipients
          .map(
            (uid) => <String, dynamic>{
              'recipientUid': uid,
              'type': 'competitionSessionRequest',
              'title': notificationTitle.length <= 120
                  ? notificationTitle
                  : notificationTitle.substring(0, 120),
              'body':
                  'يطلب $studentName تسميع الصفحات من $startPage إلى $endPage',
              'referenceId': 'compReq:${competitionId}_${sessionRef.id}',
            },
          )
          .toList();
      try {
        await _notificationGateway.sendNotifications(notifications);
      } catch (error) {
        // The session is already committed. Notifications are best-effort, so
        // a failure here must not make the caller retry and create a duplicate.
        if (error is FirebaseFunctionsException &&
            error.code == 'resource-exhausted') {
          debugPrint('Competition notification quota reached.');
          break;
        }
        debugPrint('Competition notification skipped: $error');
      }
    }
    return sessionRef.id;
  }

  // 7. قبول جلسة التسميع (من مساعد أو زميل)
  Future<void> acceptSession({
    required String competitionId,
    required String sessionId,
    required String verifierId,
  }) async {
    final sessionRef = _db
        .collection('competitions')
        .doc(competitionId)
        .collection('sessions')
        .doc(sessionId);

    final sessionData = await sessionRef.get();
    final data = sessionData.data();
    final studentId = data?['studentId'] as String? ?? '';
    final verificationRoute = data?['verificationRoute'] as String?;

    // Derive isPeerSession from session's verificationRoute (new-route) or competition's verificationType (legacy)
    bool isPeerSession;
    if (verificationRoute != null) {
      // New-route session
      isPeerSession = verificationRoute == 'peers';
    } else {
      // Legacy session — read competition doc for verificationType
      final compDoc = await _db
          .collection('competitions')
          .doc(competitionId)
          .get();
      final compData = compDoc.data();
      final verificationType = compData?['verificationType'] ?? 'peer';
      isPeerSession = verificationType == 'peer';
    }

    await sessionRef.update({
      'verifierId': verifierId,
      'status': 'active',
      'isPeerSession': isPeerSession,
      'startedAt': FieldValue.serverTimestamp(),
    });

    if (studentId.isNotEmpty) {
      final verifierDoc = await _db
          .collection('publicProfiles')
          .doc(verifierId)
          .get();
      final verifierName =
          verifierDoc.data()?['fullName'] ??
          verifierDoc.data()?['username'] ??
          'المساعد';
      try {
        await _notificationGateway.sendNotifications(<Map<String, dynamic>>[
          <String, dynamic>{
            'recipientUid': studentId,
            'type': 'sessionAccepted',
            'title': 'تم قبول طلب التسميع',
            'body': 'قبل $verifierName طلب التسميع الخاص بك في المنافسة',
            'referenceId': 'compSession:${competitionId}_$sessionId',
          },
        ]);
      } catch (error) {
        // The acceptance is already committed. Notification delivery is best-effort.
        debugPrint('Competition notification skipped: $error');
      }
    }

    await _deleteNotificationsForSession(
      competitionId,
      sessionId,
      actingUid: verifierId,
    );
  }

  // 7b. تسجيل دخول الطالب إلى جلسة المنافسة (مصادق، آمن، غير قابل للتكرار)
  Future<void> markStudentJoined({
    required String competitionId,
    required String sessionId,
    required String currentUid,
  }) async {
    final sessionRef = _db
        .collection('competitions')
        .doc(competitionId)
        .collection('sessions')
        .doc(sessionId);

    await _db.runTransaction((transaction) async {
      final snap = await transaction.get(sessionRef);
      if (!snap.exists) {
        throw StateError('جلسة التسميع غير موجودة');
      }

      final data = snap.data()!;
      final status = data['status'] as String?;

      if (status == 'cancelled' || status == 'completed') {
        throw StateError('لا يمكن تسجيل دخول الطالب لجلسة منتهية أو ملغية');
      }

      if (data['studentId'] != currentUid) {
        throw StateError('لا يمكن تسجيل الدخول إلا لجلسات الطالب نفسه');
      }

      // Idempotent: إذا كان الحقل موجوداً مسبقاً، لا نعيد كتابته
      if (data['studentJoinedAt'] != null) {
        return;
      }

      transaction.update(sessionRef, {
        'studentJoinedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // 8. إلغاء جلسة التسميع (ذري: يكتب الحالة والتوقيت والمُلغِي معاً)
  Future<void> cancelSession({
    required String competitionId,
    required String sessionId,
    required String cancelledBy,
  }) async {
    final sessionRef = _db
        .collection('competitions')
        .doc(competitionId)
        .collection('sessions')
        .doc(sessionId);

    await sessionRef.update({
      'status': 'cancelled',
      'endedAt': FieldValue.serverTimestamp(),
      'cancelledBy': cancelledBy,
    });

    await _deleteNotificationsForSession(
      competitionId,
      sessionId,
      actingUid: cancelledBy,
    );
  }

  // 9. إنهاء جلسة التسميع وتحديث تقدم التحدي وترتيب الصدارة
  Future<void> completeSession({
    required String competitionId,
    required String sessionId,
    required String studentId,
    required List<int> completedPages,
    required Map<String, dynamic> mistakes,
    bool qualityPassed = true,
    double qualityScore = 100.0,
    Map<int, int> severityCounts = const {},
    Map<String, double> pageScores = const {},
    List<int> recitedPages = const [],
    int? recitedCount,
  }) async {
    await _completionGateway.submitCompletion(
      competitionId: competitionId,
      sessionId: sessionId,
      studentId: studentId,
      completedPages: completedPages,
      mistakes: mistakes,
      pageScores: pageScores,
      recitedPages: recitedPages,
      recitedCount: recitedPages.length,
      severityCounts: severityCounts,
    );
  }

  Future<void> _deleteNotificationsForSession(
    String competitionId,
    String sessionId, {
    required String actingUid,
  }) async {
    final refId = 'compReq:${competitionId}_$sessionId';
    try {
      final snapshot = await _db
          .collection('notifications')
          .where('referenceId', isEqualTo: refId)
          .where('recipientUid', isEqualTo: actingUid)
          .get();
      if (snapshot.docs.isEmpty) return;
      final batch = _db.batch();
      for (final doc in snapshot.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (e) {
      debugPrint('Error deleting notifications for session: $e');
    }
  }

  // 9.4.5. دالة محايدة للتحقق من إكمال التحدي (للتقديم المرئي وليس للكتابة)
  static bool isCompetitionComplete({
    required List<int>? completedPages,
    required int startPage,
    required int endPage,
  }) {
    if (completedPages == null || completedPages.isEmpty) return false;
    final totalPages = endPage - startPage + 1;
    if (totalPages <= 0) return false;
    final uniqueInRange = completedPages
        .where((p) => p >= startPage && p <= endPage)
        .toSet();
    return uniqueInRange.length >= totalPages;
  }

  /// Legacy progress without cycleId belongs only to the original cycle.
  /// This prevents a prior cycle's completed pages from hiding a renewed
  /// competition in the active list.
  static bool isCompetitionCompleteForCycle({
    required String competitionId,
    required String? competitionCycleId,
    required String? progressCycleId,
    required List<int>? completedPages,
    required int startPage,
    required int endPage,
  }) {
    final activeCycle = competitionCycleId?.trim().isNotEmpty == true
        ? competitionCycleId!.trim()
        : competitionId;
    final storedProgressCycle = progressCycleId?.trim().isNotEmpty == true
        ? progressCycleId!.trim()
        : competitionId;
    if (storedProgressCycle != activeCycle) return false;
    return isCompetitionComplete(
      completedPages: completedPages,
      startPage: startPage,
      endPage: endPage,
    );
  }

  // 9.5. تحديث التقدم المباشر للقراءة الذاتية (تحدي التلاوة)
  static ({
    bool didBecomeComplete,
    double newPercent,
    List<int> updatedCompleted,
    bool isNewInRange,
  })
  computeSelfReadingCompletion({
    required List<int> currentCompleted,
    required int page,
    required int startPage,
    required int endPage,
  }) {
    if (startPage > endPage || endPage < 1 || startPage < 1) {
      return (
        didBecomeComplete: false,
        newPercent: 0.0,
        updatedCompleted: <int>[],
        isNewInRange: false,
      );
    }
    final inRangeSet = currentCompleted
        .where((p) => p >= startPage && p <= endPage)
        .toSet();
    if (inRangeSet.contains(page)) {
      final total = endPage - startPage + 1;
      final percent = total > 0 ? (inRangeSet.length / total) * 100.0 : 0.0;
      return (
        didBecomeComplete: false,
        newPercent: percent,
        updatedCompleted: <int>[],
        isNewInRange: false,
      );
    }
    if (page < startPage || page > endPage) {
      final total = endPage - startPage + 1;
      final percent = total > 0 ? (inRangeSet.length / total) * 100.0 : 0.0;
      return (
        didBecomeComplete: false,
        newPercent: percent,
        updatedCompleted: <int>[],
        isNewInRange: false,
      );
    }
    final updatedSet = {...inRangeSet, page};
    final updatedList = updatedSet.toList()..sort();
    final totalPages = endPage - startPage + 1;
    final oldPercent = totalPages > 0
        ? (inRangeSet.length / totalPages) * 100.0
        : 0.0;
    final newPercent = totalPages > 0
        ? (updatedSet.length / totalPages) * 100.0
        : 0.0;
    final didBecomeComplete = oldPercent < 100.0 && newPercent >= 100.0;
    return (
      didBecomeComplete: didBecomeComplete,
      newPercent: newPercent,
      updatedCompleted: updatedList,
      isNewInRange: true,
    );
  }

  Future<({bool didBecomeComplete, double newPercent})>
  updateSelfReadingProgress({
    required String competitionId,
    required String studentId,
    required int page,
    required bool isVocalRead,
    DateTime? acceptedAt,
    String? expectedCycleId,
  }) => _updateSelfReadingProgressAttempt(
    competitionId: competitionId,
    studentId: studentId,
    page: page,
    isVocalRead: isVocalRead,
    acceptedAt: acceptedAt,
    expectedCycleId: expectedCycleId,
    allowCycleReset: true,
  );

  Future<double> _readCurrentSelfReadingPercent({
    required String competitionId,
    required String studentId,
  }) async {
    try {
      final competitionRef = _db.collection('competitions').doc(competitionId);
      final progressRef = competitionRef.collection('progress').doc(studentId);
      final snapshots = await Future.wait([
        competitionRef.get(),
        progressRef.get(),
      ]);
      final competitionData = snapshots[0].data();
      final progressData = snapshots[1].data();
      if (competitionData == null || progressData == null) return 0.0;

      final startPage = _strictIntegralInt(competitionData['startPage']);
      final endPage = _strictIntegralInt(competitionData['endPage']);
      if (startPage == null || endPage == null || startPage > endPage) {
        return 0.0;
      }
      final rawPages = progressData['completedPages'];
      final completedPages = rawPages is List
          ? rawPages
                .whereType<int>()
                .where((page) => page >= startPage && page <= endPage)
                .toSet()
          : <int>{};
      return (completedPages.length / (endPage - startPage + 1)) * 100.0;
    } catch (_) {
      return 0.0;
    }
  }

  Future<({bool didBecomeComplete, double newPercent})>
  _updateSelfReadingProgressAttempt({
    required String competitionId,
    required String studentId,
    required int page,
    required bool isVocalRead,
    DateTime? acceptedAt,
    String? expectedCycleId,
    required bool allowCycleReset,
  }) async {
    try {
      try {
        // acceptedAt stays in the public API for existing callers; the server
        // uses its own clock and never receives a client timestamp.
        final response =
            await FirebaseFunctions.instanceFor(
              region: 'us-central1',
            ).httpsCallable('recordCompetitionReading').call(<String, dynamic>{
              'competitionId': competitionId,
              'page': page,
              'isVocalRead': isVocalRead,
              'expectedCycleId': expectedCycleId,
            });
        final data = response.data;
        if (data is! Map || data['credited'] is! bool) {
          throw StateError('استجابة تسجيل صفحة المنافسة غير صالحة');
        }
        if (data['credited'] == false) {
          if (kDebugMode) {
            debugPrint(
              'COMP_CREDIT service code=credited:false competition=$competitionId',
            );
          }
          return (
            didBecomeComplete: false,
            newPercent: await _readCurrentSelfReadingPercent(
              competitionId: competitionId,
              studentId: studentId,
            ),
          );
        }
        if (data['didBecomeComplete'] is! bool || data['newPercent'] is! num) {
          throw StateError('نتيجة تقدم المنافسة غير مكتملة');
        }
        return (
          didBecomeComplete: data['didBecomeComplete'] as bool,
          newPercent: (data['newPercent'] as num).toDouble(),
        );
      } on FirebaseFunctionsException catch (error) {
        if (isCompetitionProgressReviewRequired(error)) rethrow;
        final message = error.message ?? '';
        if (error.code == 'failed-precondition' &&
            message.contains('cycle_mismatch')) {
          final details = error.details;
          final rawCycleId = details is Map ? details['cycleId'] : null;
          if (rawCycleId is String && rawCycleId.trim().isNotEmpty) {
            if (kDebugMode) {
              debugPrint(
                'COMP_CREDIT service code=failed-precondition-cycle_mismatch competition=$competitionId',
              );
            }
            throw _CompetitionProgressCycleMismatch(rawCycleId.trim());
          }
        }
        if (error.code == 'failed-precondition' ||
            error.code == 'invalid-argument') {
          if (kDebugMode) {
            debugPrint(
              'COMP_CREDIT service code=${error.code} competition=$competitionId',
            );
          }
          return (
            didBecomeComplete: false,
            newPercent: await _readCurrentSelfReadingPercent(
              competitionId: competitionId,
              studentId: studentId,
            ),
          );
        }
        rethrow;
      }
    } on _CompetitionProgressCycleMismatch catch (mismatch) {
      if (!allowCycleReset) {
        if (kDebugMode) {
          debugPrint(
            'COMP_CREDIT service code=cycle-repair-fallback competition=$competitionId',
          );
        }
        return (
          didBecomeComplete: false,
          newPercent: await _readCurrentSelfReadingPercent(
            competitionId: competitionId,
            studentId: studentId,
          ),
        );
      }
      if (kDebugMode) {
        debugPrint(
          'COMP_CREDIT service code=cycle-repair competition=$competitionId',
        );
      }
      final response =
          await FirebaseFunctions.instanceFor(
            region: 'us-central1',
          ).httpsCallable('resetCompetitionCycleProgress').call({
            'competitionId': competitionId,
            'expectedCycleId': mismatch.cycleId,
          });
      final result = response.data;
      if (result is Map &&
          result['reset'] == false &&
          result['alreadyCurrent'] != true) {
        return (
          didBecomeComplete: false,
          newPercent: await _readCurrentSelfReadingPercent(
            competitionId: competitionId,
            studentId: studentId,
          ),
        );
      }
      return _updateSelfReadingProgressAttempt(
        competitionId: competitionId,
        studentId: studentId,
        page: page,
        isVocalRead: isVocalRead,
        acceptedAt: acceptedAt,
        expectedCycleId: expectedCycleId,
        allowCycleReset: false,
      );
    }
  }

  // 10. إغلاق المنافسة وتكريم الفائز بالتاج والوسام
  Future<void> rewardCompetition(String competitionId) async {
    final response = await FirebaseFunctions.instanceFor(
      region: 'us-central1',
    ).httpsCallable('rewardCompetition').call({'competitionId': competitionId});
    if (response.data is! Map || response.data['success'] != true) {
      throw StateError('تعذر اعتماد نتائج المنافسة.');
    }
    if (response.data['reason'] == 'ranking-backfill-required') {
      throw const CompetitionRankingNeedsReview();
    }
  }

  // 11. حذف التحدي المنتهي بالكامل (يتطلب صلاحية)
  Future<void> deleteCompetition(
    String competitionId, {
    String? userId,
    bool isAdmin = false,
  }) async {
    final compRef = _db.collection('competitions').doc(competitionId);
    final compSnap = await compRef.get();
    if (!compSnap.exists) return;

    if (!canDeleteCompetition(
      isAdmin: isAdmin,
      userId: userId,
      creatorId: (compSnap.data()!['creatorId'] as String?) ?? '',
    )) {
      if (userId == null || userId.trim().isEmpty) {
        throw Exception('يجب تسجيل الدخول للتحقق من صلاحية الحذف');
      }
      throw Exception('ليس لديك صلاحية حذف هذه المنافسة');
    }

    const int batchSize = 400;

    // حذف التقدم أولاً
    bool hasMoreProgress = true;
    while (hasMoreProgress) {
      final progressDocs = await compRef
          .collection('progress')
          .limit(batchSize)
          .get();
      if (progressDocs.docs.isEmpty) {
        hasMoreProgress = false;
      } else {
        final batch = _db.batch();
        for (final doc in progressDocs.docs) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    }

    // حذف الجلسات
    bool hasMoreSessions = true;
    while (hasMoreSessions) {
      final sessionDocs = await compRef
          .collection('sessions')
          .limit(batchSize)
          .get();
      if (sessionDocs.docs.isEmpty) {
        hasMoreSessions = false;
      } else {
        final batch = _db.batch();
        for (final doc in sessionDocs.docs) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    }

    // حذف وثيقة التحدي نفسها
    await compRef.delete();
  }

  Future<void> reactivateCompetition(String competitionId) async {
    final random = math.Random.secure();
    final requestId = List.generate(
      32,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('reactivateCompetition')
          .call({'competitionId': competitionId, 'requestId': requestId});
    } on FirebaseFunctionsException catch (error) {
      final details = error.details;
      if (error.code == 'failed-precondition' &&
          details is Map &&
          details['reason'] == 'ranking-backfill-required') {
        throw const CompetitionRankingNeedsReview();
      }
      rethrow;
    }
  }

  Future<void> removeDuplicateCompetitions() async {
    final snap = await _db.collection('competitions').get();
    final Map<String, List<QueryDocumentSnapshot>> groups = {};

    for (final doc in snap.docs) {
      final data = doc.data();
      final type = data['type'] as String? ?? '';
      final startPage = data['startPage'] as int? ?? 0;
      final endPage = data['endPage'] as int? ?? 0;
      final key = '$type|$startPage|$endPage';
      groups.putIfAbsent(key, () => []).add(doc);
    }

    for (final entry in groups.entries) {
      final docs = entry.value;
      if (docs.length <= 1) continue;

      docs.sort((a, b) {
        final aData = a.data() as Map<String, dynamic>;
        final bData = b.data() as Map<String, dynamic>;
        final aActive = (aData['status'] as String?) != 'completed';
        final bActive = (bData['status'] as String?) != 'completed';
        if (aActive != bActive) return aActive ? -1 : 1;
        final aStart =
            (aData['startDate'] as Timestamp?)?.toDate() ?? DateTime(2000);
        final bStart =
            (bData['startDate'] as Timestamp?)?.toDate() ?? DateTime(2000);
        return bStart.compareTo(aStart);
      });

      // الاحتفاظ بالأول (الأفضل)، حذف الباقي
      for (int i = 1; i < docs.length; i++) {
        await _deleteCompetitionSubcollections(docs[i].reference);
        await docs[i].reference.delete();
      }
    }
  }

  Future<void> _deleteCompetitionSubcollections(
    DocumentReference compRef,
  ) async {
    const int batchSize = 400;
    for (final subcol in ['progress', 'sessions']) {
      bool hasMore = true;
      while (hasMore) {
        final docs = await compRef.collection(subcol).limit(batchSize).get();
        if (docs.docs.isEmpty) {
          hasMore = false;
        } else {
          final batch = _db.batch();
          for (final doc in docs.docs) {
            batch.delete(doc.reference);
          }
          await batch.commit();
        }
      }
    }
  }

  Future<Competition?> findDuplicateCompetition({
    required String type,
    required int startPage,
    required int endPage,
  }) async {
    final querySnap = await _db
        .collection('competitions')
        .where('type', isEqualTo: type)
        .where('startPage', isEqualTo: startPage)
        .where('endPage', isEqualTo: endPage)
        .limit(1)
        .get();

    if (querySnap.docs.isNotEmpty) {
      return Competition.fromFirestore(
        querySnap.docs.first.id,
        querySnap.docs.first.data(),
      );
    }
    return null;
  }
}

DateTime? _strictDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}

int? _strictIntegralInt(Object? value) {
  if (value is int) return value;
  if (value is num &&
      value.isFinite &&
      value.toDouble() == value.toInt().toDouble()) {
    return value.toInt();
  }
  return null;
}
