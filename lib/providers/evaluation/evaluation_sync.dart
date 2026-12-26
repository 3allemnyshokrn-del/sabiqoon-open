// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../evaluation_provider.dart';

/// Saving, finalizing and replaying work done offline.
extension _EvaluationSync on EvaluationProvider {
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
        (_mistakesByScope[EvaluationProvider._scopeKey(
                  studentUid,
                  boardDocId,
                )] ??
                [])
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
        (_mistakesByScope[EvaluationProvider._scopeKey(
                  studentUid,
                  boardDocId,
                )] ??
                [])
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
    final scope = EvaluationProvider._scopeKey(job.studentUid, job.boardDocId);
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
          canContinue: () => !_disposed && _accountUid() == current.ownerUid,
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
          EvaluationProvider._scopeKey(f.studentUid, f.boardDocId),
    };
    for (final item in items) {
      if (_disposed || !_online || _accountUid() != owner) break;
      final scope = EvaluationProvider._scopeKey(
        item.studentUid,
        item.boardDocId,
      );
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
      if (current == null ||
          current.isFailed ||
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
