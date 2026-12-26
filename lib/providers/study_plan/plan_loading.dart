// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../study_plan_provider.dart';

/// Loads the plans and follows new evaluations.
extension _PlanLoading on StudyPlanProvider {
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
}
