// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../mushaf_screen.dart';

/// Switching between the reading modes.
extension _MushafModes on _MushafScreenState {
  void _switchMode(
    AppMode newMode, {
    int? partId,
    String? planId,
    String? compId,
    List<Board>? planBoards,
    Board? startBoard,
    RecitationCompetitionLaunchContext? compContext,
    Map<String, BoardCategory>? categoryMap,
    bool savePosition = true,
  }) {
    // The viewer below is rebuilt with its panel closed.
    _toolsPanelNotifier.value = false;
    int effectivePartId =
        compContext?.startBoard.partId ??
        startBoard?.partId ??
        partId ??
        _partId;
    Board? effectiveJumpBoard = compContext?.startBoard ?? startBoard;
    if (compContext != null) {
      _compBoards = compContext.orderedBoards;
      _compBoardIndex = compContext.currentBoardIndex;
      _compCompetitionId = compContext.competitionId;
      compId = compContext.competitionId;
    }
    if (startBoard == null && compContext == null) {
      if (newMode == AppMode.planMemorization &&
          planBoards != null &&
          planBoards.isNotEmpty &&
          partId == null) {
        effectivePartId = planBoards.first.partId;
        effectiveJumpBoard = planBoards.first;
      } else if (newMode == AppMode.planReading) {
        if (planBoards != null && planBoards.isNotEmpty) {
          effectivePartId = planBoards.first.partId;
          effectiveJumpBoard = planBoards.first;
        } else if (partId == null) {
          final plan = context.read<StudyPlanProvider>().readingPlan;
          if (plan != null && plan.targetParts.isNotEmpty) {
            effectivePartId = plan.orderedRouteParts.isNotEmpty
                ? plan.orderedRouteParts.first
                : plan.targetParts.first;
          }
        }
      }
    }
    setState(() {
      _mode = newMode;
      _activeRoutineTitle = null;
      _routineBoards = null;
      _routineBoardIndex = null;
      _sessionCounter++;
      _partId = effectivePartId;
      _jumpToBoard = effectiveJumpBoard;
      if (planBoards != null) {
        _planBoards = planBoards;
      } else if (newMode == AppMode.planReading ||
          newMode == AppMode.planMemorization) {
        _planBoards = <Board>[];
      }
      _planCategoryMap = newMode == AppMode.planMemorization
          ? categoryMap
          : null;
    });
    if (compContext == null && savePosition) {
      context.read<AppModeProvider>().saveLastPosition(
        mode: newMode,
        partId: effectivePartId,
        planId: planId,
        compId: compId,
      );
    }
    if (newMode == AppMode.freeReading) {
      _restoreFreeReadingPosition();
    } else if (newMode.isCompetition && compContext == null) {
      _restoreCompetitionPosition();
    }
  }

  Future<void> _restoreFreeReadingPosition() async {
    final modeProv = context.read<AppModeProvider>();
    final lastBoardId = modeProv.lastBoardId;
    if (lastBoardId == null) return;
    try {
      final query = await FirebaseFirestore.instance
          .collection('boards')
          .where('boardId', isEqualTo: lastBoardId)
          .limit(1)
          .get();
      if (!mounted || _mode != AppMode.freeReading) return;
      if (query.docs.isNotEmpty) {
        final board = Board.fromFirestore(
          query.docs.first.id,
          query.docs.first.data(),
        );
        setState(() {
          _jumpToBoard = board;
          _partId = board.partId;
          _sessionCounter++;
        });
      }
    } catch (e) {
      debugPrint('_restoreFreeReadingPosition error: $e');
    }
  }

  Future<void> _restoreCompetitionPosition() async {
    final modeProv = context.read<AppModeProvider>();
    final compId = modeProv.lastCompId;
    if (compId == null) return;
    if (_compCompetitionId == compId && _compBoards != null) return;
    final targetMode = _mode;
    if (!targetMode.isCompetition) return;
    try {
      final uid = context.read<app_auth.AuthProvider>().user?.uid ?? '';
      setState(() {
        _compBoards = null;
        _compBoardIndex = null;
        _compCompetitionId = null;
      });
      final res = await _resolveCompetitionContext(
        compId,
        uid,
        targetMode: targetMode,
      );
      if (!mounted) return;
      if (_mode != targetMode) return;
      if (!targetMode.isCompetition) return;
      if (compId != context.read<AppModeProvider>().lastCompId) return;
      setState(() {
        _jumpToBoard = res.startBoard;
        _partId = res.startBoard.partId;
        _compBoards = res.orderedBoards;
        _compBoardIndex = res.currentBoardIndex;
        _compCompetitionId = res.competitionId;
        _sessionCounter++;
      });
    } catch (e) {
      debugPrint('_restoreCompetitionPosition error: $e');
    }
  }

  Future<RecitationCompetitionLaunchContext> _resolveCompetitionContext(
    String compId,
    String uid, {
    required AppMode targetMode,
    bool serverFresh = false,
  }) {
    switch (targetMode) {
      case AppMode.compReading:
        return context
            .read<CompetitionProvider>()
            .resolveRecitationCompetitionStart(
              studentId: uid,
              competitionId: compId,
              serverFresh: serverFresh,
            );
      case AppMode.compMemorization:
        return context.read<CompetitionProvider>().resolveHifzCompetitionStart(
          studentId: uid,
          competitionId: compId,
          serverFresh: serverFresh,
        );
      default:
        throw StateError('وضع المنافسة غير مدعوم: $targetMode');
    }
  }

  Future<void> _refreshSelectedModePosition() async {
    if (_activeRoutineTitle != null) {
      if (_activeRoutineTitle!.contains('التدبر')) {
        final routineTitle = _activeRoutineTitle;
        final uid = context.read<app_auth.AuthProvider>().user?.uid ?? '';
        final routine = context.read<UserRoutinesProvider>().getRoutine(
          'daily_tadabbur',
        );
        if (uid.isEmpty || routine == null) {
          throw StateError('تعذر العثور على ورد التدبر الحالي.');
        }
        final nextPage = await FirestoreService().getNextTadabburRoutinePage(
          studentUid: uid,
          startPage: routine.startPage,
          endPage: routine.endPage,
          currentPage: routine.currentPage,
          serverFresh: true,
        );
        if (!mounted || _activeRoutineTitle != routineTitle) return;
        if (nextPage == null) {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text('لا توجد صفحات تدبر متاحة في نطاق هذا الورد.'),
            ),
          );
          return;
        }
        final index = _routineBoards?.indexWhere(
          (board) => board.pageNumber == nextPage,
        );
        if (index != null && index >= 0) _routineBoardIndex = index;
        _jumpToPage(nextPage, keepRoutine: true);
        return;
      }

      // Timed reading routines reload their current assigned page.
      if (mounted) setState(() => _sessionCounter++);
      return;
    }

    final uid = context.read<app_auth.AuthProvider>().user?.uid ?? '';
    switch (_mode) {
      case AppMode.freeReading:
        final previousCounter = _sessionCounter;
        await _restoreFreeReadingPosition();
        if (!mounted) return;
        if (_sessionCounter == previousCounter) {
          setState(() => _sessionCounter++);
        }
        return;
      case AppMode.planMemorization:
      case AppMode.planReading:
        final targetMode = _mode;
        if (uid.isEmpty) throw StateError('يلزم تسجيل الدخول لتحديث الخطة.');
        final planProvider = context.read<StudyPlanProvider>();
        await planProvider.loadStudyPlan(uid);
        if (!mounted || _mode != targetMode || _activeRoutineTitle != null) {
          return;
        }
        final plan = targetMode == AppMode.planReading
            ? planProvider.readingPlan
            : planProvider.currentPlan;
        if (plan == null) throw StateError('تعذر العثور على الخطة الحالية.');
        final result = await planProvider.resolvePlanStartPosition(
          studentUid: uid,
          plan: plan,
          serverFresh: true,
        );
        if (!mounted || _mode != targetMode || _activeRoutineTitle != null) {
          return;
        }
        if (result.completionNotice != null) {
          AppNotice.show(
            context,
            SnackBar(content: Text(result.completionNotice!)),
          );
          _switchMode(AppMode.freeReading);
          return;
        }
        if (result.startBoard == null) {
          AppNotice.show(
            context,
            const SnackBar(content: Text('لا توجد صفحات مستحقة في هذه الخطة.')),
          );
          return;
        }
        _switchMode(
          targetMode,
          planId: plan.id,
          planBoards: result.scheduledBoards.isNotEmpty
              ? result.scheduledBoards
              : null,
          startBoard: result.startBoard,
          categoryMap: result.categoryMap,
        );
        return;
      case AppMode.compReading:
      case AppMode.compMemorization:
        if (uid.isEmpty) throw StateError('يلزم تسجيل الدخول لتحديث المنافسة.');
        final competitionId =
            _compCompetitionId ?? context.read<AppModeProvider>().lastCompId;
        if (competitionId == null || competitionId.isEmpty) {
          throw StateError('لا توجد منافسة محددة لإعادة تحميلها.');
        }
        final targetMode = _mode;
        final resolved = await _resolveCompetitionContext(
          competitionId,
          uid,
          targetMode: targetMode,
          serverFresh: true,
        );
        if (!mounted || _mode != targetMode) return;
        final selectedCompetitionId =
            _compCompetitionId ?? context.read<AppModeProvider>().lastCompId;
        if (selectedCompetitionId != competitionId) return;
        final result = resolved;
        await context.read<AppModeProvider>().saveLastPosition(
          mode: targetMode,
          compId: result.competitionId,
        );
        if (!mounted || _mode != targetMode) return;
        _switchMode(targetMode, compContext: result);
        return;
    }
  }

  Future<void> _closeMushaf() async {
    HapticFeedback.mediumImpact();
    await _closeFlip.forward();
    if (!mounted) return;

    try {
      await context.read<app_auth.AuthProvider>().signOut();
    } catch (e) {
      debugPrint('_closeMushaf signOut error: $e');
    }

    if (!mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        await prefs.setString('lastMode', _mode.name);
        await prefs.setInt('lastPartId', _partId);
      }
    } catch (e) {
      debugPrint('_closeMushaf prefs error: $e');
    }

    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen(fromLogout: true)),
      (route) => false,
    );
  }

  Future<void> _openMemorizationPlan() async {
    final planProv = context.read<StudyPlanProvider>();
    final plan = planProv.currentPlan;
    if (plan == null) {
      _showNoPlanSnack('الحفظ');
      return;
    }
    try {
      final result = await planProv.resolvePlanStartPosition(
        studentUid: context.read<app_auth.AuthProvider>().user?.uid ?? '',
        plan: plan,
      );
      // Cancelled while its position was being resolved.
      if (!mounted || planProv.currentPlan?.id != plan.id) return;
      _switchMode(
        AppMode.planMemorization,
        planId: plan.id,
        planBoards: result.scheduledBoards.isNotEmpty
            ? result.scheduledBoards
            : null,
        startBoard: result.startBoard,
        categoryMap: result.categoryMap,
      );
    } catch (_) {
      if (mounted && planProv.currentPlan?.id == plan.id) {
        _switchMode(AppMode.planMemorization, planId: plan.id);
      }
    }
  }

  Future<void> _showModeSelector() async {
    final planProv = context.read<StudyPlanProvider>();

    final result = await showModalBottomSheet<ModeSelectorResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AppThemed(
        child: ModeSelectorDialog(
          currentMode: _mode,
          currentPlan: planProv.currentPlan,
          readingPlan: planProv.readingPlan,
        ),
      ),
    );

    if (result == null || !mounted) return;

    if (result.targetJumpPage != null) {
      _activeRoutineTitle = result.routineTitle;
      final targetPage = result.targetJumpPage!;
      if (result.routinePages != null && result.routinePages!.isNotEmpty) {
        final pages = result.routinePages!;
        _routineBoards = pages
            .map(
              (p) => Board(
                id: p.toString(),
                boardId: p,
                pageNumber: p,
                partId: pageToPart(p),
                title: 'صفحة $p',
                startSurah: '',
                startVerse: '',
                endSurah: '',
                endVerse: '',
                imageMadina: '',
                imageShamrali: '',
                videoUrl: '',
                audioUrl: '',
                hTop: (p == 293 && result.routineType == 'friday_kahf')
                    ? 62.0
                    : 0.0,
                hLeft: 0,
                hWidth: 100,
                hHeight: 100,
              ),
            )
            .toList();
        final foundIndex = pages.indexOf(targetPage);
        _routineBoardIndex = foundIndex != -1 ? foundIndex : 0;
      } else {
        _routineBoards = null;
        _routineBoardIndex = null;
      }
      if (_mode != AppMode.freeReading) {
        _mode = AppMode.freeReading;
      }
      _jumpToPage(targetPage, keepRoutine: true);
      if (result.routineTitle != null && mounted) {
        AppNotice.show(
          context,
          SnackBar(
            content: Text('📖 تم الانتقال إلى ${result.routineTitle}'),
            backgroundColor: Colors.teal.shade800,
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    _activeRoutineTitle = null;
    _routineBoards = null;
    _routineBoardIndex = null;

    switch (result.mode) {
      case AppMode.freeReading:
        _switchMode(AppMode.freeReading);
      case AppMode.planMemorization:
        await _openMemorizationPlan();
      case AppMode.planReading:
        if (planProv.readingPlan != null) {
          try {
            final authProv = context.read<app_auth.AuthProvider>();
            final result = await planProv.resolvePlanStartPosition(
              studentUid: authProv.user?.uid ?? '',
              plan: planProv.readingPlan!,
            );
            if (result.completionNotice != null) {
              if (mounted) {
                AppNotice.show(
                  context,
                  SnackBar(content: Text(result.completionNotice!)),
                );
              }
              _switchMode(AppMode.freeReading);
            } else {
              _switchMode(
                AppMode.planReading,
                planId: planProv.readingPlan!.id,
                planBoards: result.scheduledBoards.isNotEmpty
                    ? result.scheduledBoards
                    : null,
                startBoard: result.startBoard,
              );
            }
          } catch (_) {
            _switchMode(AppMode.planReading, planId: planProv.readingPlan!.id);
          }
        } else {
          _showNoPlanSnack('التلاوة');
        }
      case AppMode.compMemorization:
        if (result.selectedCompId != null) {
          try {
            final authProv = context.read<app_auth.AuthProvider>();
            final compProv = context.read<CompetitionProvider>();
            final res = await compProv.resolveHifzCompetitionStart(
              studentId: authProv.user?.uid ?? '',
              competitionId: result.selectedCompId!,
            );
            if (!mounted) return;
            await context.read<AppModeProvider>().saveLastPosition(
              mode: AppMode.compMemorization,
              compId: res.competitionId,
            );
            if (!mounted) return;
            _switchMode(AppMode.compMemorization, compContext: res);
          } on NoRecitationPagesRemaining catch (e) {
            if (mounted) {
              AppNotice.show(context, SnackBar(content: Text(e.toString())));
            }
          } catch (e) {
            if (mounted) {
              AppNotice.show(
                context,
                SnackBar(content: Text('تعذر فتح منافسة الحفظ: $e')),
              );
            }
          }
        } else {
          _showNoCompSnack();
        }
      case AppMode.compReading:
        if (result.selectedCompId != null) {
          try {
            final authProv = context.read<app_auth.AuthProvider>();
            final compProv = context.read<CompetitionProvider>();
            final res = await compProv.resolveRecitationCompetitionStart(
              studentId: authProv.user?.uid ?? '',
              competitionId: result.selectedCompId!,
            );
            if (!mounted) return;
            await context.read<AppModeProvider>().saveLastPosition(
              mode: AppMode.compReading,
              compId: res.competitionId,
            );
            if (!mounted) return;
            _switchMode(AppMode.compReading, compContext: res);
          } on NoRecitationPagesRemaining catch (e) {
            if (mounted) {
              AppNotice.show(context, SnackBar(content: Text(e.toString())));
            }
          } catch (e) {
            if (mounted) {
              AppNotice.show(
                context,
                SnackBar(content: Text('تعذر فتح منافسة التلاوة: $e')),
              );
            }
          }
        } else {
          _showNoCompSnack();
        }
    }
  }

  void _showNoPlanSnack(String type) {
    AppNotice.show(
      context,
      SnackBar(content: Text('لا توجد خطة $type نشطة. أنشئ خطة أولاً.')),
    );
  }

  void _showNoCompSnack() {
    AppNotice.show(
      context,
      const SnackBar(content: Text('لا توجد منافسة نشطة متاحة.')),
    );
  }
}
