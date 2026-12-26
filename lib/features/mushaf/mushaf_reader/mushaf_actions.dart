// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../mushaf_screen.dart';

/// Page jumps, the menu and the recitation button.
extension _MushafActions on _MushafScreenState {
  void _jumpToPage(int pageNumber, {bool keepRoutine = false}) {
    if (pageNumber < 1 || pageNumber > 604) {
      AppNotice.show(
        context,
        const SnackBar(content: Text('الرجاء إدخال رقم صفحة صحيح (1-604)')),
      );
      return;
    }
    if (!keepRoutine) {
      _activeRoutineTitle = null;
      _routineBoards = null;
      _routineBoardIndex = null;
    }
    final partId = pageToPart(pageNumber);
    _jumpToBoard = _MushafScreenState._mushafPageAnchor(pageNumber, partId);
    _partId = partId;
    if (_mode.isCompetition) {
      final competitionIndex = _compBoards?.indexWhere(
        (board) => board.pageNumber == pageNumber,
      );
      if (competitionIndex != null && competitionIndex >= 0) {
        _compBoardIndex = competitionIndex;
      }
    }
    _sessionCounter++;
    setState(() {});
    context.read<AppModeProvider>().saveLastPosition(
      mode: _mode,
      partId: partId,
      boardId: pageNumber,
    );
  }

  bool get _canAddCurrentPageAsExtra {
    final board = _jumpToBoard;
    if (_mode != AppMode.planMemorization || board == null) {
      return false;
    }
    final provider = context.read<StudyPlanProvider>();
    final plan = provider.currentPlan;
    if (plan == null || plan.positionForPart(board.partId) == null) {
      return false;
    }
    return _planCategoryMap?[boardCompositeKey(board.partId, board.boardId)] ==
        null;
  }

  bool get _isCurrentPageAddedAsExtra {
    final board = _jumpToBoard;
    if (board == null) return false;
    return _extraNewPlanBoardIdsByPart[board.partId]?.contains(board.boardId) ??
        false;
  }

  void _addCurrentPageAsExtra() {
    final board = _jumpToBoard;
    if (board == null || !_canAddCurrentPageAsExtra) return;
    setState(() {
      final extras = _extraNewPlanBoardIdsByPart;
      extras.putIfAbsent(board.partId, () => <int>{}).add(board.boardId);

      final playbackBoards = _extraNewPlanPlaybackBoardsByPart;
      playbackBoards.putIfAbsent(
        board.partId,
        () => <int, Board>{},
      )[board.boardId] = board;
    });
    AppNotice.show(
      context,
      const SnackBar(content: Text('ستُدرج هذه الصفحة في طلب التسميع.')),
    );
  }

  List<Board> get _extraPlanPlaybackBoards {
    final boardsByPart = _extraNewPlanPlaybackBoardsByPart;
    return [for (final boards in boardsByPart.values) ...boards.values];
  }

  void _onFreeReadingPageChanged(Board board) {
    if (_mode != AppMode.freeReading && !_mode.isPlan && !_mode.isCompetition) {
      return;
    }
    if (mounted) {
      setState(() {
        _jumpToBoard = board;
        _partId = board.partId;
        if (_routineBoards != null && board.pageNumber != null) {
          final idx = _routineBoards!.indexWhere(
            (b) => b.pageNumber == board.pageNumber,
          );
          if (idx != -1) _routineBoardIndex = idx;
        }
        if (_mode.isCompetition) {
          final idx = assignedBoardIndex(board, _compBoards);
          if (idx >= 0) _compBoardIndex = idx;
        }
      });
    }
    context.read<AppModeProvider>().saveLastPosition(
      mode: _mode,
      partId: board.partId,
      boardId: _mode == AppMode.freeReading ? board.boardId : null,
    );
  }

  void _showQuickJumpDialog() {
    QuickJumpDialog.show(
      context,
      onJumpToPage: (pageNumber) => _jumpToPage(pageNumber),
    );
  }

  void _onPageJump() {
    final text = _pageJumpController.text.trim();
    final pageNumber = int.tryParse(text) ?? 0;
    _pageJumpController.clear();
    _jumpToPage(pageNumber);
  }

  void _showSwipeTotal(int total) {
    // A slower initial fetch must not undo a just-replayed lifetime count.
    if (total > (_totalVerifiedSwipePageReads ?? -1)) {
      setState(() => _totalVerifiedSwipePageReads = total);
    }
  }

  Future<void> _loadVerifiedSwipePageReads(String studentUid) async {
    if (mounted && _totalVerifiedSwipePageReads == null) {
      setState(() => _totalVerifiedSwipePageReads = 0);
    }
    try {
      final total = await FirestoreService().getVerifiedSwipePageReads(
        studentUid,
      );
      final activeUid =
          _authProvider?.user?.uid ?? FirebaseAuth.instance.currentUser?.uid;
      if (!mounted ||
          activeUid != studentUid ||
          _verifiedSwipeUid != studentUid) {
        return;
      }
      _showSwipeTotal(total);
    } catch (error) {
      // The new indicator is optional; never block opening the Mushaf if its
      // separate statistics document is unavailable.
      debugPrint('MushafScreen: failed to load verified swipe total: $error');
    }
  }

  Future<void> _openHamburger() async {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'القائمة',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (ctx, anim1, anim2) => AppThemed(
        child: Align(
          alignment: Alignment.centerRight,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
                .animate(
                  CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic),
                ),
            child: HamburgerMenu(
              onExit: _closeMushaf,
              onSurahSelected: _mode == AppMode.freeReading
                  ? _jumpToPage
                  : null,
              onTadabburPromptRequested: () {
                if (!mounted) return;
                showDialog<void>(
                  context: context,
                  builder: (_) =>
                      AppThemed(child: const AdminTadabburPromptDialog()),
                );
              },
              onTadabburVideoRequested: () {
                if (!mounted) return;
                showDialog<void>(
                  context: context,
                  builder: (_) =>
                      AppThemed(child: const AdminTadabburVideoDialog()),
                );
              },
              onDownloadRequested: () {
                if (!mounted) return;
                showDialog(
                  context: context,
                  builder: (ctx) => AppThemed(
                    child: DownloadManagerDialog(
                      currentPage: _jumpToBoard?.pageNumber ?? 1,
                    ),
                  ),
                );
              },
              onAdviceRequested: () {
                if (!mounted) return;
                BoardViewerScreen.showAdviceDialog(context);
              },
            ),
          ),
        ),
      ),
    );

    // Wait for dialog to close, then check if a board was selected via navigation
    // The HamburgerMenu handles navigation internally
  }

  Future<void> _onRecitationTap() async {
    final authProv = context.read<app_auth.AuthProvider>();
    final user = authProv.user;
    if (user == null) return;
    if (user.isSuspended) {
      await showDialog<void>(
        context: context,
        builder: (_) => AppThemed(child: const AppealDialog()),
      );
      return;
    }
    if (_isPreparingRecitation) return;
    final sessionProv = context.read<SessionProvider>();
    final mode = _mode;
    String? selectedCompetition() => _mode.isCompetition
        ? _compCompetitionId ?? context.read<AppModeProvider>().lastCompId
        : null;
    final compId = selectedCompetition();
    bool stillWanted() =>
        mounted &&
        (ModalRoute.of(context)?.isCurrent ?? true) &&
        _mode == mode &&
        selectedCompetition() == compId;

    setState(() => _isPreparingRecitation = true);

    try {
      bool hasActive = false;
      for (int attempt = 0; attempt < 3; attempt++) {
        final activeToken = await sessionProv.findActiveRecitationRequest(
          user.uid,
        );
        if (activeToken == null) {
          hasActive = false;
          break;
        }
        hasActive = true;
        if (!mounted) return;
        final proceed = await showActiveRequestWarning(
          context,
          sessionProv,
          activeToken,
          actingUid: user.uid,
        );
        if (!proceed || !mounted) return;
      }
      if (hasActive) {
        final stillActive = await sessionProv.findActiveRecitationRequest(
          user.uid,
        );
        if (stillActive != null) {
          if (mounted) {
            AppNotice.show(
              context,
              const SnackBar(
                content: Text(
                  'تعذر إلغاء الطلب النشط حالياً، يرجى المحاولة مرة أخرى لاحقاً.',
                ),
              ),
            );
          }
          return;
        }
      }
      if (!mounted) return;

      if (!authProv.isAdmin) {
        final settings = context.read<AppConfigProvider>().settings;
        await showQualityNotice(
          context,
          user.uid,
          user.rushedSessionsCount,
          settings,
        );
        if (!mounted || authProv.user?.uid != user.uid) return;
      }
      // The student moved elsewhere while this was being prepared.
      if (!stillWanted()) return;

      if (_mode.isCompetition) {
        if (compId == null) return;

        showDialog(
          context: context,
          barrierDismissible: false,
          // Back would close this early, and the pop below would then close the
          // reader instead.
          builder: (_) => PopScope(
            canPop: false,
            child: AppThemed(
              child: const Center(child: CircularProgressIndicator()),
            ),
          ),
        );

        try {
          final db = widget.options.firestore ?? FirebaseFirestore.instance;
          final compDoc = await db.collection('competitions').doc(compId).get();
          if (!compDoc.exists || !mounted) {
            if (mounted && Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
            return;
          }
          final comp = Competition.fromFirestore(compDoc.id, compDoc.data()!);
          final studentId = authProv.user?.uid ?? '';

          final target =
              await CompetitionService.resolveRecitationRequestTarget(
                comp: comp,
                studentId: studentId,
                firestore: db,
              );
          final int pageToStart = target.pageToStart;
          final List<int> missingPages = target.missingPages;

          if (!mounted) return;
          if (Navigator.of(context).canPop()) Navigator.of(context).pop();

          await showHifzRequestDialog(
            context: context,
            competition: comp,
            studentId: studentId,
            suggestedStartPage: pageToStart,
            missingPages: missingPages,
            firestore: db,
            stillWanted: stillWanted,
          );
        } catch (_) {
          if (mounted) {
            if (Navigator.of(context).canPop()) Navigator.of(context).pop();
            AppNotice.show(
              context,
              const SnackBar(
                content: Text('حدث خطأ أثناء تحميل بيانات المنافسة'),
              ),
            );
          }
        }
      } else {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => AppThemed(
            child: RecitationRequestDialog(
              planType: _mode == AppMode.planReading
                  ? 'reading'
                  : 'memorization',
              initialExtraNewBoardIdsByPart: {
                for (final entry in _extraNewPlanBoardIdsByPart.entries)
                  entry.key: entry.value.toList()..sort(),
              },
              onRequestSubmitted: () {
                if (mounted) {
                  setState(() {
                    _extraNewPlanBoardIdsByPart.clear();
                  });
                }
              },
            ),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      AppNotice.show(
        context,
        const SnackBar(content: Text('حدث خطأ أثناء فتح طلب التسميع')),
      );
    } finally {
      if (mounted) setState(() => _isPreparingRecitation = false);
    }
  }
}
