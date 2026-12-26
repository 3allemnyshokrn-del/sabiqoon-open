// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Cancels or completes a recitation session.
extension _SessionCompletion on _BoardViewerScreenState {
  Future<void> _confirmCancelSession(BuildContext context) async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: _themedReaderDialog(
        (context) => AlertDialog(
          title: const Text('إلغاء الجلسة', textAlign: TextAlign.right),
          content: const Text(
            'هل أنت متأكد من إلغاء هذه الجلسة؟ لن يتم حفظ أي تقدم أو تقييمات للطالب.',
            textAlign: TextAlign.right,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('تراجع'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPalette.of(context).danger,
              ),
              child: Text(
                'نعم، إلغاء',
                style: TextStyle(color: AppPalette.of(context).onAccent),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirm == true && context.mounted) {
      await _cancelSession();
    }
  }

  Future<void> _cancelSession() async {
    _draftProvider?.discardMistakeSession(this);
    // إلغاء بدون تقييم: يخرج المساعد مباشرة ولا يظهر overlay "جاري التقييم"
    if (widget.sessionId != null) {
      try {
        if (widget.competitionId != null) {
          await context.read<CompetitionProvider>().cancelSession(
            competitionId: widget.competitionId!,
            sessionId: widget.sessionId!,
            cancelledBy: _currentUid,
          );
        } else {
          await context.read<SessionProvider>().cancelSession(
            sessionId: widget.sessionId!,
            cancelledBy: _currentUid,
          );
        }
      } catch (e) {
        debugPrint('cancelSession error: $e');
        if (widget.competitionId == null && await _isSessionFinalizing()) {
          if (mounted) {
            AppNotice.show(
              context,
              const SnackBar(
                content: Text('الجلسة قيد الاعتماد ولا يمكن إلغاؤها.'),
              ),
            );
          }
          return;
        }
      }
    }
    MushafScreen.navigateToMushafFromNavigatorKey(navigatorKey.currentState);
  }

  /// An approval in progress refuses cancellation; stay on the session then.
  Future<bool> _isSessionFinalizing() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('sessions')
          .doc(widget.sessionId)
          .get();
      return doc.data()?['status'] == 'finalizing';
    } catch (_) {
      return false;
    }
  }

  Future<List<String>?> _confirmCompletedSessionBoards() async {
    final boards = widget.requiredBoards ?? _allBoards;
    final usableBoards = boards.where((b) => b.id != null).toList();
    if (usableBoards.isEmpty) return const [];

    final isCompetition = widget.competitionId != null;
    final evalProv = context.read<EvaluationProvider>();

    // تقييم جودة كل صفحة على حدة لمنافسات التحدي
    final pageQualityMap =
        <String, ({double score, bool passed, bool visited})>{};
    if (isCompetition) {
      for (final board in usableBoards) {
        final id = board.id!;
        final visited = _visitedSessionBoardDocIds.contains(id);
        if (!visited) {
          pageQualityMap[id] = (score: 0.0, passed: false, visited: false);
        } else {
          final boardMistakes = evalProv.allSessionMistakes
              .where(
                (m) =>
                    evalProv.newMistakeIdsThisSession.contains(m.id) &&
                    (m.boardDocId == id ||
                        (board.pageNumber != null &&
                            m.pageNumber == board.pageNumber)),
              )
              .toList();
          int weight = 0;
          for (final m in boardMistakes) {
            weight +=
                (_BoardViewerScreenState._severityWeights[m.severity] ?? 0);
          }
          final score = (100.0 - weight).clamp(0.0, 100.0);
          pageQualityMap[id] = (
            score: score,
            passed: score >= 70.0,
            visited: true,
          );
        }
      }
    }

    // Extra boards require an explicit assistant check. Official boards retain
    // the existing visited-board default so the established completion flow is
    // unchanged, while merely opening an extra board can never preselect it.
    final activeSession = context.read<SessionProvider>().activeSession;
    final officialBoardKeys = <String>{};
    final extraBoardKeys = <String>{};
    for (final segment in activeSession?.segments ?? const <RequestSegment>[]) {
      for (final boardId in [
        ...segment.boardIds,
        ...segment.reviewBoardIds,
        ...segment.nearReviewBoardIds,
        ...segment.reinforcementBoardIds,
      ]) {
        officialBoardKeys.add('${segment.partId}:$boardId');
      }
      for (final boardId in segment.extraNewBoardIds) {
        extraBoardKeys.add('${segment.partId}:$boardId');
      }
      for (final boardId in segment.extraReviewBoardIds) {
        extraBoardKeys.add('${segment.partId}:$boardId');
      }
      for (final boardId in segment.extraReadingBoardIds) {
        extraBoardKeys.add('${segment.partId}:$boardId');
      }
    }
    bool isExtraOnlyBoard(Board board) =>
        extraBoardKeys.contains('${board.partId}:${board.boardId}') &&
        !officialBoardKeys.contains('${board.partId}:${board.boardId}');

    final selected = <String>{};
    if (isCompetition) {
      for (final board in usableBoards) {
        final q = pageQualityMap[board.id!];
        if (q != null && q.visited && q.passed) {
          selected.add(board.id!);
        }
      }
    } else {
      for (final board in usableBoards) {
        if (_visitedSessionBoardDocIds.contains(board.id) &&
            !isExtraOnlyBoard(board)) {
          selected.add(board.id!);
        }
      }
      if (selected.isEmpty &&
          _activeBoard.id != null &&
          usableBoards.any((board) => board.id == _activeBoard.id) &&
          _isAssignedBoard(_activeBoard) &&
          !isExtraOnlyBoard(_activeBoard)) {
        selected.add(_activeBoard.id!);
      }
    }

    return showDialog<List<String>>(
      context: context,
      barrierDismissible: false,
      builder: _themedReaderDialog(
        (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('تأكيد الصفحات المكتملة'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isCompetition
                        ? 'حدد الصفحات المجتازة لاعتمادها في المنافسة. الصفحات غير المسموعة أو التي دون 70% لا يمكن اعتمادها وتُؤجل للتسميع القادم.'
                        : 'حدد فقط الصفحات التي اكتمل تسميعها فعلاً. الصفحات غير المحددة ستبقى في المقرر القادم.',
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: usableBoards.map((board) {
                        final id = board.id!;
                        if (isCompetition) {
                          final q = pageQualityMap[id]!;
                          final isVisited = q.visited;
                          final isPassed = q.passed;
                          final scoreStr = q.score.toStringAsFixed(0);

                          String statusText;
                          Color statusColor;
                          if (!isVisited) {
                            statusText = 'لم تُسمّع بعد';
                            statusColor = AppPalette.of(context).mutedText;
                          } else if (!isPassed) {
                            statusText =
                                'إعادة حفظ ($scoreStr%) — دون حد الإتقان (70%)';
                            statusColor = AppPalette.of(context).danger;
                          } else {
                            statusText = 'مجتازة ($scoreStr%)';
                            statusColor = AppPalette.of(context).success;
                          }

                          final bool canCheck = isVisited && isPassed;

                          return CheckboxListTile(
                            dense: true,
                            value: selected.contains(id),
                            enabled: canCheck,
                            title: Text(
                              'الجزء ${board.partId} — الصفحة ${board.pageNumber ?? board.boardId}',
                              style: TextStyle(
                                color: canCheck
                                    ? null
                                    : AppPalette.of(context).mutedText,
                                fontWeight: canCheck
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            subtitle: Text(
                              statusText,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 11,
                              ),
                            ),
                            onChanged: canCheck
                                ? (value) {
                                    setDialogState(() {
                                      if (value == true) {
                                        selected.add(id);
                                      } else {
                                        selected.remove(id);
                                      }
                                    });
                                  }
                                : null,
                          );
                        }

                        return CheckboxListTile(
                          dense: true,
                          value: selected.contains(id),
                          title: Text(
                            'الجزء ${board.partId} — الصفحة ${board.pageNumber ?? board.boardId}',
                          ),
                          onChanged: (value) {
                            setDialogState(() {
                              if (value == true) {
                                selected.add(id);
                              } else {
                                selected.remove(id);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('تراجع'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(
                  dialogContext,
                  selected.toList(growable: false),
                ),
                child: const Text('اعتماد المكتمل'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Map<String, Set<BoardCategory>> _sessionObligationsByBoard(
    Session? session,
    Iterable<String> completedBoardDocIds,
  ) {
    final completed = completedBoardDocIds.toSet();
    final result = <String, Set<BoardCategory>>{};
    for (final board in widget.requiredBoards ?? _allBoards) {
      final docId = board.id;
      if (docId == null || !completed.contains(docId)) continue;
      final obligations = result.putIfAbsent(docId, () => <BoardCategory>{});
      for (final segment in session?.segments ?? const <RequestSegment>[]) {
        if (segment.partId != board.partId) continue;
        if (segment.boardIds.contains(board.boardId)) {
          obligations.add(BoardCategory.newMemorization);
        }
        if (segment.reviewBoardIds.contains(board.boardId)) {
          obligations.add(BoardCategory.review);
        }
        if (segment.nearReviewBoardIds.contains(board.boardId)) {
          obligations.add(BoardCategory.nearReview);
        }
        if (segment.reinforcementBoardIds.contains(board.boardId)) {
          obligations.add(BoardCategory.reinforcement);
        }
      }
      final displayedCategory =
          widget.categoryMap?[boardCompositeKey(board.partId, board.boardId)];
      final extraOnly =
          session?.segments.any(
            (segment) =>
                segment.partId == board.partId &&
                segment.allExtraBoardIds.contains(board.boardId),
          ) ??
          false;
      if (!extraOnly && obligations.isEmpty && displayedCategory != null) {
        obligations.add(displayedCategory);
      }
    }
    return result;
  }

  Future<void> _endSession() async {
    final sessionProv = context.read<SessionProvider>();
    final currentSession = sessionProv.activeSession;

    // Get current mistakes for display in popup (across all session boards)
    final evalProv = context.read<EvaluationProvider>();
    final currentMistakesCount = evalProv.sessionMistakesCount;
    final criticalMistakesCount = evalProv.sessionCriticalMistakesCount;

    int totalBoards = 1;
    if (currentSession != null && currentSession.segments.isNotEmpty) {
      totalBoards = currentSession.segments
          .expand(
            (segment) => segment.allRequestedBoardIds.map(
              (boardId) => boardCompositeKey(segment.partId, boardId),
            ),
          )
          .toSet()
          .length;
    }
    final int minTimeSeconds =
        totalBoards *
        context.read<AppConfigProvider>().settings.minRecitationTimePerBoard;
    final bool isRushed = _sessionSeconds < minTimeSeconds;

    int previousRushedCount = 0;
    if (isRushed && currentSession != null) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(currentSession.studentUid)
            .get();
        if (doc.exists) {
          previousRushedCount = doc.data()?['rushedSessionsCount'] ?? 0;
        }
      } catch (e) {
        debugPrint('Error fetching previous rushed count: $e');
      }
    }

    if (!mounted) return;

    final result = await showDialog<String>(
      context: context,
      builder: _themedReaderDialog(
        (ctx) => AlertDialog(
          title: Text(
            !widget.isAssistantMode
                ? 'إنهاء الجلسة'
                : (isRushed ? 'تنبيه: وقت الجلسة قصير' : 'إنهاء الجلسة'),
            style: TextStyle(
              color: (!widget.isAssistantMode || !isRushed)
                  ? AppPalette.of(ctx).text
                  : AppPalette.of(ctx).warning,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!widget.isAssistantMode) ...[
                const Text(
                  'سيتم إلغاء هذه الجلسة ولن تُحتسب في إنجازك لأن المساعد لم يعتمدها.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'هل تود الإلغاء ثم تفضل الانتظار قليلاً حتى يقوم المساعد بإنهاء الجلسة',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ] else if (isRushed) ...[
                Text(
                  'وقت الجلسة الحالي ($_sessionSeconds ثانية) أقصر من الحد الأدنى المتوقع لتسميع $totalBoards وجه ($minTimeSeconds ثانية).\n\n'
                  '${previousRushedCount > 0 ? '⚠️ للمعلومية: الطالب لديه سجل مسبق بعدد ($previousRushedCount) جلسة تسميع منتهية قبل الحد الأدنى للوقت.\n\n' : ''}'
                  'هل أنت متأكد من اكتمال التسميع؟',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ] else ...[
                const Text(
                  'هل أنت متأكد من إنهاء جلسة التسميع واعتماد التقييم؟',
                ),
                const SizedBox(height: 8),
                Text(
                  'ستظهر لك النتيجة التفصيلية بعد الإنهاء.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppPalette.of(ctx).mutedText,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            if (widget.isAssistantMode)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'cancel_session'),
                child: Text(
                  'إلغاء الجلسة (بدون تقييم)',
                  style: TextStyle(color: AppPalette.of(ctx).danger),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'back'),
              child: const Text(
                'تراجع',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: !widget.isAssistantMode
                    ? AppPalette.of(ctx).danger
                    : (isRushed
                          ? AppPalette.of(ctx).warning
                          : AppPalette.of(ctx).accent),
                foregroundColor: AppPalette.of(ctx).onAccent,
              ),
              onPressed: () => Navigator.pop(
                ctx,
                !widget.isAssistantMode ? 'cancel_session' : 'end',
              ),
              child: Text(
                !widget.isAssistantMode
                    ? 'إلغاء الجلسة'
                    : (isRushed ? 'اعتماد على أية حال' : 'إنهاء واعتماد'),
              ),
            ),
          ],
        ),
      ),
    );

    if (!mounted) return;

    if (result == 'cancel_session') {
      await _cancelSession();
      return;
    }

    if (result != 'end') return;

    final completedBoardDocIds = await _confirmCompletedSessionBoards();
    if (completedBoardDocIds == null || !mounted || _navigatingAway) return;
    final boardObligations = _sessionObligationsByBoard(
      currentSession,
      completedBoardDocIds,
    );
    final calendarTimeZoneId = _calendarTimeZoneIdForSession(currentSession);

    setState(() => _isEndingSession = true);
    var competitionMistakesPersisted = true;

    try {
      final studentUid = widget.studentUid ?? '';
      final sessionId = widget.sessionId ?? '';

      if (widget.competitionId != null) {
        // --- مسار جلسات التحدي والمنافسات ---
        // في التحدي: لا نحفظ الأخطاء في التقييم العام ولا نحدث ترتيب دراسة الطالب العام
        if (studentUid.isNotEmpty) {
          final compId = widget.competitionId!;
          // احفظ مرجع CompetitionProvider قبل أي عملية غير متزامنة
          final competitionProv = context.read<CompetitionProvider>();

          // حفظ الأخطاء على الصفحات لتظهر للطالب لاحقاً للتصحيح، ولكن دون تحديث القوائم والتقييمات
          // Ancillary per-page persistence is best-effort: the authoritative
          // mistakes copy is written into the completed session below, so a
          // failure here must not strand an otherwise valid completion.
          final canPersist = await competitionStudyAccess(
            context.read<app_auth.AuthProvider>(),
            studentUid,
          );
          if (!mounted) return;

          // تحديد الصفحات التي تم المرور عليها خلال الجلسة وتصفية القيم الفارغة
          final visitedPages = (widget.requiredBoards ?? _allBoards)
              .where((b) => completedBoardDocIds.contains(b.id))
              .where((b) => b.pageNumber != null)
              .map((b) => b.pageNumber!)
              .toSet()
              .toList();

          // تجميع الأخطاء للحفظ كمرجع داخل المنافسة
          final competitionMarks = canPersist
              ? evalProv.allSessionMistakes
              : localCompetitionMarks(evalProv, evalProv.allSessionMistakes);
          final mistakesList = competitionMarks.map((m) => m.toMap()).toList();
          final mistakesMap = {'list': mistakesList};

          // ط­ط³ط§ط¨ ظ†ط³ط¨ط© ط§ظ„ط¥طھظ‚ط§ظ† ظ…ظ† ط§ظ„ط°ط§ظƒط±ط© ظ„طھط­ط¯ظٹط¯ ط§ط¬طھظٹط§ط² ط´ط±ط· ط§ظ„ط¬ظˆط¯ط© (â‰¥ 70%)
          // حساب درجات الصفحات المعتمدة المستقلة
          final pageScores = <String, double>{};
          for (final b in (widget.requiredBoards ?? _allBoards)) {
            if (b.pageNumber != null && completedBoardDocIds.contains(b.id)) {
              final bMistakes = competitionMarks
                  .where(
                    (m) =>
                        evalProv.newMistakeIdsThisSession.contains(m.id) &&
                        (m.boardDocId == b.id ||
                            (b.pageNumber != null &&
                                m.pageNumber == b.pageNumber)),
                  )
                  .toList();
              int weight = 0;
              for (final m in bMistakes) {
                weight +=
                    (_BoardViewerScreenState._severityWeights[m.severity] ?? 0);
              }
              final score = (100.0 - weight).clamp(0.0, 100.0);
              pageScores['${b.pageNumber}'] = score;
            }
          }

          final severityCounts = <int, int>{};
          for (final m in competitionMarks) {
            final sev = m.severity;
            severityCounts[sev] = (severityCounts[sev] ?? 0) + 1;
          }
          final boardCount = visitedPages.isNotEmpty
              ? visitedPages.length
              : (widget.requiredBoards?.length ?? 1);
          final pct = _computePercentage(boardCount, severityCounts);

          // Calculate session quality score from accredited pages if available
          double sessionQualityScore = pct;
          if (visitedPages.isNotEmpty && pageScores.isNotEmpty) {
            final accreditedScores = visitedPages
                .map((p) => pageScores['$p'])
                .whereType<double>()
                .toList();
            if (accreditedScores.isNotEmpty) {
              sessionQualityScore =
                  accreditedScores.reduce((a, b) => a + b) /
                  accreditedScores.length;
            }
          }
          final qualityPassed =
              visitedPages.isNotEmpty && sessionQualityScore >= 70.0;

          final allSessionBoards = widget.requiredBoards ?? _allBoards;
          final recitedBoardDocIds = _visitedSessionBoardDocIds.toList();
          final recitedPages =
              allSessionBoards
                  .where(
                    (b) =>
                        recitedBoardDocIds.contains(b.id) &&
                        b.pageNumber != null,
                  )
                  .map((b) => b.pageNumber!)
                  .toSet()
                  .toList()
                ..sort();
          final recitedCount = recitedPages.isNotEmpty
              ? recitedPages.length
              : recitedBoardDocIds.length;

          await competitionProv.completeSession(
            competitionId: compId,
            sessionId: sessionId,
            studentId: studentUid,
            completedPages: visitedPages,
            mistakes: mistakesMap,
            qualityPassed: qualityPassed,
            qualityScore: sessionQualityScore,
            severityCounts: severityCounts,
            pageScores: pageScores,
            recitedPages: recitedPages,
            recitedCount: recitedCount,
          );

          // Page marks are saved only once the server accepted the approval,
          // so a cancelled session leaves none behind.
          try {
            if (canPersist) {
              await evalProv.saveAllSessionMistakes(
                studentUid: studentUid,
                sessionId: sessionId,
                allRecitedBoardDocIds: completedBoardDocIds,
                updateEvaluationDoc: false,
              );
            }
          } catch (e) {
            competitionMistakesPersisted = false;
            debugPrint(
              'COMPETITION_MISTAKES_ANCILLARY_FAILED (continuing; authoritative copy is in the session): $e',
            );
          }
        }

        if (mounted) {
          if (!competitionMistakesPersisted) {
            AppNotice.show(
              context,
              const SnackBar(
                content: Text(
                  'تم اعتماد الجلسة، لكن تعذر حفظ نسخة الأخطاء للتصحيح لاحقاً.',
                ),
              ),
            );
          }
          try {
            await _showDetailedSessionSummary(true, currentSession);
          } catch (e) {
            // Completion is already committed at this point. Never report a
            // failed finish because a post-commit summary failed.
            debugPrint('POSTCOMMIT_SUMMARY_FAILED: $e');
            if (mounted) {
              MushafScreen.navigateToMushaf(context);
            }
          } finally {
            evalProv.clearSessionData();
          }
        }
      } else {
        // --- ط§ظ„ظ…ط³ط§ط± ط§ظ„ط¹ط§ط¯ظٹ (ط§ظ„طھط³ظ…ظٹط¹ ط§ظ„ظپط±ط¯ظٹ ط£ظˆ ط§ظ„ظ…ط³ط§ط¹ط¯ط© ط§ظ„ط¹ط§ظ…ط©) ---
        // Keep the student in the session while evaluation/lifecycle writes
        // finish. Only the final completed state triggers the result screen.
        // Saving the first board moves the session to `finalizing`. Nothing else
        // may write that state: the rules reject a second write, which made the
        // approval fail.
        if (studentUid.isNotEmpty) {
          // Save all session mistakes across all visited boards
          await evalProv.saveAllSessionMistakes(
            completion: SessionCompletion(
              totalMistakes: currentMistakesCount,
              criticalMistakes: criticalMistakesCount,
              completedBoardDocIds: completedBoardDocIds,
              isRushed: isRushed,
              isPerfect: currentMistakesCount == 0 && !isRushed,
            ),
            studentUid: studentUid,
            sessionId: sessionId,
            allRecitedBoardDocIds: completedBoardDocIds,
            boardObligations: boardObligations,
            calendarTimeZoneId: calendarTimeZoneId,
            boardPages: {
              for (final board in widget.requiredBoards ?? _allBoards)
                if (board.id != null && board.pageNumber != null)
                  board.id!: board.pageNumber!,
            },
          );
          // Never publish the result before its evaluations: replay ends the
          // session once they are uploaded.
          if (sessionId.isNotEmpty && evalProv.hasPendingBoardJobs(sessionId)) {
            await evalProv.processSyncQueue();
            if (evalProv.hasPendingBoardJobs(sessionId)) {
              throw const SessionAwaitingSync();
            }
          }
        }

        if (mounted) {
          await context.read<SessionProvider>().endSession(
            sessionId: sessionId,
            totalMistakes: currentMistakesCount,
            criticalMistakes: criticalMistakesCount,
            completedBoardDocIds: completedBoardDocIds,
          );

          if (studentUid.isNotEmpty) {
            final bool isPerfect = currentMistakesCount == 0 && !isRushed;
            try {
              await FirestoreService().handleSessionQuality(
                sessionId: sessionId,
                studentUid: studentUid,
                isRushed: isRushed,
                isPerfect: isPerfect,
              );
            } catch (e) {
              debugPrint('SESSION_QUALITY_FAILED: $e');
              if (mounted) {
                AppNotice.show(
                  context,
                  const SnackBar(
                    content: Text('حُفظت الجلسة، لكن تعذر تسجيل تقييم الجودة.'),
                  ),
                );
              }
            }
          }

          // Kept until the quality call ran, so closing the app replays both.
          await evalProv.clearSessionCompletion(sessionId);

          if (studentUid.isNotEmpty && currentSession != null) {
            try {
              final verified = await _recordVerifiedExtraAchievements(
                studentUid: studentUid,
                session: currentSession,
                completedBoardDocIds: completedBoardDocIds,
                isRushed: isRushed,
                sessionWasPerfect: currentMistakesCount == 0,
              );
              if (verified.isNotEmpty) {
                unawaited(_loadVerifiedExtraAchievementCount());
              }
            } catch (e) {
              // Extra achievements are additive; never turn a completed
              // session into a failed session when their optional write fails.
              debugPrint('Error recording verified extra achievements: $e');
            }
          }

          if (studentUid.isNotEmpty && currentSession != null) {
            await _advancePendingPlanAssignments(
              completedBoardDocIds: completedBoardDocIds,
              session: currentSession,
            );
          }

          await _showDetailedSessionSummary(true, currentSession);

          // Clear all session data from EvaluationProvider memory after saving and showing summary
          evalProv.clearSessionData();
        }
      }
    } catch (e) {
      debugPrint('END_SESSION_FAILED: $e');
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(
            content: Text(
              isCompetitionProgressReviewRequired(e)
                  ? 'بقيت الجلسة مفتوحة إلى أن تتم مراجعة سجل تقدم المنافسة.'
                  : widget.competitionId != null
                  ? 'تعذر اعتماد الجلسة. بقيت الجلسة مفتوحة. تحقق من الاتصال وحاول مرة أخرى.'
                  : 'خطأ في إنهاء الجلسة: $e',
            ),
          ),
        );
        setState(() => _isEndingSession = false);
      }
    }
  }

  Future<Map<String, Map<String, dynamic>>> _fetchEvaluationsByIds(
    String studentUid,
    Iterable<String> boardDocIds,
  ) async {
    final ids = boardDocIds.toSet().toList();
    final result = <String, Map<String, dynamic>>{};
    for (var start = 0; start < ids.length; start += 30) {
      final snapshot = await FirebaseFirestore.instance
          .collection('students')
          .doc(studentUid)
          .collection('evaluations')
          .where(
            FieldPath.documentId,
            whereIn: ids.sublist(start, math.min(start + 30, ids.length)),
          )
          .get();
      for (final doc in snapshot.docs) {
        result[doc.id] = doc.data();
      }
    }
    return result;
  }
}
