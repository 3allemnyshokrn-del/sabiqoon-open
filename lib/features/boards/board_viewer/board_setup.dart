// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Loads the boards and keeps the open page in step with the session.
extension _BoardSetup on _BoardViewerScreenState {
  void _syncToSessionBoardIndex(int assignmentIndex) {
    _pendingSessionBoardAssignmentIndex = assignmentIndex;
    unawaited(_applyPendingSessionBoardAssignment());
  }

  Future<void> _applyPendingSessionBoardAssignment() async {
    if (!mounted ||
        _isFlipping ||
        _isApplyingSessionBoardAssignment ||
        _pendingSessionBoardAssignmentIndex == null) {
      return;
    }

    _isApplyingSessionBoardAssignment = true;
    try {
      while (mounted &&
          !_isFlipping &&
          _pendingSessionBoardAssignmentIndex != null) {
        final assignmentIndex = _pendingSessionBoardAssignmentIndex!;
        _pendingSessionBoardAssignmentIndex = null;

        final assignedBoards = widget.requiredBoards;
        final sourceBoards = assignedBoards?.isNotEmpty == true
            ? assignedBoards!
            : _allBoards;
        if (assignmentIndex < 0 || assignmentIndex >= sourceBoards.length) {
          continue;
        }

        final targetBoard = sourceBoards[assignmentIndex];
        if (_allBoards.isNotEmpty && _isSameBoard(_activeBoard, targetBoard)) {
          continue;
        }
        try {
          await _navigateToBoardRecord(targetBoard);
          _failedSessionBoardSyncIndex = null;
        } catch (error) {
          debugPrint('Could not sync session page $assignmentIndex: $error');
          if (_pendingSessionBoardAssignmentIndex != null &&
              _pendingSessionBoardAssignmentIndex != assignmentIndex) {
            continue;
          }
          _pendingSessionBoardAssignmentIndex = null;
          _failedSessionBoardSyncIndex = assignmentIndex;
          return;
        }
        if (_isFlipping) {
          _pendingSessionBoardAssignmentIndex ??= assignmentIndex;
          return;
        }
      }
    } finally {
      _isApplyingSessionBoardAssignment = false;
      if (mounted &&
          !_isFlipping &&
          _pendingSessionBoardAssignmentIndex != null) {
        unawaited(_applyPendingSessionBoardAssignment());
      }
    }
  }

  Future<void> _handleNormalStudentSessionCompleted(Session session) async {
    if (!mounted || _isEndingSession || _navigatingAway) return;
    debugPrint(
      'DEBUG_SESSION: _handleNormalStudentSessionCompleted claiming completion (_isEndingSession=true)',
    );
    _isEndingSession = true;
    if (session.completedBoardDocIds.isEmpty) {
      // A session produced by an older app version has no per-page completion
      // list, so retain the legacy reconciliation path for that data only.
      await _updateStudentStudyPlanProgress(
        session,
        completedBoardDocIds: session.completedBoardDocIds,
      );
    } else {
      await _advancePendingPlanAssignments(
        completedBoardDocIds: session.completedBoardDocIds,
        session: session,
      );
    }
    if (!mounted) return;
    await _showDetailedSessionSummary(false, session);
  }

  void _precacheAdjacentPages() {
    if (!mounted || _allBoards.isEmpty) return;

    // Helper: resolves the correct image URL for a board â€” same logic as build()
    String resolveUrl(Board board) {
      if (board.pageNumber != null) {
        return QuranLibrary.getPageUrl(board.pageNumber!, _useMadina);
      }
      return _useMadina ? board.imageMadina : board.imageShamrali;
    }

    // Helper: precache only if not already cached
    void tryPrecache(Board board) {
      final rawUrl = resolveUrl(board);
      if (rawUrl.isEmpty) return;
      final directUrl = _convertToDirectLink(rawUrl);
      if (directUrl.isEmpty || _precachedUrls.contains(directUrl)) return;
      _precachedUrls.add(directUrl);
      precacheImage(CachedNetworkImageProvider(directUrl), context);
    }

    // Pre-cache next board image
    if (_currentIndex < _allBoards.length - 1) {
      tryPrecache(_allBoards[_currentIndex + 1]);
    }

    // Pre-cache previous board image
    if (_currentIndex > 0) {
      tryPrecache(_allBoards[_currentIndex - 1]);
    }
  }

  int _resolveRequestedIndex(List<Board> boards) {
    if (boards.isEmpty) return 0;
    final req = _initialRequestedBoard;
    if (req == null) return 0;
    if (req.id != null) {
      final i = boards.indexWhere((b) => b.id == req.id);
      if (i != -1) return i;
    }
    if (req.pageNumber != null) {
      final i = boards.indexWhere((b) => b.pageNumber == req.pageNumber);
      if (i != -1) return i;
    }
    final i = boards.indexWhere(
      (b) => b.partId == req.partId && b.boardId == req.boardId,
    );
    return i == -1 ? 0 : i;
  }

  bool get _requestedBoardIsPageAnchor {
    final board = widget.board;
    return board != null &&
        board.imageMadina.isEmpty &&
        board.imageShamrali.isEmpty;
  }

  Board? get _initialRequestedBoard {
    if (widget.board != null) return widget.board;
    final assignedBoards = widget.requiredBoards;
    final requestedIndex = widget.currentBoardIndex ?? 0;
    if (assignedBoards != null &&
        assignedBoards.isNotEmpty &&
        requestedIndex >= 0 &&
        requestedIndex < assignedBoards.length) {
      return assignedBoards[requestedIndex];
    }
    return assignedBoards?.isNotEmpty == true ? assignedBoards!.first : null;
  }

  bool get _hasCompetitionProgressContext =>
      widget.tadabburCompetitionContext != null ||
      (widget.mode?.isCompetition == true &&
          widget.competitionId?.isNotEmpty == true);

  void _setupBoardState() {
    if (_allBoards.isEmpty) {
      return;
    }
    final competitionBootstrap = _competitionEncouragementBootstrap;
    if (!_competitionProgressTickerStarted &&
        !widget.isAssistantMode &&
        _hasCompetitionProgressContext &&
        competitionBootstrap != null) {
      _competitionProgressTickerStarted = true;
      unawaited(_startCompetitionProgressTicker(competitionBootstrap));
    }
    _stopTadabburReading();
    _stopAiTadabburReading();
    _practiceOverlayCapturesPage = false;
    // Resolve the intended mistake scope synchronously, BEFORE the first paint
    // of this board/user, so the provider's currentMistakes can never fall back
    // to a prior user's scope during the first frame.
    final activeId = _activeBoard.id;
    if (widget.sessionMode &&
        activeId != null &&
        _isAssignedBoard(_activeBoard)) {
      _visitedSessionBoardDocIds.add(activeId);
    }
    // ط§ط³طھط®ط¯ط§ظ… studentUid ظ…ط¹ fallback ظ„ظ„ظ€ uid ط§ظ„ط­ط§ظ„ظٹ (ط­طھظ‰ ط®ط§ط±ط¬ ط§ظ„ط¬ظ„ط³ط§طھ)
    final uid =
        widget.studentUid ?? context.read<app_auth.AuthProvider>().user?.uid;
    final evalProv = context.read<EvaluationProvider>();
    // Capture and bind the (uid, board) scope immediately.
    _activeMistakeUid = uid;
    if (activeId == null || uid == null) {
      // No valid scope: neutralise so currentMistakes cannot leak a prior user.
      evalProv.clearActiveMistakeScope();
    } else {
      evalProv.setBoard(
        activeId,
        studentUid: uid,
        pageNumber: _activeBoard.pageNumber ?? 1,
        boardNumber: _activeBoard.boardId,
      );
      if (widget.competitionId != null &&
          uid != context.read<app_auth.AuthProvider>().user?.uid) {
        // Keep unsaved annotations across page changes, never cached history.
        evalProv.updateLocalMistakesForBoard(
          uid,
          activeId,
          const [], // Keep only the local drafts until access is verified.
        );
      }
    }

    _updateWordCount(_activeBoard.pageNumber ?? 1);
    // ط¥ظ„ط؛ط§ط، ط§ظ„ط§ط´طھط±ط§ظƒ ط§ظ„ظ‚ط¯ظٹظ… ظˆطھطµظپظٹط± ط§ظ„ط¹ط¯ط§ط¯ ظ‚ط¨ظ„ ط¬ظ„ط¨ ط¨ظٹط§ظ†ط§طھ ط§ظ„ظ„ظˆط­ ط§ظ„ط¬ط¯ظٹط¯
    _mistakesSubscription?.cancel();
    _mistakesSubscription = null;
    // Invalidate any in-flight mistake load synchronously before the board/user
    // change; the post-frame continuation re-validates this token.
    _mistakeLoadGeneration++;
    _resetDragVariables(clearMaxPosition: true);
    setState(() {
      _readCount = 0;
      _recitationCount = 0;
      _vocalReadCount = 0;
      _silentReadCount = 0;
      _tilaawahReadCount = 0;
      _tilaawahVoiceCount = 0;
      _hasTadaburCrown = false;
      _currentPage =
          _activeBoard.pageNumber ??
          1; // Fix: Sync _currentPage when board changes!
    });
    _activePageLastReadAt = null;
    _activePageHasReadEvidence = false;
    _activePageReadDataLoaded = false;
    _activePageReadWasAcceptedLocally = false;
    // Keep the frozen competition page's in-memory attempt position while the
    // reader browses elsewhere and returns to the same page.
    if (widget.tadabburCompetitionContext == null) {
      _currentTadabburQuestionIndex = 0;
    }
    _completedQuestionSeconds.clear();
    _completedTadabburQuestionIndexes.clear();
    _tadabburCompetitionSelections.clear();
    _tadabburQuestionQueue = null;
    _tadabburQuestionQueuePosition = 0;
    _isTadabburVideoPlayback = false;
    _didStartTadabburVideoEndQuestions = false;
    _hasGrantedTadaburCrownForReading = false;

    // Fetch the new page text for speech matching
    QuranTextService.getPageText(_currentPage);

    if (activeId == null || uid == null) {
      return;
    }

    final generation = _mistakeLoadGeneration;
    final boundUid = uid;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted ||
          generation != _mistakeLoadGeneration ||
          _activeBoard.id != activeId ||
          _activeMistakeUid != boundUid) {
        return;
      }

      // Bump-safe: cancel any prior listener so a stale load can never attach
      // after a board/user change.
      _mistakesSubscription?.cancel();
      _mistakesSubscription = null;

      if (widget.competitionId != null) {
        final allowed = await competitionStudyAccess(
          context.read<app_auth.AuthProvider>(),
          boundUid,
        );
        if (!allowed ||
            !mounted ||
            generation != _mistakeLoadGeneration ||
            _activeBoard.id != activeId ||
            _activeMistakeUid != boundUid) {
          return;
        }
      }
      evalProv.ensureSyncReplay();

      // Listen to real-time updates from Firestore to sync offline/online changes automatically
      _mistakesSubscription = evalProv
          .mistakesStream(studentUid: boundUid, boardDocId: activeId)
          .listen(
            (mistakes) {
              if (!mounted ||
                  generation != _mistakeLoadGeneration ||
                  _activeBoard.id != activeId ||
                  _activeMistakeUid != boundUid) {
                return;
              }
              evalProv.updateLocalMistakesForBoard(
                boundUid,
                activeId,
                mistakes,
              );
              if (!widget.isAssistantMode) {
                final statusResult = BoardStatusCalculator.computeStatus(
                  mistakes: mistakes,
                  recitationCount: _recitationCount,
                );
                if ((statusResult.status == BoardStatus.brown ||
                        statusResult.status == BoardStatus.red) &&
                    !_hasShownStrugglePrompt) {
                  _hasShownStrugglePrompt = true;
                  setState(() {
                    _isExplanationFlashing = true;
                  });
                  showDialog(
                    context: context,
                    builder: _themedReaderDialog(
                      (ctx) => AlertDialog(
                        title: Text(
                          'توجيه لتعزيز الحفظ',
                          style: TextStyle(color: AppPalette.of(ctx).yellow),
                        ),
                        content: const Text(
                          'فهم الآيات يساعدك على الحفظ.. استمع أو شاهد مادة الشرح التوضيحية لتثبيت حفظك.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('حسناً'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
              }
            },
            onError: (Object e) {
              debugPrint('MISTAKES_STREAM_ERROR: $e');
              if (!mounted || generation != _mistakeLoadGeneration) return;
              if (widget.competitionId != null) {
                return;
              }
              // Never replace marks already on screen with a cached copy.
              if (evalProv.currentMistakes.isNotEmpty) return;
              unawaited(
                evalProv.loadExistingMistakesToBoard(
                  boundUid,
                  activeId,
                  notify: true,
                ),
              );
            },
          );

      // تحميل العدادات من Firestore (نفس المصدر اللي تستخدمه قائمة الصفحات)
      FirebaseFirestore.instance
          .collection('students')
          .doc(boundUid)
          .collection('evaluations')
          .doc(activeId)
          .get()
          .then((doc) {
            if (!mounted ||
                generation != _mistakeLoadGeneration ||
                _activeBoard.id != activeId ||
                _activeMistakeUid != boundUid) {
              return;
            }
            final data = doc.data();
            if (!_activePageReadDataLoaded) {
              _activePageReadDataLoaded = true;
              if (data != null) {
                final readCount = (data['readCount'] as num?)?.toInt() ?? 0;
                final tilaawahCount =
                    ((data['tilaawahReadCount'] as num?)?.toInt() ?? 0) +
                    ((data['tilaawahVoiceCount'] as num?)?.toInt() ?? 0);
                final lastRead =
                    data['lastTilaawahReadAt'] ?? data['lastReadAt'];
                _activePageHasReadEvidence = readCount > 0 || tilaawahCount > 0;
                _activePageLastReadAt = lastRead is Timestamp
                    ? lastRead.toDate()
                    : lastRead is DateTime
                    ? lastRead
                    : null;
              }
            }
            if (data != null) {
              setState(() {
                if (!_activePageReadWasAcceptedLocally) {
                  _readCount = (data['readCount'] as num?)?.toInt() ?? 0;
                  _recitationCount =
                      (data['recitationCount'] as num?)?.toInt() ?? 0;
                  _vocalReadCount =
                      (data['vocalReadCount'] as num?)?.toInt() ?? 0;
                  _silentReadCount =
                      (data['silentReadCount'] as num?)?.toInt() ?? 0;
                  _tilaawahReadCount =
                      (data['tilaawahReadCount'] as num?)?.toInt() ?? 0;
                  _tilaawahVoiceCount =
                      (data['tilaawahVoiceCount'] as num?)?.toInt() ?? 0;
                }
                _hasTadaburCrown = data['hasTadaburCrown'] as bool? ?? false;
              });
            }
          })
          .catchError((Object error) {
            debugPrint('BOARD_EVALUATION_LOAD_ERROR: $error');
          });
    });
  }
}
