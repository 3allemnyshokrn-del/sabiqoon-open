import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../core/services/services.dart';
import '../core/services/study_plan_progress_calculator.dart';
import '../core/models/models.dart';
import '../core/utils/plan_calendar.dart';

class PlanStartResult {
  final Board? startBoard;
  final List<Board> scheduledBoards;
  final String? completionNotice;
  final String? optionalProgressNotice;
  final Map<String, BoardCategory>? categoryMap;

  PlanStartResult({
    this.startBoard,
    this.scheduledBoards = const [],
    this.completionNotice,
    this.optionalProgressNotice,
    this.categoryMap,
  });
}

class StudyPlanProvider extends ChangeNotifier {
  StudyPlanProvider({FirestoreService? firestoreService})
    : _firestoreService = firestoreService ?? FirestoreService();

  final FirestoreService _firestoreService;

  StudyPlan? _currentPlan;
  StudyPlan? get currentPlan => _currentPlan;

  StudyPlan? _readingPlan;
  StudyPlan? get readingPlan => _readingPlan;
  StudyPlan? _readingPlanBeforeLocalProgress;

  void _setReadingPlan(StudyPlan? plan) {
    if (_readingPlan?.id != plan?.id ||
        _readingPlan?.studentUid != plan?.studentUid) {
      _completedReadingSessions = null;
    }
    _readingPlan = plan;
    _readingPlanBeforeLocalProgress = null;
    if (plan == null) {
      _completedReadingSessions = null;
    } else if (plan.studentUid == _subscribedStudentUid) {
      final sessions = _firestoreService.completedSessionsForStudyPlan(plan);
      if (sessions != null) _completedReadingSessions = sessions;
    }
  }

  /// Keeps the visible plan screens in sync after a page is accepted in the
  /// Mushaf without issuing another pair of plan and evaluation queries.
  void applyProgressSnapshot(StudyPlan plan) {
    if (plan.planType == 'reading') {
      _setReadingPlan(plan);
    } else {
      _currentPlan = plan;
    }
    notifyListeners();
  }

  void applyLocalReadingPageCompletion({
    required String planId,
    required int partId,
  }) {
    final plan = _readingPlan;
    if (plan == null || plan.id != planId) return;
    final position = plan.positionForPart(partId);
    if (position == null) return;

    // The listener still needs to compare its result to the stored counts.
    _readingPlanBeforeLocalProgress ??= plan;
    final positions = plan.positions
        .map((item) {
          return item.id == position.id
              ? item.copyWith(readBoardsCount: item.readBoardsCount + 1)
              : item;
        })
        .toList(growable: false);
    _readingPlan = StudyPlan(
      id: plan.id,
      studentUid: plan.studentUid,
      createdAt: plan.createdAt,
      updatedAt: DateTime.now(),
      positions: positions,
      isActive: plan.isActive,
      notes: plan.notes,
      startDate: plan.startDate,
      calendarTimeZoneId: plan.calendarTimeZoneId,
      targetParts: plan.targetParts,
      planType: plan.planType,
    );
    notifyListeners();
  }

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _error;
  String? get error => _error;

  /// True when both plans of [studentUid] are already loaded and kept fresh
  /// by the evaluations listener, so a screen can show them without reading
  /// the server again.
  bool hasFreshPlansFor(String studentUid) =>
      _subscribedStudentUid == studentUid && _error == null;

  /// True once both plans of [studentUid] have been read, so a missing plan
  /// means there is none, not that loading failed or is still running.
  bool hasLoadedPlansFor(String studentUid) =>
      _subscribedStudentUid == studentUid &&
      (_hasLoadedPlans || _cancelledBeforeLoad);

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _evaluationsSubscription;
  String? _subscribedStudentUid;
  Completer<void>? _initialEvaluations;
  StudyPlanEvaluations? _latestEvaluations;
  QuerySnapshot<Map<String, dynamic>>? _evaluationSnapshot;
  int _evaluationRevision = -1;

  QuerySnapshot<Map<String, dynamic>>? liveEvaluationsFor(String uid) =>
      uid == _subscribedStudentUid &&
          _evaluationSnapshot?.metadata.isFromCache == false &&
          _evaluationRevision == FirestoreService.evaluationRevision
      ? _evaluationSnapshot
      : null;

  List<Map<String, dynamic>>? _completedReadingSessions;
  bool _hasLoadedPlans = false;

  /// A plan made and cancelled after the first load had failed.
  bool _cancelledBeforeLoad = false;
  Future<void>? _progressRefresh;

  int _sessionGeneration = 0;

  Future<StudyPlan?>? _loadFuture;
  String? _loadUid;
  Object? _loadToken;

  Future<StudyPlan?> loadStudyPlan(String studentUid) {
    if (_loadFuture != null && _loadUid == studentUid) return _loadFuture!;

    final token = Object();
    _loadToken = token;
    _loadUid = studentUid;
    final future = Future<StudyPlan?>.microtask(
      () => _loadStudyPlanImpl(studentUid, () => identical(_loadToken, token)),
    );
    _loadFuture = future;
    return future;
  }

  /// Loads another student's plans without changing the signed-in user's state.
  Future<({StudyPlan? memorization, StudyPlan? reading})> loadPlansForStudent(
    String uid,
  ) => _fetchPlans(uid);

  Future<({StudyPlan? memorization, StudyPlan? reading})> _fetchPlans(
    String uid, {
    StudyPlanEvaluations? evaluations,
    bool Function()? canWriteProgress,
  }) async {
    final results = await Future.wait([
      _firestoreService.getStudyPlan(
        uid,
        evaluations: evaluations,
        canWriteProgress: canWriteProgress,
      ),
      _firestoreService.getStudyPlan(
        uid,
        planType: 'reading',
        evaluations: evaluations,
        canWriteProgress: canWriteProgress,
      ),
    ]);
    return (memorization: results[0], reading: results[1]);
  }

  /// Loads the plan configuration for building a request without recalculating
  /// progress first. The request flow loads the same activity data alongside
  /// its daily assignment and can reuse it there.
  Future<StudyPlan?> loadPlanForScheduling(
    String studentUid, {
    required String planType,
  }) async {
    _error = null;
    try {
      return await _firestoreService.getStudyPlan(
        studentUid,
        planType: planType,
        recalculateProgress: false,
      );
    } catch (e) {
      _error = e.toString();
      debugPrint('Error loading study plan for scheduling: $e');
      return null;
    }
  }

  Future<StudyPlan?> _loadStudyPlanImpl(
    String studentUid,
    bool Function() isCurrent,
  ) async {
    final generation = _sessionGeneration;
    bool isActive() => generation == _sessionGeneration && isCurrent();
    if (!isActive()) return null;

    StudyPlanEvaluations? usedEvaluations;
    var loaded = false;
    try {
      // Finish any positions write from the listener before reading the plans.
      final refresh = _progressRefresh;
      if (refresh != null) await _safeSettle(refresh);
      if (!isActive()) return null;

      if (_subscribedStudentUid != studentUid) {
        final previous = _detachEvaluations();
        if (previous != null) await _safeCancel(previous);
        if (!isActive()) return null;
        _listenToEvaluations(studentUid, generation);
      }

      _isLoading = true;
      _error = null;
      final initialEvaluations = _initialEvaluations!;
      notifyListeners();

      await initialEvaluations.future;
      if (!isActive()) return null;
      usedEvaluations = _latestEvaluations;
      final plans = await _fetchPlans(
        studentUid,
        evaluations: usedEvaluations,
        canWriteProgress: isActive,
      );
      if (isActive()) {
        _currentPlan = plans.memorization;
        _completedReadingSessions = null;
        _setReadingPlan(plans.reading);
        _hasLoadedPlans = true;
        loaded = true;
      }
      return plans.memorization;
    } catch (e) {
      if (isActive()) {
        _error = e.toString();
        debugPrint('Error loading study plan: $e');
      }
      return null;
    } finally {
      if (isActive()) {
        _loadFuture = null;
        _loadUid = null;
        _loadToken = null;
        _isLoading = false;
        notifyListeners();
        if (loaded && !identical(usedEvaluations, _latestEvaluations)) {
          _refreshFromEvaluations(studentUid);
        }
      }
    }
  }

  void _listenToEvaluations(String studentUid, int generation) {
    final initialEvaluations = Completer<void>();

    bool isSubscribed() =>
        generation == _sessionGeneration &&
        identical(initialEvaluations, _initialEvaluations);

    void finishInitialLoad() {
      if (!initialEvaluations.isCompleted) initialEvaluations.complete();
    }

    _evaluationsSubscription = _firestoreService.db
        .collection('students')
        .doc(studentUid)
        .collection('evaluations')
        .snapshots()
        .listen(
          (snapshot) {
            if (!isSubscribed()) return;
            _evaluationSnapshot = snapshot;
            _evaluationRevision = FirestoreService.evaluationRevision;
            _latestEvaluations = FirestoreService.studyPlanEvaluationData(
              snapshot,
            );
            if (initialEvaluations.isCompleted) {
              _refreshFromEvaluations(studentUid);
            } else {
              finishInitialLoad();
            }
          },
          onError: (Object error, StackTrace _) {
            if (!isSubscribed()) return;
            _evaluationSnapshot = null;
            debugPrint('Evaluations stream error: $error');
            finishInitialLoad();
          },
          onDone: () {
            if (isSubscribed()) _evaluationSnapshot = null;
            finishInitialLoad();
          },
        );
    _initialEvaluations = initialEvaluations;
    _subscribedStudentUid = studentUid;
  }

  void _refreshFromEvaluations(String studentUid) {
    if (_subscribedStudentUid != studentUid ||
        _loadToken != null ||
        _progressRefresh != null) {
      return;
    }
    final evaluations = _latestEvaluations;
    if (evaluations == null) return;

    final memorization = _currentPlan;
    final visibleReading = _readingPlan;
    final reading = _readingPlanBeforeLocalProgress ?? visibleReading;
    final memorizationBoards = memorization == null
        ? null
        : _firestoreService.cachedStudyPlanProgressBoards(memorization);
    final readingBoards = reading == null
        ? null
        : _firestoreService.cachedStudyPlanProgressBoards(reading);
    final sessions = _completedReadingSessions;
    if (!_hasLoadedPlans ||
        (memorization != null &&
            (memorization.studentUid != studentUid ||
                memorizationBoards == null)) ||
        (reading != null &&
            (reading.studentUid != studentUid ||
                readingBoards == null ||
                (sessions == null && reading.orderedRouteParts.isNotEmpty)))) {
      unawaited(_safeSettle(loadStudyPlan(studentUid)));
      return;
    }

    final generation = _sessionGeneration;
    final subscription = _initialEvaluations;
    bool isCurrent() =>
        generation == _sessionGeneration &&
        identical(subscription, _initialEvaluations) &&
        _loadToken == null;

    final refresh =
        Future.wait([
          if (memorization != null && memorizationBoards != null)
            _firestoreService.updateStudyPlanProgressFromData(
              memorization,
              boards: memorizationBoards,
              evaluations: evaluations,
              completedSessions: const [],
            )
          else
            Future<StudyPlan?>.value(),
          if (reading != null && readingBoards != null)
            _firestoreService.updateStudyPlanProgressFromData(
              reading,
              boards: readingBoards,
              evaluations: evaluations,
              completedSessions: sessions ?? const [],
            )
          else
            Future<StudyPlan?>.value(),
        ]).then<void>((plans) {
          if (!isCurrent()) return;
          var changed = false;
          if (identical(_currentPlan, memorization) &&
              !identical(plans[0], memorization)) {
            _currentPlan = plans[0];
            changed = true;
          }
          if (!identical(plans[1], reading)) {
            if (identical(_readingPlan, visibleReading)) {
              _setReadingPlan(plans[1]);
              changed = true;
            } else if (identical(_readingPlanBeforeLocalProgress, reading)) {
              _readingPlanBeforeLocalProgress = plans[1];
            }
          }
          if (changed) notifyListeners();
        });
    _progressRefresh = refresh;
    unawaited(
      _safeSettle(refresh).then((_) {
        if (!identical(_progressRefresh, refresh)) return;
        _progressRefresh = null;
        if (isCurrent() && !identical(evaluations, _latestEvaluations)) {
          _refreshFromEvaluations(studentUid);
        }
      }),
    );
  }

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _detachEvaluations() {
    final previous = _evaluationsSubscription;
    _evaluationsSubscription = null;
    _subscribedStudentUid = null;
    final initial = _initialEvaluations;
    _initialEvaluations = null;
    if (initial != null && !initial.isCompleted) initial.complete();
    _evaluationSnapshot = null;
    _latestEvaluations = null;
    _completedReadingSessions = null;
    _hasLoadedPlans = false;
    _cancelledBeforeLoad = false;
    return previous;
  }

  Future<void> _safeCancel<T>(StreamSubscription<T> sub) async {
    try {
      await sub.cancel();
    } catch (_) {
      // Cancellation failure must not become an unhandled error.
    }
  }

  Future<void> _safeSettle(Future<void> work) async {
    try {
      await work;
    } catch (_) {
      // A stale in-flight failure must not become an unhandled error.
    }
  }

  Future<void> reset() async {
    // Invalidate before awaiting so no stale work can publish provider state.
    _sessionGeneration++;
    final previous = _detachEvaluations();
    final loadFuture = _loadFuture;
    _loadFuture = null;
    _loadUid = null;
    _loadToken = null;
    final refresh = _progressRefresh;
    _progressRefresh = null;

    final hadPublicState =
        _currentPlan != null ||
        _readingPlan != null ||
        _isLoading ||
        _error != null;
    _currentPlan = null;
    _setReadingPlan(null);
    _isLoading = false;
    _error = null;
    if (hadPublicState) notifyListeners();

    // Settle outstanding writes while Firebase auth is still present.
    if (previous != null) await _safeCancel(previous);
    if (loadFuture != null) await _safeSettle(loadFuture);
    if (refresh != null) await _safeSettle(refresh);
  }

  @override
  void dispose() {
    _sessionGeneration++;
    final previous = _detachEvaluations();
    final loadFuture = _loadFuture;
    _loadFuture = null;
    _loadUid = null;
    _loadToken = null;
    final refresh = _progressRefresh;
    _progressRefresh = null;
    _readingPlanBeforeLocalProgress = null;
    if (previous != null) unawaited(_safeCancel(previous));
    if (loadFuture != null) unawaited(_safeSettle(loadFuture));
    if (refresh != null) unawaited(_safeSettle(refresh));
    super.dispose();
  }

  Future<String?> createStudyPlan({
    required String studentUid,
    required List<MemorizationPosition> positions,
    String? notes,
    DateTime? startDate,
    List<int>? targetParts,
    required String calendarTimeZoneId,
    String planType = 'memorization',
  }) async {
    for (final position in positions) {
      if (!position.schedule.any(
        (day) => day.isEnabled && day.newBoardsCount > 0,
      )) {
        _error = 'حدد وردًا يوميًا أكبر من صفر للموضع ${position.partId}';
        notifyListeners();
        return null;
      }
      if (position.schedule.any(
        (day) => day.isEnabled && day.newBoardsCount < 0,
      )) {
        _error = 'قيمة الورد لا يمكن أن تكون سالبة للموضع ${position.partId}';
        notifyListeners();
        return null;
      }
    }

    final validationError = validatePositionParts(
      targetParts: targetParts ?? const [],
      positionPartIds: positions.map((p) => p.partId),
    );
    if (validationError != null) {
      _error = validationError;
      return null;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final planId = await _firestoreService.createStudyPlan(
        studentUid: studentUid,
        positions: positions,
        notes: notes,
        startDate: startDate,
        targetParts: targetParts,
        calendarTimeZoneId: calendarTimeZoneId,
        planType: planType,
      );

      // The plan is saved. A failed reload must not be reported as a failed
      // creation: trying again would leave a second active plan.
      try {
        final saved = await _firestoreService.getStudyPlan(
          studentUid,
          planType: planType,
        );
        if (planType == 'memorization') {
          _currentPlan = saved;
        } else {
          _setReadingPlan(saved);
        }
      } catch (e) {
        debugPrint('Study plan reload after creation failed: $e');
      }

      return planId;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error creating study plan: $e');
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateActiveStudyPlan({
    required String studentUid,
    required String planId,
    required List<MemorizationPosition> positions,
    required DateTime startDate,
    required List<int> targetParts,
    required String calendarTimeZoneId,
    String? notes,
    bool clearNotes = false,
    String planType = 'memorization',
  }) async {
    final activePlan = planType == 'memorization' ? _currentPlan : _readingPlan;
    if (activePlan == null ||
        activePlan.id != planId ||
        activePlan.studentUid != studentUid) {
      _error = 'الخطة النشطة تغيّرت. حدّث الصفحة وحاول مرة أخرى.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      await _firestoreService.updateActiveStudyPlan(
        planId: planId,
        studentUid: studentUid,
        planType: planType,
        positions: positions,
        startDate: startDate,
        targetParts: targetParts,
        calendarTimeZoneId: calendarTimeZoneId,
        notes: notes,
        clearNotes: clearNotes,
      );

      final updatedPlan = StudyPlan(
        id: activePlan.id,
        studentUid: activePlan.studentUid,
        createdAt: activePlan.createdAt,
        updatedAt: DateTime.now(),
        positions: positions,
        isActive: true,
        notes: clearNotes ? null : notes,
        startDate: PlanCalendar.dateOnly(startDate),
        calendarTimeZoneId: calendarTimeZoneId,
        targetParts: targetParts,
        planType: planType,
      );
      if (planType == 'memorization') {
        _currentPlan = updatedPlan;
      } else {
        _setReadingPlan(updatedPlan);
      }
      return true;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating active study plan: $e');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updatePositionProgress({
    required String positionId,
    required int currentBoardId,
  }) async {
    if (_currentPlan == null) return false;
    _error = null;

    try {
      final positions = _currentPlan!.positions.map((p) {
        if (p.id == positionId) {
          return p.copyWith(currentBoardId: currentBoardId);
        }
        return p;
      }).toList();

      await _firestoreService.updateStudyPlan(
        planId: _currentPlan!.id,
        positions: positions,
      );

      _currentPlan = StudyPlan(
        id: _currentPlan!.id,
        studentUid: _currentPlan!.studentUid,
        createdAt: _currentPlan!.createdAt,
        updatedAt: DateTime.now(),
        positions: positions,
        isActive: _currentPlan!.isActive,
        notes: _currentPlan!.notes,
        startDate: _currentPlan!.startDate,
        calendarTimeZoneId: _currentPlan!.calendarTimeZoneId,
        targetParts: _currentPlan!.targetParts,
        planType: _currentPlan!.planType,
      );
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error updating position progress: $e');
      return false;
    }
  }

  Future<bool> deactivateCurrentPlan({String planType = 'memorization'}) async {
    final targetPlan = planType == 'memorization' ? _currentPlan : _readingPlan;
    if (targetPlan == null) return false;
    _error = null;

    try {
      await _firestoreService.deactivateStudyPlan(targetPlan.id);
      if (planType == 'memorization') {
        _currentPlan = null;
      } else {
        _setReadingPlan(null);
      }
      if (!_hasLoadedPlans && _subscribedStudentUid == targetPlan.studentUid) {
        _cancelledBeforeLoad = true;
      }
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      debugPrint('Error deactivating study plan: $e');
      return false;
    }
  }

  Future<List<StudyPlan>> getStudyPlanHistory(String studentUid) async {
    _isLoading = true;
    _error = null;

    try {
      return await _firestoreService.getStudyPlanHistory(studentUid);
    } catch (e) {
      _error = e.toString();
      debugPrint('Error getting study plan history: $e');
      return [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  static String _planBoardKey(int partId, int boardId) => '$partId:$boardId';

  static (int, int)? _parsePlanBoardKey(String key) {
    final pieces = key.split(':');
    if (pieces.length != 2) return null;
    final partId = int.tryParse(pieces[0]);
    final boardId = int.tryParse(pieces[1]);
    if (partId == null || boardId == null) return null;
    return (partId, boardId);
  }

  static List<int> _pendingIdsForPart(Iterable<String> keys, int partId) {
    final result = <int>[];
    for (final key in keys) {
      final parsed = _parsePlanBoardKey(key);
      if (parsed != null && parsed.$1 == partId) result.add(parsed.$2);
    }
    return result;
  }

  static int? _boardIdFromKey(String? key, int partId) {
    if (key == null) return null;
    final parsed = _parsePlanBoardKey(key);
    return parsed != null && parsed.$1 == partId ? parsed.$2 : null;
  }

  static MemorizationPosition _positionForRoutePart({
    required MemorizationPosition position,
    required int partId,
    required int firstBoardId,
    required List<String> newKeys,
    required List<String> reviewKeys,
    required List<String> nearReviewKeys,
    required List<String> reinforcementKeys,
  }) {
    final isAnchorPart = partId == position.partId;
    final newIds = _pendingIdsForPart(newKeys, partId);
    final reviewIds = _pendingIdsForPart(reviewKeys, partId);
    final nearReviewIds = _pendingIdsForPart(nearReviewKeys, partId);
    final reinforcementIds = _pendingIdsForPart(reinforcementKeys, partId);
    return MemorizationPosition(
      id: position.id,
      partId: partId,
      label: position.label,
      startBoardId: isAnchorPart ? position.startBoardId : firstBoardId,
      currentBoardId: isAnchorPart ? position.currentBoardId : firstBoardId,
      perfectBoardsCount: position.perfectBoardsCount,
      readBoardsCount: position.readBoardsCount,
      schedule: position.schedule,
      lastRotatedBoardId:
          _boardIdFromKey(position.lastRotatedBoardKey, partId) ??
          (isAnchorPart ? position.lastRotatedBoardId : null),
      pendingNewBoardIds: newIds.isNotEmpty
          ? newIds
          : (isAnchorPart && newKeys.isEmpty
                ? position.pendingNewBoardIds
                : const []),
      pendingReviewBoardIds: reviewIds.isNotEmpty
          ? reviewIds
          : (isAnchorPart && reviewKeys.isEmpty
                ? position.pendingReviewBoardIds
                : const []),
      pendingNearReviewBoardIds: nearReviewIds.isNotEmpty
          ? nearReviewIds
          : (isAnchorPart && nearReviewKeys.isEmpty
                ? position.pendingNearReviewBoardIds
                : const []),
      pendingReinforcementBoardIds: reinforcementIds.isNotEmpty
          ? reinforcementIds
          : (isAnchorPart && reinforcementKeys.isEmpty
                ? position.pendingReinforcementBoardIds
                : const []),
      nextNewScheduleDate: position.nextNewScheduleDate,
      nextReviewScheduleDate: position.nextReviewScheduleDate,
      nextNearReviewScheduleDate: position.nextNearReviewScheduleDate,
      nextReinforcementScheduleDate: position.nextReinforcementScheduleDate,
      pendingReviewRotationEndBoardId:
          _boardIdFromKey(position.pendingReviewRotationEndBoardKey, partId) ??
          (isAnchorPart ? position.pendingReviewRotationEndBoardId : null),
    );
  }

  Future<
    (
      Iterable<Board>,
      QuerySnapshot<Map<String, dynamic>>,
      List<Map<String, dynamic>>,
    )
  >
  _scheduleData(
    String uid,
    StudyPlan plan,
    List<int> parts,
    bool serverFresh,
  ) async {
    final db = _firestoreService.db;
    final current = plan.planType == 'reading' ? _readingPlan : _currentPlan;
    final subscription = _initialEvaluations;
    final matches =
        plan.studentUid == uid &&
        current?.studentUid == uid &&
        current?.id == plan.id &&
        _subscribedStudentUid == uid &&
        _loadToken == null;
    final reuse = !serverFresh && matches;
    final options = serverFresh
        ? const GetOptions(source: Source.server)
        : null;

    Future<Iterable<Board>> boards() async {
      if (!serverFresh) {
        final result = await _firestoreService.loadBoardsForParts(
          parts.toSet(),
        );
        return result.boardsByPart.values.expand((part) => part);
      }
      final snapshot = await db
          .collection('boards')
          .where('partId', whereIn: parts)
          .get(options);
      return snapshot.docs.map(
        (doc) => Board.fromFirestore(doc.id, doc.data()),
      );
    }

    Future<List<Map<String, dynamic>>> sessions() async {
      if (plan.planType != 'reading') return const [];
      final snapshot = await db
          .collection('sessions')
          .where('studentUid', isEqualTo: uid)
          .where('status', isEqualTo: 'completed')
          .get(options);
      return snapshot.docs.map(FirestoreService.studyPlanSessionData).toList();
    }

    Future<QuerySnapshot<Map<String, dynamic>>> evaluations() async {
      final live = reuse ? liveEvaluationsFor(uid) : null;
      if (live != null) return live;
      final revision = FirestoreService.evaluationRevision;
      final previous = _evaluationSnapshot;
      final snapshot = await db
          .collection('students')
          .doc(uid)
          .collection('evaluations')
          .get(options);
      if (matches &&
          identical(subscription, _initialEvaluations) &&
          identical(previous, _evaluationSnapshot) &&
          previous != null &&
          !snapshot.metadata.isFromCache) {
        _evaluationSnapshot = snapshot;
        _evaluationRevision = revision;
        _latestEvaluations = FirestoreService.studyPlanEvaluationData(snapshot);
      }
      return snapshot;
    }

    final revision = FirestoreService.evaluationRevision;
    final (catalog, activity, completed) = await (
      boards(),
      evaluations(),
      sessions(),
    ).wait;
    // Board/session loading may outlast a save or a newer listener event.
    final latest = reuse ? liveEvaluationsFor(uid) : null;
    final result =
        latest ??
        (revision == FirestoreService.evaluationRevision
            ? activity
            : await evaluations());
    return (catalog, result, completed);
  }

  Future<ScheduledBoardsResult> getTodayScheduledBoards({
    required String studentUid,
    required StudyPlan plan,
    int? partId,
    DateTime? referenceDate,
    bool serverFresh = false,
  }) async {
    final hasImplicitRoute =
        plan.targetParts.isNotEmpty &&
        plan.positions.any(
          (position) => plan.partsForPosition(position).length > 1,
        );
    if (hasImplicitRoute) {
      return _getTodayScheduledBoardsForRoute(
        studentUid: studentUid,
        plan: plan,
        partId: partId,
        referenceDate: referenceDate,
        serverFresh: serverFresh,
      );
    }

    final results = <ScheduledBoardsResult>[];
    final assignmentUpdates = <String, MemorizationPosition>{};
    final effectiveScheduleDate =
        PlanBoardSuggestionService.effectivePlanScheduleDate(
          plan,
          referenceDate: referenceDate,
        );

    final positions = partId != null
        ? plan.positions.where((p) => p.partId == partId).toList()
        : plan.positions;

    if (positions.isEmpty) {
      return ScheduledBoardsResult(newBoards: [], reviewBoards: []);
    }

    final partIds = positions
        .map((position) => position.partId)
        .toSet()
        .toList();
    final (boards, evalsSnapshot, sessionData) = await _scheduleData(
      studentUid,
      plan,
      partIds,
      serverFresh,
    );

    final boardsByPart = <int, Map<int, Board>>{};
    final allIdsByPart = <int, List<int>>{};
    final boardIdByDocIdByPart = <int, Map<String, int>>{};
    for (final board in boards) {
      boardsByPart.putIfAbsent(
        board.partId,
        () => <int, Board>{},
      )[board.boardId] = board;
      allIdsByPart.putIfAbsent(board.partId, () => <int>[]).add(board.boardId);
      boardIdByDocIdByPart.putIfAbsent(
        board.partId,
        () => <String, int>{},
      )[board.id!] = board.boardId;
    }
    for (final ids in allIdsByPart.values) {
      ids.sort();
    }

    for (final pos in positions) {
      final allBoards = boardsByPart[pos.partId] ?? <int, Board>{};
      final allIds = allIdsByPart[pos.partId] ?? <int>[];
      final boardIdByDocId =
          boardIdByDocIdByPart[pos.partId] ?? <String, int>{};

      final completedReadingIds = plan.planType == 'reading'
          ? PlanBoardSuggestionService.completedReadingBoardIdsForPosition(
              plan: plan,
              position: pos,
              boardIdByDocId: boardIdByDocId,
              evalDocs: evalsSnapshot.docs,
              sessionData: sessionData,
            )
          : <int>{};
      final completedReadingIdsToday = plan.planType == 'reading'
          ? PlanBoardSuggestionService.completedReadingBoardIdsForDate(
              plan: plan,
              position: pos,
              boardIdByDocId: boardIdByDocId,
              evalDocs: evalsSnapshot.docs,
              sessionData: sessionData,
              referenceDate: referenceDate ?? DateTime.now(),
            )
          : <int>{};
      final positionForSuggestion = plan.planType == 'reading'
          ? PlanBoardSuggestionService.positionForReadingSchedule(
              position: pos,
              completedBoardIds: completedReadingIds,
              effectiveScheduleDate: effectiveScheduleDate,
            )
          : pos;
      final result = await PlanBoardSuggestionService.suggestForPosition(
        studentUid: studentUid,
        plan: plan,
        position: positionForSuggestion,
        allBoards: allBoards,
        allIds: allIds,
        boardIdByDocId: boardIdByDocId,
        evalsSnapshot: evalsSnapshot,
        sessionData: sessionData,
        referenceDate: referenceDate,
        effectiveScheduleDate: effectiveScheduleDate,
      );

      final sortedAllBoards = allBoards.values.toList()
        ..sort((a, b) => a.boardId.compareTo(b.boardId));
      results.add(
        ScheduledBoardsResult(
          newBoards: result.newBoards,
          reviewBoards: result.reviewBoards,
          nearReviewBoards: result.nearReviewBoards,
          reinforcementBoards: result.reinforcementBoards,
          reviewUnavailablePartIds: result.reviewUnavailablePartIds,
          allBoardsByPart: {pos.partId: sortedAllBoards},
          completedReadingBoardIdsByPart: plan.planType == 'reading'
              ? {pos.partId: completedReadingIds}
              : const {},
          completedReadingBoardIdsTodayByPart: plan.planType == 'reading'
              ? {pos.partId: completedReadingIdsToday}
              : const {},
          approvedMemorizationBoardIdsByPart: plan.planType == 'memorization'
              ? {
                  pos.partId: _approvedMemorizationBoards(
                    boardIdByDocId,
                    evalsSnapshot.docs,
                  ),
                }
              : const {},
        ),
      );

      if (effectiveScheduleDate != null) {
        var updated = positionForSuggestion;
        var changed = !identical(positionForSuggestion, pos);
        if (plan.planType == 'reading' &&
            positionForSuggestion.pendingNewBoardIds.isEmpty &&
            result.newBoards.isNotEmpty) {
          updated = updated.copyWith(
            pendingNewBoardIds: result.newBoards
                .map((board) => board.boardId)
                .toList(),
            nextNewScheduleDate: effectiveScheduleDate,
          );
          changed = true;
        }
        if (plan.planType == 'memorization') {
          if (pos.pendingNewBoardIds.isEmpty && result.newBoards.isNotEmpty) {
            updated = updated.copyWith(
              pendingNewBoardIds: result.newBoards
                  .map((board) => board.boardId)
                  .toList(),
              nextNewScheduleDate: effectiveScheduleDate,
            );
            changed = true;
          }
          if (pos.pendingReviewBoardIds.isEmpty &&
              result.reviewBoards.isNotEmpty) {
            updated = updated.copyWith(
              pendingReviewBoardIds: result.reviewBoards
                  .map((board) => board.boardId)
                  .toList(),
              nextReviewScheduleDate: effectiveScheduleDate,
              pendingReviewRotationEndBoardId: result.reviewBoards.last.boardId,
            );
            changed = true;
          }
          if (pos.pendingNearReviewBoardIds.isEmpty &&
              result.nearReviewBoards.isNotEmpty) {
            updated = updated.copyWith(
              pendingNearReviewBoardIds: result.nearReviewBoards
                  .map((board) => board.boardId)
                  .toList(),
              nextNearReviewScheduleDate: effectiveScheduleDate,
            );
            changed = true;
          }
          if (pos.pendingReinforcementBoardIds.isEmpty &&
              result.reinforcementBoards.isNotEmpty) {
            updated = updated.copyWith(
              pendingReinforcementBoardIds: result.reinforcementBoards
                  .map((board) => board.boardId)
                  .toList(),
              nextReinforcementScheduleDate: effectiveScheduleDate,
            );
            changed = true;
          }
          if (changed) assignmentUpdates[pos.id] = updated;
        } else if (changed) {
          assignmentUpdates[pos.id] = updated;
        }
      }
    }

    if (assignmentUpdates.isNotEmpty) {
      await _firestoreService.commitPendingStudyPlanAssignments(
        planId: plan.id,
        assignments: assignmentUpdates,
      );
      // Keep the provider snapshot aligned with the transaction result. A
      // second screen opened in the same app must see the persisted daily
      // snapshot instead of recalculating it from the pre-commit object.
      final freshPlan = await _firestoreService.getStudyPlan(
        studentUid,
        planType: plan.planType,
        recalculateProgress: false,
      );
      if (freshPlan != null) {
        if (_currentPlan?.id == plan.id) _currentPlan = freshPlan;
        if (_readingPlan?.id == plan.id) _setReadingPlan(freshPlan);
        notifyListeners();
      }
    }

    return aggregatePositionResults(results);
  }

  Future<ScheduledBoardsResult> _getTodayScheduledBoardsForRoute({
    required String studentUid,
    required StudyPlan plan,
    int? partId,
    DateTime? referenceDate,
    required bool serverFresh,
  }) async {
    final routePositions = plan.routeOrderedPositions;
    final routeParts = plan.orderedRouteParts.toSet().toList();
    if (routePositions.isEmpty || routeParts.isEmpty) {
      return ScheduledBoardsResult(newBoards: [], reviewBoards: []);
    }

    final effectiveScheduleDate =
        PlanBoardSuggestionService.effectivePlanScheduleDate(
          plan,
          referenceDate: referenceDate,
        );
    final (boards, evalsSnapshot, sessionData) = await _scheduleData(
      studentUid,
      plan,
      routeParts,
      serverFresh,
    );

    final boardsByPart = <int, Map<int, Board>>{};
    final allIdsByPart = <int, List<int>>{};
    final boardIdByDocIdByPart = <int, Map<String, int>>{};
    for (final board in boards) {
      boardsByPart.putIfAbsent(
        board.partId,
        () => <int, Board>{},
      )[board.boardId] = board;
      allIdsByPart.putIfAbsent(board.partId, () => <int>[]).add(board.boardId);
      boardIdByDocIdByPart.putIfAbsent(
        board.partId,
        () => <String, int>{},
      )[board.id!] = board.boardId;
    }
    for (final ids in allIdsByPart.values) {
      ids.sort();
    }

    final results = <ScheduledBoardsResult>[];
    final assignmentUpdates = <String, MemorizationPosition>{};
    for (final position in routePositions) {
      final ownedParts = plan.partsForPosition(position);
      final completedReadingByPart = <int, Set<int>>{};
      final completedReadingTodayByPart = <int, Set<int>>{};
      if (plan.planType == 'reading') {
        for (final partId in ownedParts) {
          final ids = allIdsByPart[partId] ?? const <int>[];
          final localPosition = _positionForRoutePart(
            position: position,
            partId: partId,
            firstBoardId: ids.isEmpty ? 1 : ids.first,
            newKeys: position.pendingNewBoardKeys,
            reviewKeys: position.pendingReviewBoardKeys,
            nearReviewKeys: position.pendingNearReviewBoardKeys,
            reinforcementKeys: position.pendingReinforcementBoardKeys,
          );
          completedReadingByPart[partId] =
              PlanBoardSuggestionService.completedReadingBoardIdsForPosition(
                plan: plan,
                position: localPosition,
                boardIdByDocId:
                    boardIdByDocIdByPart[partId] ?? const <String, int>{},
                evalDocs: evalsSnapshot.docs,
                sessionData: sessionData,
              );
          completedReadingTodayByPart[partId] =
              PlanBoardSuggestionService.completedReadingBoardIdsForDate(
                plan: plan,
                position: localPosition,
                boardIdByDocId:
                    boardIdByDocIdByPart[partId] ?? const <String, int>{},
                evalDocs: evalsSnapshot.docs,
                sessionData: sessionData,
                referenceDate: referenceDate ?? DateTime.now(),
              );
        }
      }

      var newKeys = position.pendingNewBoardKeys;
      if (newKeys.isEmpty && position.pendingNewBoardIds.isNotEmpty) {
        newKeys = position.pendingNewBoardIds
            .map((id) => _planBoardKey(position.partId, id))
            .toList();
      }
      var reviewKeys = position.pendingReviewBoardKeys;
      if (reviewKeys.isEmpty && position.pendingReviewBoardIds.isNotEmpty) {
        reviewKeys = position.pendingReviewBoardIds
            .map((id) => _planBoardKey(position.partId, id))
            .toList();
      }
      var nearReviewKeys = position.pendingNearReviewBoardKeys;
      if (nearReviewKeys.isEmpty &&
          position.pendingNearReviewBoardIds.isNotEmpty) {
        nearReviewKeys = position.pendingNearReviewBoardIds
            .map((id) => _planBoardKey(position.partId, id))
            .toList();
      }
      var reinforcementKeys = position.pendingReinforcementBoardKeys;
      if (reinforcementKeys.isEmpty &&
          position.pendingReinforcementBoardIds.isNotEmpty) {
        reinforcementKeys = position.pendingReinforcementBoardIds
            .map((id) => _planBoardKey(position.partId, id))
            .toList();
      }

      var updatedPosition = position;
      var changed = false;
      if (plan.planType == 'reading' &&
          newKeys.isNotEmpty &&
          effectiveScheduleDate != null) {
        final assignmentDate = position.nextNewScheduleDate;
        final isLaterSchedule =
            assignmentDate == null ||
            DateTime(
              assignmentDate.year,
              assignmentDate.month,
              assignmentDate.day,
            ).isBefore(
              DateTime(
                effectiveScheduleDate.year,
                effectiveScheduleDate.month,
                effectiveScheduleDate.day,
              ),
            );
        final assignmentComplete = newKeys.every((key) {
          final parsed = _parsePlanBoardKey(key);
          return parsed != null &&
              (completedReadingByPart[parsed.$1] ?? const <int>{}).contains(
                parsed.$2,
              );
        });
        if (isLaterSchedule && assignmentComplete) {
          newKeys = const [];
          updatedPosition = updatedPosition.copyWith(
            pendingNewBoardIds: const [],
            pendingNewBoardKeys: const [],
            clearNextNewScheduleDate: true,
          );
          changed = true;
        }
      }

      final daySchedule = effectiveScheduleDate == null
          ? null
          : position.getScheduleForDate(effectiveScheduleDate);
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
        final localPosition = _positionForRoutePart(
          position: updatedPosition,
          partId: partId,
          firstBoardId: allIds.isEmpty ? 1 : allIds.first,
          newKeys: newKeys,
          reviewKeys: reviewKeys,
          nearReviewKeys: nearReviewKeys,
          reinforcementKeys: reinforcementKeys,
        );
        final completedReadingIds =
            completedReadingByPart[partId] ?? const <int>{};
        final positionForSuggestion = plan.planType == 'reading'
            ? PlanBoardSuggestionService.positionForReadingSchedule(
                position: localPosition,
                completedBoardIds: completedReadingIds,
                effectiveScheduleDate: effectiveScheduleDate,
              )
            : localPosition;
        final suggestion = await PlanBoardSuggestionService.suggestForPosition(
          studentUid: studentUid,
          plan: plan,
          position: positionForSuggestion,
          allBoards: allBoards,
          allIds: allIds,
          boardIdByDocId: boardIdByDocIdByPart[partId] ?? const <String, int>{},
          evalsSnapshot: evalsSnapshot,
          sessionData: sessionData,
          referenceDate: referenceDate,
          effectiveScheduleDate: effectiveScheduleDate,
          newBoardCountOverride: newKeys.isEmpty ? remainingNew : 0,
          reviewBoardCountOverride: reviewKeys.isEmpty ? remainingReview : 0,
        );
        if (newKeys.isEmpty) remainingNew -= suggestion.newBoards.length;
        if (reviewKeys.isEmpty) {
          remainingReview -= suggestion.reviewBoards.length;
        }
        routeResults.add(
          ScheduledBoardsResult(
            newBoards: suggestion.newBoards,
            reviewBoards: suggestion.reviewBoards,
            nearReviewBoards: suggestion.nearReviewBoards,
            reinforcementBoards: suggestion.reinforcementBoards,
            reviewUnavailablePartIds: suggestion.reviewUnavailablePartIds,
            allBoardsByPart: {
              partId: allBoards.values.toList()
                ..sort((a, b) => a.boardId.compareTo(b.boardId)),
            },
            completedReadingBoardIdsByPart: plan.planType == 'reading'
                ? {partId: completedReadingIds}
                : const {},
            completedReadingBoardIdsTodayByPart: plan.planType == 'reading'
                ? {partId: completedReadingTodayByPart[partId] ?? const <int>{}}
                : const {},
            approvedMemorizationBoardIdsByPart: plan.planType == 'memorization'
                ? {
                    partId: _approvedMemorizationBoards(
                      boardIdByDocIdByPart[partId] ?? const {},
                      evalsSnapshot.docs,
                    ),
                  }
                : const {},
          ),
        );
      }

      final positionResult = aggregatePositionResults(routeResults);
      results.add(positionResult);
      if (effectiveScheduleDate == null) continue;

      if (newKeys.isEmpty && positionResult.newBoards.isNotEmpty) {
        newKeys = positionResult.newBoards
            .map((board) => _planBoardKey(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingNewBoardIds: const [],
          pendingNewBoardKeys: newKeys,
          nextNewScheduleDate: effectiveScheduleDate,
        );
        changed = true;
      }
      if (plan.planType == 'memorization' &&
          reviewKeys.isEmpty &&
          positionResult.reviewBoards.isNotEmpty) {
        final last = positionResult.reviewBoards.last;
        reviewKeys = positionResult.reviewBoards
            .map((board) => _planBoardKey(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingReviewBoardIds: const [],
          pendingReviewBoardKeys: reviewKeys,
          nextReviewScheduleDate: effectiveScheduleDate,
          pendingReviewRotationEndBoardId: last.boardId,
          pendingReviewRotationEndBoardKey: _planBoardKey(
            last.partId,
            last.boardId,
          ),
        );
        changed = true;
      }
      if (plan.planType == 'memorization' &&
          nearReviewKeys.isEmpty &&
          positionResult.nearReviewBoards.isNotEmpty) {
        nearReviewKeys = positionResult.nearReviewBoards
            .map((board) => _planBoardKey(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingNearReviewBoardIds: const [],
          pendingNearReviewBoardKeys: nearReviewKeys,
          nextNearReviewScheduleDate: effectiveScheduleDate,
        );
        changed = true;
      }
      if (plan.planType == 'memorization' &&
          reinforcementKeys.isEmpty &&
          positionResult.reinforcementBoards.isNotEmpty) {
        reinforcementKeys = positionResult.reinforcementBoards
            .map((board) => _planBoardKey(board.partId, board.boardId))
            .toList();
        updatedPosition = updatedPosition.copyWith(
          pendingReinforcementBoardIds: const [],
          pendingReinforcementBoardKeys: reinforcementKeys,
          nextReinforcementScheduleDate: effectiveScheduleDate,
        );
        changed = true;
      }
      if (changed) assignmentUpdates[position.id] = updatedPosition;
    }

    if (assignmentUpdates.isNotEmpty) {
      await _firestoreService.commitPendingStudyPlanAssignments(
        planId: plan.id,
        assignments: assignmentUpdates,
      );
      final freshPlan = await _firestoreService.getStudyPlan(
        studentUid,
        planType: plan.planType,
        recalculateProgress: false,
      );
      if (freshPlan != null) {
        if (_currentPlan?.id == plan.id) _currentPlan = freshPlan;
        if (_readingPlan?.id == plan.id) _setReadingPlan(freshPlan);
        notifyListeners();
      }
    }
    final combined = aggregatePositionResults(results);
    if (partId == null) return combined;
    final partBoards = combined.allBoardsByPart[partId];
    final completedReading = combined.completedReadingBoardIdsByPart[partId];
    final completedReadingToday =
        combined.completedReadingBoardIdsTodayByPart[partId];
    return ScheduledBoardsResult(
      newBoards: combined.newBoards
          .where((board) => board.partId == partId)
          .toList(),
      reviewBoards: combined.reviewBoards
          .where((board) => board.partId == partId)
          .toList(),
      nearReviewBoards: combined.nearReviewBoards
          .where((board) => board.partId == partId)
          .toList(),
      reinforcementBoards: combined.reinforcementBoards
          .where((board) => board.partId == partId)
          .toList(),
      reviewUnavailablePartIds: combined.reviewUnavailablePartIds,
      allBoardsByPart: partBoards == null ? {} : {partId: partBoards},
      completedReadingBoardIdsByPart: completedReading == null
          ? {}
          : {partId: completedReading},
      completedReadingBoardIdsTodayByPart: completedReadingToday == null
          ? {}
          : {partId: completedReadingToday},
      approvedMemorizationBoardIdsByPart:
          combined.approvedMemorizationBoardIdsByPart.containsKey(partId)
          ? {partId: combined.approvedMemorizationBoardIdsByPart[partId]!}
          : const {},
    );
  }

  static Set<int> _approvedMemorizationBoards(
    Map<String, int> boardIdsByDocument,
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> evaluations,
  ) => {
    for (final evaluation in evaluations)
      if (boardIdsByDocument[evaluation.id] case final boardId?)
        if (PlanBoardSuggestionService.hasApprovedMemorization(
          evaluation.data(),
        ))
          boardId,
  };

  Future<Board?> getNextBoardForPlan({
    required String studentUid,
    required StudyPlan plan,
    bool serverFresh = false,
  }) async {
    if (plan.positions.isEmpty) return null;

    final hasImplicitRoute =
        plan.targetParts.isNotEmpty &&
        plan.positions.any(
          (position) => plan.partsForPosition(position).length > 1,
        );
    if (hasImplicitRoute) {
      return _getNextBoardForSelectedPartsRoute(
        studentUid: studentUid,
        plan: plan,
        serverFresh: serverFresh,
      );
    }

    final planPositions = plan.positions;
    final partIds = planPositions.map((p) => p.partId).toSet().toList();
    final (boards, evalsSnapshot, sessionData) = await _scheduleData(
      studentUid,
      plan,
      partIds,
      serverFresh,
    );

    if (plan.planType == 'memorization') {
      final boardsByPart = <int, List<Board>>{};
      final boardByDocId = <String, int>{};
      final boardPartByDocId = <String, int>{};
      for (final board in boards) {
        boardsByPart.putIfAbsent(board.partId, () => []).add(board);
        boardByDocId[board.id!] = board.boardId;
        boardPartByDocId[board.id!] = board.partId;
      }

      // أرقام الألواح تتكرر بين الأجزاء، لذا نرصد المحفوظ لكل جزء على حدة
      // ليبقى تقدم كل موضع معزولاً داخل جزئه.
      final recitedByPart = <int, Set<int>>{};
      for (final doc in evalsSnapshot.docs) {
        if (PlanBoardSuggestionService.hasApprovedMemorization(doc.data())) {
          final bid = boardByDocId[doc.id];
          final pid = boardPartByDocId[doc.id];
          if (bid != null && pid != null) {
            recitedByPart.putIfAbsent(pid, () => <int>{}).add(bid);
          }
        }
      }

      return nextBoardForPositions(
        positions: planPositions,
        boardsByPart: boardsByPart,
        recitedByPart: recitedByPart,
      );
    }

    // Reading continuation is based on actual reading events, not the count of
    // perfectly memorized boards. Board numbers are resolved from Firestore so
    // a completed plan returns null instead of looping on its last page.
    final boardsByPart = <int, List<Board>>{};
    final boardIdByDocId = <String, int>{};
    final partIdByDocId = <String, int>{};
    for (final board in boards) {
      boardsByPart.putIfAbsent(board.partId, () => <Board>[]).add(board);
      boardIdByDocId[board.id!] = board.boardId;
      partIdByDocId[board.id!] = board.partId;
    }

    for (final position in planPositions) {
      final positionBoardIds = {
        for (final entry in boardIdByDocId.entries)
          if (partIdByDocId[entry.key] == position.partId)
            entry.key: entry.value,
      };
      final completed =
          PlanBoardSuggestionService.completedReadingBoardIdsForPosition(
            plan: plan,
            position: position,
            boardIdByDocId: positionBoardIds,
            evalDocs: evalsSnapshot.docs,
            sessionData: sessionData,
          );
      final candidates = List<Board>.from(
        boardsByPart[position.partId] ?? const <Board>[],
      )..sort((a, b) => a.boardId.compareTo(b.boardId));
      for (final board in candidates) {
        if (board.boardId >= position.startBoardId &&
            !completed.contains(board.boardId)) {
          return board;
        }
      }
    }
    return null;
  }

  Future<Board?> _getNextBoardForSelectedPartsRoute({
    required String studentUid,
    required StudyPlan plan,
    required bool serverFresh,
  }) async {
    final routePositions = plan.routeOrderedPositions;
    final routeParts = plan.orderedRouteParts.toSet().toList();
    if (routePositions.isEmpty || routeParts.isEmpty) return null;

    final (boards, evalsSnapshot, sessionData) = await _scheduleData(
      studentUid,
      plan,
      routeParts,
      serverFresh,
    );

    final boardsByPart = <int, List<Board>>{};
    final boardIdByDocIdByPart = <int, Map<String, int>>{};
    final recitedByPart = <int, Set<int>>{};
    for (final board in boards) {
      boardsByPart.putIfAbsent(board.partId, () => <Board>[]).add(board);
      boardIdByDocIdByPart.putIfAbsent(
        board.partId,
        () => <String, int>{},
      )[board.id!] = board.boardId;
    }
    for (final partBoards in boardsByPart.values) {
      partBoards.sort((a, b) => a.boardId.compareTo(b.boardId));
    }

    if (plan.planType == 'memorization') {
      final partIdByDocId = <String, int>{
        for (final entry in boardIdByDocIdByPart.entries)
          for (final docId in entry.value.keys) docId: entry.key,
      };
      final boardIdByDocId = <String, int>{
        for (final entry in boardIdByDocIdByPart.entries) ...entry.value,
      };
      for (final doc in evalsSnapshot.docs) {
        if (!PlanBoardSuggestionService.hasApprovedMemorization(doc.data())) {
          continue;
        }
        final partId = partIdByDocId[doc.id];
        final boardId = boardIdByDocId[doc.id];
        if (partId != null && boardId != null) {
          recitedByPart.putIfAbsent(partId, () => <int>{}).add(boardId);
        }
      }

      for (final position in routePositions) {
        for (final partId in plan.partsForPosition(position)) {
          final candidates = boardsByPart[partId] ?? const <Board>[];
          final firstBoardId = candidates.isEmpty
              ? 1
              : candidates.first.boardId;
          final startBoardId = partId == position.partId
              ? position.startBoardId
              : firstBoardId;
          for (final board in candidates) {
            if (board.boardId < startBoardId) continue;
            if (!(recitedByPart[partId] ?? const <int>{}).contains(
              board.boardId,
            )) {
              return board;
            }
          }
        }
      }
      return null;
    }

    for (final position in routePositions) {
      for (final partId in plan.partsForPosition(position)) {
        final candidates = boardsByPart[partId] ?? const <Board>[];
        final firstBoardId = candidates.isEmpty ? 1 : candidates.first.boardId;
        final localPosition = _positionForRoutePart(
          position: position,
          partId: partId,
          firstBoardId: firstBoardId,
          newKeys: position.pendingNewBoardKeys,
          reviewKeys: position.pendingReviewBoardKeys,
          nearReviewKeys: position.pendingNearReviewBoardKeys,
          reinforcementKeys: position.pendingReinforcementBoardKeys,
        );
        final completed =
            PlanBoardSuggestionService.completedReadingBoardIdsForPosition(
              plan: plan,
              position: localPosition,
              boardIdByDocId:
                  boardIdByDocIdByPart[partId] ?? const <String, int>{},
              evalDocs: evalsSnapshot.docs,
              sessionData: sessionData,
            );
        for (final board in candidates) {
          if (board.boardId >= localPosition.startBoardId &&
              !completed.contains(board.boardId)) {
            return board;
          }
        }
      }
    }
    return null;
  }

  /// أول لوح غير معتمد من بداية نطاق الموضع، بترتيب مواضع الخطة.
  /// مؤشر القراءة لا يُسقط صفحة ما زالت غير معتمدة.
  static Board? nextBoardForPositions({
    required List<MemorizationPosition> positions,
    required Map<int, List<Board>> boardsByPart,
    required Map<int, Set<int>> recitedByPart,
  }) {
    for (final pos in positions) {
      final partBoards = boardsByPart[pos.partId];
      if (partBoards == null || partBoards.isEmpty) continue;
      final recited = recitedByPart[pos.partId] ?? const <int>{};
      final sorted = List<Board>.from(partBoards)
        ..sort((a, b) => a.boardId.compareTo(b.boardId));
      for (final board in sorted) {
        if (board.boardId >= pos.startBoardId &&
            !recited.contains(board.boardId)) {
          return board;
        }
      }
    }
    return null;
  }

  Future<PlanStartResult> resolvePlanStartPosition({
    required String studentUid,
    required StudyPlan plan,
    DateTime? referenceDate,
    bool serverFresh = false,
  }) async {
    final result = await getTodayScheduledBoards(
      studentUid: studentUid,
      plan: plan,
      referenceDate: referenceDate,
      serverFresh: serverFresh,
    );

    final isMemorizationPlan = plan.planType == 'memorization';
    final Map<String, BoardCategory>? memoCategoryMap =
        isMemorizationPlan && result.allSortedBoards.isNotEmpty
        ? buildCategoryMap(
            plan.positions.expand(
              (p) => plan
                  .partsForPosition(p)
                  .map(
                    (partId) => BoardCategoryAssignmentGroup(
                      partId: partId,
                      boardIds: result.newBoards
                          .where((b) => b.partId == partId)
                          .map((b) => b.boardId)
                          .toList(),
                      reviewBoardIds: result.reviewBoards
                          .where((b) => b.partId == partId)
                          .map((b) => b.boardId)
                          .toList(),
                      nearReviewBoardIds: result.nearReviewBoards
                          .where((b) => b.partId == partId)
                          .map((b) => b.boardId)
                          .toList(),
                      reinforcementBoardIds: result.reinforcementBoards
                          .where((b) => b.partId == partId)
                          .map((b) => b.boardId)
                          .toList(),
                    ),
                  ),
            ),
          )
        : null;

    // خطة الحفظ يجب أن تعرض نفس القائمة اليومية التي يستخدمها طلب التسميع.
    // عند انتهاء مقرر اليوم نفتح اللوح التالي غير المحفوظ للتقدم الاختياري؛
    // إبقاؤه خارج scheduledBoards يمنع احتسابه ضمن طلب التسميع الرسمي.
    if (isMemorizationPlan) {
      var startBoard = firstDueMemorizationBoard(result);
      startBoard ??= await getNextBoardForPlan(
        studentUid: studentUid,
        plan: plan,
        serverFresh: serverFresh,
      );
      return PlanStartResult(
        startBoard: startBoard,
        scheduledBoards: result.allSortedBoards,
        categoryMap: memoCategoryMap,
      );
    }

    if (result.allSortedBoards.isNotEmpty) {
      final Map<String, int> readCounts = {};

      for (final partId in plan.orderedRouteParts.toSet()) {
        final completedIds =
            result.completedReadingBoardIdsByPart[partId] ?? const <int>{};
        final positionBoards =
            result.allBoardsByPart[partId] ?? const <Board>[];
        for (final board in positionBoards) {
          if (completedIds.contains(board.boardId)) readCounts[board.id!] = 1;
        }
      }

      final pendingBoards = pendingBoardsForPlan(
        result.allSortedBoards,
        readCounts,
        false,
      );

      final nextBoard = plan.orderedRouteParts.length > plan.positions.length
          ? await getNextBoardForPlan(
              studentUid: studentUid,
              plan: plan,
              serverFresh: serverFresh,
            )
          : PlanBoardSuggestionService.nextUnreadReadingBoard(
              positions: plan.positions,
              boardsByPart: result.allBoardsByPart,
              completedBoardIdsByPart: result.completedReadingBoardIdsByPart,
            );
      return resolveReadingPlanResult(
        pendingBoards: pendingBoards,
        nextBoard: nextBoard,
        assignedBoards: result.allSortedBoards,
      );
    }

    final nextBoard = plan.orderedRouteParts.length > plan.positions.length
        ? await getNextBoardForPlan(
            studentUid: studentUid,
            plan: plan,
            serverFresh: serverFresh,
          )
        : PlanBoardSuggestionService.nextUnreadReadingBoard(
            positions: plan.positions,
            boardsByPart: result.allBoardsByPart,
            completedBoardIdsByPart: result.completedReadingBoardIdsByPart,
          );
    return resolveReadingPlanResult(
      pendingBoards: const [],
      nextBoard: nextBoard,
    );
  }

  static Board? firstDueMemorizationBoard(ScheduledBoardsResult schedule) {
    final due = buildDeduplicatedNavigableBoards(
      newBoards: schedule.newBoards.where((board) {
        final approved =
            schedule.approvedMemorizationBoardIdsByPart[board.partId];
        return approved == null || !approved.contains(board.boardId);
      }).toList(),
      reviewBoards: schedule.reviewBoards,
      nearReviewBoards: schedule.nearReviewBoards,
      reinforcementBoards: schedule.reinforcementBoards,
    );
    return due.isEmpty ? null : due.first;
  }

  /// المواضع اختيارات بداية لمسارات تغطي الأجزاء المستهدفة بالترتيب؛
  /// لا يلزم إنشاء موضع مستقل لكل جزء.
  static String? validatePositionParts({
    required List<int> targetParts,
    required Iterable<int> positionPartIds,
  }) {
    final targetSet = targetParts.toSet();
    final seen = <int>{};
    for (final partId in positionPartIds) {
      if (!targetSet.contains(partId)) {
        return 'الجزء $partId غير ضمن الأجزاء المستهدفة المختارة';
      }
      if (!seen.add(partId)) {
        return 'الجزء $partId مكرر في أكثر من موضع';
      }
    }
    return null;
  }

  /// يجمع نتائج الاقتراحات لكل المواضع مع الحفاظ على قوائم الجديد والمراجعة
  /// والتعزيز (التقوية الملونة) بدل إسقاط التعزيز.
  static ScheduledBoardsResult aggregatePositionResults(
    Iterable<ScheduledBoardsResult> results,
  ) {
    final newBoards = <Board>[];
    final reviewBoards = <Board>[];
    final nearReviewBoards = <Board>[];
    final reinforcementBoards = <Board>[];
    final reviewUnavailablePartIds = <int>{};
    final allBoardsByPart = <int, List<Board>>{};
    final completedReadingBoardIdsByPart = <int, Set<int>>{};
    final completedReadingBoardIdsTodayByPart = <int, Set<int>>{};
    final approvedMemorizationBoardIdsByPart = <int, Set<int>>{};
    for (final r in results) {
      newBoards.addAll(r.newBoards);
      reviewBoards.addAll(r.reviewBoards);
      nearReviewBoards.addAll(r.nearReviewBoards);
      reinforcementBoards.addAll(r.reinforcementBoards);
      reviewUnavailablePartIds.addAll(r.reviewUnavailablePartIds);
      allBoardsByPart.addAll(r.allBoardsByPart);
      completedReadingBoardIdsByPart.addAll(r.completedReadingBoardIdsByPart);
      completedReadingBoardIdsTodayByPart.addAll(
        r.completedReadingBoardIdsTodayByPart,
      );
      approvedMemorizationBoardIdsByPart.addAll(
        r.approvedMemorizationBoardIdsByPart,
      );
    }
    return ScheduledBoardsResult(
      newBoards: newBoards,
      reviewBoards: reviewBoards,
      nearReviewBoards: nearReviewBoards,
      reinforcementBoards: reinforcementBoards,
      reviewUnavailablePartIds: reviewUnavailablePartIds,
      allBoardsByPart: allBoardsByPart,
      completedReadingBoardIdsByPart: completedReadingBoardIdsByPart,
      completedReadingBoardIdsTodayByPart: completedReadingBoardIdsTodayByPart,
      approvedMemorizationBoardIdsByPart: approvedMemorizationBoardIdsByPart,
    );
  }

  /// يحدد موضع البداية داخل قائمة الألواح المقررة: أول لوح غير مقروء.
  /// يرجع null إذا كانت كل الألواح مقروءة (ليستمر المتصل في منطق التالية).
  static PlanStartResult? resolveMemorizationStart({
    required List<Board> pendingBoards,
    required Map<String, int> readCounts,
    Map<String, BoardCategory>? categoryMap,
  }) {
    for (final board in pendingBoards) {
      if (board.id != null && (readCounts[board.id!] ?? 0) == 0) {
        return PlanStartResult(
          startBoard: board,
          scheduledBoards: pendingBoards,
          categoryMap: categoryMap,
        );
      }
    }
    return null;
  }

  static List<Board> pendingBoardsForPlan(
    List<Board> allBoards,
    Map<String, int> readCounts,
    bool isMemorizationPlan,
  ) {
    if (isMemorizationPlan) return allBoards;
    return allBoards
        .where((b) => b.id == null || (readCounts[b.id!] ?? 0) == 0)
        .toList();
  }

  static PlanStartResult resolveReadingPlanResult({
    required List<Board> pendingBoards,
    required Board? nextBoard,
    List<Board>? assignedBoards,
  }) {
    if (pendingBoards.isNotEmpty) {
      final startBoard = pendingBoards.firstWhere(
        (b) => b.id != null,
        orElse: () => pendingBoards.first,
      );
      return PlanStartResult(
        startBoard: startBoard,
        scheduledBoards: assignedBoards ?? pendingBoards,
      );
    }
    if (nextBoard != null) {
      final hasCompletedDailyAssignment =
          assignedBoards?.isNotEmpty ?? pendingBoards.isNotEmpty;
      return PlanStartResult(
        startBoard: nextBoard,
        // The next unread page is optional progress beyond today's official
        // quota; it must not be reported as an assigned daily board.
        scheduledBoards: assignedBoards ?? const [],
        optionalProgressNotice: hasCompletedDailyAssignment
            ? 'مقرر اليوم اكتمل؛ الصفحة التالية اختيارية وخارج مقرر اليوم.'
            : 'لا توجد صفحات مقررة لليوم؛ يمكنك متابعة القراءة بهذه الصفحة كقراءة إضافية.',
      );
    }
    return PlanStartResult(
      completionNotice: 'أكملت جميع صفحات القراءة المقررة',
    );
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
