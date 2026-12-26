import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/theme/app_themed.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../providers/app_config_provider.dart';
import '../home/widgets/appeal_dialog.dart';
import '../sessions/widgets/session_banner.dart';
import '../sessions/widgets/session_request_banner.dart';
import '../sessions/widgets/scheduled_session_banner.dart';
import 'quality_notice.dart';
import '../../core/enums/app_mode.dart';
import '../../core/models/board.dart';
import '../../core/models/board_category.dart';
import '../../core/models/recitation_competition_launch_context.dart';
import '../../core/services/flip_animation.dart';
import '../../core/services/app_telemetry_service.dart';
import '../../core/services/competition_service.dart';
import '../../core/services/firestore_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/utils/quran_metadata.dart';
import '../../core/utils/assigned_board_navigation.dart';
import '../boards/widgets/download_manager_dialog.dart';
import '../boards/widgets/admin_tadabbur_prompt_dialog.dart';
import '../boards/widgets/admin_tadabbur_video_dialog.dart';
import '../../providers/app_mode_provider.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../../providers/session_provider.dart';
import '../../providers/study_plan_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/competition_provider.dart';
import '../../providers/evaluation_provider.dart';
import '../../providers/reading_preferences_provider.dart';
import '../../providers/user_routines_provider.dart';
import '../../core/models/competition.dart';
import '../../widgets/page_flip_widget.dart';
import '../boards/board_viewer_screen.dart';
import '../auth/login_screen.dart';
import '../home/recitation_request_dialog.dart';
import '../home/widgets/hijri_date_banner.dart';
import '../notifications/notifications_screen.dart';
import '../../widgets/active_request_warning_dialog.dart';
import '../competitions/hifz_request_dialog.dart';
import 'widgets/top_controls.dart';
import 'widgets/bottom_controls.dart';
import 'widgets/mode_selector_dialog.dart';
import 'widgets/hamburger_menu.dart';
import 'widgets/quick_jump_dialog.dart';
import '../../core/ui/app_notice.dart';
import '../../core/ui/app_share_action.dart';

class MushafScreen extends StatelessWidget {
  final AppMode? initialMode;
  final int? initialPartId;
  final Board? initialBoard;
  final List<Board>? initialPlanBoards;
  final Map<String, BoardCategory>? initialCategoryMap;
  final RecitationCompetitionLaunchContext? initialCompetitionContext;
  final FirebaseFirestore? firestore;

  const MushafScreen({
    super.key,
    this.firestore,
    this.initialMode,
    this.initialPartId,
    this.initialBoard,
    this.initialPlanBoards,
    this.initialCategoryMap,
    this.initialCompetitionContext,
  });

  static void navigateToMushaf(BuildContext context) {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MushafScreen()),
      (route) => false,
    );
  }

  static void navigateToMushafFromNavigatorKey(NavigatorState? navigator) {
    navigator?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MushafScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) =>
      ReaderSurface(child: _Reader(this));
}

class _Reader extends StatefulWidget {
  const _Reader(this.options);
  final MushafScreen options;

  @override
  State<_Reader> createState() => _MushafScreenState();
}

class _MushafScreenState extends State<_Reader>
    with TickerProviderStateMixin {
  AppMode _mode = AppMode.freeReading;
  String? _activeRoutineTitle;
  List<Board>? _routineBoards;
  int? _routineBoardIndex;
  int _partId = 1;
  int _sessionCounter = 0;
  final _pageJumpController = TextEditingController();
  Board? _jumpToBoard;
  List<Board>? _planBoards;
  Map<String, BoardCategory>? _planCategoryMap;
  final Map<int, Set<int>> _extraNewPlanBoardIdsByPart = {};
  final Map<int, Map<int, Board>> _extraNewPlanPlaybackBoardsByPart = {};
  List<Board>? _compBoards;
  int? _compBoardIndex;
  String? _compCompetitionId;
  bool _isInitializing = true;
  bool _isPreparingRecitation = false;
  final ValueNotifier<bool> _toolsPanelNotifier = ValueNotifier(false);
  int? _totalVerifiedSwipePageReads;
  StreamSubscription<({String studentUid, int total})>? _swipeSubscription;
  app_auth.AuthProvider? _authProvider;
  StudyPlanProvider? _planProvider;
  String? _verifiedSwipeUid;
  bool _authListenerAttached = false;

  late final FlipAnimation _closeFlip;

  @override
  void initState() {
    super.initState();
    _closeFlip = FlipAnimation(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _initFromState();
      }
    });
  }

  Future<void> _initFromState() => AppTelemetryService.trace(
    'mushaf_initial_load',
    _initializeMushafFromState,
  );

  Future<void> _initializeMushafFromState() async {
    try {
      final modeProv = context.read<AppModeProvider>();
      final authProv = context.read<app_auth.AuthProvider>();
      final planProv = context.read<StudyPlanProvider>();
      _authProvider = authProv;
      final evaluations = context.read<EvaluationProvider>();
      _swipeSubscription ??= evaluations.swipeTotals.listen((event) {
        if (!mounted ||
            event.studentUid != _verifiedSwipeUid ||
            (authProv.user?.uid ?? FirebaseAuth.instance.currentUser?.uid) !=
                event.studentUid) {
          return;
        }
        _showSwipeTotal(event.total);
      });
      evaluations.ensureSyncReplay();
      if (!_authListenerAttached) {
        authProv.addListener(_onAuthProviderChanged);
        _authListenerAttached = true;
        _planProvider = planProv..addListener(_leaveCancelledPlan);
      }

      if (authProv.isLoggedIn && authProv.user != null) {
        context.read<NotificationProvider>().initialize(authProv.user!.uid);
        await planProv.loadStudyPlan(authProv.user!.uid);
      }

      // Firebase may restore the session before AuthProvider finishes loading
      // the user's Firestore profile. Use either source so the counter does not
      // disappear permanently during that startup race.
      final studentUid =
          authProv.user?.uid ?? FirebaseAuth.instance.currentUser?.uid;
      if (studentUid != null) {
        if (_verifiedSwipeUid != studentUid) _totalVerifiedSwipePageReads = null;
        _verifiedSwipeUid = studentUid;
        unawaited(_loadVerifiedSwipePageReads(studentUid));
      }

      AppMode mode;
      if (widget.options.initialMode != null) {
        mode = widget.options.initialMode!;
      } else if (authProv.isLoggedIn) {
        if (modeProv.currentMode.isCompetition && modeProv.lastCompId != null) {
          mode = modeProv.currentMode;
        } else {
          mode = await modeProv.validateMode(
            modeProv.currentMode,
            plan: modeProv.currentMode == AppMode.planMemorization
                ? planProv.currentPlan
                : planProv.readingPlan,
            compId: modeProv.lastCompId,
          );
        }
      } else {
        mode = AppMode.freeReading;
      }

      final restoredPartId =
          widget.options.initialPartId ??
          (await SharedPreferences.getInstance()).getInt('lastPartId') ??
          1;

      // Restore last page for plan / competition modes
      int partId = restoredPartId;
      if (mode == AppMode.planMemorization) _planBoards = <Board>[];
      if (mode.isCompetition && widget.options.initialCompetitionContext != null) {
        final ctx = widget.options.initialCompetitionContext!;
        _jumpToBoard = ctx.startBoard;
        partId = ctx.startBoard.partId;
        _compBoards = ctx.orderedBoards;
        _compBoardIndex = ctx.currentBoardIndex;
        _compCompetitionId = ctx.competitionId;
      } else if (widget.options.initialBoard != null) {
        _jumpToBoard = widget.options.initialBoard;
        partId = widget.options.initialBoard!.partId;
        if (widget.options.initialPlanBoards != null) {
          _planBoards = widget.options.initialPlanBoards;
        } else if (mode == AppMode.planReading) {
          _planBoards = <Board>[];
        }
        if (widget.options.initialCategoryMap != null) {
          _planCategoryMap = widget.options.initialCategoryMap;
        }
      } else if (mode == AppMode.planMemorization ||
          mode == AppMode.planReading) {
        if (mode == AppMode.planMemorization) _planBoards = <Board>[];
        final plan = mode == AppMode.planMemorization
            ? planProv.currentPlan
            : planProv.readingPlan;
        if (plan != null && plan.targetParts.isNotEmpty) {
          final fallbackPartId = plan.orderedRouteParts.isNotEmpty
              ? plan.orderedRouteParts.first
              : plan.targetParts.first;
          try {
            final planUid = authProv.user?.uid ?? '';
            final result = await planProv.resolvePlanStartPosition(
              studentUid: planUid,
              plan: plan,
            );
            if (result.completionNotice != null) {
              mode = AppMode.freeReading;
              if (mounted) {
                await context.read<AppModeProvider>().saveLastPosition(
                  mode: AppMode.freeReading,
                  partId: fallbackPartId,
                );
              }
              if (mounted) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    AppNotice.show(
                      context,
                      SnackBar(content: Text(result.completionNotice!)),
                    );
                  }
                });
              }
            } else if (result.scheduledBoards.isNotEmpty) {
              _planBoards = result.scheduledBoards;
              if (mode == AppMode.planMemorization) {
                _planCategoryMap = result.categoryMap;
              }
              if (result.startBoard != null) {
                _jumpToBoard = result.startBoard;
                partId = result.startBoard!.partId;
              } else if (result.scheduledBoards.isNotEmpty) {
                _jumpToBoard = result.scheduledBoards.first;
                partId = result.scheduledBoards.first.partId;
              }
            } else if (result.startBoard != null) {
              _planBoards = result.scheduledBoards;
              _jumpToBoard = result.startBoard;
              partId = result.startBoard!.partId;
            } else {
              partId = fallbackPartId;
            }
            if (result.optionalProgressNotice != null && mounted) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  AppNotice.show(
                    context,
                    SnackBar(content: Text(result.optionalProgressNotice!)),
                  );
                }
              });
            }
          } catch (e) {
            debugPrint('MushafScreen: failed to restore plan position: $e');
            _planCategoryMap = null;
            partId = fallbackPartId;
          }
        }
      } else if (mode == AppMode.freeReading) {
        final lastBoardId = modeProv.lastBoardId;
        if (widget.options.initialPartId == null && lastBoardId != null) {
          final targetPage = lastBoardId;
          final targetPart = pageToPart(targetPage);
          _jumpToBoard = Board(
            id: targetPage.toString(),
            boardId: targetPage,
            pageNumber: targetPage,
            partId: targetPart,
            title: 'صفحة $targetPage',
            startSurah: '',
            startVerse: '',
            endSurah: '',
            endVerse: '',
            imageMadina: '',
            imageShamrali: '',
            videoUrl: '',
            audioUrl: '',
            hTop: 0,
            hLeft: 0,
            hWidth: 100,
            hHeight: 100,
          );
          partId = targetPart;
          unawaited(
            FirebaseFirestore.instance
                .collection('boards')
                .where('boardId', isEqualTo: lastBoardId)
                .limit(1)
                .get()
                .then((query) {
                  if (query.docs.isNotEmpty &&
                      mounted &&
                      _jumpToBoard?.boardId == targetPage) {
                    setState(() {
                      _jumpToBoard = Board.fromFirestore(
                        query.docs.first.id,
                        query.docs.first.data(),
                      );
                    });
                  }
                })
                .catchError((e) {
                  debugPrint(
                    '_initFromState background restore board error: $e',
                  );
                }),
          );
        }
      } else if (mode.isCompetition) {
        final compId = modeProv.lastCompId;
        if (compId != null) {
          try {
            if (!mounted) {
              mode = AppMode.freeReading;
            } else {
              final uid = authProv.user?.uid ?? '';
              final res = await _resolveCompetitionContext(
                compId,
                uid,
                targetMode: mode,
              );
              if (!mounted) {
                mode = AppMode.freeReading;
              } else {
                _jumpToBoard = res.startBoard;
                partId = res.startBoard.partId;
                _compBoards = res.orderedBoards;
                _compBoardIndex = res.currentBoardIndex;
                _compCompetitionId = res.competitionId;
              }
            }
          } on NoRecitationPagesRemaining catch (e) {
            debugPrint('_initFromState: $mode all pages completed');
            if (mounted) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  AppNotice.show(
                    context,
                    SnackBar(content: Text(e.toString())),
                  );
                }
              });
            }
            mode = AppMode.freeReading;
          } catch (e) {
            debugPrint('_initFromState restore $mode error: $e');
            mode = AppMode.freeReading;
          }
        } else {
          mode = AppMode.freeReading;
        }
      }

      if (mounted) {
        setState(() {
          _mode = mode;
          _sessionCounter++;
          _partId = partId;
          _isInitializing = false;
        });
        // The plan may have been cancelled while this was loading.
        _leaveCancelledPlan();
      }
    } catch (e) {
      debugPrint('_initFromState error: $e');
      if (mounted) {
        setState(() {
          _isInitializing = false;
        });
      }
    }
  }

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

  /// A plan mode cannot outlive its plan: cancelling it returns to free reading.
  void _leaveCancelledPlan() {
    final uid = _authProvider?.user?.uid;
    if (!mounted || _isInitializing || uid == null) return;
    // Extra pages belong to the plan they were added to.
    if ((_extraNewPlanBoardIdsByPart.isNotEmpty ||
            _extraNewPlanPlaybackBoardsByPart.isNotEmpty) &&
        planProviderLacksPlan(_planProvider!, AppMode.planMemorization, uid)) {
      _extraNewPlanBoardIdsByPart.clear();
      _extraNewPlanPlaybackBoardsByPart.clear();
    }
    if (planProviderLacksPlan(_planProvider!, _mode, uid)) {
      _switchMode(
        AppMode.freeReading,
        // Another reader opened above this one may have saved its own mode.
        savePosition: context.read<AppModeProvider>().currentMode == _mode,
      );
    }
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
      builder: (_) => AppThemed(child: ModeSelectorDialog(
        currentMode: _mode,
        currentPlan: planProv.currentPlan,
        readingPlan: planProv.readingPlan,
      )),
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
    _jumpToBoard = _mushafPageAnchor(pageNumber, partId);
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

  static Board _mushafPageAnchor(int pageNumber, int partId) => Board(
    id: pageNumber.toString(),
    boardId: pageNumber,
    pageNumber: pageNumber,
    partId: partId,
    title: '',
    startSurah: '',
    startVerse: '',
    endSurah: '',
    endVerse: '',
    imageMadina: '',
    imageShamrali: '',
    videoUrl: '',
    audioUrl: '',
    hTop: 0,
    hLeft: 0,
    hWidth: 100,
    hHeight: 100,
  );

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

  void _onAuthProviderChanged() {
    if (!mounted) return;
    final studentUid =
        _authProvider?.user?.uid ?? FirebaseAuth.instance.currentUser?.uid;
    if (studentUid == _verifiedSwipeUid) return;
    _verifiedSwipeUid = studentUid;
    setState(() => _totalVerifiedSwipePageReads = null);
    if (studentUid != null) unawaited(_loadVerifiedSwipePageReads(studentUid));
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
      pageBuilder: (ctx, anim1, anim2) => AppThemed(child: Align(
        alignment: Alignment.centerRight,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic)),
          child: HamburgerMenu(
            onExit: _closeMushaf,
            onSurahSelected: _mode == AppMode.freeReading ? _jumpToPage : null,
            onTadabburPromptRequested: () {
              if (!mounted) return;
              showDialog<void>(
                context: context,
                builder: (_) => AppThemed(child: const AdminTadabburPromptDialog()),
              );
            },
            onTadabburVideoRequested: () {
              if (!mounted) return;
              showDialog<void>(
                context: context,
                builder: (_) => AppThemed(child: const AdminTadabburVideoDialog()),
              );
            },
            onDownloadRequested: () {
              if (!mounted) return;
              showDialog(
                context: context,
                builder: (ctx) => AppThemed(child: DownloadManagerDialog(
                  currentPage: _jumpToBoard?.pageNumber ?? 1,
                )),
              );
            },
            onAdviceRequested: () {
              if (!mounted) return;
              BoardViewerScreen.showAdviceDialog(context);
            },
          ),
        ),
      )),
    );

    // Wait for dialog to close, then check if a board was selected via navigation
    // The HamburgerMenu handles navigation internally
  }

  Future<void> _onRecitationTap() async {
    final authProv = context.read<app_auth.AuthProvider>();
    final user = authProv.user;
    if (user == null) return;
    if (user.isSuspended) {
      await showDialog<void>(context: context, builder: (_) => AppThemed(child: const AppealDialog()));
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
        await showQualityNotice(context, user.uid, user.rushedSessionsCount, settings);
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
            child: AppThemed(child: const Center(
              child: CircularProgressIndicator(),
            )),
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
          builder: (_) => AppThemed(child: RecitationRequestDialog(
            planType: _mode == AppMode.planReading ? 'reading' : 'memorization',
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
          )),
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

  @override
  void dispose() {
    _swipeSubscription?.cancel();
    if (_authListenerAttached) {
      _authProvider?.removeListener(_onAuthProviderChanged);
    }
    _planProvider?.removeListener(_leaveCancelledPlan);
    _closeFlip.dispose();
    _pageJumpController.dispose();
    _toolsPanelNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _closeFlip.animation,
      builder: (context, child) {
        return Material(
          color: Colors.transparent,
          child: Stack(
            children: [
              // Overlay behind the flip
              if (_closeFlip.animation.value > 0)
                Positioned.fill(
                  child: Container(
                    color: const Color(0xFF0A0F11),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Image.asset(
                            'assets/images/sabiqoon-cover-logo.png',
                            width: 72,
                            height: 72,
                            fit: BoxFit.contain,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'يتم إغلاق المصحف...',
                            style: TextStyle(
                              color: Colors.grey.shade400,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // Flip content on top
              PageFlipWidget(
                animation: _closeFlip.animation,
                alignment: Alignment.centerRight,
                child: child ?? const SizedBox.shrink(),
              ),
            ],
          ),
        );
      },
      child: _buildMushafStack(),
    );
  }

  Widget _buildMushafStack() {
    if (_isInitializing) {
      return const SizedBox.expand(
        child: ColoredBox(
          color: Color(0xFF0F171A),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(color: Colors.tealAccent),
                SizedBox(height: 16),
                Text(
                  'جاري التحميل...',
                  style: TextStyle(color: Colors.white54, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      );
    }

    ReadingPreferencesProvider? readPrefs;
    try {
      readPrefs = context.watch<ReadingPreferencesProvider>();
    } catch (_) {}
    final width = MediaQuery.sizeOf(context).width;
    bool visible(MushafTool tool) =>
        readPrefs?.showsTool(tool, width) ?? (tool.essential || width >= 600);
    final hijri = readPrefs?.hijriBannerMode ?? HijriBannerMode.cycle;
    return ValueListenableBuilder<bool>(
      valueListenable: _toolsPanelNotifier,
      builder: (context, isPanelOpen, _) {
        final fixed = !isPanelOpen && hijri == HijriBannerMode.fixed;
        final insets = MediaQuery.paddingOf(context);
        final padding = fixed ? insets.copyWith(top: 0) : insets;
        final reader = Stack(
          children: [
            BoardViewerScreen(
              key: ValueKey(
                '${_mode.name}_${_activeRoutineTitle ?? ""}_$_sessionCounter',
              ),
              mode: _mode,
              routineTitle: _activeRoutineTitle,
              partId: _partId,
              studentUid: context.read<app_auth.AuthProvider>().user?.uid,
              board: _jumpToBoard,
              requiredBoards: _mode.isCompetition
                  ? _compBoards
                  : (_activeRoutineTitle != null ? _routineBoards : null),
              currentBoardIndex: _mode.isCompetition
                  ? _compBoardIndex
                  : (_activeRoutineTitle != null ? _routineBoardIndex : null),
              categoryMap: _planCategoryMap,
              extraBoardKeys: {
                for (final entry in _extraNewPlanBoardIdsByPart.entries)
                  for (final boardId in entry.value)
                    boardCompositeKey(entry.key, boardId),
              },
              onBoardChangedWithBoard: _onFreeReadingPageChanged,
              onRefreshRequested: _refreshSelectedModePosition,
              readingPlan: _mode == AppMode.planReading
                  ? context.read<StudyPlanProvider>().readingPlan
                  : null,
              contextualPlanBoards:
                  _mode == AppMode.planReading ||
                      _mode == AppMode.planMemorization
                  ? _planBoards
                  : null,
              contextualPlanExtraBoards: _mode == AppMode.planMemorization
                  ? _extraPlanPlaybackBoards
                  : const <Board>[],
              competitionId: _mode.isCompetition
                  ? (_compCompetitionId ??
                        context.read<AppModeProvider>().lastCompId)
                  : null,
              defaultTilaawahMode:
                  _mode == AppMode.compReading ||
                  _mode == AppMode.planReading ||
                  _mode == AppMode.freeReading,
              activePlan: _mode == AppMode.planMemorization
                  ? context.read<StudyPlanProvider>().currentPlan
                  : (_mode == AppMode.planReading
                        ? context.read<StudyPlanProvider>().readingPlan
                        : null),
              hideFloatingBackButton: true,
              onToolsPanelChanged: (val) => _toolsPanelNotifier.value = val,
              mushafLayout: true,
              showCompetitionProgressTickerAboveMushafControls: true,
            ),
            if (!isPanelOpen)
              AnimatedPositioned(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              top: padding.top + 4,
              left: visible(MushafTool.notifications) ? 64 : 8,
              right: visible(MushafTool.share) ? 104 : 56,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: TopControls(
                  mode: _mode,
                  activeRoutineTitle: _activeRoutineTitle,
                  onModeTap: _showModeSelector,
                  onQuickJumpTap: visible(MushafTool.jump)
                      ? _showQuickJumpDialog
                      : null,
                  pageJumpController: visible(MushafTool.jump)
                      ? _pageJumpController
                      : null,
                  onPageJump: _onPageJump,
                  showAddExtraPage:
                      visible(MushafTool.addPage) && _canAddCurrentPageAsExtra,
                  isCurrentPageExtra: _isCurrentPageAddedAsExtra,
                  onAddExtraPage: _addCurrentPageAsExtra,
                ),
              ),
            ),
            // Drawn after the controls so the Hijri line covers the "انتقال"
            // button while it shows. It ignores pointers, so taps still reach it.
            if (!isPanelOpen && hijri == HijriBannerMode.cycle)
              const HijriDateBannerOverlay(),
            if (!isPanelOpen &&
                visible(MushafTool.recitation) &&
                _mode.hasRecitationButton)
              Positioned(
                bottom: padding.bottom + 4,
                left: 90,
                right: 90,
                height: 40,
                child: BottomControls(
                  onRecitationTap: _isPreparingRecitation
                      ? null
                      : _onRecitationTap,
                  isRecitationLoading:
                      _isPreparingRecitation &&
                      (ModalRoute.isCurrentOf(context) ?? true),
                ),
              ),
            if (visible(MushafTool.share))
              AnimatedPositioned(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                top: padding.top + 4,
                right: 56,
                child: AppShareIconButton(color: Colors.teal.shade200),
              ),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              top: padding.top + 4,
              right: 8,
              child: _HamburgerButton(onPressed: _openHamburger),
            ),
            if (visible(MushafTool.counter) &&
                _totalVerifiedSwipePageReads != null)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                top: padding.top + 48,
                right: 8,
                child: _VerifiedSwipePageReadsBadge(
                  count: _totalVerifiedSwipePageReads!,
                ),
              ),
            if (!isPanelOpen && visible(MushafTool.notifications)) ...[
              AnimatedPositioned(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                top: padding.top + 4,
                left: 8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<int>(
                      valueListenable: NotificationService().unreadCount,
                      builder: (context, unreadCount, child) {
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            SizedBox.square(
                              dimension: 52,
                              child: IconButton(
                                tooltip: 'الإشعارات',
                                icon: const Icon(
                                  Icons.notifications,
                                  color: Colors.white,
                                  size: 22,
                                ),
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const NotificationsScreen(),
                                  ),
                                ),
                                padding: EdgeInsets.zero,
                                alignment: Alignment.center,
                                constraints: const BoxConstraints.tightFor(
                                  width: 52,
                                  height: 52,
                                ),
                              ),
                            ),
                            if (unreadCount > 0)
                              Positioned(
                                right: 6,
                                top: 6,
                                child: IgnorePointer(
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: Colors.red,
                                      shape: BoxShape.circle,
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 14,
                                      minHeight: 14,
                                    ),
                                    child: Text(
                                      unreadCount > 99 ? '99+' : '$unreadCount',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
            if (context.select((app_auth.AuthProvider auth) => auth.user?.uid) != null &&
                context.read<SessionProvider?>() != null &&
                // False while another full screen covers this one, so stacked
                // readers never keep duplicate listeners.
                TickerMode.valuesOf(context).enabled)
              Positioned(
                // Below the Hijri line, the ticker, the page counter and the
                // open tools bar.
                top: padding.top + 88,
                // Level with the request button, which the waiting pill replaces.
                bottom: padding.bottom + 4,
                left: 0,
                right: 0,
                child: ReaderSessionAlerts(panelOpen: isPanelOpen),
              ),
          ],
        );
        return HijriReaderLayout(fixed: fixed, child: reader);
      },
    );
  }

  // _showAdviceDialog was removed — confirmed unused (dead code).

  // _buildFormattedText was removed — unused after _showAdviceDialog deletion.
}

class _HamburgerButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _HamburgerButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withValues(alpha: 0.5),
          border: Border.all(color: Colors.teal.shade300, width: 1),
        ),
        child: Icon(Icons.menu, color: Colors.teal.shade200, size: 20),
      ),
    );
  }
}

String formatVerifiedPageCount(int value) {
  if (value < 1000) return '$value';
  if (value < 1000000) {
    final fraction = (value % 1000).toString().padLeft(3, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    final suffix = fraction.isEmpty ? '' : '.$fraction';
    return '${value ~/ 1000}$suffix ألف';
  }
  if (value < 1000000000) {
    return '${_trimDecimal(value / 1000000)} مليون';
  }
  return '${_trimDecimal(value / 1000000000)} مليار';
}

String _trimDecimal(double value) {
  final decimals = value < 10 ? 1 : 0;
  return value.toStringAsFixed(decimals).replaceFirst(RegExp(r'\.0$'), '');
}

class _VerifiedSwipePageReadsBadge extends StatelessWidget {
  final int count;

  const _VerifiedSwipePageReadsBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    final exactLabel = 'إجمالي الصفحات المثبتة: $count صفحة';
    return Semantics(
      label: exactLabel,
      child: Tooltip(
        message: exactLabel,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 112),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFF0A0F11).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: Colors.tealAccent.withValues(alpha: 0.65),
              width: 0.8,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.menu_book_outlined,
                  color: Colors.tealAccent,
                  size: 13,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    formatVerifiedPageCount(count),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      height: 1.0,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// True once the plans of [uid] have loaded without the one [mode] reads from.
@visibleForTesting
bool planProviderLacksPlan(StudyPlanProvider plans, AppMode mode, String uid) {
  if (mode != AppMode.planMemorization && mode != AppMode.planReading) {
    return false;
  }
  if (plans.isLoading || !plans.hasLoadedPlansFor(uid)) return false;
  return switch (mode) {
    AppMode.planMemorization => plans.currentPlan == null,
    AppMode.planReading => plans.readingPlan == null,
    _ => false,
  };
}

class ReaderSessionAlerts extends StatelessWidget {
  const ReaderSessionAlerts({super.key, required this.panelOpen});
  final bool panelOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // Desktop adds a scrollbar that would swallow every tap on the page below.
    builder: (context, box) => ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        hitTestBehavior: HitTestBehavior.deferToChild,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: IntrinsicHeight(
            child: Column(
              children: [
                const ReaderAlertFrame(child: SessionBanner()),
                const ReaderAlertFrame(child: ScheduledSessionBanner()),
                // Fills what is left: the accepted card sits at its top and the
                // waiting pill at its bottom.
                Expanded(child: SessionRequestBanner(hideWaiting: panelOpen)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
