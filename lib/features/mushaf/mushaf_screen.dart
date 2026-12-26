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

part 'mushaf_reader/mushaf_widgets.dart';
part 'mushaf_reader/mushaf_modes.dart';
part 'mushaf_reader/mushaf_actions.dart';
part 'mushaf_reader/mushaf_layout.dart';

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

  void _onAuthProviderChanged() {
    if (!mounted) return;
    final studentUid =
        _authProvider?.user?.uid ?? FirebaseAuth.instance.currentUser?.uid;
    if (studentUid == _verifiedSwipeUid) return;
    _verifiedSwipeUid = studentUid;
    setState(() => _totalVerifiedSwipePageReads = null);
    if (studentUid != null) unawaited(_loadVerifiedSwipePageReads(studentUid));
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

  // _showAdviceDialog was removed — confirmed unused (dead code).

  // _buildFormattedText was removed — unused after _showAdviceDialog deletion.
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
