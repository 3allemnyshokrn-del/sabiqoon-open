// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Tadabbur questions, their answers and competition attempts.
extension _TadabburQuestions on _BoardViewerScreenState {
  void _checkQuestionsForAudio(int second) {
    // Competition questions are presented as one ordered set after the frozen
    // audio has finished. Timestamp-driven prompts can be skipped by seeking.
    if (widget.tadabburCompetitionContext != null) return;
    final questions = _activeBoard.effectiveTadabburQuestions;
    for (
      var questionIndex = 0;
      questionIndex < questions.length;
      questionIndex++
    ) {
      final question = questions[questionIndex];
      if (question.second != second ||
          _completedQuestionSeconds.contains(second)) {
        continue;
      }
      _explanationAudioPlayer.pause();
      setState(() => _isQuestionShowing = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDialog(
          context: context,
          barrierDismissible: true,
          builder: _themedQuestion(
            (dialogContext, palette) => _QuestionDialog(
              question: question,
              onCheckAnswer: (selectedIndex) => _checkTadabburAnswer(
                questionIndex: questionIndex,
                selectedIndex: selectedIndex,
              ),
              onAnswered: (wasCorrect) {
                Navigator.pop(dialogContext);
                if (!mounted) return;
                setState(() => _isQuestionShowing = false);
                if (wasCorrect) {
                  _completedQuestionSeconds.add(second);
                  _grantCrownIfLastQuestion(question, second);
                  AppNotice.show(
                    context,
                    SnackBar(
                      backgroundColor: palette.success,
                      content: const Text(
                        'أحسنت! إجابة صحيحة، واصل بهذا التركيز',
                      ),
                    ),
                  );
                  _explanationAudioPlayer.resume();
                } else {
                  final retryAt = _previousQuestionSecond(second);
                  _lastCheckedSecond = retryAt;
                  unawaited(
                    _explanationAudioPlayer
                        .seek(Duration(seconds: retryAt))
                        .then((_) => _explanationAudioPlayer.resume()),
                  );
                  AppNotice.show(
                    context,
                    SnackBar(
                      backgroundColor: palette.danger,
                      content: const Text('إجابة غير صحيحة، حاول مرة أخرى'),
                    ),
                  );
                }
              },
            ),
          ),
        ).then((_) {
          if (mounted) setState(() => _isQuestionShowing = false);
        });
      });
      break;
    }
  }

  void _grantTadaburCrown({
    int timeSpent = 0,
    String reason = 'لفهمك الشرح',
    required String crownSource,
  }) {
    final currentUid = context.read<app_auth.AuthProvider>().user?.uid;
    if (currentUid != null && _activeBoard.id != null) {
      unawaited(
        () async {
          await FirestoreService().grantTadaburCrown(
            studentUid: currentUid,
            boardDocId: _activeBoard.id!,
            timeSpent: timeSpent,
            crownSource: crownSource,
          );
          if (!mounted) return;
          setState(() => _hasTadaburCrown = true);
          if (_isTadabburRoutine) {
            final routines = context.read<UserRoutinesProvider>();
            final routine = routines.getRoutine('daily_tadabbur');
            if (routine != null && routine.isEnabled) {
              final page = _activeBoard.pageNumber ?? _activeBoard.boardId;
              final index = routine.targetPages.indexOf(page);
              final nextPage =
                  index < 0 || index + 1 >= routine.targetPages.length
                  ? routine.targetPages.first
                  : routine.targetPages[index + 1];
              await routines.updateTadabburProgress(nextPage);
              await routines.markCompleted('daily_tadabbur');
              _initializeTadabburRoutineProgressBadge();
            }
          }
          if (!mounted) return;
          if (crownSource == 'video') _uncoverCelebration();
          _confettiController.play();
          AppNotice.show(
            context,
            SnackBar(
              content: Text('🎉 مبروك! حصلت على تاج التدبر $reason'),
              backgroundColor: Colors.amber,
            ),
          );
        }().catchError((Object error, StackTrace stackTrace) {
          debugPrint('Failed to save Tadabbur crown: $error');
          if (mounted) {
            setState(() => _hasGrantedTadaburCrownForReading = false);
            AppNotice.show(
              context,
              const SnackBar(
                content: Text('تعذر حفظ تاج التدبر. حاول مرة أخرى.'),
              ),
            );
          }
        }),
      );
    }
  }

  void _startTadabburQuestions() {
    if (_isQuestionShowing) return;
    final pendingLoad = _missingTadabburQuestionsLoad;
    if (pendingLoad != null &&
        _activeBoard.effectiveTadabburQuestions.isEmpty) {
      // Finishing without questions would grant the crown, so wait for them.
      final boardId = _activeBoard.id;
      unawaited(
        pendingLoad.then((_) {
          if (!mounted ||
              _activeBoard.id != boardId ||
              !(_showTadabbur ||
                  (_isTadabburVideoPlayback &&
                      _didStartTadabburVideoEndQuestions))) {
            return;
          }
          if (_tadabburQuestionQueue != null) _queueTadabburQuestions();
          _startTadabburQuestions();
        }),
      );
      return;
    }
    if (widget.tadabburCompetitionContext != null &&
        !_isAssignedBoard(_activeBoard)) {
      return;
    }
    final questions = _activeBoard.effectiveTadabburQuestions;
    final queue = _tadabburQuestionQueue;
    if (queue != null) {
      while (_tadabburQuestionQueuePosition < queue.length &&
          _completedTadabburQuestionIndexes.contains(
            queue[_tadabburQuestionQueuePosition],
          )) {
        _tadabburQuestionQueuePosition++;
      }
      if (_tadabburQuestionQueuePosition >= queue.length) {
        _tadabburQuestionQueue = null;
        _tadabburQuestionQueuePosition = 0;
        if (widget.tadabburCompetitionContext == null &&
            !_hasGrantedTadaburCrownForReading) {
          _hasGrantedTadaburCrownForReading = true;
          _grantTadaburCrown(
            reason: 'لقراءتك التدبر واجتياز الأسئلة',
            crownSource: 'video',
          );
        }
        return;
      }
    }
    if (questions.isEmpty) {
      if (widget.tadabburCompetitionContext == null &&
          !_hasGrantedTadaburCrownForReading) {
        _hasGrantedTadaburCrownForReading = true;
        _grantTadaburCrown(reason: 'لقراءتك التدبر', crownSource: 'text');
      }
      return;
    }

    if (queue == null && _currentTadabburQuestionIndex >= questions.length) {
      if (widget.tadabburCompetitionContext == null &&
          !_hasGrantedTadaburCrownForReading) {
        _hasGrantedTadaburCrownForReading = true;
        _grantTadaburCrown(
          reason: 'لقراءتك التدبر واجتياز الأسئلة',
          crownSource: 'text',
        );
      }
      return;
    }

    final questionIndex = queue == null
        ? _currentTadabburQuestionIndex
        : queue[_tadabburQuestionQueuePosition];
    final q = questions[questionIndex];

    // Show the question immediately; start the attempt in the background while
    // the participant reads. The server still validates each submitted answer.
    setState(() => _isQuestionShowing = true);
    if (widget.tadabburCompetitionContext != null) {
      // Warm the server request while the participant reads. If they answer
      // immediately, _checkTadabburAnswer awaits this same request.
      unawaited(
        _ensureTadabburCompetitionAttempt().then<void>(
          (_) {},
          onError: (Object error, StackTrace stackTrace) {
            debugPrint('Tadabbur competition attempt start failed: $error');
          },
        ),
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog(
        context: context,
        barrierDismissible: true,
        builder: _themedQuestion(
          (dialogContext, palette) => _QuestionDialog(
            question: q,
            revealCorrectness: widget.tadabburCompetitionContext == null,
            onCheckAnswer: (selectedIndex) => _checkTadabburAnswer(
              questionIndex: questionIndex,
              selectedIndex: selectedIndex,
            ),
            onAnswered: (isCorrect) {
              Navigator.pop(dialogContext);
              if (!mounted) return;
              setState(() => _isQuestionShowing = false);
              if (widget.tadabburCompetitionContext != null) {
                // Choices stay on this device until the whole page is submitted;
                // the server grades the page once and reveals no per-answer result.
                if (_currentTadabburQuestionIndex + 1 < questions.length) {
                  setState(() => _currentTadabburQuestionIndex++);
                  Future.delayed(const Duration(milliseconds: 300), () {
                    if (mounted &&
                        (_showTadabbur || _isTadabburVideoPlayback)) {
                      _startTadabburQuestions();
                    }
                  });
                  return;
                }
                unawaited(_submitTadabburCompetitionPage(questions.length));
                return;
              }
              if (isCorrect) {
                _completedTadabburQuestionIndexes.add(questionIndex);
                if (_tadabburQuestionQueue != null) {
                  _tadabburQuestionQueuePosition++;
                  final activeQueue = _tadabburQuestionQueue!;
                  while (_tadabburQuestionQueuePosition < activeQueue.length &&
                      _completedTadabburQuestionIndexes.contains(
                        activeQueue[_tadabburQuestionQueuePosition],
                      )) {
                    _tadabburQuestionQueuePosition++;
                  }
                  if (_tadabburQuestionQueuePosition >= activeQueue.length) {
                    _tadabburQuestionQueue = null;
                    _tadabburQuestionQueuePosition = 0;
                    _hasGrantedTadaburCrownForReading = true;
                    _grantTadaburCrown(
                      reason: 'لقراءتك التدبر واجتياز الأسئلة',
                      crownSource: 'video',
                    );
                  } else {
                    Future.delayed(const Duration(milliseconds: 300), () {
                      if (mounted &&
                          (_showTadabbur || _isTadabburVideoPlayback)) {
                        _startTadabburQuestions();
                      }
                    });
                  }
                } else {
                  _currentTadabburQuestionIndex++;
                  if (_currentTadabburQuestionIndex >= questions.length) {
                    _hasGrantedTadaburCrownForReading = true;
                    _grantTadaburCrown(
                      reason: 'لقراءتك التدبر واجتياز الأسئلة',
                      crownSource: 'text',
                    );
                  } else {
                    Future.delayed(const Duration(milliseconds: 300), () {
                      if (mounted &&
                          (_showTadabbur || _isTadabburVideoPlayback)) {
                        _startTadabburQuestions();
                      }
                    });
                  }
                }
              } else {
                AppNotice.show(
                  context,
                  SnackBar(
                    backgroundColor: palette.danger,
                    content: const Text('إجابة غير صحيحة، حاول مرة أخرى'),
                  ),
                );
                if (_tadabburQuestionQueue != null) {
                  Future.delayed(const Duration(milliseconds: 900), () {
                    if (mounted && _tadabburQuestionQueue != null) {
                      _startTadabburQuestions();
                    }
                  });
                }
              }
            },
          ),
        ),
      ).then((_) {
        if (mounted) setState(() => _isQuestionShowing = false);
      });
    });
  }

  void _grantCrownIfLastQuestion(Question question, int timeSpent) {
    final questions = _activeBoard.effectiveTadabburQuestions;
    if (questions.isNotEmpty &&
        questions.last.questionText == question.questionText) {
      _grantTadaburCrown(
        timeSpent: timeSpent,
        reason: 'لفهمك الشرح',
        crownSource: 'audio',
      );
    }
  }

  int _previousQuestionSecond(int currentSecond) {
    final previousSeconds =
        _activeBoard.effectiveTadabburQuestions
            .map((question) => question.second)
            .where((second) => second < currentSecond)
            .toList()
          ..sort();
    return previousSeconds.isEmpty ? 0 : previousSeconds.last;
  }

  Future<void> _submitTadabburCompetitionPage(int questionCount) async {
    final competition = widget.tadabburCompetitionContext;
    if (competition == null || _isSubmittingTadabburCompetitionPage) return;
    _isSubmittingTadabburCompetitionPage = true;
    final Map<String, dynamic> result;
    try {
      final attemptId = await _ensureTadabburCompetitionAttempt();
      if (!mounted) return;
      result = await context
          .read<CompetitionProvider>()
          .submitTadabburCompetitionPage(
            competitionId: competition.competitionId,
            cycleId: competition.cycleId,
            pageNumber: competition.pageNumber,
            attemptId: attemptId,
            answers: <String, int>{
              for (final entry in _tadabburCompetitionSelections.entries)
                '${entry.key}': entry.value,
            },
          );
    } catch (error) {
      final code = error is FirebaseFunctionsException ? error.code : 'local';
      debugPrint('Tadabbur page submit error: $code');
      if (!mounted) return;
      // Keep the local choices; answering the last question again resubmits.
      setState(() => _currentTadabburQuestionIndex = questionCount - 1);
      final message = switch (code) {
        'unauthenticated' => 'انتهت جلسة الدخول. سجّل الدخول مرة أخرى.',
        'permission-denied' => 'حسابك غير مخوّل لتسليم إجابات هذه الصفحة.',
        'invalid-argument' => 'أجب عن جميع الأسئلة الإلزامية قبل تسليم الصفحة.',
        'failed-precondition' || 'not-found' =>
          'تعذر تسليم إجابات الصفحة. أعد فتح التدبر للصفحة، وبلّغ الدعم إن تكرر الخطأ.',
        'unavailable' || 'deadline-exceeded' || 'network-request-failed' =>
          'تعذر الاتصال بخدمة التصحيح. تحقق من الاتصال ثم أعد الإجابة عن السؤال الأخير.',
        _ => 'تعذر تسليم إجابات الصفحة الآن. أعد الإجابة عن السؤال الأخير.',
      };
      AppNotice.show(
        context,
        SnackBar(content: Text(message), backgroundColor: Colors.red),
      );
      return;
    } finally {
      _isSubmittingTadabburCompetitionPage = false;
    }
    if (!mounted) return;
    _tadabburCompetitionSelections.clear();
    final status = result['status'];
    if (status == 'completed') {
      setState(() => _currentTadabburQuestionIndex = questionCount);
      final completedCount = result['completedCount'];
      final totalEligiblePages = result['totalEligiblePages'];
      if (completedCount is num &&
          totalEligiblePages is num &&
          totalEligiblePages > 0) {
        final completedPages = completedCount.toInt();
        final totalPages = totalEligiblePages.toInt();
        _competitionEncouragementTotalPages = totalPages;
        _setCompetitionProgressPercent(completedPages * 100 / totalPages);
        final event = _takeCompetitionEncouragementEvent(completedPages);
        if (completedPages >= totalPages && !_hasShownCompletionCelebration) {
          _uncoverCelebration();
          _clearCompetitionEncouragement();
          _isDismissingCompletionCelebration = false;
          _stopCompetitionProgressTicker();
          _completionConfettiController.play();
          setState(() {
            _showCompletionCelebration = true;
            _hasShownCompletionCelebration = true;
            _isHifzCelebration = false;
          });
        } else if (event != null) {
          _showCompetitionEncouragement(event);
        } else {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text('أُنجزت الصفحة واجتزت شرط المنافسة.'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } else {
        debugPrint(
          'Tadabbur completion response lacked authoritative progress counts.',
        );
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('تم اجتياز أسئلة الصفحة بنجاح.'),
            backgroundColor: Colors.green,
          ),
        );
      }
      return;
    }
    if (status == 'failed') {
      _tadabburCompetitionAttemptId = null;
      setState(() => _currentTadabburQuestionIndex = 0);
      AppNotice.show(
        context,
        const SnackBar(
          content: Text(
            'انتهت المحاولة دون بلوغ 70٪. أعد الأسئلة لتحاول من جديد.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    debugPrint('Tadabbur page submit returned an unknown status: $status');
  }

  Future<String> _ensureTadabburCompetitionAttempt() async {
    final competition = widget.tadabburCompetitionContext;
    if (competition == null) {
      throw StateError('سياق منافسة التدبر غير متاح');
    }
    if (_tadabburCompetitionAttemptPageNumber == competition.pageNumber &&
        _tadabburCompetitionAttemptId != null) {
      return _tadabburCompetitionAttemptId!;
    }
    final pendingRequest = _tadabburCompetitionAttemptRequest;
    if (pendingRequest != null) return pendingRequest;

    final request = _beginTadabburCompetitionAttempt(competition);
    _tadabburCompetitionAttemptRequest = request;
    try {
      return await request;
    } finally {
      if (identical(_tadabburCompetitionAttemptRequest, request)) {
        _tadabburCompetitionAttemptRequest = null;
      }
    }
  }

  Future<String> _beginTadabburCompetitionAttempt(
    TadabburCompetitionLaunchContext competition,
  ) async {
    final result = await context
        .read<CompetitionProvider>()
        .beginTadabburCompetitionPage(
          competitionId: competition.competitionId,
          cycleId: competition.cycleId,
          pageNumber: competition.pageNumber,
        );
    if (result['status'] == 'completed') {
      throw StateError('هذه الصفحة محسوبة ضمن إنجازك بالفعل');
    }
    final attemptId = result['attemptId'];
    if (result['success'] != true ||
        result['status'] != 'in_progress' ||
        attemptId is! String ||
        attemptId.isEmpty) {
      throw StateError('لم يبدأ الخادم محاولة التدبر');
    }
    _tadabburCompetitionAttemptId = attemptId;
    _tadabburCompetitionAttemptPageNumber = competition.pageNumber;
    return attemptId;
  }

  Future<bool> _checkTadabburAnswer({
    required int questionIndex,
    required int selectedIndex,
  }) async {
    final competition = widget.tadabburCompetitionContext;
    if (competition != null) {
      // Recorded locally; the whole page is graded once after the last answer.
      _tadabburCompetitionSelections[questionIndex] = selectedIndex;
      return true;
    }

    final boardDocId = _activeBoard.id;
    if (boardDocId == null || boardDocId.isEmpty) {
      throw StateError('تعذر تحديد صفحة السؤال');
    }
    return BoardQuestionSecurityService().checkAnswer(
      boardDocId: boardDocId,
      category: _activeBoard.effectiveTadabburQuestionCategory,
      questionIndex: questionIndex,
      selectedIndex: selectedIndex,
    );
  }

  void _handleTadabburVideoEnded() {
    if (!mounted || _didStartTadabburVideoEndQuestions) return;
    _didStartTadabburVideoEndQuestions = true;
    // The cards must not sit over the player: it can replay itself, cover them
    // in full screen, and on the web it takes their taps.
    _closeExplanationPanel();

    if (widget.tadabburCompetitionContext != null) {
      // Keep competitive answers in the server's required question order.
      _tadabburQuestionQueue = null;
      _completedTadabburQuestionIndexes.clear();
      _tadabburCompetitionSelections.clear();
      setState(() => _currentTadabburQuestionIndex = 0);
    } else {
      _queueTadabburQuestions();
    }
    _startTadabburQuestions();
  }

  void _queueTadabburQuestions() {
    final questions = _activeBoard.effectiveTadabburQuestions;
    _tadabburQuestionQueue = [
      for (var index = 0; index < questions.length; index++)
        if (!_completedTadabburQuestionIndexes.contains(index)) index,
    ];
    _tadabburQuestionQueuePosition = 0;
  }

  void _checkVideoPosition() {
    if (!mounted || _isQuestionShowing) return;
    final controller = _videoController;
    if (controller == null) return;

    controller.currentTime.then((time) {
      if (!mounted || _isQuestionShowing || _videoController != controller) {
        return;
      }
      final previousPosition = _lastVideoPosition;
      _lastVideoPosition = time;
      int currentSecond = time.floor();
      // ظپط­طµ ط¥ط°ط§ ط¯ط®ظ„ظ†ط§ ظپظٹ ط«ط§ظ†ظٹط© ط¬ط¯ظٹط¯ط©
      if (currentSecond != _lastCheckedSecond) {
        final skipped = currentSecond - _lastCheckedSecond;
        // A faster video can pass a whole second between two checks, and its
        // question must still appear.
        final first =
            controller.value.playbackRate > 1 && skipped > 1 && skipped <= 3
            ? currentSecond - skipped + 1
            : currentSecond;
        for (var second = first; second <= currentSecond; second++) {
          // After a question, the seconds that follow it are checked next.
          _lastCheckedSecond = second;
          _checkQuestions(second);
          if (_isQuestionShowing) break;
        }
      }
      if (!_isTadabburVideoPlayback ||
          _didStartTadabburVideoEndQuestions ||
          _isQuestionShowing) {
        return;
      }
      if (_videoDurationSeconds <= 1) {
        // The player can report no duration at first, so ask until it does.
        unawaited(
          controller.duration.then((duration) {
            if (_videoController == controller) {
              _videoDurationSeconds = duration;
            }
          }, onError: (_) {}),
        );
        return;
      }
      final questions = _activeBoard.effectiveTadabburQuestions;
      if (tadabburVideoReachedEnd(
        position: time,
        previousPosition: previousPosition,
        duration: _videoDurationSeconds,
        speed: controller.value.playbackRate,
        hasLaterTimedQuestion:
            widget.tadabburCompetitionContext == null &&
            questions.indexed.any(
              (entry) =>
                  entry.$2.second > time &&
                  entry.$2.second < _videoDurationSeconds &&
                  !_completedTadabburQuestionIndexes.contains(entry.$1),
            ),
      )) {
        _handleTadabburVideoEnded();
      }
    });
  }

  void _checkQuestions(int second) {
    if (widget.tadabburCompetitionContext != null && _isTadabburVideoPlayback) {
      return;
    }
    final questions = _activeBoard.effectiveTadabburQuestions;
    for (
      var questionIndex = 0;
      questionIndex < questions.length;
      questionIndex++
    ) {
      final question = questions[questionIndex];
      if (question.second != second ||
          (_isTadabburVideoPlayback && question.second <= 0) ||
          (_isTadabburVideoPlayback
              ? _completedTadabburQuestionIndexes.contains(questionIndex)
              : _completedQuestionSeconds.contains(second))) {
        continue;
      }
      _videoController?.pauseVideo();
      setState(() => _isQuestionShowing = true);
      // The video can end before its pause takes effect.
      bool videoEnded() =>
          _isTadabburVideoPlayback && _didStartTadabburVideoEndQuestions;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDialog(
          context: context,
          barrierDismissible: true,
          builder: _themedQuestion(
            (dialogContext, palette) => _QuestionDialog(
              question: question,
              onCheckAnswer: (selectedIndex) => _checkTadabburAnswer(
                questionIndex: questionIndex,
                selectedIndex: selectedIndex,
              ),
              onAnswered: (isCorrect) {
                Navigator.pop(dialogContext);
                if (!mounted) return;
                setState(() => _isQuestionShowing = false);
                if (isCorrect) {
                  _completedQuestionSeconds.add(second);
                  _completedTadabburQuestionIndexes.add(questionIndex);
                  if (!_isTadabburVideoPlayback) {
                    _grantCrownIfLastQuestion(question, second);
                  }
                  if (!videoEnded()) _playVideoAfterPlayerReturns();
                  AppNotice.show(
                    context,
                    SnackBar(
                      backgroundColor: palette.success,
                      content: const Text(
                        'أحسنت! إجابة صحيحة، واصل بهذا التركيز',
                      ),
                    ),
                  );
                } else {
                  final controller = _videoController;
                  if (controller != null) {
                    final retryAt = _previousQuestionSecond(second);
                    _lastCheckedSecond = retryAt;
                    // Going back for another try is not the video replaying.
                    _lastVideoPosition = -1;
                    unawaited(
                      controller
                          .seekTo(
                            seconds: retryAt.toDouble(),
                            allowSeekAhead: true,
                          )
                          .then((_) => controller.playVideo()),
                    );
                  }
                  AppNotice.show(
                    context,
                    SnackBar(
                      backgroundColor: palette.danger,
                      content: const Text('إجابة غير صحيحة، حاول مرة أخرى'),
                    ),
                  );
                }
              },
            ),
          ),
        ).then((_) {
          if (!mounted) return;
          setState(() => _isQuestionShowing = false);
          if (!videoEnded()) return;
          // The closing questions waited for this one, answered or dismissed.
          Future.delayed(const Duration(milliseconds: 300), () {
            if (!mounted || !videoEnded()) return;
            _queueTadabburQuestions();
            _startTadabburQuestions();
          });
        });
      });
      break;
    }
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final seconds = twoDigits(duration.inSeconds.remainder(60));
    return "$minutes:$seconds";
  }

  /// A page cached before its questions were added gets them while the user
  /// watches or reads. Pages that already have questions read nothing.
  void _loadMissingTadabburQuestions() {
    final load = _fetchMissingTadabburQuestions();
    _missingTadabburQuestionsLoad = load;
    unawaited(
      load.whenComplete(() {
        if (_missingTadabburQuestionsLoad == load) {
          _missingTadabburQuestionsLoad = null;
        }
      }),
    );
  }

  Future<void> _fetchMissingTadabburQuestions() async {
    final boardId = _allBoards.isEmpty ? null : _activeBoard.id;
    if (widget.tadabburCompetitionContext != null ||
        boardId == null ||
        _activeBoard.effectiveTadabburQuestions.isNotEmpty) {
      return;
    }
    try {
      final data =
          (await FirebaseFirestore.instance
                  .collection('boards')
                  .doc(boardId)
                  .get()
                  .timeout(const Duration(seconds: 8)))
              .data();
      if (!mounted || data == null) return;
      final fresh = Board.fromFirestore(boardId, data);
      final index = _allBoards.indexWhere((board) => board.id == boardId);
      if (index < 0 || fresh.effectiveTadabburQuestions.isEmpty) return;
      setState(() {
        _allBoards[index] = _allBoards[index].copyWith(
          questions: fresh.questions,
          tadabburQuestions: fresh.tadabburQuestions,
        );
      });
    } catch (error) {
      debugPrint('Missing Tadabbur questions load failed: $error');
    }
  }
}
