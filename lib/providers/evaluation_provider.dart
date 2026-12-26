import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../core/services/services.dart';
import '../core/models/models.dart';
import '../core/utils/utils.dart';
import '../core/utils/reading_count_delta.dart';
import '../core/offline/offline.dart';
import '../core/offline/board_finalizer.dart';
import '../features/evaluation/widgets/evaluation_summary.dart';

/// The save of a board waits behind older unsynced work of the same board.
/// The new work is stored and will replay after the older work.
class BoardFinalizationBlocked implements Exception {
  const BoardFinalizationBlocked(this.olderItemId);
  final String olderItemId;
  @override
  String toString() =>
      'BoardFinalizationBlocked: older unsynced work $olderItemId comes first';
}

/// The session was not ended because its evaluations are still queued.
class SessionAwaitingSync implements Exception {
  const SessionAwaitingSync();

  @override
  String toString() =>
      'لم تُرفع نتائج التقييم بعد. حُفظت على الجهاز وستُنهى الجلسة تلقائيًا بعد رفعها.';
}

class SessionCompletion {
  const SessionCompletion({
    required this.totalMistakes,
    required this.criticalMistakes,
    required this.completedBoardDocIds,
    required this.isRushed,
    required this.isPerfect,
  });

  final int totalMistakes;
  final int criticalMistakes;
  final List<String> completedBoardDocIds;
  final bool isRushed;
  final bool isPerfect;
}

/// A pending swipe is durable locally, but server reads can still be stale.
enum SwipeWriteResult { pending, committed }

class EvaluationProvider extends ChangeNotifier {
  /// All parameters are optional test seams; production uses Firebase,
  /// Hive and the connectivity service.
  EvaluationProvider({
    FirestoreService? firestoreService,
    BoardFinalizationStore? finalizationStore,
    String? Function()? currentAccountUid,
    bool Function()? isOnline,
    Stream<ConnectionStatus>? connectivityChanges,
    Stream<String?>? accountChanges,
    OfflineCacheService? cacheService,
    Future<void> Function(SyncQueueItem)? sessionCompleter,
  }) : _firestoreOverride = firestoreService,
       _storeOverride = finalizationStore,
       _accountOverride = currentAccountUid,
       _onlineOverride = isOnline,
       _connectivityChangesOverride = connectivityChanges,
       _accountChangesOverride = accountChanges,
       _cacheOverride = cacheService,
       _sessionCompleter = sessionCompleter;

  final Future<void> Function(SyncQueueItem)? _sessionCompleter;

  final BoardFinalizationStore? _storeOverride;
  final String? Function()? _accountOverride;
  final bool Function()? _onlineOverride;
  final Stream<ConnectionStatus>? _connectivityChangesOverride;
  final Stream<String?>? _accountChangesOverride;
  final OfflineCacheService? _cacheOverride;

  // Services are created lazily so the pure scope/state contract can be
  // exercised in unit tests without Firebase/Hive/plugin initialization.
  final FirestoreService? _firestoreOverride;
  late final FirestoreService _firestoreService =
      _firestoreOverride ?? FirestoreService();
  late final OfflineCacheService _cacheService =
      _cacheOverride ?? OfflineCacheService();
  late final SyncQueueService _syncQueue = SyncQueueService();
  late final ConnectivityService _connectivity = ConnectivityService();
  late final BoardFinalizer _finalizer = BoardFinalizer(
    _storeOverride ?? FirestoreBoardFinalizationStore(),
  );

  bool get _online => _onlineOverride?.call() ?? _connectivity.isOnline;
  String? _accountUid() =>
      _accountOverride != null
          ? _accountOverride()
          : FirebaseAuth.instance.currentUser?.uid;

  StreamSubscription<ConnectionStatus>? _connectivitySub;
  StreamSubscription<String?>? _accountSub;
  bool _replayWired = false;
  bool _disposed = false;
  Future<void>? _replayInFlight;
  bool _replayRequested = false;
  final Map<String, Future<BoardFinalizationOutcome>> _jobsInFlight = {};
  final _swipesInFlight = <String, Future<SwipeWriteResult>>{};
  final _swipeRetries = <String, Timer>{};
  final _swipeTotals =
      StreamController<({String studentUid, int total})>.broadcast();
  Stream<({String studentUid, int total})> get swipeTotals => _swipeTotals.stream;
  // Finalizations of one (student, board) run one after another, so two
  // sessions never plan healing from the same snapshot on this device.
  final Map<String, Future<void>> _boardTails = {};

  static String _scopeKey(String studentUid, String boardDocId) =>
      '$studentUid\u0000$boardDocId';

  final Map<String, List<Mistake>> _mistakesByScope = {};
  final _approvedByScope = <String, List<Mistake>>{};
  Object? _draftOwner;
  String? _draftSessionId;

  void beginMistakeSession(Object owner, {String? sessionId}) {
    _resetMistakes();
    _draftOwner = owner;
    _draftSessionId = sessionId;
  }

  void discardMistakeSession(Object owner) {
    if (!identical(owner, _draftOwner)) return;
    _resetMistakes();
  }

  Mistake? get lastDraft => currentMistakes
      .where((m) => _newMistakeIdsThisSession.contains(m.id))
      .lastOrNull;

  final Set<String> _newMistakeIdsThisSession = {};
  Set<String> get newMistakeIdsThisSession => _newMistakeIdsThisSession;

  String? _currentStudentUid;

  List<Mistake> get currentMistakes {
    final uid = _currentStudentUid;
    final board = _currentBoardId;
    if (uid == null || board == null) return [];
    return _mistakesByScope[_scopeKey(uid, board)] ?? [];
  }

  List<Mistake> get allSessionMistakes {
    final uid = _currentStudentUid;
    if (uid == null) return [];
    final List<Mistake> list = [];
    final prefix = '$uid\u0000';
    for (final entry in _mistakesByScope.entries) {
      if (entry.key.startsWith(prefix)) {
        list.addAll(entry.value);
      }
    }
    return list;
  }

  int get sessionMistakesCount => allSessionMistakes
      .where((m) => _newMistakeIdsThisSession.contains(m.id))
      .length;
  int get sessionCriticalMistakesCount => allSessionMistakes
      .where((m) => _newMistakeIdsThisSession.contains(m.id) && m.severity >= 3)
      .length;

  String? _currentBoardId;
  int _currentBoardNumber = 1;
  int _currentPageNumber = 1;
  int _currentSeverity = 0;
  int get currentSeverity => _currentSeverity;

  List<EvaluationSummary> _allEvaluations = [];
  String? _evaluationsUid;
  List<EvaluationSummary> get allEvaluations => _allEvaluations;

  List<Mistake> _allMistakes = [];
  List<Mistake> get allMistakes => _allMistakes;

  bool _isSaving = false;
  bool get isSaving => _isSaving;

  bool _isOfflineMode = false;
  bool get isOfflineMode => _isOfflineMode;

  /// Unsynced work (pending or failed) of the signed-in account only.
  int get pendingSyncCount {
    final owner = _accountUid();
    return owner == null ? 0 : _syncQueue.unsyncedCountFor(owner);
  }

  bool hasPendingSwipesFor(String studentUid) {
    final owner = _accountUid();
    return owner != null && _syncQueue.hasPendingSwipes(owner, studentUid);
  }

  /// Items of the signed-in account that failed [SyncQueueService.maxRetries]
  /// times. They are kept until retried or explicitly discarded.
  List<SyncQueueItem> get failedSyncItems {
    final owner = _accountUid();
    return owner == null ? const [] : _syncQueue.failedItemsFor(owner);
  }

  int get failedSyncCount => failedSyncItems.length;

  Future<void> retryFailedSyncItem(String itemId) async {
    final item = _syncQueue.getItem(itemId);
    if (item == null || item.ownerUid != _accountUid()) return;
    await _syncQueue.resetFailed(itemId);
    // Offline, the replay returns early; the list must still update.
    if (!_disposed) notifyListeners();
    await processSyncQueue();
  }

  Future<void> discardSyncItem(String itemId) async {
    final item = _syncQueue.getItem(itemId);
    final owner = _accountUid();
    if (item == null || owner == null || item.ownerUid != owner) return;
    if (item.action == SyncAction.finalizeBoard) {
      await _excludeDiscardedBoard(item, owner);
      if (_accountUid() != owner) return;
    }
    await _syncQueue.removeFromQueue(itemId);
    if (!_disposed) notifyListeners();
    // Work of the same board that waited behind this item can now run.
    await processSyncQueue();
  }

  Future<void> _excludeDiscardedBoard(SyncQueueItem item, String owner) async {
    final session = item.payload['sessionId'];
    if (session is! String || session.isEmpty) return;
    final endId = 'end|$owner|$session';
    final board = item.boardDocId;
    final marker = BoardFinalizer.markerIdFor(
      sessionId: session,
      boardDocId: board,
      updateEvaluationDoc: true,
      hasObligations: false,
    )!;
    if (_syncQueue.getItem(endId) == null) return;
    // Another save may already have published the board (e.g. a lost ACK).
    var recheck = false;
    try {
      if (await _finalizer.store.markerExists(item.studentUid, marker)) return;
    } catch (error) {
      // Offline, exclude the board now and check for a saved marker on replay.
      recheck = true;
      debugPrint('Could not verify discarded board marker: $error');
    }
    final end = _syncQueue.getItem(endId);
    if (end == null ||
        end.action != SyncAction.completeSession ||
        end.ownerUid != owner ||
        end.studentUid != item.studentUid ||
        end.payload['sessionId'] != session ||
        _accountUid() != owner ||
        _syncQueue.getItem(item.id) == null) {
      return;
    }
    final ids = List<String>.from(end.payload['completedBoardDocIds'] as List);
    if (!ids.contains(board)) return;
    if (_syncQueue.getPendingItems().any(
      (other) =>
          other.id != item.id &&
          other.action == SyncAction.finalizeBoard &&
          other.ownerUid == owner &&
          other.studentUid == item.studentUid &&
          other.payload['sessionId'] == session &&
          other.boardDocId == board,
    )) {
      return;
    }
    // Persist first: replay is blocked while the discarded job still exists.
    await _syncQueue.updatePayload(endId, {
      ...end.payload,
      'completedBoardDocIds': ids.where((id) => id != board).toList(),
      if (recheck)
        'discardedBoardMarkers': {
          ...?end.payload['discardedBoardMarkers'] as Map?,
          board: marker,
        },
    });
  }

  Future<SyncQueueItem> _restoreSavedBoards(SyncQueueItem end) async {
    final markers = end.payload['discardedBoardMarkers'] as Map?;
    if (markers == null) return end;
    final ids = List<String>.from(end.payload['completedBoardDocIds'] as List);
    for (final entry in markers.entries) {
      if (_accountUid() != end.ownerUid || _disposed) break;
      final board = entry.key as String;
      if (ids.contains(board)) continue;
      try {
        final saved = await _finalizer.store.markerExists(
          end.studentUid,
          entry.value as String,
        );
        if (saved) ids.add(board);
      } catch (error) {
        // An unreadable marker cannot strand an explicitly discarded job.
        debugPrint('Could not restore discarded board: $error');
      }
    }
    return end.copyWith(payload: {
      ...end.payload,
      'completedBoardDocIds': ids,
    }..remove('discardedBoardMarkers'));
  }

  Stream<void> get syncStatusStream {
    return _connectivity.statusStream.map((status) {
      _isOfflineMode = status == ConnectionStatus.offline;
      notifyListeners();
      if (status == ConnectionStatus.online) {
        processSyncQueue();
      }
    });
  }

  /// Starts automatic replay once: when the connection returns or an
  /// account signs in, that account's queued work is replayed.
  void ensureSyncReplay() {
    if (_replayWired || _disposed) return;
    _replayWired = true;
    final connectivity =
        _connectivityChangesOverride ?? _connectivity.statusStream;
    _connectivitySub = connectivity.listen((status) {
      _isOfflineMode = status == ConnectionStatus.offline;
      if (status == ConnectionStatus.online) unawaited(processSyncQueue());
    });
    final accounts =
        _accountChangesOverride ??
        FirebaseAuth.instance.authStateChanges().map((u) => u?.uid);
    _accountSub = accounts.listen((uid) {
      if (uid != null) unawaited(processSyncQueue());
    });
    if (_online) unawaited(processSyncQueue());
  }

  @override
  void dispose() {
    _disposed = true;
    _connectivitySub?.cancel();
    _accountSub?.cancel();
    for (final timer in _swipeRetries.values) {
      timer.cancel();
    }
    _swipeRetries.clear();
    _swipeTotals.close();
    _connectivity.dispose();
    super.dispose();
  }

  void setBoard(
    String boardDocId, {
    required String studentUid,
    int pageNumber = 1,
    int boardNumber = 1,
  }) {
    _currentStudentUid = studentUid;
    _currentBoardId = boardDocId;
    _currentBoardNumber = boardNumber;
    _currentPageNumber = pageNumber;
    _mistakesByScope.putIfAbsent(_scopeKey(studentUid, boardDocId), () => []);
    notifyListeners();
  }

  // Neutralises the active scope so currentMistakes cannot fall back to a
  // previous user/board during the first frame after a route/board change.
  // Scoped maps are preserved; only the active selection is cleared.
  void clearActiveMistakeScope() {
    _currentStudentUid = null;
    _currentBoardId = null;
    notifyListeners();
  }

  void setPageNumber(int pageNumber) {
    _currentPageNumber = pageNumber;
    notifyListeners();
  }

  Future<void> loadExistingMistakesToBoard(
    String studentUid,
    String boardDocId, {
    bool notify = false,
  }) async {
    final owner = _draftOwner;
    void apply(List<Mistake> history) {
      if (!identical(owner, _draftOwner)) return;
      _mergeHistory(_scopeKey(studentUid, boardDocId), history);
      if (notify) notifyListeners();
    }
        ensureSyncReplay();
    final current = _cacheGuard(_accountUid(), studentUid);
    final mistakes = await getMistakesForBoard(
      studentUid: studentUid,
      boardDocId: boardDocId,
    );
    if (!current()) return;
    apply(mistakes);
  }

  void setSeverity(int severity) {
    _currentSeverity = severity;
    notifyListeners();
  }

  Mistake? addMistake(
    List<List<Map<String, double>>> paths, {
    bool disableTimeMerge = false,
    String? tappedId,
  }) {
    final uid = _currentStudentUid;
    final board = _currentBoardId;
    if (board == null || uid == null) return null;

    final key = _scopeKey(uid, board);
    final existingMistakes = _mistakesByScope[key] ?? [];
    final now = DateTime.now();

    // An explicit tap or overlap takes precedence over freehand time merging.
    Mistake? target = existingMistakes.where((m) => tappedId != null
        ? m.id == tappedId
        : HealingAlgorithm.sameLocation(m.paths, paths)).firstOrNull;
    if (tappedId != null && target == null) return null;
    if (target == null && !disableTimeMerge) {
      final recent = lastDraft;
      if (recent != null &&
          now.difference(recent.timestamp).inMilliseconds <= 2500) {
        target = recent;
      }
    }
    final draft = target != null && _newMistakeIdsThisSession.contains(target.id);
    final mark = Mistake(
      id: target?.id ?? now.microsecondsSinceEpoch.toString(),
      sessionId: '',
      boardDocId: board,
      boardNumber: _currentBoardNumber,
      pageNumber: _currentPageNumber,
      severity: math.max(
        _currentSeverity,
        target == null ? 0 : math.min(3, target.severity + (draft ? 0 : 1)),
      ),
      paths: target == null || tappedId != null
          ? paths
          : [...target.paths, ...paths],
      timestamp: now,
      markCount: target == null ? 1 : target.markCount + (draft ? 0 : 1),
    );
    _newMistakeIdsThisSession.add(mark.id);
    _mistakesByScope[key] = [
      ...existingMistakes.where((m) => m.id != mark.id),
      mark,
    ];
    notifyListeners();
    return mark;
  }

  void updateLocalMistakesForBoard(
    String studentUid,
    String boardDocId,
    List<Mistake> mistakes,
  ) {
    _mergeHistory(_scopeKey(studentUid, boardDocId), mistakes);
    notifyListeners();
  }

  void _mergeHistory(String key, List<Mistake> history) {
    final drafts = (_mistakesByScope[key] ?? const <Mistake>[])
        .where((m) => _newMistakeIdsThisSession.contains(m.id))
        .toList();
    final merged = HealingAlgorithm.reconcileDrafts(
      drafts,
      history.where((m) => m.sessionId != _draftSessionId),
    );
    _newMistakeIdsThisSession
      ..removeAll(drafts.map((m) => m.id))
      ..addAll(merged.map((m) => m.id));
    _approvedByScope[key] = history;
    _mistakesByScope[key] = [
      ...history.where((m) => !_newMistakeIdsThisSession.contains(m.id)),
      ...merged,
    ];
  }

  Future<void> removeMistake({
    required String studentUid,
    required String boardDocId,
    required String mistakeId,
  }) async {
    final key = _scopeKey(studentUid, boardDocId);
    final marks = _mistakesByScope[key];
    if (marks == null ||
        !marks.any((m) => m.id == mistakeId) ||
        !_newMistakeIdsThisSession.remove(mistakeId)) {
      return;
    }
    _mergeHistory(key, _approvedByScope[key] ?? const []);
    notifyListeners();
  }

  Future<void> updateMistakePaths({
    required String studentUid,
    required String boardDocId,
    required String mistakeId,
    required List<List<Map<String, double>>> newPaths,
  }) async {
    final key = _scopeKey(studentUid, boardDocId);
    final mistakes = _mistakesByScope[key] ?? [];
    final index = mistakes.indexWhere((m) => m.id == mistakeId);
    if (index == -1 || !_newMistakeIdsThisSession.contains(mistakeId)) return;

    final oldMistake = mistakes[index];
    final updatedMistake = Mistake(
      id: oldMistake.id,
      sessionId: oldMistake.sessionId,
      boardDocId: oldMistake.boardDocId,
      boardNumber: oldMistake.boardNumber,
      pageNumber: oldMistake.pageNumber,
      severity: oldMistake.severity,
      paths: newPaths,
      timestamp: DateTime.now(),
      markCount: oldMistake.markCount,
    );

    mistakes[index] = updatedMistake;
    _mistakesByScope[key] = mistakes;
    notifyListeners();
  }

  void clearMistakes(String boardDocId) {
    final uid = _currentStudentUid;
    if (uid == null) return;
    final key = _scopeKey(uid, boardDocId);
    final mistakesForBoard = _mistakesByScope[key] ?? [];
    for (var m in mistakesForBoard) {
      _newMistakeIdsThisSession.remove(m.id);
    }
    _mistakesByScope[key] = [...?_approvedByScope[key]];
    notifyListeners();
  }

  void clearSessionData() {
    _resetMistakes();
    notifyListeners();
  }

  void _resetMistakes() {
    _draftOwner = null;
    _draftSessionId = null;
    _approvedByScope.clear();
    _mistakesByScope.clear();
    _newMistakeIdsThisSession.clear();
    _currentBoardId = null;
    _currentStudentUid = null;
  }

  List<Mistake> _cachedMistakesForBoard(String studentUid, String boardDocId) {
    return _cacheService
        .getCachedMistakes(studentUid, viewerUid: _accountUid())
        .where((m) => m.boardDocId == boardDocId)
        .toList();
  }

  Future<void> saveAllSessionMistakes({
    required String studentUid,
    required String sessionId,
    List<String>? allRecitedBoardDocIds,
    Map<String, Set<BoardCategory>> boardObligations = const {},
    bool updateEvaluationDoc = true,
    String? calendarTimeZoneId,
    Map<String, int> boardPages = const {},
    SessionCompletion? completion,
  }) async {
    final prefix = '$studentUid\u0000';
    final boardDocIds = Set<String>.from(
      _mistakesByScope.keys
          .where((key) => key.startsWith(prefix))
          .map((key) => key.substring(prefix.length)),
    );
    if (allRecitedBoardDocIds != null) {
      boardDocIds.addAll(allRecitedBoardDocIds);
    }
    ensureSyncReplay();
    // One owner for the whole finish, read once: an account switch while
    // the jobs are being written can never split one finish across accounts.
    final owner = _requireOwner();
    final finishedAt = DateTime.now();

    // 1. Make every board's work durable before writing anything, so a
    //    failure on one board never loses the others.
    final jobs = <String, SyncQueueItem>{};
    for (final boardDocId in boardDocIds) {
      jobs[boardDocId] = await _enqueueFinalization(
        owner: owner,
        finishedAt: finishedAt,
        studentUid: studentUid,
        boardDocId: boardDocId,
        pageNumber: boardPages[boardDocId],
        sessionId: sessionId,
        updateEvaluationDoc: updateEvaluationDoc,
        obligations: boardObligations[boardDocId] ?? const {},
        calendarTimeZoneId: calendarTimeZoneId,
      );
    }

    // Kept when a save below fails: replay ends the session after its boards.
    if (completion != null && sessionId.isNotEmpty) {
      await _syncQueue.addToQueue(SyncQueueItem(
        id: 'end|$owner|$sessionId',
        ownerUid: owner,
        studentUid: studentUid,
        boardDocId: '',
        action: SyncAction.completeSession,
        createdAt: finishedAt,
        payload: {
          'sessionId': sessionId,
          'totalMistakes': completion.totalMistakes,
          'criticalMistakes': completion.criticalMistakes,
          'completedBoardDocIds': completion.completedBoardDocIds,
          'isRushed': completion.isRushed,
          'isPerfect': completion.isPerfect,
        },
      ));
    }

    // 2. Finalize online now; offline the jobs replay when the connection
    //    returns, through the same finalizer.
    for (final boardDocId in boardDocIds) {
      List<Mistake>? previousMistakes;
      if (!_online) {
        try {
          previousMistakes = await getMistakesForBoard(
            studentUid: studentUid,
            boardDocId: boardDocId,
          );
        } catch (e) {
          debugPrint('Handled error: $e');
        }
      }
      await _saveBoard(
        job: jobs[boardDocId]!,
        studentUid: studentUid,
        boardDocId: boardDocId,
        previousMistakes: previousMistakes,
      );
    }
  }

  /// Whether an evaluation of [sessionId] is still queued (pending or failed).
  bool hasPendingBoardJobs(String sessionId) {
    final owner = _accountUid();
    return owner != null && _hasBoardJobs(owner, sessionId);
  }

  bool _hasBoardJobs(String owner, Object? sessionId) =>
      _syncQueue.getPendingItems().any(
        (job) =>
            job.ownerUid == owner &&
            job.action == SyncAction.finalizeBoard &&
            job.payload['sessionId'] == sessionId,
      );

  Future<void> clearSessionCompletion(String sessionId) async {
    final owner = _accountUid();
    if (owner == null || owner.isEmpty || sessionId.isEmpty) return;
    await _syncQueue.removeFromQueue('end|$owner|$sessionId');
    if (!_disposed) notifyListeners();
  }

  Future<void> _completeSession(SyncQueueItem item) async {
    final data = item.payload;
    final sessionId = data['sessionId'] as String;
    await _firestoreService.endSession(
      sessionId: sessionId,
      totalMistakes: data['totalMistakes'] as int,
      criticalMistakes: data['criticalMistakes'] as int,
      completedBoardDocIds: List<String>.from(data['completedBoardDocIds'] as List),
    );
    try {
      await _firestoreService.handleSessionQuality(
        sessionId: sessionId,
        studentUid: item.studentUid,
        isRushed: data['isRushed'] as bool,
        isPerfect: data['isPerfect'] as bool,
      );
    } catch (e) {
      debugPrint('SESSION_QUALITY_FAILED: $e');
    }
  }

  Future<void> saveMistakes({
    required String studentUid,
    required String boardDocId,
    required String sessionId,
  }) async {
    var mistakes = _mistakesByScope[_scopeKey(studentUid, boardDocId)] ?? [];
    if (mistakes.isEmpty) return;

    _isSaving = true;
    notifyListeners();

    try {
      if (_online) {
        for (var m in mistakes) {
          var updatedMistake = Mistake(
            id: m.id,
            sessionId: sessionId,
            boardDocId: boardDocId,
            boardNumber: m.boardNumber,
            pageNumber: m.pageNumber,
            severity: m.severity,
            paths: m.paths,
            timestamp: m.timestamp,
            markCount: m.markCount,
          );
          await _firestoreService.addMistake(
            studentUid: studentUid,
            boardDocId: boardDocId,
            mistake: updatedMistake,
          );
        }
      } else {
        final owner = _accountUid();
        await _cacheService.cacheMistakes(
          studentUid,
          mistakes,
          viewerUid: owner,
        );
        for (var m in mistakes) {
          await _syncQueue.addToQueue(
            SyncQueueItem(
              id: 'mistake_${m.id}',
              action: SyncAction.addMistake,
              studentUid: studentUid,
              boardDocId: boardDocId,
              payload: BoardFinalizer.mistakeToJson(m),
              createdAt: DateTime.now(),
              ownerUid: owner,
            ),
          );
        }
        _isOfflineMode = true;
      }
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  Future<void> batchSaveMistakes({
    required String studentUid,
    required String boardDocId,
    required String sessionId,
    List<Mistake>? previousMistakes,
    bool updateEvaluationDoc = true,
    Set<BoardCategory> obligations = const {},
    String? calendarTimeZoneId,
  }) async {
    ensureSyncReplay();
    final job = await _enqueueFinalization(
      owner: _requireOwner(),
      finishedAt: DateTime.now(),
      studentUid: studentUid,
      boardDocId: boardDocId,
      sessionId: sessionId,
      updateEvaluationDoc: updateEvaluationDoc,
      obligations: obligations,
      calendarTimeZoneId: calendarTimeZoneId,
    );
    await _saveBoard(
      job: job,
      studentUid: studentUid,
      boardDocId: boardDocId,
      previousMistakes: previousMistakes,
    );
  }

  String _requireOwner() {
    final owner = _accountUid();
    if (owner == null || owner.isEmpty) {
      throw StateError('No signed-in account to own the evaluation save');
    }
    return owner;
  }

  /// Writes the durable, account-owned finalization job for one board.
  Future<SyncQueueItem> _enqueueFinalization({
    required String owner,
    required DateTime finishedAt,
    required String studentUid,
    required String boardDocId,
    int? pageNumber,
    required String sessionId,
    required bool updateEvaluationDoc,
    required Set<BoardCategory> obligations,
    String? calendarTimeZoneId,
  }) {
    final newSessionMistakes =
        (_mistakesByScope[_scopeKey(studentUid, boardDocId)] ?? [])
            .where((m) => _newMistakeIdsThisSession.contains(m.id))
            .toList();
    final now = finishedAt;
    final id = sessionId.isEmpty
        ? 'fin|$owner|$studentUid||$boardDocId|${DateTime.now().microsecondsSinceEpoch}'
        : BoardFinalizer.jobId(
            ownerUid: owner,
            studentUid: studentUid,
            sessionId: sessionId,
            boardDocId: boardDocId,
          );
    return _syncQueue.putFinalization(
      SyncQueueItem(
        id: id,
        action: SyncAction.finalizeBoard,
        studentUid: studentUid,
        boardDocId: boardDocId,
        payload: BoardFinalizer.buildPayload(
          sessionId: sessionId,
          newMistakes: newSessionMistakes,
          updateEvaluationDoc: updateEvaluationDoc,
          obligations: obligations,
          calendarTimeZoneId: calendarTimeZoneId,
          finishedAt: finishedAt,
          pageNumber: pageNumber,
        ),
        createdAt: now,
        ownerUid: owner,
      ),
    );
  }

  Future<void> _saveBoard({
    required SyncQueueItem job,
    required String studentUid,
    required String boardDocId,
    List<Mistake>? previousMistakes,
  }) async {
    _isSaving = true;
    notifyListeners();
    try {
      if (_online) {
        await _runOlderJobsOfBoard(job);
        await _runFinalization(job);
      } else {
        if (job.ownerUid == _accountUid()) {
          await _cacheOfflinePreview(
            studentUid: studentUid,
            boardDocId: boardDocId,
            previousMistakes: previousMistakes,
          );
        }
        _isOfflineMode = true;
      }
    } finally {
      _isSaving = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Local preview of the evaluation while offline (unchanged behaviour).
  /// The server record is written only by the replayed finalization.
  Future<void> _cacheOfflinePreview({
    required String studentUid,
    required String boardDocId,
    List<Mistake>? previousMistakes,
  }) async {
    final newSessionMistakes =
        (_mistakesByScope[_scopeKey(studentUid, boardDocId)] ?? [])
            .where((m) => _newMistakeIdsThisSession.contains(m.id))
            .toList();
    final actualPrevious = (previousMistakes ?? const <Mistake>[])
        .where((m) => !_newMistakeIdsThisSession.contains(m.id))
        .toList();
    if (actualPrevious.isEmpty) return;
    final result = HealingAlgorithm.applyHealing(
      previousMistakes: actualPrevious,
      currentMistakes: newSessionMistakes,
    );
    final activeMistakes =
        result.updatedPrevious.length + result.newMistakes.length;
    final mastery = MasteryCalculator.calculate(
      totalMistakes: activeMistakes,
      healedMistakes: result.deletedIds.length,
    );
    await _cacheService.cacheEvaluation(
      studentUid,
      boardDocId,
      Evaluation(
        boardDocId: boardDocId,
        totalMistakes: activeMistakes,
        healedMistakes: result.deletedIds.length,
        masteryPercent: mastery,
        lastSessionAt: DateTime.now(),
        nextReviewAt: SpacedRepetition.calculateNextReview(
          lastSession: DateTime.now(),
          errorCount: result.newMistakes.length,
          masteryPercent: mastery,
        ),
        sessionCount: 0,
      ),
      viewerUid: _accountUid(),
    );
  }

  /// Finalizes older queued work of the same board before [job], so sessions
  /// heal and publish in the order they happened. If older work cannot be
  /// finalized now (it fails, or it is marked failed), [job] stays queued
  /// behind it and the save reports [BoardFinalizationBlocked]; nothing is
  /// lost and replay keeps the order.
  Future<void> _runOlderJobsOfBoard(SyncQueueItem job) async {
    final owner = job.ownerUid;
    if (owner == null) return;
    final older = _syncQueue
        .getPendingItems()
        .where(
          (i) =>
              i.id != job.id &&
              i.ownerUid == owner &&
              i.action == SyncAction.finalizeBoard &&
              i.studentUid == job.studentUid &&
              i.boardDocId == job.boardDocId &&
              i.createdAt.isBefore(job.createdAt),
        )
        .toList();
    for (final item in older) {
      if (item.isFailed) {
        throw BoardFinalizationBlocked(item.id);
      }
      try {
        await _runFinalization(item);
      } catch (e) {
        throw BoardFinalizationBlocked(item.id);
      }
    }
  }

  /// Runs one finalization job; the same job never runs twice at once. On
  /// success the job leaves the queue; on failure the attempt is counted
  /// (the job is kept, as failed after the retry limit) and rethrown.
  Future<BoardFinalizationOutcome> _runFinalization(SyncQueueItem job) {
    final running = _jobsInFlight[job.id];
    if (running != null) return running;
    final scope = _scopeKey(job.studentUid, job.boardDocId);
    final previous = _boardTails[scope] ?? Future<void>.value();
    final future = () async {
      await previous.catchError((_) {});
      try {
        final current = _syncQueue.getItem(job.id);
        if (current == null) {
          // Already finalized by an earlier run of the same job.
          return BoardFinalizationOutcome.alreadyFinalized;
        }
        final outcome = await _finalizer.run(
          current,
          saveProgress: (payload) => _syncQueue.updatePayload(job.id, payload),
          canContinue: () =>
              !_disposed && _accountUid() == current.ownerUid,
        );
        FirestoreService.evaluationRevision++;
        await _syncQueue.removeFromQueue(job.id);
        return outcome;
      } on BoardFinalizationInterrupted {
        rethrow; // Not a failure: the job keeps its retry budget.
      } catch (e) {
        debugPrint('Board finalization failed for ${job.id}: $e');
        await _syncQueue.recordFailure(job.id, e);
        rethrow;
      }
    }();
    _jobsInFlight[job.id] = future;
    final tail = future.then<void>((_) {}, onError: (_) {});
    _boardTails[scope] = tail;
    return future.whenComplete(() {
      _jobsInFlight.remove(job.id);
      if (identical(_boardTails[scope], tail)) _boardTails.remove(scope);
    });
  }

  /// Replays the signed-in account's queued work, oldest first, one pass at
  /// a time. Other accounts' items are never touched; replay stops when the
  /// connection drops or the account changes.
  Future<void> processSyncQueue() {
    final running = _replayInFlight;
    if (running != null) {
      // A signal during a pass (reconnect, sign-in) gets one more pass.
      _replayRequested = true;
      return running;
    }
    final future = () async {
      do {
        _replayRequested = false;
        await _replayOnce();
      } while (_replayRequested && !_disposed);
    }();
    _replayInFlight = future;
    return future.whenComplete(() => _replayInFlight = null);
  }

  Future<void> _replayOnce() async {
    if (!_online) return;
    final owner = _accountUid();
    if (owner == null || owner.isEmpty) return;

    final items = _syncQueue.replayableItemsFor(owner);
    if (items.isEmpty) return;
    // Work on one board is applied strictly in order: a board with a failed
    // item (kept until retried or discarded), or one that fails in this
    // pass, holds back its later items.
    final blocked = <String>{
      for (final f in _syncQueue.failedItemsFor(owner))
        if (f.action != SyncAction.recordSwipe)
          _scopeKey(f.studentUid, f.boardDocId),
    };
    for (final item in items) {
      if (_disposed || !_online || _accountUid() != owner) break;
      final scope = _scopeKey(item.studentUid, item.boardDocId);
      // Swipe increments commute with session summaries. Neither should
      // block the other after a failed write on the same page.
      if (item.action != SyncAction.recordSwipe && blocked.contains(scope)) {
        continue;
      }
      try {
        switch (item.action) {
          case SyncAction.recordSwipe:
            await _syncSwipe(item);
            continue;
          case SyncAction.completeSession:
            continue;
          case SyncAction.finalizeBoard:
            await _runFinalization(item);
            continue;
          case SyncAction.addMistake:
            final mistake = Mistake(
              id: item.payload['id'] ?? '',
              sessionId: item.payload['sessionId'] ?? '',
              boardDocId: item.payload['boardDocId'] ?? item.boardDocId,
              boardNumber: (item.payload['boardNumber'] as num?)?.toInt() ?? 1,
              pageNumber: (item.payload['pageNumber'] as num?)?.toInt() ?? 1,
              severity: (item.payload['severity'] as num?)?.toInt() ?? 0,
              paths: _parsePaths(item.payload['paths']),
              timestamp: _parseTimestamp(item.payload['timestamp']),
              markCount: (item.payload['markCount'] as num?)?.toInt() ?? 1,
            );
            await _firestoreService.addMistake(
              studentUid: item.studentUid,
              boardDocId: item.boardDocId,
              mistake: mistake,
            );
            break;
          case SyncAction.updateEvaluation:
            await FirebaseFirestore.instance
                .collection('students')
                .doc(item.studentUid)
                .collection('evaluations')
                .doc(item.boardDocId)
                .set(item.payload, SetOptions(merge: true));
            FirestoreService.evaluationRevision++;
            break;
          case SyncAction.deleteMistake:
            break;
        }
        await _syncQueue.removeFromQueue(item.id);
      } catch (e) {
        if (item.action != SyncAction.recordSwipe) blocked.add(scope);
        if (item.action != SyncAction.finalizeBoard) {
          debugPrint('Sync failed for item ${item.id}: $e');
          await _syncQueue.recordFailure(item.id, e);
        }
      }
    }

    for (final item in items) {
      if (item.action != SyncAction.completeSession) continue;
      if (_disposed || !_online || _accountUid() != owner) break;
      final current = _syncQueue.getItem(item.id);
      if (current == null || current.isFailed ||
          _hasBoardJobs(owner, current.payload['sessionId'])) {
        continue;
      }
      try {
        var completion = current;
        if (current.payload.containsKey('discardedBoardMarkers')) {
          completion = await _restoreSavedBoards(current);
          if (_disposed || !_online || _accountUid() != owner) break;
          if (_hasBoardJobs(owner, current.payload['sessionId'])) continue;
        }
        await (_sessionCompleter ?? _completeSession)(completion);
      } on SessionCancelledException {
        // Cancellation is terminal.
      } catch (e) {
        await _syncQueue.recordFailure(item.id, e);
        continue;
      }
      await _syncQueue.removeFromQueue(item.id);
    }

    if (!_disposed) notifyListeners();
  }

  DateTime _parseTimestamp(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is String) {
      try {
        return DateTime.parse(value);
      } catch (e) {
        debugPrint('Handled error: $e');
      }
    }
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    try {
      // Firestore Timestamp
      return value.toDate();
    } catch (e) {
      debugPrint('Handled error: $e');
    }
    if (value is Map) {
      final seconds = value['_seconds'] ?? value['seconds'];
      final nanos = value['_nanoseconds'] ?? value['nanoseconds'] ?? 0;
      if (seconds is num && nanos is num) {
        return DateTime.fromMillisecondsSinceEpoch(
          (seconds.toInt() * 1000 + nanos.toInt() ~/ 1000000),
        );
      }
    }
    return DateTime.now();
  }

  List<List<Map<String, double>>> _parsePaths(dynamic data) {
    if (data == null) return [];

    final List<List<Map<String, double>>> result = [];

    if (data is List) {
      for (var pathWrapper in data) {
        List<Map<String, double>> parsedPath = [];

        if (pathWrapper is Map && pathWrapper.containsKey('points')) {
          final points = pathWrapper['points'];
          if (points is List) {
            for (var p in points) {
              if (p is Map && p.containsKey('x') && p.containsKey('y')) {
                parsedPath.add({
                  'x': (p['x'] as num).toDouble(),
                  'y': (p['y'] as num).toDouble(),
                });
              } else if (p is List && p.length >= 2) {
                parsedPath.add({
                  'x': (p[0] as num).toDouble(),
                  'y': (p[1] as num).toDouble(),
                });
              }
            }
          }
        } else if (pathWrapper is List) {
          for (var p in pathWrapper) {
            if (p is Map && p.containsKey('x') && p.containsKey('y')) {
              parsedPath.add({
                'x': (p['x'] as num).toDouble(),
                'y': (p['y'] as num).toDouble(),
              });
            } else if (p is List && p.length >= 2) {
              parsedPath.add({
                'x': (p[0] as num).toDouble(),
                'y': (p[1] as num).toDouble(),
              });
            }
          }
        }

        if (parsedPath.isNotEmpty) result.add(parsedPath);
      }
    }

    return result;
  }

  int _evaluationRequest = 0;
  int _mistakeRequest = 0;
  String? _mistakesUid;
  String? _mistakesViewer;
  String? _evaluationsViewer;

  // A denial also invalidates earlier reads still in flight for this pair.
  final _revocations = <(String?, String), int>{};
  bool Function() _cacheGuard(String? viewer, String student) {
    final pair = (viewer, student);
    final version = _revocations[pair];
    return () =>
        !_disposed && viewer == _accountUid() && version == _revocations[pair];
  }

  bool _denied(Object error) =>
      error is FirebaseException && error.code == 'permission-denied';

  Future<void> _purgeDenied(String? viewer, String student) async {
    final pair = (viewer, student);
    _revocations[pair] = (_revocations[pair] ?? 0) + 1;
    if (_mistakesUid == student && _mistakesViewer == viewer) {
      _allMistakes = [];
      _mistakesUid = null;
    }
    if (_evaluationsUid == student && _evaluationsViewer == viewer) {
      _allEvaluations = [];
      _evaluationsUid = null;
    }
    final purge = viewer == null
        ? null
        : _cacheService.clearStudent(viewer, student);
    if (!_disposed && viewer == _accountUid()) {
      _mistakesByScope.removeWhere(
        (key, _) => key.startsWith('$student\u0000'),
      );
      notifyListeners();
    }
    await purge;
  }

  Stream<List<Mistake>> mistakesStream({
    required String studentUid,
    required String boardDocId,
  }) {
    final viewer = _accountUid();
    final current = _cacheGuard(viewer, studentUid);
    List<Mistake> fallback() =>
        current() ? _cachedMistakesForBoard(studentUid, boardDocId) : [];
    final offline = _onlineOverride == null
        ? _connectivity.isOffline
        : !_online;
    if (offline) return Stream.value(null).map((_) => fallback());
    return _firestoreService
        .mistakesStream(studentUid: studentUid, boardDocId: boardDocId)
        .transform(
          StreamTransformer<List<Mistake>, List<Mistake>>.fromHandlers(
            handleData: (rows, sink) => sink.add(current() ? rows : []),
            handleError: (error, stack, sink) {
              if (_denied(error)) {
                unawaited(_purgeDenied(viewer, studentUid));
                sink.add([]);
              } else {
                sink.add(fallback());
              }
            },
          ),
        );
  }

  Future<List<EvaluationSummary>> loadAllEvaluations(
    String studentUid, {
    QuerySnapshot<Map<String, dynamic>>? live,
    void Function(QuerySnapshot<Map<String, dynamic>>)? onSnapshot,
  }) async {
    ensureSyncReplay();
    final request = ++_evaluationRequest;
    final viewer = _accountUid();
    final current = _cacheGuard(viewer, studentUid);
    List<EvaluationSummary> cached() => _cacheService
        .getCachedEvaluationSummaries(studentUid, viewerUid: viewer);
    List<EvaluationSummary> rows;
    try {
      if (_online) {
        final snapshot =
            live ??
            await _firestoreService.db
                .collection('students')
                .doc(studentUid)
                .collection('evaluations')
                .get();
        if (!current()) return [];
        onSnapshot?.call(snapshot);
        rows = snapshot.docs
            .map((doc) => EvaluationSummary.fromFirestore(doc.id, doc.data()))
            .toList();
        if (!current()) return [];
        await _cacheService.cacheEvaluations(
          studentUid,
          rows,
          viewerUid: viewer,
        );
      } else {
        rows = cached();
      }
    } catch (e) {
      if (_denied(e)) {
        await _purgeDenied(viewer, studentUid);
        return [];
      }
      if (!current()) return [];
      debugPrint('Error loading evaluations: $e');
      rows = cached();
    }
    if (!current()) return [];
    rows.sort((a, b) {
      if (a.lastSessionAt == null && b.lastSessionAt == null) return 0;
      if (a.lastSessionAt == null) return 1;
      if (b.lastSessionAt == null) return -1;
      return b.lastSessionAt!.compareTo(a.lastSessionAt!);
    });
    if (request == _evaluationRequest) {
      _evaluationsUid = studentUid;
      _evaluationsViewer = viewer;
      _allEvaluations = rows;
      notifyListeners();
    }
    return rows;
  }

  Future<List<Mistake>> loadAllMistakes(
    String studentUid, {
    QuerySnapshot<Map<String, dynamic>>? evaluations,
  }) async {
    final request = ++_mistakeRequest;
    final viewer = _accountUid();
    final current = _cacheGuard(viewer, studentUid);
    List<Mistake> cached() =>
        _cacheService.getCachedMistakes(studentUid, viewerUid: viewer);
    var rows = <Mistake>[];
    try {
      if (_online) {
        final snapshot =
            evaluations ??
            await _firestoreService.db
                .collection('students')
                .doc(studentUid)
                .collection('evaluations')
                .get();

        for (var doc in snapshot.docs) {
          if (!current()) return [];
          var mistakesSnapshot = await doc.reference
              .collection('mistakes')
              .get();
          for (var mistakeDoc in mistakesSnapshot.docs) {
            rows.add(Mistake.fromFirestore(mistakeDoc.id, mistakeDoc.data()));
          }
        }

        if (!current()) return [];
        await _cacheService.cacheMistakes(studentUid, rows, viewerUid: viewer);
      } else {
        rows = cached();
      }
    } catch (e) {
      if (_denied(e)) {
        await _purgeDenied(viewer, studentUid);
        return [];
      }
      if (!current()) return [];
      debugPrint('Error loading mistakes: $e');
      rows = cached();
    }
    if (!current()) return [];
    rows.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    if (request == _mistakeRequest) {
      _mistakesUid = studentUid;
      _mistakesViewer = viewer;
      _allMistakes = rows;
      notifyListeners();
    }
    return rows;
  }

  Future<List<Mistake>> getMistakesForBoard({
    required String studentUid,
    required String boardDocId,
  }) async {
    final viewer = _accountUid();
    final current = _cacheGuard(viewer, studentUid);
    try {
      if (_online) {
        var snapshot = await _firestoreService.db
            .collection('students')
            .doc(studentUid)
            .collection('evaluations')
            .doc(boardDocId)
            .collection('mistakes')
            .get();

        if (!current()) return [];
        return snapshot.docs
            .map((doc) => Mistake.fromFirestore(doc.id, doc.data()))
            .toList();
      } else {
        return _cachedMistakesForBoard(studentUid, boardDocId);
      }
    } catch (e) {
      if (_denied(e)) {
        await _purgeDenied(viewer, studentUid);
        return [];
      }
      if (!current()) return [];
      debugPrint('Error loading board mistakes: $e');
      return _cachedMistakesForBoard(studentUid, boardDocId);
    }
  }

  PatternReport getPatternReport(int recurringThreshold) {
    return PatternMatcher.generateReport(
      _allMistakes,
      recurringThreshold: recurringThreshold,
    );
  }

  double getOverallMastery() {
    if (_allEvaluations.isEmpty) return 0;
    double sum = _allEvaluations
        .map((e) => e.masteryPercent)
        .reduce((a, b) => a + b);
    return sum / _allEvaluations.length;
  }

  int getBoardsMastered() {
    return _allEvaluations.where((e) => e.masteryPercent >= 80).length;
  }

  List<EvaluationSummary> getBoardsDueForReview() {
    var now = DateTime.now();
    return _allEvaluations
        .where((e) => e.nextReviewAt != null && e.nextReviewAt!.isBefore(now))
        .toList();
  }

  Future<void> resetReadCount({
    required String studentUid,
    required String boardDocId,
  }) async {
    await _firestoreService.resetReadCount(
      studentUid: studentUid,
      boardDocId: boardDocId,
    );
    final existing = _allEvaluations.where((e) => e.boardDocId == boardDocId);
    if (existing.isNotEmpty) {
      final updated = existing.first;
      _allEvaluations.remove(updated);
      _allEvaluations.add(
        EvaluationSummary(
          boardDocId: updated.boardDocId,
          boardTitle: updated.boardTitle,
          totalMistakes: updated.totalMistakes,
          healedMistakes: updated.healedMistakes,
          masteryPercent: updated.masteryPercent,
          lastSessionAt: updated.lastSessionAt,
          nextReviewAt: updated.nextReviewAt,
          sessionCount: updated.sessionCount,
          readCount: 0,
          vocalReadCount: 0,
          silentReadCount: 0,
          tilaawahReadCount: 0,
          tilaawahVoiceCount: 0,
        ),
      );
      notifyListeners();
    }
  }

  Future<SwipeWriteResult> incrementReadCount({
    required String studentUid,
    required String boardDocId,
    String? signedInUid,
    int? pageNumber,
    int? elapsedSeconds,
    String? selectedPace,
    int? minRequiredTime,
    bool isVocalRead = false,
    bool isTilaawahMode = false,
  }) async {
    final owner = _requireOwner();
    if (signedInUid != null && signedInUid != owner) {
      throw StateError('The reading account changed');
    }
    ensureSyncReplay();
    final eventId = _firestoreService.newSwipeId(studentUid, boardDocId);
    final item = SyncQueueItem(
      id: 'swipe|$eventId',
      action: SyncAction.recordSwipe,
      ownerUid: owner,
      studentUid: studentUid,
      boardDocId: boardDocId,
      createdAt: DateTime.now(),
      payload: {
        'pageNumber': ?pageNumber,
        'elapsedSeconds': elapsedSeconds ?? 0,
        'selectedPace': selectedPace ?? 'tadweer',
        'minRequiredTime': minRequiredTime ?? 5,
        'isVocalRead': isVocalRead,
        'isTilaawahMode': isTilaawahMode,
      },
    );
    await _syncQueue.addToQueue(item);
    if (_disposed || _accountUid() != owner) return SwipeWriteResult.pending;

    // Apply the local delta once on durable acceptance, never on replay.
    if (_evaluationsUid == studentUid) {
      _applyLocalRead(
        boardDocId,
        ReadingCountDelta.compute(
          isTilaawahMode: isTilaawahMode,
          isVocalRead: isVocalRead,
        ),
      );
    }
    final result = _online ? await _syncSwipe(item) : SwipeWriteResult.pending;
    if (!_disposed && _accountUid() == owner) notifyListeners();
    return result;
  }

  Future<SwipeWriteResult> _syncSwipe(SyncQueueItem item) {
    return _swipesInFlight.putIfAbsent(item.id, () {
      _swipeRetries.remove(item.id)?.cancel();
      return _commitSwipe(item).whenComplete(() {
        _swipesInFlight.remove(item.id);
      });
    });
  }

  Future<SwipeWriteResult> _commitSwipe(SyncQueueItem item) async {
    bool current() => !_disposed && _accountUid() == item.ownerUid;
    if (!current()) return SwipeWriteResult.pending;
    final queued = _syncQueue.getItem(item.id);
    if (queued == null) return SwipeWriteResult.committed;
    if (queued.isFailed) return SwipeWriteResult.pending;
    final data = item.payload;
    try {
      final total = await _firestoreService.recordVerifiedSwipe(
        eventId: item.id,
        studentUid: item.studentUid,
        boardDocId: item.boardDocId,
        isVocalRead: data['isVocalRead'] as bool,
        isTilaawahMode: data['isTilaawahMode'] as bool,
        elapsedSeconds: data['elapsedSeconds'] as int,
        selectedPace: data['selectedPace'] as String,
        minRequiredTime: data['minRequiredTime'] as int,
        checkOwner: () {
          if (!current()) throw StateError('The reading account changed');
        },
      );
      if (!current()) return SwipeWriteResult.pending;
      await _syncQueue.removeFromQueue(item.id);
      if (current() && item.studentUid == item.ownerUid) {
        _swipeTotals.add((studentUid: item.studentUid, total: total));
      }
      return SwipeWriteResult.committed;
    } catch (error) {
      if (!current() || !_online) return SwipeWriteResult.pending;
      final updated = await _syncQueue.recordFailure(item.id, error);
      // A transaction can fail without a connectivity transition. Retry
      // only this event, leaving unrelated session jobs and accounts alone.
      if (current() && updated != null && !updated.isFailed) {
        _swipeRetries[item.id] = Timer(
          Duration(seconds: updated.retryCount),
          () async {
            _swipeRetries.remove(item.id);
            if (!current() || !_online) return;
            await _syncSwipe(updated);
            if (current()) notifyListeners();
          },
        );
      }
      return SwipeWriteResult.pending;
    }
  }

  void _applyLocalRead(String boardDocId, ReadingCountDelta delta) {
    final existing = _allEvaluations.where((e) => e.boardDocId == boardDocId);
    if (existing.isNotEmpty) {
      final updated = existing.first;
      _allEvaluations.remove(updated);
      _allEvaluations.add(
        EvaluationSummary(
          boardDocId: updated.boardDocId,
          boardTitle: updated.boardTitle,
          totalMistakes: updated.totalMistakes,
          healedMistakes: updated.healedMistakes,
          masteryPercent: updated.masteryPercent,
          lastSessionAt: updated.lastSessionAt,
          nextReviewAt: updated.nextReviewAt,
          sessionCount: updated.sessionCount,
          readCount: updated.readCount + delta.readCount,
          vocalReadCount: updated.vocalReadCount + delta.vocalReadCount,
          silentReadCount: updated.silentReadCount + delta.silentReadCount,
          tilaawahReadCount:
              updated.tilaawahReadCount + delta.tilaawahReadCount,
          tilaawahVoiceCount:
              updated.tilaawahVoiceCount + delta.tilaawahVoiceCount,
        ),
      );
    }
  }
}
