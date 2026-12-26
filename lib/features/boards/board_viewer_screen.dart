// ignore_for_file: curly_braces_in_flow_control_structures
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_themed.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../../main.dart' show navigatorKey;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import 'widgets/download_manager_dialog.dart';
import '../../core/services/download_service.dart';
import '../../core/services/recitation_preloader.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/competition_service.dart'
    show
        NoRecitationPagesRemaining,
        NoTadabburPagesRemaining,
        isCompetitionProgressReviewRequired;
import '../../widgets/page_flip_widget.dart';
import 'package:universal_io/io.dart' as io;
import 'package:audioplayers/audioplayers.dart' as ap;
import 'package:audioplayers/audioplayers.dart' hide PlayerState, Source;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsheikh_app/core/diagnostics/voice_diagnostics.dart';
import 'package:alsheikh_app/core/widgets/vertical_mic_indicator.dart';
import 'package:provider/provider.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import '../../core/enums/app_mode.dart';
import '../../core/utils/finger_tracker_release.dart';
import '../../core/models/models.dart';
import '../../core/models/competition.dart';
import '../../core/models/tadabbur_competition_launch_context.dart';
import '../../core/services/flip_animation.dart';
import '../../core/services/plan_board_suggestion_service.dart';
import '../../core/utils/quran_library.dart';
import '../../core/utils/tadabbur_audio_probe.dart';
import '../../core/utils/quran_page_stats.dart';
import '../../core/utils/youtube_video_url.dart';
import '../../core/utils/reading_count_delta.dart';
import '../../core/utils/plan_calendar.dart';
import '../../core/utils/plan_board_navigation.dart';
import '../../core/utils/assigned_board_navigation.dart';
import '../competitions/competition_encouragement_policy.dart';
import '../competitions/widgets/competition_progress_widgets.dart';
import '../../providers/evaluation_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/reciter_provider.dart';
import '../../providers/app_config_provider.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../../providers/competition_provider.dart';
import '../../providers/study_plan_provider.dart';
import '../../providers/user_routines_provider.dart';
import '../../providers/reading_preferences_provider.dart';
import '../../core/services/quran_text_service.dart';
import '../../core/services/speech_service.dart';
import '../../core/services/voice_level_meter_service.dart';
import '../../core/utils/onset_pace_tracker.dart';
import '../../core/services/tadabbur_reading_service.dart';
import '../../core/services/tadabbur_reading_service_types.dart';
import '../../core/services/ai_tts_service.dart';
import '../../core/services/madinah_page_layout_service.dart';
import '../../core/utils/voice_reading_tracker.dart';
import '../../core/utils/voice_display_smoother.dart';
import '../../core/utils/voice_silence_detector.dart';
import '../../core/utils/early_finish_grace.dart';
import 'widgets/heatmap_overlay.dart';
import 'widgets/page_curl_button.dart';
import 'widgets/pulsing_nav_arrow.dart';
import '../../core/services/firestore_service.dart';
import '../../core/services/board_question_security_service.dart';
import '../sessions/drawing_canvas.dart';
import 'widgets/interactive_mistake_canvas.dart';
import 'widgets/mushaf_practice_overlay.dart';
import 'widgets/failed_sync_banner.dart';

import 'package:confetti/confetti.dart';
import '../../core/utils/board_status_calculator.dart';
import '../sessions/widgets/session_chat_widget.dart';
import '../sessions/session_boards.dart';
import '../sessions/widgets/session_chat_safety.dart';
import '../../core/services/audio_call_service.dart';
import 'widgets/tadabbur_floating_button.dart';
import 'widgets/tadabbur_competition_toolbar.dart';
import '../../core/utils/env.dart';
import '../mushaf/mushaf_screen.dart';
import '../mushaf/widgets/hamburger_menu.dart';
import '../notifications/notifications_screen.dart';
import '../../core/ui/app_notice.dart';
import '../../core/ui/app_route_observer.dart';

class _SessionSummaryData {
  final int totalMistakes;
  final int totalCritical;
  final Map<int, int> severityCounts;
  final int boardCount;
  final int? sessionSeconds;
  final double percentage;
  final String gradeText;
  final String gradeMessage;
  final Color gradeColor;
  final String gradeIcon;
  final int? requiredCount;
  final int? recitedCount;
  final int? accreditedCount;
  final List<int>? repeatPages;

  _SessionSummaryData({
    required this.totalMistakes,
    required this.totalCritical,
    required this.severityCounts,
    required this.boardCount,
    required this.sessionSeconds,
    required this.percentage,
    required this.gradeText,
    required this.gradeMessage,
    required this.gradeColor,
    required this.gradeIcon,
    this.requiredCount,
    this.recitedCount,
    this.accreditedCount,
    this.repeatPages,
  });
}

class _AcceptedReadSnapshot {
  final Board board;
  final int page;
  final String boardDocId;
  final String studentUid;
  final String? signedInUid;
  final String? competitionId;
  final String? competitionStudentId;
  final String? competitionCycleId;
  final AppMode? mode;
  final bool isTilaawahMode;
  final DateTime acceptedAt;
  final List<Competition> memberships;

  const _AcceptedReadSnapshot({
    required this.board,
    required this.page,
    required this.boardDocId,
    required this.studentUid,
    required this.signedInUid,
    required this.competitionId,
    required this.competitionStudentId,
    required this.competitionCycleId,
    required this.mode,
    required this.isTilaawahMode,
    required this.acceptedAt,
    required this.memberships,
  });
}

class _ColorBadge extends StatelessWidget {
  final Color color;
  final int count;
  final String label;

  const _ColorBadge({
    required this.color,
    required this.count,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: 0.15),
            border: Border.all(color: color, width: 2),
          ),
          alignment: Alignment.center,
          child: count > 0
              ? Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                )
              : Icon(
                  Icons.check_circle_outline,
                  size: 20,
                  color: AppPalette.of(context).success,
                ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: AppPalette.of(context).mutedText),
        ),
      ],
    );
  }
}

class _PlanProgressBadgeData {
  final String label;
  final int? remainingCount;
  final Color textColor;
  final Color backgroundColor;
  final Color borderColor;

  const _PlanProgressBadgeData({
    required this.label,
    this.remainingCount,
    required this.textColor,
    required this.backgroundColor,
    required this.borderColor,
  });
}

class _BoardAchievementBadges extends StatelessWidget {
  final bool hasTadabburCrown;
  final bool isHafiz;
  final double size;

  const _BoardAchievementBadges({
    required this.hasTadabburCrown,
    required this.isHafiz,
    required this.size,
  });

  Widget _buildBadge({
    required IconData icon,
    required Color color,
    required String label,
  }) {
    final iconSize = (size * 0.52).clamp(12.0, 19.0).toDouble();
    return Semantics(
      label: label,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(size * 0.22),
          border: Border.all(color: Colors.white, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: iconSize),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final badges = <Widget>[];
    if (hasTadabburCrown) {
      badges.add(
        _buildBadge(
          icon: Icons.workspace_premium,
          color: Colors.amber.shade700,
          label: 'متدبر',
        ),
      );
    }
    if (isHafiz) {
      badges.add(
        _buildBadge(
          icon: Icons.menu_book,
          color: Colors.blue.shade700,
          label: 'حافظ',
        ),
      );
    }

    if (badges.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < badges.length; i++) ...[
          badges[i],
          if (i < badges.length - 1) const SizedBox(height: 2),
        ],
      ],
    );
  }
}

class OfflineAwareImage extends StatefulWidget {
  final String imageUrl;
  final String fallbackUrl;

  const OfflineAwareImage({
    super.key,
    required this.imageUrl,
    required this.fallbackUrl,
  });

  @override
  State<OfflineAwareImage> createState() => _OfflineAwareImageState();
}

class _OfflineAwareImageState extends State<OfflineAwareImage> {
  Uint8List? _webBytes;
  bool _loadingWebBytes = false;

  @override
  void initState() {
    super.initState();
    _checkWebCache();
  }

  @override
  void didUpdateWidget(OfflineAwareImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _checkWebCache();
    }
  }

  Future<void> _checkWebCache() async {
    if (kIsWeb) {
      final service = DownloadService();
      if (service.hasFileSync(widget.imageUrl)) {
        setState(() => _loadingWebBytes = true);
        final bytes = await service.getLocalFileBytes(widget.imageUrl);
        if (mounted) {
          setState(() {
            _webBytes = bytes;
            _loadingWebBytes = false;
          });
        }
      } else {
        setState(() {
          _webBytes = null;
          _loadingWebBytes = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = DownloadService();

    if (kIsWeb) {
      if (_loadingWebBytes) {
        return const Center(
          child: CircularProgressIndicator(color: Colors.teal),
        );
      }
      if (_webBytes != null) {
        return GestureDetector(
          onSecondaryTap: () {},
          onLongPress: () {},
          child: Image.memory(
            _webBytes!,
            fit: BoxFit.fill,
            errorBuilder: (context, error, stackTrace) =>
                _buildNetworkFallback(),
          ),
        );
      }
    } else {
      final localPath = service.getLocalFilePathSync(widget.imageUrl);
      if (localPath != null) {
        return GestureDetector(
          onSecondaryTap: () {},
          onLongPress: () {},
          child: Image.file(
            io.File(localPath),
            fit: BoxFit.fill,
            errorBuilder: (context, error, stackTrace) =>
                _buildNetworkFallback(),
          ),
        );
      }
    }

    return _buildNetworkFallback();
  }

  Widget _buildNetworkFallback() {
    return GestureDetector(
      onSecondaryTap: () {},
      onLongPress: () {},
      child: CachedNetworkImage(
        imageUrl: widget.imageUrl,
        fit: BoxFit.fill,
        placeholder: (context, url) =>
            const Center(child: CircularProgressIndicator(color: Colors.teal)),
        errorWidget: (context, url, error) {
          if (widget.imageUrl != widget.fallbackUrl &&
              widget.fallbackUrl.isNotEmpty) {
            return CachedNetworkImage(
              imageUrl: widget.fallbackUrl,
              fit: BoxFit.fill,
              placeholder: (context, url) => const Center(
                child: CircularProgressIndicator(color: Colors.teal),
              ),
              errorWidget: (context, url, error) =>
                  const Center(child: Icon(Icons.error, color: Colors.red)),
            );
          }
          return const Center(child: Icon(Icons.error, color: Colors.red));
        },
      ),
    );
  }
}

// Competition assignment alone never grants access to personal study history.
Future<bool> canUseCompetitionStudyData({
  required String studentUid,
  required String? viewerUid,
  required bool isAdmin,
  required Future<bool> Function(String student, String viewer) currentLink,
}) async {
  if (studentUid.isEmpty || viewerUid == null || viewerUid.isEmpty) return false;
  if (viewerUid == studentUid || isAdmin) return true;
  try {
    return await currentLink(studentUid, viewerUid);
  } catch (_) {
    // Offline or revoked access must not block the competition session.
    return false;
  }
}

Future<bool> competitionStudyAccess(
  app_auth.AuthProvider auth,
  String studentUid,
) async {
  final viewer = auth.user?.uid;
  final allowed = await canUseCompetitionStudyData(
    studentUid: studentUid,
    viewerUid: viewer,
    isAdmin: auth.isAdmin,
    currentLink: (student, actor) async {
      final profile = await FirebaseFirestore.instance
          .collection('users')
          .doc(student)
          .get(); // server first, cached link when offline
      final assistants = profile.data()?['assistants'];
      return assistants is List && assistants.contains(actor);
    },
  );
  return allowed && auth.user?.uid == viewer;
}

List<Mistake> localCompetitionMarks(
  EvaluationProvider provider,
  Iterable<Mistake> marks,
) => marks.where((m) => provider.newMistakeIdsThisSession.contains(m.id)).toList();

/// The next unread item past the current one in route order, wrapping to an
/// earlier one. Never the current item, which may not be recorded as read yet.
T? nextUnreadRouteItem<T>(
  Iterable<T> route, {
  required bool Function(T) isUnread,
  bool Function(T)? isCurrent,
}) {
  T? first;
  var passed = false;
  for (final item in route) {
    if (isCurrent != null && isCurrent(item)) {
      passed = true;
    } else if (isUnread(item)) {
      if (isCurrent == null || passed) return item;
      first ??= item;
    }
  }
  return first;
}

class BoardViewerScreen extends StatefulWidget {
  final Board? board;
  final int? partId;
  final String? studentUid;
  final bool sessionMode;
  final String? sessionId;
  final List<Board>? allBoards; // All boards in the part (for numbering)
  final List<Board>? requiredBoards; // Only the boards requested for recitation
  final List<Board>? contextualPlanBoards;
  final List<Board> contextualPlanExtraBoards;
  final List<int>? reviewBoardIds; // Review board IDs for the session
  final Map<String, BoardCategory>? categoryMap;
  final Set<String> extraBoardKeys;
  final int? currentBoardIndex;
  final Function(int)? onBoardChanged;
  final Function(Board)? onBoardChangedWithBoard;
  final bool isAssistantMode; // true if came from notification (assistant)
  final String? competitionId;
  final TadabburCompetitionLaunchContext? tadabburCompetitionContext;
  final bool
  defaultTilaawahMode; // طھظ…ط±ظٹط± ظ…ط¹ط±ظ‘ظپ ط§ظ„ظ…ظ†ط§ظپط³ط© ظ„طھط­ط¯ظٹط¯ ظ…ط³ط§ط± ط§ظ„ط¬ظ„ط³ط© ظˆط¹ط²ظ„ظ‡ط§
  final AppMode? mode;
  final StudyPlan? activePlan;
  final StudyPlan? readingPlan;
  final bool hideFloatingBackButton;
  final ValueChanged<bool>? onToolsPanelChanged;
  final Future<void> Function()? onRefreshRequested;
  final bool showCompetitionProgressTickerAboveMushafControls;
  final bool mushafLayout;
  final String? routineTitle;

  const BoardViewerScreen({
    super.key,
    this.board,
    this.partId,
    this.studentUid,
    this.sessionMode = false,
    this.sessionId,
    this.allBoards,
    this.requiredBoards,
    this.contextualPlanBoards,
    this.contextualPlanExtraBoards = const [],
    this.reviewBoardIds,
    this.categoryMap,
    this.extraBoardKeys = const {},
    this.currentBoardIndex,
    this.onBoardChanged,
    this.onBoardChangedWithBoard,
    this.isAssistantMode = false,
    this.competitionId,
    this.tadabburCompetitionContext,
    this.defaultTilaawahMode = false,
    this.mode,
    this.activePlan,
    this.readingPlan,
    this.hideFloatingBackButton = false,
    this.onToolsPanelChanged,
    this.onRefreshRequested,
    this.mushafLayout = false,
    this.showCompetitionProgressTickerAboveMushafControls = false,
    this.routineTitle,
  });

  @override
  State<BoardViewerScreen> createState() => _BoardViewerScreenState();

  /// Opens the advice dialog from the fullscreen side menu without removing
  /// the existing tools-panel entry point.
  static Future<void> showAdviceDialog(BuildContext context) {
    return _BoardViewerScreenState.showAdviceDialog(context);
  }
}

enum RecitationPace {
  tarteel(name: "ترتيل", factor: 1.0, wpm: 95),
  tadweer(name: "تدوير", factor: 0.8, wpm: 130),
  hadr(name: "حدر", factor: 0.6, wpm: 175);

  final String name;
  final double factor;
  final int wpm;
  const RecitationPace({
    required this.name,
    required this.factor,
    required this.wpm,
  });

  int getDurationSec(int pageNumber) {
    return QuranPageStats.calculateDuration(pageNumber, wpm);
  }
}

enum BoardBackAction { allow, closePanel, confirmSession }

BoardBackAction boardBackAction({
  required bool panelOpen,
  required bool sessionMode,
  required bool endingSession,
}) {
  if (panelOpen) return BoardBackAction.closePanel;
  if (sessionMode && !endingSession) return BoardBackAction.confirmSession;
  return BoardBackAction.allow;
}

/// Whether the Tadabbur video is at its end. Some phones replay a short
/// vertical video without reporting that it ended, so its time decides:
/// either the last half second, or a jump from the last moments to the start
/// when a slow check missed it.
bool tadabburVideoReachedEnd({
  required double position,
  required double previousPosition,
  required double duration,
  double speed = 1,
  bool hasLaterTimedQuestion = false,
}) {
  if (duration <= 1) return false;
  // A faster video covers more of itself between two checks.
  final pace = math.max(1.0, speed);
  if (position >= duration - 0.5 * pace && !hasLaterTimedQuestion) return true;
  return previousPosition >= duration - 1.5 * pace &&
      position < 1.5 * pace &&
      position < previousPosition - 1;
}

double tadabburVideoHeight(double width, double availableHeight) =>
    math.min(width * 16 / 9, availableHeight);


/// Both offsets are local to the reader, including below a fixed Hijri row.
class MushafDockLayout {
  const MushafDockLayout(this.bottomInset);
  final double bottomInset;
  static const height = 72.0;
  double get band => bottomInset + 48;
  double get reserved => band + height + 12;

  /// Whether a usable page and the whole dock fit in the screen.
  bool fits({
    required double pageHeight,
    required double pageBottom,
    required double stackHeight,
  }) =>
      pageHeight >= 48 &&
      pageBottom > 0 &&
      pageBottom + reserved <= stackHeight + 0.001;

  Widget arrow(PulsingNavArrow arrow) => Positioned(
    bottom: bottomInset, height: 48, width: 80,
    left: arrow.isLeft ? 8 : null,
    right: arrow.isLeft ? null : 8,
    child: FittedBox(fit: BoxFit.scaleDown, child: arrow),
  );

  Widget overlay(Widget dock) => Positioned(
    bottom: band, left: 12, right: 12, height: height,
    child: Center(child: dock),
  );
}

/// Page space held for the audio dock: while a start is pending, then for as
/// long as the dock is open. A reservation belongs to one start, so an older
/// close or failure can neither release a newer start's space nor leave the
/// page shrunken after a canceled one.
class MushafDockReservation {
  int? _token;

  void request(int token) => _token = token;

  void release(int token) {
    if (_token == token) _token = null;
  }

  bool holds({required int currentToken, required bool dockOpen}) =>
      dockOpen || _token == currentToken;
}

class MushafPageSlot extends StatelessWidget {
  const MushafPageSlot({super.key, required this.expand, required this.builder});
  final bool expand;
  final Widget Function(double bleedInset) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, slot) {
      final width = slot.maxWidth;
      final pageWidth = math.min(
        width * (expand ? 1.10 : 1.0),
        slot.maxHeight * 0.65,
      );
      final pageHeight = pageWidth / 0.65;
      final bleeds = pageWidth > width;
      // One tree shape for every size: the page holds a GlobalKey and its own
      // LayoutBuilder, so moving it to another parent during layout (unfolding
      // a phone, opening the dock) throws.
      return ClipRect(
        clipBehavior: bleeds ? Clip.hardEdge : Clip.none,
        child: SizedBox(
          width: math.min(pageWidth, width),
          height: pageHeight,
          child: OverflowBox(
            minWidth: pageWidth, maxWidth: pageWidth,
            minHeight: pageHeight, maxHeight: pageHeight,
            child: builder(bleeds ? (pageWidth - width) / 2 : 0),
          ),
        ),
      );
    },
  );
}

enum _FullscreenAudioMode { none, recitation, explanation }

enum _ContinuousPlaybackScope { currentPage, contextualPlan, toPage }

class _ContinuousPlaybackSettings {
  final _ContinuousPlaybackScope scope;
  final int repeatCount; // 0 means repeat until the user stops playback.
  final int? endPageNumber;

  const _ContinuousPlaybackSettings({
    required this.scope,
    required this.repeatCount,
    this.endPageNumber,
  });
}

class _BoardViewerScreenState extends State<BoardViewerScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin, RouteAware {
  List<Board> _allBoards = [];
  int _currentIndex = 0;
  bool _isFlipping = false;
  int _partDataLoadGeneration = 0;
  bool _isFlipForward = true;
  int _targetIndex = 0;
  String? _fromImageUrl;
  String? _fromFallbackUrl;
  late final FlipAnimation _pageFlip;
  int? _lastCachedIndex;
  int _lastCachedBoardsCount = 0;
  bool _isLoading = true;

  late PageController _pageController;
  int _currentPage = 1;
  Future<void> _pendingCompetitionProgressWrite = Future<void>.value();
  Future<void> _pendingReadingPlanWrite = Future<void>.value();
  VoidCallback? _cancelPlanSwipeListener;

  YoutubePlayerController? _videoController;
  bool _isVideoInitialized = false;
  bool _isVideoExpanded = false;
  // True while the enlarge button has turned the phone to landscape.
  bool _videoEnlargedLandscape = false;
  bool _isVideoPlaying = false;
  Timer? _videoCheckTimer;
  final AudioPlayer _audioPlayer = AudioPlayer();
  final RecitationPreloader _recitationPreloader = RecitationPreloader();
  String? _checkedPreloadUrl;
  final AudioPlayer _explanationAudioPlayer = AudioPlayer();
  final ap.AudioPlayer _aiTadabburPlayer = ap.AudioPlayer();
  final AudioPlayer _sfxPlayer = AudioPlayer();
  late ConfettiController _confettiController;
  bool _showCompletionCelebration = false;
  bool _hasShownCompletionCelebration = false;
  bool _observedActiveCompetitionSession = false;
  bool _isDismissingCompletionCelebration = false;
  bool _isHifzCelebration = false;
  late ConfettiController _completionConfettiController;
  Future<void>? _competitionEncouragementBootstrap;
  bool _competitionEncouragementReady = false;
  int? _competitionEncouragementStartPage;
  int? _competitionEncouragementEndPage;
  int? _competitionEncouragementTotalPages;
  int? _competitionEncouragementDurationDays;
  DateTime? _competitionEncouragementStartDate;
  String? _competitionEncouragementCycleId;
  int? _lastCompetitionEncouragementPageCount;
  String? _competitionEncouragementMessage;
  bool _isCompetitionEncouragementVisible = false;
  bool _navigateAfterCompetitionEncouragement = false;
  Timer? _competitionEncouragementTimer;
  double _competitionProgressPercent = 0;
  bool _competitionProgressTickerStarted = false;
  final ValueNotifier<CompetitionProgressTickerSnapshot>
  _competitionProgressTicker = ValueNotifier(
    const CompetitionProgressTickerSnapshot(percent: 0, isVisible: false),
  );
  Timer? _competitionProgressTickerTimer;
  OverlayEntry? _competitionProgressTickerOverlayEntry;
  // The route this page is shown on, so the ticker can hide when it is covered.
  ModalRoute<void>? _subscribedBoardRoute;
  CompetitionEncouragementEvent? _activeCompetitionEncouragementEvent;
  int _competitionCelebrationSequence = 0;
  bool _isExplanationFlashing = false;
  bool _hasShownStrugglePrompt = false;
  bool _hasGrantedTadaburCrownForReading = false;
  bool _hasTadaburCrown = false;
  Timer? _recordingTimer;
  bool _showVideo = false;
  // The explanation panel is shared by the audio and the video explanations.
  bool get _isVideoPanelOpen => _showVideo && !_isAudioExplanation;
  bool _showRecitationPlayer = false;
  bool _isAudioExplanation = false;
  bool _isTadabburVideoPlayback = false;
  bool _showVideoSpeeds = false;
  bool _didStartTadabburVideoEndQuestions = false;
  double _videoDurationSeconds = 0;
  double _lastVideoPosition = -1;
  Future<void>? _missingTadabburQuestionsLoad;
  bool _isExplanationAudioInitialized = false;
  double _explanationPlaybackSpeed = 1.0;
  bool _isRecitationLooping = false;
  bool _isExplanationLooping = false;
  bool _showTadabbur = false;
  final ScrollController _tadabburScrollController = ScrollController();
  double _tadabburFontSize = 20.0;
  final TadabburReadingService _tadabburReadingService =
      TadabburReadingService();
  bool _isTadabburReading = false;
  bool _isTadabburReadingPaused = false;
  List<TadabburReadingVoice> _availableTadabburReadingVoices = const [];
  String _tadabburReadingLanguage = 'ar';
  String? _tadabburReadingVoiceName;
  double _tadabburReadingRate = 1;
  bool _isAiTadabburReading = false;
  bool _isAiTadabburLoading = false;
  final String _selectedAiTadabburVoice = AiTtsService.defaultVoice;
  int _aiTadabburRequestGeneration = 0;
  bool _isAiTadabburSequenceRunning = false;
  Completer<void>? _aiTadabburAudioCompletion;
  bool _isAutoSyncEnabled = false;
  int _activeParagraphIndex = -1;
  final Map<int, GlobalKey> _tadabburParagraphKeys = {};
  bool _isPlaying = false;
  bool _isAudioLoading = false;
  bool _isExplanationAudioLoading = false;
  double _playbackSpeed = 1.0;
  final bool _useMadina = true;
  int _lastCheckedSecond = -1;
  late bool _isQuestionShowing;
  int _currentTadabburQuestionIndex = 0;
  final Set<int> _completedQuestionSeconds = {};
  final Set<int> _completedTadabburQuestionIndexes = {};
  List<int>? _tadabburQuestionQueue;
  int _tadabburQuestionQueuePosition = 0;
  String? _tadabburCompetitionAttemptId;
  int? _tadabburCompetitionAttemptPageNumber;
  Future<String>? _tadabburCompetitionAttemptRequest;
  final Map<int, int> _tadabburCompetitionSelections = <int, int>{};
  bool _isSubmittingTadabburCompetitionPage = false;

  Board get _activeBoard {
    if (_allBoards.isNotEmpty) return _allBoards[_currentIndex];
    return widget.board!;
  }

  bool _showDrawingTools = false;
  bool _practiceOverlayCapturesPage = false;
  bool _isEndingSession = false;
  final Set<String> _visitedSessionBoardDocIds = {};
  int? _lastObservedSessionBoardIndex;
  int? _failedSessionBoardSyncIndex;
  int? _pendingSessionBoardAssignmentIndex;
  bool _isApplyingSessionBoardAssignment = false;
  bool _navigatingAway = false;
  bool _isWaitingForStudent = false;
  int _readCount = 0;
  int _recitationCount =
      0; // Formal recitation sessions only (incremented at session end)
  int _vocalReadCount = 0;
  int _silentReadCount = 0;
  int _tilaawahReadCount = 0;
  int _tilaawahVoiceCount = 0;
  bool _showReadFlash = false;
  bool _isVocalReadFlash = false;
  Timer? _readFlashTimer;
  bool _isMicEnabled = false;
  // Voice-driven reading tracker: off by default and not saved between visits.
  // It feeds the same finger-tracker handlers as a touch, so the speed check,
  // warnings, countdown and approval read one position.
  bool _voiceTrackingOn = false;
  VoiceDiagnostics? _voiceDiag;
  bool _voiceDiagAttached = false;
  Object? _voiceDiagLastRaw;
  DateTime? _voiceDiagLastPointerAt;
  // True while a browser voice read is being ended. Such reads are a demo only.
  bool _webVoiceDemoRead = false;
  // Mobile voice tracking: the line eases between matched words at the pace.
  VoiceDisplaySmoother? _voiceSmoother;
  final Stopwatch _voiceClock = Stopwatch();
  Timer? _voiceDisplayTimer;
  static const double _voiceLatencyAllowanceMs = 1500.0;
  bool _voiceStarting = false;
  VoiceReadingTracker? _voiceTracker;
  int _voiceTrackerLineCount = 0;
  BoxConstraints? _lastTrackerConstraints;
  Timer? _voiceRestartTimer;
  int _voiceSilentRestarts = 0;
  // When the current recognizer session was armed, to tell a quick failure from silence.
  DateTime? _voiceArmedAt;
  final SpeechService _speechService = SpeechService();
  final double _brushSize = 6.0;
  final double _blurIntensity = 10.0;
  final bool _useSmartObjects = true; // Added toggle for smart objects
  bool _isToolsPanelOpen = false; // Toggle for sliding tools panel
  bool _toolsOpenedForTadabbur = false;
  void _setPracticeOverlayCapture(bool capture) {
    if (!mounted || _practiceOverlayCapturesPage == capture) return;
    setState(() {
      _practiceOverlayCapturesPage = capture;
    });
  }

  void _rememberPracticePageSize(Size size) {
    if (size.isEmpty || _practicePageSize == size) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _practicePageSize == size) return;
      setState(() => _practicePageSize = size);
    });
  }

  void _setToolsPanelOpen(bool open) {
    if (_isToolsPanelOpen != open) {
      setState(() {
        _isToolsPanelOpen = open;
      });
      if (widget.tadabburCompetitionContext != null) {
        _competitionProgressTickerOverlayEntry?.markNeedsBuild();
      }
      widget.onToolsPanelChanged?.call(open);
    }
  }

  double? _fingerYPercentage;
  double? _minYReached;
  double? _maxYReached;
  double? _dragStartX;
  double? _dragEndX;
  DateTime? _dragStartTimestamp;
  int _accumulatedMs = 0;
  int _remainingSeconds = 0;
  double _currentScale = 1.0;
  RecitationPace _selectedPace = RecitationPace.hadr;
  bool _isSpeedViolated = false;
  double? _lastMaxPosition;
  bool _showFingerIndicator = false;
  double? _touchStartMinY;
  String? _educationalMessage;
  double? _educationalMessageY;
  Timer? _educationalMessageTimer;
  bool _showHighlightHint = true;
  Timer? _highlightHintTimer;
  bool _isRefreshingReaderPosition = false;
  bool _isBoardListExpanded = false;
  _PlanProgressBadgeData? _planProgressBadge;
  StudyPlan? _planProgressSnapshot;
  String? _memorizationPlanAssignmentSnapshotId;
  DateTime? _memorizationPlanAssignmentSnapshotDate;
  int? _memorizationPlanScheduledBoardCount;
  final Set<String> _memorizationPlanScheduledBoardKeys = {};
  bool _memorizationPlanAssignmentSnapshotLoaded = false;
  bool _memorizationPlanAssignmentLoading = false;
  String? _memorizationPlanAssignmentLoadingId;
  DateTime? _memorizationPlanAssignmentLoadingDate;
  int _memorizationPlanAssignmentLoadGeneration = 0;
  String? _readingPlanAssignmentSnapshotId;
  DateTime? _readingPlanAssignmentSnapshotDate;
  final Set<String> _readingPlanRemainingAssignmentBoardKeys = {};
  final Set<String> _readingPlanOverdueAssignmentBoardKeys = {};
  final Set<String> _readingPlanTodayAssignmentBoardKeys = {};
  String? _readingPlanNavigationSnapshotId;
  final Map<int, List<Board>> _readingPlanNavigationBoardsByPart = {};
  final Map<int, Set<int>> _readingPlanCompletedBoardIdsByPart = {};
  final Set<String> _readingPlanLocallyCompletedBoardKeys = {};
  final Set<String> _readingPlanExtraBoardKeys = {};
  final Set<String> _readingPlanLocallyNewCompletionBoardKeys = {};
  final Map<String, Board> _contextualPlanExtraBoardsByKey = {};
  Set<String> _lastContextualPlanExtraWidgetKeys = {};
  String? _contextualPlanExtraPlanId;
  DateTime? _contextualPlanExtraDate;
  final Set<String> _verifiedExtraAchievementBoardKeysToday = {};
  String? _verifiedExtraAchievementPlanId;
  DateTime? _verifiedExtraAchievementDate;
  String? _readingPlanExtraStorageKey;
  String? _readingPlanExtraStudentUid;
  String? _readingPlanExtraPlanId;
  String? _readingPlanExtraDateKey;
  DateTime? _readingPlanLocalCompletionDate;
  Future<void> _readingPlanExtraPersistenceTail = Future.value();
  bool _readingPlanAssignmentSnapshotLoaded = false;
  bool _readingPlanAssignmentLoading = false;
  String? _readingPlanAssignmentLoadingId;
  DateTime? _readingPlanAssignmentLoadingDate;
  int _readingPlanAssignmentLoadGeneration = 0;
  int _localReadPlanProgressDelta = 0;
  String? _localReadPlanProgressId;
  DateTime? _activePageLastReadAt;
  bool _activePageHasReadEvidence = false;
  bool _activePageReadDataLoaded = false;
  bool _activePageReadWasAcceptedLocally = false;
  int _verifiedExtraAchievementCount = 0;
  StudyPlan? _assistantPlan;
  bool _isPageSoundEnabled = true;
  Duration _audioDuration = Duration.zero;
  Duration _explanationAudioDuration = Duration.zero;
  Duration _explanationAudioPosition = Duration.zero;
  final Map<String, bool> _explanationAvailabilityCache = {};
  bool _isTadabburChooserBusy = false;
  bool _isContinuousPlay = false;
  _ContinuousPlaybackSettings? _continuousPlaybackSettings;
  List<Board> _continuousPlanPlaybackBoards = const [];
  List<int> _continuousPlanPlaybackRouteParts = const [];
  int _continuousPlaybackStartIndex = 0;
  int _continuousPlaybackEndIndex = 0;
  int _continuousPlaybackCyclesCompleted = 0;
  _FullscreenAudioMode _fullscreenAudioMode = _FullscreenAudioMode.none;
  bool _isFullscreenContinuous = false;
  final MushafDockReservation _dockReservation = MushafDockReservation();
  bool get _isDockReserved => _dockReservation.holds(
    currentToken: _fullscreenAudioToken,
    dockOpen: _fullscreenAudioMode != _FullscreenAudioMode.none,
  );
  final GlobalKey _dockStackKey = GlobalKey();
  final GlobalKey _pageAreaKey = GlobalKey();
  final LayerLink _practiceLayerLink = LayerLink();
  Size _practicePageSize = Size.zero;

  // Monotonic fullscreen-audio intent token: every fullscreen start, close,
  // manual-navigation stop, and auto-advance intent captures a fresh value
  // synchronously; every async continuation re-validates it before acting so a
  // stale request can never stop, restart, or supersede a newer one.
  int _fullscreenAudioToken = 0;
  Future<void> _fullscreenOpTail = Future.value();
  bool _dockSpaceWarningShown = false;

  EvaluationProvider? _draftProvider;
  StreamSubscription? _mistakesSubscription;
  // Monotonic mistake-load generation: incremented synchronously on every board
  // change and disposal; every await/subscription captures (uid, board,
  // generation) and re-validates all three before applying state so a delayed
  // assistant-session result becomes a harmless no-op after exit.
  int _mistakeLoadGeneration = 0;
  // Captured mistake scope UID, bound synchronously before first paint and
  // re-validated together with the generation and active board ID after every
  // await/stream so currentMistakes can never paint a prior user's marks.
  String? _activeMistakeUid;
  StreamSubscription? _competitionSessionSub;
  SessionProvider? _sessionProvider;
  Timer? _sessionDurationTimer;
  int _sessionSeconds = 0;
  int _cachedWordCount = 130;
  late bool _isTilaawahMode;
  AudioCallService? _audioCallService;

  Future<void> _updateWordCount(int pageNumber) async {
    final text = await QuranTextService.getPageText(pageNumber);
    if (text.trim().isNotEmpty && mounted) {
      setState(() {
        _cachedWordCount = text.trim().split(RegExp(r'\s+')).length;
      });
    }
  }

  StudyPlan? get _basePlanForProgressBadge =>
      widget.activePlan ?? widget.readingPlan ?? _assistantPlan;

  StudyPlan? get _planForProgressBadge {
    final basePlan = _basePlanForProgressBadge;
    final snapshot = _planProgressSnapshot;
    return snapshot != null && snapshot.id == basePlan?.id
        ? snapshot
        : basePlan;
  }

  String? _calendarTimeZoneIdForSession(Session? session) {
    final isPlanMemorizationMode = widget.mode == AppMode.planMemorization;
    if (!isPlanMemorizationMode &&
        (session == null || session.planType != 'memorization')) {
      return null;
    }

    final plans = <StudyPlan?>[
      widget.activePlan,
      _assistantPlan,
      context.read<StudyPlanProvider>().currentPlan,
    ];
    final sessionPlanId = session?.planId;
    if (sessionPlanId != null) {
      for (final plan in plans) {
        if (plan?.id == sessionPlanId) return plan!.calendarTimeZoneId;
      }
      return null;
    }

    if (isPlanMemorizationMode) return widget.activePlan?.calendarTimeZoneId;
    return _assistantPlan?.calendarTimeZoneId;
  }

  DateTime _planProgressDateOnly(DateTime value) =>
      PlanCalendar.dateOnly(value);

  bool _hasCurrentReadingPlanAssignmentSnapshot(
    StudyPlan plan,
    DateTime today,
  ) {
    return _readingPlanAssignmentSnapshotLoaded &&
        _readingPlanAssignmentSnapshotId == plan.id &&
        _readingPlanAssignmentSnapshotDate == today;
  }

  bool _hasCurrentMemorizationPlanAssignmentSnapshot(
    StudyPlan plan,
    DateTime today,
  ) {
    return _memorizationPlanAssignmentSnapshotLoaded &&
        _memorizationPlanAssignmentSnapshotId == plan.id &&
        _memorizationPlanAssignmentSnapshotDate == today;
  }

  Set<String> _contextualPlanExtraKeys(Iterable<Board> boards) => {
    for (final board in boards) boardCompositeKey(board.partId, board.boardId),
  };

  void _syncContextualPlanExtraBoards() {
    final plan = _planForProgressBadge;
    if (plan == null) {
      _contextualPlanExtraBoardsByKey.clear();
      _lastContextualPlanExtraWidgetKeys = {};
      _contextualPlanExtraPlanId = null;
      _contextualPlanExtraDate = null;
      return;
    }

    final today = PlanCalendar.today(plan.calendarTimeZoneId);
    final planChanged = _contextualPlanExtraPlanId != plan.id;
    final dateChanged = _contextualPlanExtraDate != today;
    if (planChanged || dateChanged) {
      _contextualPlanExtraBoardsByKey.clear();
      _contextualPlanExtraPlanId = plan.id;
      _contextualPlanExtraDate = today;
    }

    final currentWidgetKeys = _contextualPlanExtraKeys(
      widget.contextualPlanExtraBoards,
    );
    for (final board in widget.contextualPlanExtraBoards) {
      final key = boardCompositeKey(board.partId, board.boardId);
      // When the date changes, don't carry yesterday's still-mounted widget
      // selection into today's badge.
      if (dateChanged && _lastContextualPlanExtraWidgetKeys.contains(key)) {
        continue;
      }
      _contextualPlanExtraBoardsByKey[key] = board;
    }
    _lastContextualPlanExtraWidgetKeys = currentWidgetKeys;
  }

  int _pendingContextualPlanExtraCount(StudyPlan plan, DateTime today) {
    final officialKeys = plan.planType == 'reading'
        ? <String>{
            ..._readingPlanTodayAssignmentBoardKeys,
            ..._readingPlanOverdueAssignmentBoardKeys,
          }
        : _memorizationPlanScheduledBoardKeys;
    final completedExtraKeys = plan.planType == 'reading'
        ? _readingPlanExtraBoardKeys
        : (_verifiedExtraAchievementPlanId == plan.id &&
                  _verifiedExtraAchievementDate == today
              ? _verifiedExtraAchievementBoardKeysToday
              : const <String>{});

    return _contextualPlanExtraBoardsByKey.keys
        .where(
          (key) =>
              !officialKeys.contains(key) && !completedExtraKeys.contains(key),
        )
        .length;
  }

  bool _hasContextualPlanExtraAssignment(StudyPlan plan, DateTime today) {
    return _contextualPlanExtraPlanId == plan.id &&
        _contextualPlanExtraDate == today &&
        _contextualPlanExtraBoardsByKey.isNotEmpty;
  }

  String _readingPlanExtraStorageKeyFor(
    String studentUid,
    String planId,
    DateTime today,
  ) {
    final month = today.month.toString().padLeft(2, '0');
    final day = today.day.toString().padLeft(2, '0');
    return 'reading_plan_extra_${studentUid}_${planId}_'
        '${today.year}$month$day';
  }

  String _readingPlanExtraDateKeyFor(DateTime today) {
    final month = today.month.toString().padLeft(2, '0');
    final day = today.day.toString().padLeft(2, '0');
    return '${today.year}-$month-$day';
  }

  void _persistReadingPlanExtraBoardKeys() {
    final storageKey = _readingPlanExtraStorageKey;
    if (storageKey == null) return;
    final studentUid = _readingPlanExtraStudentUid;
    final planId = _readingPlanExtraPlanId;
    final dateKey = _readingPlanExtraDateKey;
    final keys = _readingPlanExtraBoardKeys.toList()..sort();
    _readingPlanExtraPersistenceTail = _readingPlanExtraPersistenceTail.then((
      _,
    ) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(storageKey, keys);
      } catch (error) {
        debugPrint(
          'BoardViewerScreen: failed to save extra reading progress: $error',
        );
      }
      if (studentUid == null || planId == null || dateKey == null) return;
      try {
        await FirestoreService().mergeReadingPlanExtraBoardKeys(
          studentUid: studentUid,
          planId: planId,
          dateKey: dateKey,
          boardKeys: keys,
        );
      } catch (error) {
        debugPrint(
          'BoardViewerScreen: failed to sync extra reading progress: $error',
        );
      }
    });
  }

  Future<void> _loadReadingPlanAssignmentProgress({
    StudyPlan? planOverride,
    bool force = false,
  }) async {
    final plan = planOverride ?? _planForProgressBadge;
    final isAssistantPlanSession =
        widget.sessionMode &&
        widget.isAssistantMode &&
        widget.competitionId == null;
    if (plan == null ||
        plan.planType != 'reading' ||
        (widget.mode?.isPlan != true && !isAssistantPlanSession)) {
      return;
    }

    final studentUid =
        widget.studentUid ?? context.read<app_auth.AuthProvider>().user?.uid;
    if (studentUid == null || studentUid.isEmpty) return;

    final now = DateTime.now();
    final today = PlanCalendar.today(plan.calendarTimeZoneId, instant: now);
    if (!force && _hasCurrentReadingPlanAssignmentSnapshot(plan, today)) {
      return;
    }
    if (_readingPlanAssignmentLoading &&
        _readingPlanAssignmentLoadingId == plan.id &&
        _readingPlanAssignmentLoadingDate == today) {
      return;
    }

    final generation = ++_readingPlanAssignmentLoadGeneration;
    _readingPlanAssignmentLoading = true;
    _readingPlanAssignmentLoadingId = plan.id;
    _readingPlanAssignmentLoadingDate = today;
    final provider = context.read<StudyPlanProvider>();
    try {
      final scheduled = await provider.getTodayScheduledBoards(
        studentUid: studentUid,
        plan: plan,
        referenceDate: now,
      );
      if (!mounted ||
          generation != _readingPlanAssignmentLoadGeneration ||
          _planForProgressBadge?.id != plan.id) {
        return;
      }
      if (PlanCalendar.today(plan.calendarTimeZoneId) != today) {
        unawaited(
          _loadReadingPlanAssignmentProgress(planOverride: plan, force: true),
        );
        return;
      }

      final assignmentPlan = provider.readingPlan?.id == plan.id
          ? provider.readingPlan!
          : (_planProgressSnapshot?.id == plan.id
                ? _planProgressSnapshot!
                : plan);
      final effectiveScheduleDate =
          PlanBoardSuggestionService.effectivePlanScheduleDate(
            assignmentPlan,
            referenceDate: now,
          ) ??
          today;
      final remainingKeys = <String>{};
      final overdueKeys = <String>{};
      final todayKeys = <String>{};

      for (final board in scheduled.newBoards) {
        final position = assignmentPlan.positionForPart(board.partId);
        final assignmentDate =
            position?.nextNewScheduleDate ?? effectiveScheduleDate;
        final normalizedAssignmentDate = _planProgressDateOnly(assignmentDate);
        if (normalizedAssignmentDate.isAfter(today)) continue;

        final key = boardCompositeKey(board.partId, board.boardId);
        if (normalizedAssignmentDate.isBefore(today)) {
          overdueKeys.add(key);
        } else {
          todayKeys.add(key);
        }

        final wasCompleted =
            scheduled.completedReadingBoardIdsByPart[board.partId]?.contains(
              board.boardId,
            ) ??
            false;
        if (!wasCompleted &&
            !_readingPlanLocallyCompletedBoardKeys.contains(key)) {
          remainingKeys.add(key);
        }
      }

      final extraStorageKey = _readingPlanExtraStorageKeyFor(
        studentUid,
        plan.id,
        today,
      );
      final extraKeys = <String>{};
      try {
        final prefs = await SharedPreferences.getInstance();
        extraKeys.addAll(prefs.getStringList(extraStorageKey) ?? const []);
      } catch (error) {
        debugPrint(
          'BoardViewerScreen: failed to load extra reading progress: $error',
        );
      }
      final extraDateKey = _readingPlanExtraDateKeyFor(today);
      try {
        extraKeys.addAll(
          await FirestoreService().getReadingPlanExtraBoardKeys(
            studentUid: studentUid,
            planId: plan.id,
            dateKey: extraDateKey,
          ),
        );
      } catch (error) {
        debugPrint(
          'BoardViewerScreen: failed to sync extra reading progress: $error',
        );
      }
      if (!mounted ||
          generation != _readingPlanAssignmentLoadGeneration ||
          _planForProgressBadge?.id != plan.id) {
        return;
      }
      if (PlanCalendar.today(plan.calendarTimeZoneId) != today) {
        unawaited(
          _loadReadingPlanAssignmentProgress(planOverride: plan, force: true),
        );
        return;
      }
      if (_readingPlanLocalCompletionDate == today) {
        for (final key in _readingPlanLocallyNewCompletionBoardKeys) {
          if (!todayKeys.contains(key) && !overdueKeys.contains(key)) {
            extraKeys.add(key);
          }
        }
      }
      extraKeys.removeAll(todayKeys);
      extraKeys.removeAll(overdueKeys);

      setState(() {
        _readingPlanAssignmentSnapshotId = plan.id;
        _readingPlanAssignmentSnapshotDate = today;
        _cacheReadingPlanNavigationData(plan, scheduled);
        _readingPlanRemainingAssignmentBoardKeys
          ..clear()
          ..addAll(remainingKeys);
        _readingPlanOverdueAssignmentBoardKeys
          ..clear()
          ..addAll(overdueKeys);
        _readingPlanTodayAssignmentBoardKeys
          ..clear()
          ..addAll(todayKeys);
        _readingPlanExtraStorageKey = extraStorageKey;
        _readingPlanExtraStudentUid = studentUid;
        _readingPlanExtraPlanId = plan.id;
        _readingPlanExtraDateKey = extraDateKey;
        _readingPlanExtraBoardKeys
          ..clear()
          ..addAll(extraKeys);
        _readingPlanAssignmentSnapshotLoaded = true;
        _initializePlanProgressBadge();
      });
      if (extraKeys.isNotEmpty) _persistReadingPlanExtraBoardKeys();
    } catch (error) {
      debugPrint(
        'BoardViewerScreen: reading assignment progress refresh failed: $error',
      );
      if (mounted &&
          generation == _readingPlanAssignmentLoadGeneration &&
          _planForProgressBadge?.id == plan.id &&
          PlanCalendar.today(plan.calendarTimeZoneId) == today) {
        setState(() {
          _planProgressBadge = const _PlanProgressBadgeData(
            label: 'تعذر تحديث التقدم',
            remainingCount: null,
            textColor: Color(0xFF1565C0),
            backgroundColor: Color(0xFFE3F2FD),
            borderColor: Color(0xFF64B5F6),
          );
        });
      }
    } finally {
      if (generation == _readingPlanAssignmentLoadGeneration) {
        _readingPlanAssignmentLoading = false;
        _readingPlanAssignmentLoadingId = null;
        _readingPlanAssignmentLoadingDate = null;
      }
    }
  }

  Future<void> _loadMemorizationPlanAssignmentProgress({
    StudyPlan? planOverride,
    bool force = false,
  }) async {
    final plan = planOverride ?? _planForProgressBadge;
    final isAssistantPlanSession =
        widget.sessionMode &&
        widget.isAssistantMode &&
        widget.competitionId == null;
    if (plan == null ||
        plan.planType != 'memorization' ||
        (widget.mode?.isPlan != true && !isAssistantPlanSession)) {
      return;
    }

    final studentUid =
        widget.studentUid ?? context.read<app_auth.AuthProvider>().user?.uid;
    if (studentUid == null || studentUid.isEmpty) return;

    final now = DateTime.now();
    final today = PlanCalendar.today(plan.calendarTimeZoneId, instant: now);
    final planStart = plan.startDate == null
        ? PlanCalendar.dayForInstant(plan.createdAt, plan.calendarTimeZoneId)
        : PlanCalendar.dateOnly(plan.startDate!);
    if (today.isBefore(planStart)) return;
    if (!force && _hasCurrentMemorizationPlanAssignmentSnapshot(plan, today)) {
      return;
    }
    if (_memorizationPlanAssignmentLoading &&
        _memorizationPlanAssignmentLoadingId == plan.id &&
        _memorizationPlanAssignmentLoadingDate == today) {
      return;
    }

    final generation = ++_memorizationPlanAssignmentLoadGeneration;
    _memorizationPlanAssignmentLoading = true;
    _memorizationPlanAssignmentLoadingId = plan.id;
    _memorizationPlanAssignmentLoadingDate = today;
    try {
      final scheduled = await context
          .read<StudyPlanProvider>()
          .getTodayScheduledBoards(
            studentUid: studentUid,
            plan: plan,
            referenceDate: now,
          );
      if (!mounted ||
          generation != _memorizationPlanAssignmentLoadGeneration ||
          _planForProgressBadge?.id != plan.id) {
        return;
      }
      if (PlanCalendar.today(plan.calendarTimeZoneId) != today) {
        unawaited(
          _loadMemorizationPlanAssignmentProgress(
            planOverride: plan,
            force: true,
          ),
        );
        return;
      }

      setState(() {
        _memorizationPlanAssignmentSnapshotId = plan.id;
        _memorizationPlanAssignmentSnapshotDate = today;
        _memorizationPlanScheduledBoardCount = scheduled.allSortedBoards.length;
        _memorizationPlanScheduledBoardKeys
          ..clear()
          ..addAll(
            scheduled.allSortedBoards.map(
              (board) => boardCompositeKey(board.partId, board.boardId),
            ),
          );
        _memorizationPlanAssignmentSnapshotLoaded = true;
        _initializePlanProgressBadge();
      });
    } catch (error) {
      debugPrint(
        'BoardViewerScreen: memorization assignment progress refresh failed: '
        '$error',
      );
      if (mounted &&
          generation == _memorizationPlanAssignmentLoadGeneration &&
          _planForProgressBadge?.id == plan.id) {
        setState(() {
          _memorizationPlanAssignmentSnapshotId = plan.id;
          _memorizationPlanAssignmentSnapshotDate = today;
          _memorizationPlanScheduledBoardCount = null;
          _memorizationPlanScheduledBoardKeys.clear();
          _memorizationPlanAssignmentSnapshotLoaded = true;
          _initializePlanProgressBadge();
        });
      }
    } finally {
      if (generation == _memorizationPlanAssignmentLoadGeneration) {
        _memorizationPlanAssignmentLoading = false;
        _memorizationPlanAssignmentLoadingId = null;
        _memorizationPlanAssignmentLoadingDate = null;
      }
    }
  }

  void _cacheReadingPlanNavigationData(
    StudyPlan plan,
    ScheduledBoardsResult scheduled,
  ) {
    _readingPlanNavigationSnapshotId = plan.id;
    _readingPlanNavigationBoardsByPart
      ..clear()
      ..addEntries(
        scheduled.allBoardsByPart.entries.map((entry) {
          final boards = List<Board>.from(entry.value)
            ..sort((a, b) => a.boardId.compareTo(b.boardId));
          return MapEntry(entry.key, boards);
        }),
      );
    _readingPlanCompletedBoardIdsByPart
      ..clear()
      ..addEntries(
        scheduled.completedReadingBoardIdsByPart.entries.map(
          (entry) => MapEntry(entry.key, Set<int>.from(entry.value)),
        ),
      );
  }

  Future<void> _ensureReadingPlanNavigationData(StudyPlan plan) async {
    if (_readingPlanNavigationSnapshotId == plan.id) return;
    final studentUid =
        widget.studentUid ?? context.read<app_auth.AuthProvider>().user?.uid;
    if (studentUid == null || studentUid.isEmpty) return;

    try {
      final scheduled = await context
          .read<StudyPlanProvider>()
          .getTodayScheduledBoards(
            studentUid: studentUid,
            plan: plan,
            referenceDate: DateTime.now(),
          );
      if (!mounted || _planForProgressBadge?.id != plan.id) return;
      _cacheReadingPlanNavigationData(plan, scheduled);
    } catch (error) {
      debugPrint(
        'BoardViewerScreen: reading-plan navigation refresh failed: $error',
      );
    }
  }

  Iterable<Board> _readingPlanRouteBoards(StudyPlan plan) sync* {
    for (final position in plan.routeOrderedPositions) {
      for (final partId in plan.partsForPosition(position)) {
        final partBoards = _readingPlanNavigationBoardsByPart[partId];
        if (partBoards == null || partBoards.isEmpty) continue;
        final firstBoardId = partId == position.partId
            ? position.startBoardId
            : partBoards.first.boardId;
        yield* partBoards.where((board) => board.boardId >= firstBoardId);
      }
    }
  }

  Board? _firstUnreadReadingPlanBoard(StudyPlan plan, {Board? after}) {
    if (_readingPlanNavigationSnapshotId != plan.id) return null;
    return nextUnreadRouteItem<Board>(
      _readingPlanRouteBoards(plan),
      isUnread: (board) =>
          !(_readingPlanCompletedBoardIdsByPart[board.partId] ?? const <int>{})
              .contains(board.boardId) &&
          !_readingPlanLocallyCompletedBoardKeys.contains(
            boardCompositeKey(board.partId, board.boardId),
          ),
      isCurrent: after == null ? null : (board) => _isSameBoard(board, after),
    );
  }

  Future<Board?> _nextUnreadReadingPlanBoard() async {
    if (widget.mode != AppMode.planReading) return null;
    final plan = _planForProgressBadge;
    if (plan == null || plan.planType != 'reading') return null;

    await _ensureReadingPlanNavigationData(plan);
    if (!mounted) return null;
    return _firstUnreadReadingPlanBoard(plan, after: _activeBoard);
  }

  bool get _hasNextReadingPlanBoard {
    if (widget.mode != AppMode.planReading) return false;
    final plan = _planForProgressBadge;
    if (plan == null || plan.planType != 'reading') return false;

    if (_firstUnreadReadingPlanBoard(plan) != null) return true;

    // Fallback if cache is still loading or checking upcoming parts in the route
    final routeParts = _planRoutePartOrder(plan);
    final currentPartIndex = routeParts.indexOf(_activeBoard.partId);
    if (currentPartIndex >= 0 && currentPartIndex < routeParts.length - 1) {
      return true;
    }

    return false;
  }

  bool get _canShowNextButton {
    if (_allBoards.isEmpty) return false;
    if (_currentIndex < _allBoards.length - 1) return true;
    if (!widget.sessionMode &&
        widget.mode == AppMode.planReading &&
        _hasNextReadingPlanBoard) {
      return true;
    }
    if (_allowsFreeMushafNavigation && _activeBoard.partId < 30) return true;
    return false;
  }

  bool get _usesDuePageNavigation =>
      widget.tadabburCompetitionContext != null ||
      (!widget.sessionMode &&
          widget.onRefreshRequested != null &&
          (widget.mode?.isCompetition == true ||
              widget.mode == AppMode.planReading ||
              widget.mode == AppMode.planMemorization ||
              (widget.mode == AppMode.freeReading &&
                  widget.routineTitle?.contains('التدبر') == true)));

  bool get _canShowPreviousButton {
    if (_currentIndex > 0) return true;
    if (_allowsFreeMushafNavigation && _activeBoard.partId > 1) return true;
    return false;
  }

  bool get _allowsFreeMushafNavigation =>
      !widget.sessionMode &&
      (widget.mode?.isCompetition == true ||
          widget.tadabburCompetitionContext != null);

  bool _isAssignedBoard(Board board) {
    final competition = widget.tadabburCompetitionContext;
    if (competition != null) {
      return (board.pageNumber ?? board.boardId) == competition.pageNumber;
    }
    final assignedBoards = widget.requiredBoards;
    if (assignedBoards == null || assignedBoards.isEmpty) return true;
    return assignedBoardIndex(board, assignedBoards) >= 0;
  }

  bool _planContainsBoard(StudyPlan plan, Board board) {
    return plan.positions.any((position) {
      final routeParts = plan.partsForPosition(position);
      if (!routeParts.contains(board.partId)) return false;
      return board.partId != position.partId ||
          board.boardId >= position.startBoardId;
    });
  }

  bool _activePageWasReadDuringPlan(StudyPlan plan) {
    final lastReadAt = _activePageLastReadAt;
    if (!_activePageHasReadEvidence || lastReadAt == null) return false;
    final start = plan.startDate;
    if (start != null) {
      return !PlanCalendar.dayForInstant(
        lastReadAt,
        plan.calendarTimeZoneId,
      ).isBefore(PlanCalendar.dateOnly(start));
    }
    return lastReadAt.isAfter(plan.createdAt);
  }

  bool _recordLocalReadingPlanCompletion() {
    final plan = _planForProgressBadge;
    if (plan == null ||
        plan.planType != 'reading' ||
        !_planContainsBoard(plan, _activeBoard)) {
      return false;
    }

    final now = DateTime.now();
    final today = PlanCalendar.today(plan.calendarTimeZoneId, instant: now);
    final start =
        plan.startDate ??
        PlanCalendar.dayForInstant(plan.createdAt, plan.calendarTimeZoneId);
    if (today.isBefore(PlanCalendar.dateOnly(start))) {
      return false;
    }

    final alreadyCounted = _activePageWasReadDuringPlan(plan);
    _activePageReadDataLoaded = true;
    _activePageHasReadEvidence = true;
    _activePageLastReadAt = now;
    _activePageReadWasAcceptedLocally = true;
    final pageKey = boardCompositeKey(
      _activeBoard.partId,
      _activeBoard.boardId,
    );
    final overdueBeforeRead = _readingPlanOverdueAssignmentBoardKeys
        .intersection(_readingPlanRemainingAssignmentBoardKeys);
    final completesOverdueBacklog =
        _readingPlanOverdueAssignmentBoardKeys.contains(pageKey) &&
        _readingPlanRemainingAssignmentBoardKeys.contains(pageKey) &&
        overdueBeforeRead.length == 1;
    if (_readingPlanLocalCompletionDate != today) {
      _readingPlanLocalCompletionDate = today;
      _readingPlanLocallyNewCompletionBoardKeys.clear();
    }
    _readingPlanLocallyCompletedBoardKeys.add(pageKey);
    if (!alreadyCounted) {
      _readingPlanLocallyNewCompletionBoardKeys.add(pageKey);
    }
    final isOfficialAssignmentPage =
        _readingPlanTodayAssignmentBoardKeys.contains(pageKey) ||
        _readingPlanOverdueAssignmentBoardKeys.contains(pageKey);
    if (_hasCurrentReadingPlanAssignmentSnapshot(plan, today) &&
        !isOfficialAssignmentPage) {
      _readingPlanExtraBoardKeys.add(pageKey);
      _persistReadingPlanExtraBoardKeys();
    }
    if (alreadyCounted) {
      _updateVisibleReadingProgressBadge(
        assignmentRefreshPending: completesOverdueBacklog,
      );
      return completesOverdueBacklog;
    }

    if (_localReadPlanProgressId != plan.id) {
      _localReadPlanProgressId = plan.id;
      _localReadPlanProgressDelta = 0;
    }
    _localReadPlanProgressDelta++;
    final authenticatedUid = context.read<app_auth.AuthProvider>().user?.uid;
    if (authenticatedUid != null &&
        (widget.studentUid == null || widget.studentUid == authenticatedUid)) {
      context.read<StudyPlanProvider>().applyLocalReadingPageCompletion(
        planId: plan.id,
        partId: _activeBoard.partId,
      );
    }
    _updateVisibleReadingProgressBadge(
      assignmentRefreshPending: completesOverdueBacklog,
    );
    return completesOverdueBacklog;
  }

  void _updateVisibleReadingProgressBadge({
    bool assignmentRefreshPending = false,
  }) {
    if (!mounted) return;
    final plan = _planForProgressBadge;
    if (plan != null && plan.planType == 'reading') {
      if (!_hasCurrentReadingPlanAssignmentSnapshot(
        plan,
        PlanCalendar.today(plan.calendarTimeZoneId),
      )) {
        unawaited(
          _loadReadingPlanAssignmentProgress(planOverride: plan, force: true),
        );
        return;
      }
      final key = boardCompositeKey(_activeBoard.partId, _activeBoard.boardId);
      final wasAssignedPage = _readingPlanRemainingAssignmentBoardKeys.remove(
        key,
      );
      if (!wasAssignedPage && !_readingPlanExtraBoardKeys.contains(key)) return;
      if (assignmentRefreshPending) {
        setState(() {
          _planProgressBadge = const _PlanProgressBadgeData(
            label: 'جارٍ تحديث التقدم',
            remainingCount: null,
            textColor: Color(0xFF1565C0),
            backgroundColor: Color(0xFFE3F2FD),
            borderColor: Color(0xFF64B5F6),
          );
        });
        return;
      }
      setState(_initializePlanProgressBadge);
      return;
    }

    final data = _planProgressBadge;
    final remaining = data?.remainingCount;
    if (data == null || (data.label != 'متأخر' && data.label != 'مقرر اليوم')) {
      return;
    }
    if (remaining == null || remaining <= 1) {
      setState(_initializePlanProgressBadge);
      return;
    }

    setState(() {
      _planProgressBadge = _PlanProgressBadgeData(
        label: data.label,
        remainingCount: remaining - 1,
        textColor: data.textColor,
        backgroundColor: data.backgroundColor,
        borderColor: data.borderColor,
      );
    });
  }

  Future<void> _refreshPlanProgressFromStore({String? expectedPlanId}) async {
    final plan = _planForProgressBadge;
    final studentUid =
        widget.studentUid ?? context.read<app_auth.AuthProvider>().user?.uid;
    if (plan == null ||
        studentUid == null ||
        studentUid.isEmpty ||
        (expectedPlanId != null && plan.id != expectedPlanId)) {
      return;
    }

    try {
      final service = FirestoreService();
      final refreshed = widget.isAssistantMode
          ? await service.getSessionStudyPlan(studentUid, planType: plan.planType)
          : await service.getStudyPlan(studentUid, planType: plan.planType);
      if (!mounted || refreshed == null || refreshed.id != plan.id) return;
      if (plan.planType == 'reading' &&
          context.read<EvaluationProvider>().hasPendingSwipesFor(studentUid)) {
        return;
      }
      _applyRefreshedPlanProgress(refreshed);
      unawaited(_loadVerifiedExtraAchievementCount());
    } catch (error) {
      debugPrint('BoardViewerScreen: plan progress refresh failed: $error');
    }
  }

  void _applyRefreshedPlanProgress(StudyPlan refreshed) {
    if (!mounted || _basePlanForProgressBadge?.id != refreshed.id) return;
    setState(() {
      _planProgressSnapshot = refreshed;
      if (refreshed.planType == 'reading') {
        _readingPlanAssignmentLoadGeneration++;
        _readingPlanAssignmentSnapshotLoaded = false;
        _readingPlanAssignmentSnapshotId = null;
        _readingPlanAssignmentSnapshotDate = null;
        _readingPlanRemainingAssignmentBoardKeys.clear();
        _readingPlanOverdueAssignmentBoardKeys.clear();
        _readingPlanTodayAssignmentBoardKeys.clear();
        _readingPlanAssignmentLoading = false;
        _readingPlanAssignmentLoadingId = null;
        _readingPlanAssignmentLoadingDate = null;
      } else if (refreshed.planType == 'memorization') {
        _memorizationPlanAssignmentLoadGeneration++;
        _memorizationPlanAssignmentSnapshotLoaded = false;
        _memorizationPlanAssignmentSnapshotId = null;
        _memorizationPlanAssignmentSnapshotDate = null;
        _memorizationPlanScheduledBoardCount = null;
        _memorizationPlanScheduledBoardKeys.clear();
        _memorizationPlanAssignmentLoading = false;
        _memorizationPlanAssignmentLoadingId = null;
        _memorizationPlanAssignmentLoadingDate = null;
      }
      if (_localReadPlanProgressId == refreshed.id) {
        _localReadPlanProgressDelta = 0;
      }
      _initializePlanProgressBadge();
    });
    final authenticatedUid = context.read<app_auth.AuthProvider>().user?.uid;
    if (authenticatedUid != null &&
        (widget.studentUid == null || widget.studentUid == authenticatedUid)) {
      context.read<StudyPlanProvider>().applyProgressSnapshot(refreshed);
    }
    if (refreshed.planType == 'reading') {
      unawaited(
        _loadReadingPlanAssignmentProgress(
          planOverride: refreshed,
          force: true,
        ),
      );
    } else if (refreshed.planType == 'memorization') {
      unawaited(
        _loadMemorizationPlanAssignmentProgress(
          planOverride: refreshed,
          force: true,
        ),
      );
    }
  }

  bool get _isTadabburRoutine =>
      widget.routineTitle != null && widget.routineTitle!.contains('التدبر');

  void _initializeTadabburRoutineProgressBadge() {
    try {
      final routinesProv = context.read<UserRoutinesProvider>();
      final tadabbur = routinesProv.getRoutine('daily_tadabbur');
      if (tadabbur == null || !tadabbur.isEnabled) {
        _planProgressBadge = null;
        return;
      }

      final now = DateTime.now();
      final todayWeekday = now.weekday;
      final isTodayActive = tadabbur.activeDays.contains(todayWeekday);

      if (!isTodayActive) {
        _planProgressBadge = const _PlanProgressBadgeData(
          label: 'راحة اليوم 🌿',
          remainingCount: 0,
          textColor: Color(0xFF1565C0),
          backgroundColor: Color(0xFFE3F2FD),
          borderColor: Color(0xFF64B5F6),
        );
        return;
      }

      final last = tadabbur.lastCompletedAt;
      final isCompletedToday =
          last != null &&
          last.year == now.year &&
          last.month == now.month &&
          last.day == now.day;

      if (isCompletedToday) {
        _planProgressBadge = const _PlanProgressBadgeData(
          label: 'منجز اليوم 🎉',
          remainingCount: 0,
          textColor: Color(0xFF1B5E20),
          backgroundColor: Color(0xFFE8F5E9),
          borderColor: Color(0xFF81C784),
        );
        return;
      }

      final dailyPages = tadabbur.dailyPages;
      _planProgressBadge = _PlanProgressBadgeData(
        label: 'المتبقي $dailyPages ص',
        remainingCount: dailyPages,
        textColor: const Color(0xFFE65100),
        backgroundColor: const Color(0xFFFFF3E0),
        borderColor: const Color(0xFFFFB74D),
      );
    } catch (e) {
      debugPrint('Error initializing tadabbur progress badge: $e');
      _planProgressBadge = null;
    }
  }

  /// Shows the competition's pace in the plan badge's place and terms.
  void _initializeCompetitionProgressBadge() {
    _planProgressBadge = null;
    final completed = _lastCompetitionEncouragementPageCount;
    final total = _competitionEncouragementTotalPages;
    final start = _competitionEncouragementStartDate;
    if (widget.sessionMode ||
        widget.isAssistantMode ||
        completed == null ||
        total == null ||
        start == null) {
      return;
    }
    final pace = CompetitionEncouragementPolicy.paceFor(
      completedPages: completed,
      totalPages: total,
      durationDays: _competitionEncouragementDurationDays ?? 1,
      startDate: start,
      today: DateTime.now(),
    );
    if (pace == null) return;
    final (label, text, background, border) = switch (pace.state) {
      CompetitionPaceState.late => (
        'متأخر',
        const Color(0xFFB71C1C),
        const Color(0xFFFFEBEE),
        const Color(0xFFEF5350),
      ),
      CompetitionPaceState.ahead => (
        'متقدم',
        const Color(0xFF00695C),
        const Color(0xFFE0F2F1),
        const Color(0xFF4DB6AC),
      ),
      CompetitionPaceState.done || CompetitionPaceState.finished => (
        pace.state == CompetitionPaceState.done ? 'مقرر اليوم مكتمل' : 'منجز',
        const Color(0xFF1B5E20),
        const Color(0xFFE8F5E9),
        const Color(0xFF66BB6A),
      ),
      CompetitionPaceState.due ||
      CompetitionPaceState.notStarted ||
      CompetitionPaceState.none => (
        switch (pace.state) {
          CompetitionPaceState.due => 'مقرر اليوم',
          CompetitionPaceState.notStarted => 'لم تبدأ',
          _ => 'لا مقرر اليوم',
        },
        const Color(0xFF1565C0),
        const Color(0xFFE3F2FD),
        const Color(0xFF64B5F6),
      ),
    };
    _planProgressBadge = _PlanProgressBadgeData(
      label: label,
      remainingCount: pace.pages,
      textColor: text,
      backgroundColor: background,
      borderColor: border,
    );
  }

  void _initializePlanProgressBadge() {
    if (_hasCompetitionProgressContext) {
      _initializeCompetitionProgressBadge();
      return;
    }
    _syncContextualPlanExtraBoards();
    final plan = _planForProgressBadge;
    if (widget.sessionMode || plan == null || widget.mode?.isPlan != true) {
      if (_isTadabburRoutine) {
        _initializeTadabburRoutineProgressBadge();
        return;
      }
      _planProgressBadge = null;
      return;
    }

    final now = DateTime.now();
    final today = PlanCalendar.today(plan.calendarTimeZoneId, instant: now);
    final expectedThroughYesterday = plan.getScheduledNewPagesBefore(today);
    final expectedThroughToday = plan.getScheduledNewPagesThrough(today);
    final todayScheduledPages = plan.positions.fold<int>(0, (total, position) {
      final schedule = position.getScheduleForDate(today);
      return total +
          (schedule?.newBoardsCount ?? 0) +
          (schedule?.reviewBoardsCount ?? 0);
    });
    final overdueAssignedBoardKeys = <String>{};
    for (final position in plan.positions) {
      void accountPendingTrack(
        List<int> legacyIds,
        List<String> boardKeys,
        DateTime? assignedDate,
      ) {
        if (legacyIds.isEmpty && boardKeys.isEmpty) return;
        if (assignedDate != null &&
            PlanCalendar.dateOnly(assignedDate).isBefore(today)) {
          overdueAssignedBoardKeys.addAll(
            boardKeys.isNotEmpty
                ? boardKeys
                : legacyIds.map((id) => '${position.partId}:$id'),
          );
        }
      }

      accountPendingTrack(
        position.pendingNewBoardIds,
        position.pendingNewBoardKeys,
        position.nextNewScheduleDate,
      );
      accountPendingTrack(
        position.pendingReviewBoardIds,
        position.pendingReviewBoardKeys,
        position.nextReviewScheduleDate,
      );
      accountPendingTrack(
        position.pendingNearReviewBoardIds,
        position.pendingNearReviewBoardKeys,
        position.nextNearReviewScheduleDate,
      );
      accountPendingTrack(
        position.pendingReinforcementBoardIds,
        position.pendingReinforcementBoardKeys,
        position.nextReinforcementScheduleDate,
      );
    }

    final localReadProgressDelta =
        plan.planType == 'reading' && _localReadPlanProgressId == plan.id
        ? _localReadPlanProgressDelta
        : 0;
    final pendingContextualExtraCount = _pendingContextualPlanExtraCount(
      plan,
      today,
    );
    final completedPages =
        plan.getCompletedPagesCount() + localReadProgressDelta;
    final remainingToday = plan.planType == 'reading'
        ? (expectedThroughToday - completedPages).clamp(0, 1 << 30).toInt()
        : (_memorizationPlanScheduledBoardCount ?? 0) +
              pendingContextualExtraCount;
    final planStart = plan.startDate ?? plan.createdAt;
    final start = plan.startDate == null
        ? PlanCalendar.dayForInstant(planStart, plan.calendarTimeZoneId)
        : PlanCalendar.dateOnly(planStart);
    if (today.isBefore(start)) {
      _planProgressBadge = _PlanProgressBadgeData(
        label: 'لم تبدأ',
        remainingCount: plan.getTotalPagesCount(),
        textColor: Color(0xFF1565C0),
        backgroundColor: Color(0xFFE3F2FD),
        borderColor: Color(0xFF64B5F6),
      );
      return;
    }

    if (plan.planType == 'memorization' &&
        !_hasCurrentMemorizationPlanAssignmentSnapshot(plan, today)) {
      _planProgressBadge = const _PlanProgressBadgeData(
        label: 'جارٍ تحديث التقدم',
        remainingCount: null,
        textColor: Color(0xFF1565C0),
        backgroundColor: Color(0xFFE3F2FD),
        borderColor: Color(0xFF64B5F6),
      );
      return;
    }
    if (plan.planType == 'memorization' &&
        _memorizationPlanScheduledBoardCount == null) {
      _planProgressBadge = const _PlanProgressBadgeData(
        label: 'تعذر تحديث التقدم',
        remainingCount: null,
        textColor: Color(0xFF1565C0),
        backgroundColor: Color(0xFFE3F2FD),
        borderColor: Color(0xFF64B5F6),
      );
      return;
    }

    if (plan.planType == 'reading') {
      if (!_hasCurrentReadingPlanAssignmentSnapshot(plan, today)) {
        _planProgressBadge = const _PlanProgressBadgeData(
          label: 'جارٍ تحديث التقدم',
          remainingCount: null,
          textColor: Color(0xFF1565C0),
          backgroundColor: Color(0xFFE3F2FD),
          borderColor: Color(0xFF64B5F6),
        );
        return;
      }

      final remaining = _readingPlanRemainingAssignmentBoardKeys.length;
      final overdueRemaining = _readingPlanOverdueAssignmentBoardKeys
          .intersection(_readingPlanRemainingAssignmentBoardKeys)
          .length;
      final hasTodayAssignment =
          _readingPlanTodayAssignmentBoardKeys.isNotEmpty ||
          todayScheduledPages > 0 ||
          _hasContextualPlanExtraAssignment(plan, today);

      if (overdueRemaining > 0) {
        _planProgressBadge = _PlanProgressBadgeData(
          label: 'متأخر',
          remainingCount: overdueRemaining,
          textColor: const Color(0xFFB71C1C),
          backgroundColor: const Color(0xFFFFEBEE),
          borderColor: const Color(0xFFEF5350),
        );
      } else if (remaining > 0) {
        _planProgressBadge = _PlanProgressBadgeData(
          label: 'مقرر اليوم',
          remainingCount: remaining,
          textColor: const Color(0xFF1565C0),
          backgroundColor: const Color(0xFFE3F2FD),
          borderColor: const Color(0xFF64B5F6),
        );
      } else if (_readingPlanExtraBoardKeys.isNotEmpty) {
        _planProgressBadge = _PlanProgressBadgeData(
          label: 'متقدم',
          remainingCount: _readingPlanExtraBoardKeys.length,
          textColor: const Color(0xFF00695C),
          backgroundColor: const Color(0xFFE0F2F1),
          borderColor: const Color(0xFF4DB6AC),
        );
      } else if (_verifiedExtraAchievementCount > 0 &&
          completedPages >= plan.getTotalPagesCount()) {
        _planProgressBadge = _PlanProgressBadgeData(
          label: 'منجز +$_verifiedExtraAchievementCount إضافي موثق',
          remainingCount: 0,
          textColor: const Color(0xFF1B5E20),
          backgroundColor: const Color(0xFFE8F5E9),
          borderColor: const Color(0xFF66BB6A),
        );
      } else if (hasTodayAssignment) {
        _planProgressBadge = _PlanProgressBadgeData(
          label: 'مقرر اليوم مكتمل',
          remainingCount: 0,
          textColor: Color(0xFF1B5E20),
          backgroundColor: Color(0xFFE8F5E9),
          borderColor: Color(0xFF66BB6A),
        );
      } else if (completedPages >= plan.getTotalPagesCount()) {
        _planProgressBadge = _PlanProgressBadgeData(
          label: 'منجز',
          remainingCount: 0,
          textColor: Color(0xFF66BB6A),
          backgroundColor: Color(0xFFF1F8E9),
          borderColor: Color(0xFFA5D6A7),
        );
      } else {
        _planProgressBadge = _PlanProgressBadgeData(
          label: 'لا مقرر اليوم',
          remainingCount: 0,
          textColor: Color(0xFF1565C0),
          backgroundColor: Color(0xFFE3F2FD),
          borderColor: Color(0xFF64B5F6),
        );
      }
      return;
    }

    final hasMemorizationTodayAssignment =
        todayScheduledPages > 0 ||
        (_memorizationPlanScheduledBoardCount ?? 0) > 0 ||
        _hasContextualPlanExtraAssignment(plan, today);
    final isFirstPlanDay = today.isAtSameMomentAs(start);
    // On day one, older perfect evaluations are part of the learner's history,
    // not evidence that today's assignment has already been completed.
    if (isFirstPlanDay) {
      final hasOpenTodayAssignment = remainingToday > 0;
      _planProgressBadge = _PlanProgressBadgeData(
        label: hasOpenTodayAssignment
            ? 'مقرر اليوم'
            : (hasMemorizationTodayAssignment
                  ? 'مقرر اليوم مكتمل'
                  : 'لا مقرر اليوم'),
        remainingCount: hasOpenTodayAssignment ? remainingToday : 0,
        textColor: const Color(0xFF1565C0),
        backgroundColor: const Color(0xFFE3F2FD),
        borderColor: const Color(0xFF64B5F6),
      );
      return;
    }

    final lateBy = (expectedThroughYesterday - completedPages)
        .clamp(0, 1 << 30)
        .toInt();
    final effectiveLateBy = lateBy > overdueAssignedBoardKeys.length
        ? lateBy
        : overdueAssignedBoardKeys.length;
    if (remainingToday > 0 && effectiveLateBy > 0) {
      _planProgressBadge = _PlanProgressBadgeData(
        label: 'متأخر',
        remainingCount: effectiveLateBy,
        textColor: const Color(0xFFB71C1C),
        backgroundColor: const Color(0xFFFFEBEE),
        borderColor: const Color(0xFFEF5350),
      );
    } else if (remainingToday > 0) {
      _planProgressBadge = _PlanProgressBadgeData(
        label: 'مقرر اليوم',
        remainingCount: remainingToday,
        textColor: Color(0xFF1565C0),
        backgroundColor: Color(0xFFE3F2FD),
        borderColor: Color(0xFF64B5F6),
      );
    } else {
      if (_verifiedExtraAchievementCount > 0) {
        _planProgressBadge = _PlanProgressBadgeData(
          label: 'مقرر اليوم مكتمل +$_verifiedExtraAchievementCount إضافي موثق',
          remainingCount: 0,
          textColor: const Color(0xFF1B5E20),
          backgroundColor: const Color(0xFFE8F5E9),
          borderColor: const Color(0xFF66BB6A),
        );
      } else if (hasMemorizationTodayAssignment) {
        _planProgressBadge = const _PlanProgressBadgeData(
          label: 'مقرر اليوم مكتمل',
          remainingCount: 0,
          textColor: Color(0xFF1B5E20),
          backgroundColor: Color(0xFFE8F5E9),
          borderColor: Color(0xFF66BB6A),
        );
      } else if (completedPages >= plan.getTotalPagesCount()) {
        _planProgressBadge = const _PlanProgressBadgeData(
          label: 'منجز',
          remainingCount: 0,
          textColor: Color(0xFF66BB6A),
          backgroundColor: Color(0xFFF1F8E9),
          borderColor: Color(0xFFA5D6A7),
        );
      } else {
        _planProgressBadge = const _PlanProgressBadgeData(
          label: 'لا مقرر اليوم',
          remainingCount: 0,
          textColor: Color(0xFF1565C0),
          backgroundColor: Color(0xFFE3F2FD),
          borderColor: Color(0xFF64B5F6),
        );
      }
    }
  }

  Future<void> _loadVerifiedExtraAchievementCount() async {
    final plan = widget.activePlan ?? widget.readingPlan ?? _assistantPlan;
    final studentUid = widget.studentUid;
    if (plan == null || studentUid == null || studentUid.isEmpty) return;
    final today = PlanCalendar.today(plan.calendarTimeZoneId);

    try {
      final records = await FirestoreService().getVerifiedExtraAchievements(
        studentUid: studentUid,
        planId: plan.id,
      );
      if (!mounted) return;
      final currentPlan =
          widget.activePlan ?? widget.readingPlan ?? _assistantPlan;
      if (currentPlan?.id != plan.id) return;
      final todayKeys = records
          .where((record) {
            final verifiedAt = record.verifiedAt;
            return verifiedAt != null &&
                PlanCalendar.dayForInstant(
                      verifiedAt,
                      plan.calendarTimeZoneId,
                    ) ==
                    today;
          })
          .map((record) => boardCompositeKey(record.partId, record.boardId))
          .toSet();
      setState(() {
        _verifiedExtraAchievementCount = records.length;
        _verifiedExtraAchievementPlanId = plan.id;
        _verifiedExtraAchievementDate = today;
        _verifiedExtraAchievementBoardKeysToday
          ..clear()
          ..addAll(todayKeys);
        _initializePlanProgressBadge();
      });
    } catch (e) {
      debugPrint(
        'BoardViewerScreen: failed to load verified extra achievements: $e',
      );
    }
  }

  Future<void> _loadAssistantPlanForProgress() async {
    if (!widget.sessionMode ||
        !widget.isAssistantMode ||
        widget.competitionId != null ||
        widget.studentUid == null ||
        widget.activePlan != null ||
        widget.readingPlan != null) {
      return;
    }

    try {
      final firestoreService = FirestoreService();
      final activeSessionPlanType = context
          .read<SessionProvider>()
          .activeSession
          ?.planType;
      final preferredPlanType = activeSessionPlanType == 'reading'
          ? 'reading'
          : 'memorization';
      final plan = await firestoreService.getSessionStudyPlan(
        widget.studentUid!,
        planType: preferredPlanType,
        tryOtherType: true,
      );
      if (!mounted || plan == null) return;
      setState(() {
        _assistantPlan = plan;
        _initializePlanProgressBadge();
      });
    } catch (e) {
      debugPrint('BoardViewerScreen: failed to load assistant plan: $e');
    }
  }

  Widget _buildPlanProgressBadge() {
    final data = _planProgressBadge;
    if (data == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: Semantics(
        label: _hasCompetitionProgressContext
            ? 'حالة التقدم في المنافسة: ${data.label}'
            : 'حالة التقدم في الخطة: ${data.label}',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: data.backgroundColor,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: data.borderColor, width: 1),
            boxShadow: const [
              BoxShadow(
                color: Colors.black38,
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Text(
            data.label,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              color: data.textColor,
              fontSize: 9,
              fontWeight: FontWeight.bold,
              height: 1.1,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlanProgressCount() {
    final data = _planProgressBadge;
    final count = data?.remainingCount;
    if (data == null || count == null) return const SizedBox.shrink();
    final isCompleted =
        count == 0 &&
        (data.label.contains('مكتمل') ||
            data.label == 'منجز' ||
            data.label.startsWith('منجز +'));
    return IgnorePointer(
      child: Semantics(
        label: isCompleted
            ? data.label
            : data.label == 'متأخر'
            ? 'عدد الصفحات المتأخرة: $count'
            : data.label == 'متقدم'
            ? _hasCompetitionProgressContext
                  ? 'عدد الصفحات المتقدمة: $count'
                  : 'عدد الصفحات الإضافية المعتمدة بالسحب: $count'
            : 'المتبقي $count صفحة',
        child: isCompleted
            ? const Icon(Icons.check, color: Colors.white, size: 11)
            : Text(
                '$count',
                textDirection: TextDirection.rtl,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  height: 1,
                  shadows: [Shadow(color: Colors.black87, blurRadius: 2)],
                ),
              ),
      ),
    );
  }

  String? _activeBoardPlanLabel() {
    final key = boardCompositeKey(_activeBoard.partId, _activeBoard.boardId);
    final session = widget.sessionMode
        ? context.read<SessionProvider>().activeSession
        : null;
    if (widget.sessionMode && widget.extraBoardKeys.contains(key)) {
      return session?.planType == 'reading'
          ? 'تلاوة إضافية — خارج مقرر اليوم'
          : 'حفظ إضافي — سيُرسل للمساعد';
    }
    if (widget.sessionMode) {
      final isRequestedExtra =
          session?.segments.any(
            (segment) =>
                segment.partId == _activeBoard.partId &&
                segment.allExtraBoardIds.contains(_activeBoard.boardId),
          ) ??
          false;
      if (isRequestedExtra) {
        return session?.planType == 'reading'
            ? 'تلاوة إضافية — خارج مقرر اليوم'
            : 'إضافي في طلب التسميع';
      }
    }
    return null;
  }

  Widget _buildPlanBoardContextBadge(String label) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFF3E5F5),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: const Color(0xFFBA68C8)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: Color(0xFF6A1B9A),
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  final TransformationController _transformationController =
      TransformationController();

  void _resetZoom() {
    _transformationController.value = Matrix4.identity();
    if (mounted) {
      setState(() {
        _currentScale = 1.0;
      });
    }
  }

  Color get _drawingColor {
    final severity = context.read<EvaluationProvider>().currentSeverity;
    switch (severity) {
      case 0:
        return const Color(0xFFFFEB3B);
      case 1:
        return const Color(0xFF2196F3);
      case 2:
        return const Color(0xFF795548);
      case 3:
      default:
        return const Color(0xFFF44336);
    }
  }

  String _convertToDirectLink(String url) {
    if (url.isEmpty) return '';
    if (url.contains('drive.google.com')) {
      final fileId = RegExp(r'\/d\/([^\/]+)').firstMatch(url)?.group(1);
      if (fileId != null) {
        return 'https://drive.google.com/uc?export=download&id=$fileId';
      }
    }
    return url;
  }

  // Chat variables
  int _unreadMessagesCount = 0;
  bool _isChatOpen = false;
  StreamSubscription? _chatSubscription;

  // Chat top-banner notification
  String _chatBannerText = '';
  bool _chatBannerVisible = false;
  Timer? _chatBannerTimer;

  // Pre-caching: track already-precached URLs to avoid redundant disk/network lookups
  final Set<String> _precachedUrls = {};

  DocumentReference<Map<String, dynamic>> get _sessionDocRef {
    if (widget.competitionId != null) {
      return FirebaseFirestore.instance
          .collection('competitions')
          .doc(widget.competitionId)
          .collection('sessions')
          .doc(widget.sessionId!);
    }
    return FirebaseFirestore.instance
        .collection('sessions')
        .doc(widget.sessionId!);
  }

  final String _currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
  Offset? _sessionToolsPosition;

  bool _lastStudentMutedState = false;
  bool _lastMicRequestedState = false;
  StreamSubscription? _sessionDocSubscription;

  @override
  void initState() {
    super.initState();
    if (widget.sessionMode && widget.isAssistantMode) {
      _draftProvider = context.read<EvaluationProvider>();
      _draftProvider!.beginMistakeSession(this, sessionId: widget.sessionId);
    }
    _lastObservedSessionBoardIndex = widget.currentBoardIndex ?? 0;
    _isTilaawahMode = widget.defaultTilaawahMode;
    _initializePlanProgressBadge();
    unawaited(_loadReadingPlanAssignmentProgress());
    unawaited(_loadMemorizationPlanAssignmentProgress());
    unawaited(_loadVerifiedExtraAchievementCount());
    unawaited(_loadAssistantPlanForProgress());
    _initChatListener();
    WidgetsBinding.instance.addObserver(this);
    _confettiController = ConfettiController(
      duration: const Duration(seconds: 3),
    );
    _completionConfettiController = ConfettiController(
      duration: const Duration(seconds: 3),
    );
    if (_hasCompetitionProgressContext) {
      final bootstrap = _loadCompetitionEncouragementContext();
      _competitionEncouragementBootstrap = bootstrap;
    }
    _isQuestionShowing = false;
    unawaited(_loadTadabburReadingSettings());
    _currentPage = widget.board?.pageNumber ?? 1;
    _pageController = PageController(initialPage: _currentPage - 1);
    _pageController.addListener(_onPageChanged);
    _aiTadabburPlayer.onPlayerComplete.listen((_) {
      if (_isAiTadabburSequenceRunning) {
        final completion = _aiTadabburAudioCompletion;
        if (completion != null && !completion.isCompleted) {
          completion.complete();
        }
        return;
      }
      if (mounted) {
        setState(() => _isAiTadabburReading = false);
        _clearActiveTadabburParagraph();
      }
    });
    _audioCallService = context.read<AudioCallService>();
    _pageFlip = FlipAnimation(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );

    // We no longer trigger questions automatically on scroll end

    // Assignment lists define completion, while free Mushaf navigation uses
    // every page in the currently open Quran part.
    List<Board> navigationBoards;
    if (widget.sessionMode) {
      navigationBoards = widget.requiredBoards ?? const [];
      _isLoading = false;
    } else if (_usesDuePageNavigation && _initialRequestedBoard != null) {
      // Show the page already resolved from the current progress while the
      // full part loads for manual browsing.
      navigationBoards = [_initialRequestedBoard!];
      unawaited(_fetchPartData());
    } else if (_allowsFreeMushafNavigation) {
      _fetchPartData();
      navigationBoards = [];
    } else if (widget.requiredBoards != null &&
        widget.requiredBoards!.isNotEmpty) {
      navigationBoards = widget.requiredBoards!;
    } else if (widget.allBoards != null && widget.allBoards!.isNotEmpty) {
      navigationBoards = widget.allBoards!;
    } else {
      _fetchPartData();
      navigationBoards = [];
    }

    if (navigationBoards.isNotEmpty) {
      _allBoards = navigationBoards;
      final index = widget.currentBoardIndex;
      _currentIndex = index != null && index >= 0 && index < navigationBoards.length
          ? index
          : _resolveRequestedIndex(navigationBoards);
      _isLoading = false;
      _setupBoardState();
    }
    _sfxPlayer.setSource(AssetSource('audio/page-flip.mp3'));

    _audioPlayer.setAudioContext(
      AudioContext(
        android: AudioContextAndroid(
          isSpeakerphoneOn: true,
          stayAwake: true,
          contentType: AndroidContentType.music,
          usageType: AndroidUsageType.media,
          audioFocus: AndroidAudioFocus.none,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playback,
          options: {AVAudioSessionOptions.mixWithOthers},
        ),
      ),
    );

    _audioPlayer.onDurationChanged.listen((Duration d) {
      if (mounted) setState(() => _audioDuration = d);
    });
    _audioPlayer.onPositionChanged.listen(_preloadNextRecitation);
    _audioPlayer.onPlayerComplete.listen((_) async {
      if (mounted) {
        if (_isRecitationLooping) {
          final int token = _fullscreenAudioToken;
          final mode = _fullscreenAudioMode;
          await _audioPlayer.seek(Duration.zero);
          if (!_isFullscreenPlaybackCurrent(token, mode)) return;
          if (_fullscreenAudioMode == _FullscreenAudioMode.recitation) {
            await _audioPlayer.setPlaybackRate(_playbackSpeed);
            if (!_isFullscreenPlaybackCurrent(token, mode)) return;
          }
          await _audioPlayer.resume();
        } else if (_fullscreenAudioMode == _FullscreenAudioMode.recitation) {
          setState(() {
            _isPlaying = false;
          });
          if (_isFullscreenContinuous) {
            _autoAdvanceFullscreen(_FullscreenAudioMode.recitation);
          }
        } else {
          setState(() {
            _isPlaying = false;
          });

          if (_isContinuousPlay) {
            await _continueNormalContinuousPlayback();
          }
        }
      }
    });

    if (widget.sessionMode) {
      _sessionDurationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {
            _sessionSeconds++;
          });
        }
      });
      if (widget.competitionId != null) {
        // ظ„ظ„ط·ط§ظ„ط¨ ظپظٹ ط§ظ„ظ…ظ†ط§ظپط³ط§طھ: ط§ط³طھظ…ط¹ ظ…ط¨ط§ط´ط±ط© ط¥ظ„ظ‰ ظ…ط³طھظ†ط¯ ط¬ظ„ط³ط© ط§ظ„ظ…ظ†ط§ظپط³ط©
        if (!widget.isAssistantMode && widget.sessionId != null) {
          _competitionSessionSub = FirebaseFirestore.instance
              .collection('competitions')
              .doc(widget.competitionId)
              .collection('sessions')
              .doc(widget.sessionId)
              .snapshots()
              .listen((snapshot) async {
                if (snapshot.exists && mounted) {
                  final data = snapshot.data()!;
                  final status = data['status'] ?? 'pending';
                  final verifierId = data['verifierId'] ?? '';
                  // ط§ط­ظپط¸ ظ…ط±ط§ط¬ط¹ context ظ‚ط¨ظ„ ط£ظٹ ط¹ظ…ظ„ظٹط© ط؛ظٹط± ظ…طھط²ط§ظ…ظ†ط©
                  final navigator = Navigator.of(context);

                  // D1: latch set when we first observe active
                  if (status == 'active') {
                    _observedActiveCompetitionSession = true;
                  }

                  if (status == 'completed' &&
                      !_isEndingSession &&
                      !_navigatingAway) {
                    _isEndingSession = true;
                    final fakeSession = Session(
                      id: snapshot.id,
                      studentUid: widget.studentUid ?? '',
                      assistantUid: verifierId,
                      status: SessionStatus.completed,
                      partId: widget.partId ?? 1,
                      requestedAt: DateTime.now(),
                      segments: [],
                    );
                    if (!mounted) return;
                    context.read<EvaluationProvider>().clearSessionData();
                    // D2: strict quality check â€” must be exactly true
                    final bool qualityPassed =
                        data['qualityPassed'] is bool &&
                        data['qualityPassed'] == true;
                    var verifiedProgress = (percent: 0.0, completedPages: 0);
                    if (qualityPassed) {
                      final encouragementBootstrap =
                          _competitionEncouragementBootstrap;
                      if (encouragementBootstrap != null) {
                        await encouragementBootstrap;
                      }
                      verifiedProgress =
                          await _getCompetitionProgressSnapshot();
                      _setCompetitionProgressPercent(verifiedProgress.percent);
                    }

                    // D1/D2: all five predicates
                    final bool canCelebrate =
                        qualityPassed &&
                        _observedActiveCompetitionSession &&
                        verifiedProgress.percent >= 100.0 &&
                        !_hasShownCompletionCelebration;

                    if (canCelebrate) {
                      _clearCompetitionEncouragement();
                      _lastCompetitionEncouragementPageCount =
                          _competitionEncouragementTotalPages;
                      _setCompetitionProgressPercent(100);
                      // D3/E1: show summary without navigation
                      await _showDetailedSessionSummary(
                        false,
                        fakeSession,
                        navigateAfterDismiss: false,
                      );
                      // D3: after summary dismiss, show celebration overlay
                      if (mounted) {
                        _isDismissingCompletionCelebration = false;
                        _stopCompetitionProgressTicker();
                        _uncoverCelebration();
                        _clearCompetitionEncouragement();
                        _completionConfettiController.play();
                        setState(() {
                          _showCompletionCelebration = true;
                          _hasShownCompletionCelebration = true;
                          _isHifzCelebration = true;
                        });
                      }
                      return; // celebration dismiss handler performs navigation
                    }

                    if (qualityPassed && _observedActiveCompetitionSession) {
                      final encouragement = _takeCompetitionEncouragementEvent(
                        verifiedProgress.completedPages,
                      );
                      if (encouragement != null) {
                        await _showDetailedSessionSummary(
                          false,
                          fakeSession,
                          navigateAfterDismiss: false,
                        );
                        if (mounted) {
                          _showCompetitionEncouragement(
                            encouragement,
                            navigateToMushafAfterDismiss: true,
                          );
                        }
                        return;
                      }
                    }

                    // Non-qualifying path: existing summary with default navigation
                    if (mounted)
                      _showDetailedSessionSummary(false, fakeSession);
                  }

                  if (status == 'cancelled' && !_navigatingAway) {
                    _navigatingAway = true;
                    debugPrint(
                      'DEBUG_CANCEL: competition cancelled, navigating to Mushaf',
                    );
                    AppNotice.showGlobal(
                      const SnackBar(
                        content: Text('تم إلغاء الجلسة من قبل المساعد'),
                      ),
                    );
                    navigator.pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const MushafScreen()),
                      (route) => false,
                    );
                  }

                  final int assistantBoardIndex =
                      (data['currentBoardIndex'] as num?)?.toInt() ?? -1;
                  if (assistantBoardIndex >= 0) {
                    final assignmentChanged =
                        shouldSyncToSessionAssignmentIndex(
                          lastObservedIndex: _lastObservedSessionBoardIndex,
                          currentIndex: assistantBoardIndex,
                          failedIndex: _failedSessionBoardSyncIndex,
                        );
                    _lastObservedSessionBoardIndex = assistantBoardIndex;
                    if (assignmentChanged) {
                      _failedSessionBoardSyncIndex = null;
                      _syncToSessionBoardIndex(assistantBoardIndex);
                    }
                  }
                }
              });
        }
      } else {
        _sessionProvider = context.read<SessionProvider>();
        _sessionProvider!.addListener(_onSessionUpdated);
        if (widget.sessionId != null) {
          // Both roles need the committed segments for manual extras and grading.
          final currentUid =
              context.read<app_auth.AuthProvider>().user?.uid ?? '';
          _sessionProvider!.listenToSession(widget.sessionId!, currentUid);
        }
      }
    }

    QuranTextService.getPageText(_currentPage);

    if (widget.sessionMode &&
        widget.isAssistantMode &&
        !_isToolsPanelOpen &&
        !_showDrawingTools) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _highlightHintTimer = Timer(const Duration(seconds: 5), () {
          if (mounted) {
            setState(() => _showHighlightHint = false);
          }
        });
      });
    }
  }

  @override
  void didUpdateWidget(covariant BoardViewerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final readingPlanIdentityChanged =
        oldWidget.activePlan?.id != widget.activePlan?.id ||
        oldWidget.readingPlan?.id != widget.readingPlan?.id;
    final planInputsChanged =
        oldWidget.activePlan?.id != widget.activePlan?.id ||
        oldWidget.readingPlan?.id != widget.readingPlan?.id ||
        oldWidget.activePlan?.getCompletedPagesCount() !=
            widget.activePlan?.getCompletedPagesCount() ||
        oldWidget.readingPlan?.getCompletedPagesCount() !=
            widget.readingPlan?.getCompletedPagesCount();
    final contextualExtrasChanged = !setEquals(
      _contextualPlanExtraKeys(oldWidget.contextualPlanExtraBoards),
      _contextualPlanExtraKeys(widget.contextualPlanExtraBoards),
    );
    if (planInputsChanged) {
      _planProgressSnapshot = null;
      _localReadPlanProgressDelta = 0;
      _localReadPlanProgressId = null;
      _readingPlanAssignmentLoadGeneration++;
      _readingPlanAssignmentLoading = false;
      _readingPlanAssignmentLoadingId = null;
      _readingPlanAssignmentLoadingDate = null;
      _readingPlanAssignmentSnapshotLoaded = false;
      _readingPlanAssignmentSnapshotId = null;
      _readingPlanAssignmentSnapshotDate = null;
      _readingPlanRemainingAssignmentBoardKeys.clear();
      _readingPlanOverdueAssignmentBoardKeys.clear();
      _readingPlanTodayAssignmentBoardKeys.clear();
      _memorizationPlanAssignmentLoadGeneration++;
      _memorizationPlanAssignmentSnapshotLoaded = false;
      _memorizationPlanAssignmentSnapshotId = null;
      _memorizationPlanAssignmentSnapshotDate = null;
      _memorizationPlanScheduledBoardCount = null;
      _memorizationPlanScheduledBoardKeys.clear();
      _memorizationPlanAssignmentLoading = false;
      _memorizationPlanAssignmentLoadingId = null;
      _memorizationPlanAssignmentLoadingDate = null;
      if (readingPlanIdentityChanged) {
        _readingPlanNavigationSnapshotId = null;
        _readingPlanNavigationBoardsByPart.clear();
        _readingPlanCompletedBoardIdsByPart.clear();
        _readingPlanLocallyCompletedBoardKeys.clear();
        _readingPlanExtraBoardKeys.clear();
        _readingPlanLocallyNewCompletionBoardKeys.clear();
        _readingPlanExtraStorageKey = null;
        _readingPlanExtraStudentUid = null;
        _readingPlanExtraPlanId = null;
        _readingPlanExtraDateKey = null;
        _readingPlanLocalCompletionDate = null;
      }
    }
    if (oldWidget.mode != widget.mode || planInputsChanged) {
      _initializePlanProgressBadge();
      unawaited(_loadReadingPlanAssignmentProgress());
      unawaited(_loadMemorizationPlanAssignmentProgress());
    } else if (contextualExtrasChanged) {
      _initializePlanProgressBadge();
    }
  }

  void _onSessionUpdated() {
    if (!mounted) return;
    debugPrint(
      'DEBUG_SESSION: _onSessionUpdated() called, sessionMode=${widget.sessionMode}, isAssistantMode=${widget.isAssistantMode}',
    );
    if (widget.sessionMode && !widget.isAssistantMode) {
      final sessionProv = context.read<SessionProvider>();
      final session = sessionProv.activeSession;
      debugPrint('DEBUG_SESSION: session is null? ${session == null}');
      if (session != null && session.id == widget.sessionId) {
        debugPrint(
          'DEBUG_SESSION: session.status=${session.status}, _isEndingSession=$_isEndingSession',
        );
        // ط¥ط°ط§ طھظ… ط¥ظ†ظ‡ط§ط، ط§ظ„ط¬ظ„ط³ط© ظ…ظ† ظ‚ط¨ظ„ ط§ظ„ظ…ط³ط§ط¹ط¯
        if (session.status == SessionStatus.completed &&
            !_isEndingSession &&
            !_navigatingAway) {
          debugPrint(
            'DEBUG_SESSION: ENTERED completed handler, delegating to _handleNormalStudentSessionCompleted',
          );
          unawaited(_handleNormalStudentSessionCompleted(session));
          return;
        }

        // ط¥ط°ط§ طھظ… ط¥ظ„ط؛ط§ط،/ط¥ط؛ظ„ط§ظ‚ ط§ظ„ط¬ظ„ط³ط© ظ…ظ† ظ‚ط¨ظ„ ط§ظ„ظ…ط³ط§ط¹ط¯ ط¨ط¯ظˆظ† طھط³ظ…ظٹط¹
        if (session.status == SessionStatus.cancelled && !_navigatingAway) {
          _navigatingAway = true;
          debugPrint('DEBUG_CANCEL: session cancelled, navigating to Mushaf');
          AppNotice.show(
            context,
            const SnackBar(content: Text('تم اغلاق الجلسة من قبل المساعد')),
          );
          MushafScreen.navigateToMushaf(context);
          return;
        }

        // The session index is an assignment index, not a physical index into
        // the current part's browsing list.
        final assignmentIndex = session.currentBoardIndex;
        final assignmentChanged = shouldSyncToSessionAssignmentIndex(
          lastObservedIndex: _lastObservedSessionBoardIndex,
          currentIndex: assignmentIndex,
          failedIndex: _failedSessionBoardSyncIndex,
        );
        _lastObservedSessionBoardIndex = assignmentIndex;
        if (!assignmentChanged) return;

        _failedSessionBoardSyncIndex = null;
        _syncToSessionBoardIndex(assignmentIndex);
      }
    }
  }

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

  void _onPageChanged() {
    if (_pageController.page != null && _allBoards.isNotEmpty) {
      final boardIndex = _pageController.page!
          .toInt()
          .clamp(0, _allBoards.length - 1)
          .toInt();
      final board = _allBoards[boardIndex];
      final newPage = board.pageNumber ?? board.boardId;
      if (newPage != _currentPage) {
        _stopTadabburReading();
        final bool restartVoice = _voiceTrackingOn;
        if (!_usesNativeVoiceTracking) {
          if (restartVoice) _stopVoiceTracking();
          _resetDragVariables(clearMaxPosition: true);
        }
        setState(() {
          _currentIndex = boardIndex;
          _currentPage = newPage;
        });
        if (_usesNativeVoiceTracking) {
          _resetDragVariables(clearMaxPosition: true);
        } else if (restartVoice) {
          unawaited(_startVoiceTracking(announce: false));
        }
        QuranTextService.getPageText(_currentPage);
        // Update provider with current page number for mistake tracking
        context.read<EvaluationProvider>().setPageNumber(_currentPage);
      }
    }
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
          .listen((mistakes) {
            if (!mounted ||
                generation != _mistakeLoadGeneration ||
                _activeBoard.id != activeId ||
                _activeMistakeUid != boundUid) {
              return;
            }
            evalProv.updateLocalMistakesForBoard(boundUid, activeId, mistakes);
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
                  builder: _themedReaderDialog((ctx) => AlertDialog(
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
                  )),
                );
              }
            }
          }, onError: (Object e) {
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
          });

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
          }).catchError((Object error) {
            debugPrint('BOARD_EVALUATION_LOAD_ERROR: $error');
          });
    });
  }

  _AcceptedReadSnapshot _captureAcceptedReadSnapshot() {
    final board = _activeBoard;
    final authUid = context.read<app_auth.AuthProvider>().user?.uid;
    final studentUid = widget.studentUid ?? authUid ?? '';
    final competitionProvider = context.read<CompetitionProvider>();
    List<Competition> memberships = const [];
    if (authUid != null && studentUid == authUid) {
      competitionProvider.init(authUid);
      if (competitionProvider.hasUserCompetitionsSnapshot) {
        memberships = List.unmodifiable(competitionProvider.userCompetitions);
      }
    }
    String? selectedCycleId;
    for (final competition in memberships) {
      if (competition.id == widget.competitionId) {
        selectedCycleId = competition.cycleId;
        break;
      }
    }
    return _AcceptedReadSnapshot(
      board: board,
      page: board.pageNumber ?? _currentPage,
      boardDocId: board.id ?? widget.board?.id ?? '',
      studentUid: studentUid,
      signedInUid: authUid,
      competitionId: widget.competitionId,
      competitionStudentId: widget.studentUid,
      competitionCycleId: selectedCycleId,
      mode: widget.mode,
      isTilaawahMode: _isTilaawahMode,
      acceptedAt: DateTime.now(),
      memberships: memberships,
    );
  }

  Future<void> _incrementRead({
    int? elapsedSeconds,
    String? selectedPace,
    int? minRequiredTime,
    bool isVocalRead = false,
    _AcceptedReadSnapshot? acceptedSwipe,
  }) async {
    if (widget.mode == AppMode.freeReading && widget.routineTitle == null)
      return;
    final swipe = acceptedSwipe ?? _captureAcceptedReadSnapshot();
    final boardId = swipe.boardDocId;
    final uid = swipe.studentUid;
    if (!mounted || boardId.isEmpty || uid.isEmpty) return;
    if (!widget.sessionMode &&
        (swipe.signedInUid == null ||
            context.read<app_auth.AuthProvider>().user?.uid !=
                swipe.signedInUid)) {
      return;
    }

    final delta = ReadingCountDelta.compute(
      isTilaawahMode: swipe.isTilaawahMode,
      isVocalRead: isVocalRead,
    );

    setState(() {
      if (!widget.sessionMode) {
        _readCount += delta.readCount;
        _vocalReadCount += delta.vocalReadCount;
        _silentReadCount += delta.silentReadCount;
        _tilaawahReadCount += delta.tilaawahReadCount;
        _tilaawahVoiceCount += delta.tilaawahVoiceCount;
      }
      _showReadFlash = true;
      _isVocalReadFlash = isVocalRead;
    });

    if (!widget.sessionMode) {
      final competitionProvider = context.read<CompetitionProvider>();
      final membershipsAtSwipe = swipe.memberships;

      final plan = _planForProgressBadge;
      final isReadingPlanPage =
          plan?.planType == 'reading' && _planContainsBoard(plan!, swipe.board);
      final isStillOnAcceptedBoard = _activeBoard.id == swipe.boardDocId;
      final mustReconcileReadPlan =
          isReadingPlanPage &&
          (!_activePageReadDataLoaded || !isStillOnAcceptedBoard);
      var refreshPlanOnSuccess = mustReconcileReadPlan;
      if (isReadingPlanPage &&
          !mustReconcileReadPlan &&
          isStillOnAcceptedBoard) {
        // The page has just been accepted. Update the visible count now; the
        // Firestore write below persists the evidence in the background.
        refreshPlanOnSuccess = _recordLocalReadingPlanCompletion();
      }
      final readCountWrite = context
          .read<EvaluationProvider>()
          .incrementReadCount(
            studentUid: uid,
            boardDocId: boardId,
            signedInUid: swipe.signedInUid,
            pageNumber: swipe.page,
            elapsedSeconds: elapsedSeconds,
            selectedPace: selectedPace,
            minRequiredTime: minRequiredTime,
            isVocalRead: isVocalRead,
            isTilaawahMode: swipe.isTilaawahMode,
          );
      if (isReadingPlanPage) {
        // Wait for durable acceptance before checking for queued swipes.
        final barrier = readCountWrite.then<void>(
          (_) {},
          onError: (Object _) {},
        );
        _pendingReadingPlanWrite = Future.wait<void>([
          _pendingReadingPlanWrite,
          barrier,
        ]).then((_) {});
      }
      unawaited(
        _persistAcceptedReadCount(
          readCountWrite,
          swipe: swipe,
          planId: isReadingPlanPage ? plan.id : null,
          refreshPlanOnSuccess: refreshPlanOnSuccess,
        ),
      );
      // Credit an accepted competition reading independently of the
      // evaluation-counter write. Keep the selected competition serialized
      // for refresh; other eligible competitions remain background work.
      _pendingCompetitionProgressWrite = _pendingCompetitionProgressWrite
          .then((_) async {
            await _applyAcceptedReadToCompetitions(
              provider: competitionProvider,
              membershipsAtSwipe: membershipsAtSwipe,
              studentUid: uid,
              signedInUid: swipe.signedInUid,
              page: swipe.page,
              acceptedAt: swipe.acceptedAt,
              isVocalRead: isVocalRead,
              competitionId: swipe.competitionId,
              competitionStudentId: swipe.competitionStudentId,
              competitionCycleId: swipe.competitionCycleId,
              mode: swipe.mode,
              voiceTimingAttempt: kDebugMode
                  ? _voiceEndTimingAttempts[swipe]
                  : null,
              includeCurrentCompetition: true,
              includeOtherCompetitions: false,
            );
          })
          .catchError((Object error, StackTrace stackTrace) {
            debugPrint('Competition approval queue failed: $error');
          });
      unawaited(_pendingCompetitionProgressWrite);
      unawaited(
        _applyAcceptedReadToCompetitions(
          provider: competitionProvider,
          membershipsAtSwipe: membershipsAtSwipe,
          studentUid: uid,
          signedInUid: swipe.signedInUid,
          page: swipe.page,
          acceptedAt: swipe.acceptedAt,
          isVocalRead: isVocalRead,
          competitionId: swipe.competitionId,
          competitionStudentId: swipe.competitionStudentId,
          competitionCycleId: swipe.competitionCycleId,
          mode: swipe.mode,
          voiceTimingAttempt: kDebugMode
              ? _voiceEndTimingAttempts[swipe]
              : null,
          includeCurrentCompetition: false,
          includeOtherCompetitions: true,
        ),
      );
    }

    _readFlashTimer?.cancel();
    _readFlashTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _showReadFlash = false);
    });
  }

  Future<void> _applyAcceptedReadToCompetitions({
    required CompetitionProvider provider,
    required List<Competition> membershipsAtSwipe,
    required String studentUid,
    required String? signedInUid,
    required int page,
    required DateTime acceptedAt,
    required bool isVocalRead,
    required String? competitionId,
    required String? competitionStudentId,
    required String? competitionCycleId,
    required AppMode? mode,
    bool includeCurrentCompetition = true,
    bool includeOtherCompetitions = true,
    int? voiceTimingAttempt,
  }) async {
    var reviewNoticeShown = false;
    void reportProgressReview(Object error) {
      if (reviewNoticeShown ||
          !mounted ||
          !isCompetitionProgressReviewRequired(error)) {
        return;
      }
      reviewNoticeShown = true;
      AppNotice.show(
        context,
        const SnackBar(
          content: Text('تعذر احتساب تقدم المنافسة حتى مراجعة سجل الدورة.'),
        ),
      );
    }

    if (includeCurrentCompetition &&
        competitionId != null &&
        competitionStudentId != null &&
        mode == AppMode.compReading) {
      try {
        final encouragementBootstrap = _competitionEncouragementBootstrap;
        if (encouragementBootstrap != null) await encouragementBootstrap;
        if (kDebugMode && voiceTimingAttempt != null) {
          _logVoiceEndTiming(voiceTimingAttempt, 'approval call start');
        }
        final result = await provider.updateSelfReadingProgress(
          competitionId: competitionId,
          studentId: competitionStudentId,
          page: page,
          isVocalRead: isVocalRead,
          acceptedAt: acceptedAt,
          expectedCycleId: competitionCycleId,
        );
        if (kDebugMode && voiceTimingAttempt != null) {
          _logVoiceEndTiming(voiceTimingAttempt, 'callable returned');
        }
        if (mounted) _setCompetitionProgressPercent(result.newPercent);
        final totalPages = _competitionEncouragementTotalPages;
        if (mounted && totalPages != null && result.newPercent > 0) {
          final completedPages = (result.newPercent * totalPages / 100).round();
          final encouragement = _takeCompetitionEncouragementEvent(
            completedPages,
          );
          if (encouragement != null) {
            _showCompetitionEncouragement(encouragement);
          }
        }
        if (result.didBecomeComplete &&
            !_hasShownCompletionCelebration &&
            mounted) {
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
          if (kDebugMode && voiceTimingAttempt != null) {
            _logVoiceEndTiming(voiceTimingAttempt, 'celebration shown');
          }
        }
      } catch (error) {
        reportProgressReview(error);
        debugPrint('Could not credit accepted swipe to $competitionId: $error');
      }
    }

    if (kDebugMode) {
      debugPrint(
        'COMP_CREDIT start uid=$studentUid signedIn=$signedInUid page=$page memberships=${membershipsAtSwipe.length} competitionId=$competitionId',
      );
      for (final c in membershipsAtSwipe) {
        debugPrint(
          'COMP_CREDIT candidate ${c.id} type=${c.type} status=${c.status} renewing=${c.isRenewing} '
          'inWindow=${!acceptedAt.isBefore(c.startDate) && !acceptedAt.isAfter(c.endDate)} '
          'member=${c.participants.contains(studentUid)} range=${c.startPage}-${c.endPage} '
          'eligible=${c.acceptsRecitationSwipe(studentUid: studentUid, page: page, at: acceptedAt)}',
        );
      }
    }
    if (!includeOtherCompetitions) return;
    if (studentUid.isEmpty || studentUid != signedInUid) return;
    final eligible = membershipsAtSwipe
        .where(
          (competition) =>
              competition.id != competitionId &&
              competition.acceptsRecitationSwipe(
                studentUid: studentUid,
                page: page,
                at: acceptedAt,
              ),
        )
        .toList(growable: false);

    // Keep writes sequential. Each eligible competition causes one progress
    // read and one bounded self-progress update; we never scan other users
    // or participant rosters here.
    for (final competition in eligible) {
      try {
        if (kDebugMode && voiceTimingAttempt != null) {
          _logVoiceEndTiming(voiceTimingAttempt, 'approval call start');
        }
        final diagResult = await provider.updateSelfReadingProgress(
          competitionId: competition.id,
          studentId: studentUid,
          page: page,
          isVocalRead: isVocalRead,
          acceptedAt: acceptedAt,
          expectedCycleId: competition.cycleId,
        );
        if (kDebugMode) {
          debugPrint(
            'COMP_CREDIT credited ${competition.id} result=$diagResult',
          );
        }
        if (kDebugMode && voiceTimingAttempt != null) {
          _logVoiceEndTiming(voiceTimingAttempt, 'callable returned');
        }
      } catch (error) {
        // A single stale/ended competition must not prevent credit in the
        // remaining active competitions or interrupt the reading flow.
        reportProgressReview(error);
        debugPrint(
          'Could not credit accepted swipe to ${competition.id}: $error',
        );
      }
    }
  }

  Future<void> _persistAcceptedReadCount(
    Future<SwipeWriteResult> write, {
    required _AcceptedReadSnapshot swipe,
    required String? planId,
    required bool refreshPlanOnSuccess,
  }) async {
    final evaluations = context.read<EvaluationProvider>();
    bool samePlan() =>
        mounted &&
        planId != null &&
        _planForProgressBadge?.id == planId &&
        context.read<app_auth.AuthProvider>().user?.uid == swipe.signedInUid &&
        (widget.studentUid ?? swipe.signedInUid) == swipe.studentUid;

    final SwipeWriteResult result;
    try {
      result = await write;
    } catch (error) {
      debugPrint('BoardViewerScreen: failed to save accepted read: $error');
      if (samePlan()) {
        _localReadPlanProgressDelta = 0;
        if (_activeBoard.id == swipe.boardDocId) {
          _activePageLastReadAt = null;
          _activePageHasReadEvidence = false;
          _activePageReadWasAcceptedLocally = false;
        }
        await _refreshPlanProgressFromStore();
      }
      return;
    }
    if (!refreshPlanOnSuccess || !samePlan()) return;
    _cancelPlanSwipeListener?.call();
    if (result == SwipeWriteResult.committed &&
        !evaluations.hasPendingSwipesFor(swipe.studentUid)) {
      await _refreshPlanProgressFromStore(expectedPlanId: planId);
      return;
    }

    // Keep the local badge (including the last overdue page) until all
    // swipes for this student have left the queue, even across retries.
    setState(_initializePlanProgressBadge);
    void reconcile() {
      if (samePlan() && evaluations.hasPendingSwipesFor(swipe.studentUid)) {
        return;
      }
      _cancelPlanSwipeListener?.call();
      if (samePlan()) {
        unawaited(_refreshPlanProgressFromStore(expectedPlanId: planId));
      }
    }
    evaluations.addListener(reconcile);
    _cancelPlanSwipeListener = () {
      evaluations.removeListener(reconcile);
      _cancelPlanSwipeListener = null;
    };
    reconcile();
  }

  Timer? _countdownTimer;

  double _lastScreenHeight = 800.0;
  // The green line follows the tracked position itself. The resume hand has a
  // separate offset because it belongs below the line, not below the final
  // Quran text.
  // Keep the user's touch point below the tracking line. This is the original
  // visual relationship: the line is drawn 35px above the fingertip.
  static const double _greenLineFingerOffsetPx = 35.0;
  // Give the line a small completion runway below the final Quran line. This
  // extends only the bottom limit; it does not shift the line during reading.
  static const double _greenLineBottomExtensionPx = 20.0;
  // The resume hand is anchored by the fingertip: keep the tip just below the
  // lower edge of the green line so it never covers the current Quran line.
  static const double _resumeHandTipGapPx = 20.0;
  static const double _resumeHandGlyphTopInsetPx = 3.0;
  static const double _planProgressBadgeHorizontalOffsetPx = 64.0;
  int _speedViolationCount = 0;
  DateTime? _lastViolationTime;
  // Voice silence: after a pause in speech the countdown stops, as it does when
  // a finger lifts, and resumes from the same point once speech returns.
  final VoiceSilenceDetector _voiceSilence = VoiceSilenceDetector();
  bool _voiceCountdownPaused = false;
  String _accumulatedRecognizedWords = '';
  int _activePointers = 0;

  bool get _hasReachedBottom {
    if (_maxYReached == null) return false;
    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, hHeight) = _getPageBounds(pageNum);
    final double boardBottom = hTop + hHeight;
    final double trackingBottom =
        boardBottom + ((_greenLineBottomExtensionPx / _lastScreenHeight) * 100);

    // حساب موقع الخط الأخضر الفعلي بالنسبة لموضع الإصبع
    final double greenLineY =
        _maxYReached! - ((_greenLineFingerOffsetPx / _lastScreenHeight) * 100);
    // السماح بنسبة تفاوت 1% فقط (حوالي 8 بكسل)
    return greenLineY >= (trackingBottom - 1.0);
  }

  void _resetDragVariables({
    bool clearMaxPosition = false,
    bool stopManualSpeech = true,
  }) {
    final nativeVoice = _usesNativeVoiceTracking;
    if (!nativeVoice && stopManualSpeech && !widget.isAssistantMode) {
      _speechService.stopListening();
    }
    _countdownTimer?.cancel();
    setState(() {
      _fingerYPercentage = null;
      _minYReached = null;
      _maxYReached = null;
      _dragStartX = null;
      _dragEndX = null;
      _dragStartTimestamp = null;
      _accumulatedMs = 0;
      _remainingSeconds = 0;
      _lastInstantCheckTime = null;
      _lastInstantProgress = null;
      _speedViolationCount = 0;
      _accumulatedRecognizedWords = '';
      _showFingerIndicator = false;
      _touchStartMinY = null;
      _educationalMessage = null;
      _educationalMessageY = null;
      _voiceCountdownPaused = false;
      if (clearMaxPosition || nativeVoice) {
        _lastMaxPosition = null;
      }
    });
    _voiceSilence.reset();
    if (nativeVoice) unawaited(_restartNativeVoiceAttempt());
  }

  DateTime? _lastInstantCheckTime;
  double? _lastInstantProgress;

  bool get _isKahfRoutine =>
      widget.routineTitle != null &&
      (widget.routineTitle!.contains('الكهف') ||
          widget.routineTitle!.contains('الجمعة'));

  int _getRequiredSecondsForActiveBoard([RecitationPace? pace]) {
    final effectivePace = pace ?? _selectedPace;
    final pageNum = _activeBoard.pageNumber ?? _activeBoard.boardId;
    final base = effectivePace.getDurationSec(pageNum);
    if (_isKahfRoutine && pageNum == 293) {
      return (base * 0.35).round().clamp(10, base);
    }
    return base;
  }

  void _startOrResumeTimer() {
    if (_countdownTimer != null && _countdownTimer!.isActive) return;

    final int requiredSeconds = _getRequiredSecondsForActiveBoard();
    _countdownTimer = Timer.periodic(const Duration(milliseconds: 100), (
      timer,
    ) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      int currentElapsedMs = _accumulatedMs;
      if (_dragStartTimestamp != null) {
        currentElapsedMs += DateTime.now()
            .difference(_dragStartTimestamp!)
            .inMilliseconds;
      }

      final int elapsedSec = currentElapsedMs ~/ 1000;
      final int newRemaining = requiredSeconds - elapsedSec;

      if (newRemaining != _remainingSeconds) {
        setState(() {
          _remainingSeconds = newRemaining;
          if (_remainingSeconds <= 0) {
            _remainingSeconds = 0;
            timer.cancel();
          }
        });
      } else if (newRemaining <= 0) {
        timer.cancel();
      }
    });
  }

  // Get precise bounding box for page text area to skip headers
  (double, double) _getPageBounds(int? pageNum) {
    if (pageNum == null) return (8.0, 84.0);

    if (pageNum == 293) {
      if (_isKahfRoutine) {
        return (62.0, 30.0);
      }
      return (8.0, 84.0);
    }

    if (pageNum == 1)
      return (30.0, 48.0); // الفاتحة (تم زيادة الطول ليصل لآخر سطر)
    if (pageNum == 2) return (25.0, 52.0); // أول البقرة

    // الصفحات التي تبدأ بترويسة اسم سورة أعلى الصفحة مباشرة
    const List<int> surahStartPages = [
      50,
      77,
      106,
      128,
      151,
      177,
      187,
      208,
      221,
      235,
      249,
      255,
      262,
      267,
      282,
      305,
      312,
      322,
      332,
      342,
      350,
      359,
      367,
      377,
      385,
      396,
      404,
      411,
      415,
      418,
      428,
      434,
      440,
      446,
      453,
      458,
      467,
      477,
      483,
      489,
      496,
      499,
      502,
      507,
      511,
      515,
      518,
      520,
      523,
      526,
      528,
      531,
      534,
      537,
      542,
      545,
      549,
      551,
      553,
      554,
      556,
      558,
      560,
      562,
      564,
      566,
      568,
      570,
      572,
      574,
      575,
      577,
      578,
      580,
      582,
      583,
      585,
      586,
      587,
      589,
      590,
      591,
      593,
      594,
      595,
      596,
      597,
      598,
      599,
      600,
      601,
      602,
      603,
      604,
    ];

    if (surahStartPages.contains(pageNum)) {
      return (15.5, 76.5); // تخطي الترويسة العلوية للبدء من السطر الأول الفعلي
    }

    return (8.0, 84.0); // الصفحات العادية
  }

  void _handleFingerTrackerStart(
    Offset localPosition,
    BoxConstraints constraints, {
    bool voiceDriven = false,
  }) {
    _lastTrackerConstraints = constraints;
    // A new read (no line on screen) starts fresh after a speed violation.
    if (_fingerYPercentage == null) _isSpeedViolated = false;
    if (_showDrawingTools ||
        widget.isAssistantMode ||
        _isSpeedViolated ||
        widget.sessionMode)
      return;
    _educationalMessageTimer?.cancel();
    _educationalMessage = null;
    final yPercent = (localPosition.dy / constraints.maxHeight) * 100;
    final xPercent = (localPosition.dx / constraints.maxWidth) * 100;

    final double hLeft = _activeBoard.activeHLeft;
    final double hWidth = _activeBoard.activeHWidth;

    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, hHeight) = _getPageBounds(pageNum);

    // Expanded flexible starting touch zone: from the right edge inward to the middle (48%) of active page width,
    // with a safe inward margin (6px) to avoid accidental Android/iOS system back gestures.
    final bool isTrackingTouchArea =
        xPercent >= (hLeft + hWidth * 0.48) &&
        (localPosition.dx < constraints.maxWidth - 6);
    final bool isTopRegion =
        (yPercent <= (hTop + hHeight * 0.50)) &&
        (hTop <= 45.0 || yPercent >= (hTop - 5.0));

    final bool isResumeTarget =
        _lastMaxPosition != null &&
        (localPosition.dy - (constraints.maxHeight * (_lastMaxPosition! / 100)))
                .abs() <=
            18;

    final bool isNewSwipe = _fingerYPercentage == null;

    setState(() {
      if (isNewSwipe) {
        if (isTrackingTouchArea && (isTopRegion || isResumeTarget)) {
          final double clampedY = yPercent.clamp(hTop, hTop + hHeight);
          final double startY = _lastMaxPosition != null
              ? math.max(clampedY, _lastMaxPosition!)
              : clampedY;
          _fingerYPercentage = startY;
          _minYReached = startY;
          _maxYReached = startY;
          _showFingerIndicator = false;
          _touchStartMinY = startY;
          _dragStartX = xPercent;
          _dragEndX = xPercent;

          // ابدأ المؤقت فقط إذا تجاوز الإصبع نقطة البداية الفعلية للآيات (Snap to text logic)
          if (yPercent > hTop || voiceDriven) {
            _dragStartTimestamp = DateTime.now();
            _voiceCountdownPaused = false;
            final requiredSeconds = _getRequiredSecondsForActiveBoard();
            _accumulatedMs = voiceDriven
                ? _voiceTracker!.initialRecognitionElapsedMs(
                    elapsedMs: _voiceClock.elapsedMilliseconds,
                    requiredSeconds: requiredSeconds,
                  )
                : 0;
            _remainingSeconds = requiredSeconds;
            _startOrResumeTimer();
          }
        }
      } else {
        if (_lastMaxPosition != null) {
          if (_touchStartMinY == null || _lastMaxPosition! > _touchStartMinY!) {
            _touchStartMinY = _lastMaxPosition;
          }
          if (_maxYReached == null || _lastMaxPosition! > _maxYReached!) {
            _maxYReached = _lastMaxPosition;
          }
        }
        _lastInstantCheckTime = null;
        _lastInstantProgress = null;
        _showFingerIndicator = false;
        if (_dragStartTimestamp == null && yPercent > hTop) {
          _dragStartTimestamp = DateTime.now();
          _voiceCountdownPaused = false;
          _startOrResumeTimer();
        }
        _updateTrackerPosition(xPercent, yPercent, constraints);
      }
    });

    if (!_usesNativeVoiceTracking &&
        !widget.isAssistantMode &&
        _dragStartTimestamp != null &&
        _isMicEnabled) {
      _speechService.startListening();
      if (isNewSwipe) {
        _accumulatedRecognizedWords = '';
      }
    }
  }

  void _handleFingerTrackerUpdate(
    Offset localPosition,
    BoxConstraints constraints, {
    bool voiceDriven = false,
  }) {
    _lastTrackerConstraints = constraints;
    if (_showDrawingTools ||
        widget.isAssistantMode ||
        _isSpeedViolated ||
        widget.sessionMode)
      return;
    final yPercent = (localPosition.dy / constraints.maxHeight) * 100;
    final xPercent = (localPosition.dx / constraints.maxWidth) * 100;

    final double hLeft = _activeBoard.activeHLeft;
    final double hWidth = _activeBoard.activeHWidth;

    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, hHeight) = _getPageBounds(pageNum);

    // Expanded flexible tracking touch zone: right 48% of active page width with safe margin
    final bool isTrackingTouchArea =
        xPercent >= (hLeft + hWidth * 0.48) &&
        (localPosition.dx < constraints.maxWidth - 6);
    final bool isTopRegion =
        (yPercent <= (hTop + hHeight * 0.50)) &&
        (hTop <= 45.0 || yPercent >= (hTop - 5.0));

    final bool isResumeTarget =
        _lastMaxPosition != null &&
        (localPosition.dy - (constraints.maxHeight * (_lastMaxPosition! / 100)))
                .abs() <=
            18;

    if (_fingerYPercentage != null) {
      // Throttle rapid updates to prevent flickering
      if ((_fingerYPercentage! - yPercent).abs() < 0.3) return;
    }

    setState(() {
      if (_fingerYPercentage != null) {
        if (_dragStartTimestamp == null &&
            yPercent > hTop &&
            !_voiceCountdownPaused) {
          _dragStartTimestamp = DateTime.now();
          // Free reading and voice tracking resume a paused countdown from the
          // same point: a touch does not end a voice read. Other modes start a
          // fresh countdown on a new drag, as before.
          if (!_voiceTrackingOn &&
              shouldClearFingerTrackerOnRelease(
                mode: widget.mode,
                routineTitle: widget.routineTitle,
              )) {
            _accumulatedMs = 0;
            _remainingSeconds = _getRequiredSecondsForActiveBoard();
          }
          _startOrResumeTimer();
          if (!_usesNativeVoiceTracking &&
              !widget.isAssistantMode &&
              _isMicEnabled) {
            _speechService.startListening();
          }
        }
        _updateTrackerPosition(
          xPercent,
          yPercent,
          constraints,
          voiceDriven: voiceDriven,
        );
      } else if (isTrackingTouchArea && (isTopRegion || isResumeTarget)) {
        final double clampedY = yPercent.clamp(hTop, hTop + hHeight);
        final double startY = _lastMaxPosition != null
            ? math.max(clampedY, _lastMaxPosition!)
            : clampedY;
        _fingerYPercentage = startY;
        _minYReached = startY;
        _maxYReached = startY;
        _lastInstantCheckTime = null;
        _lastInstantProgress = null;
        _showFingerIndicator = false;
        _dragStartX = xPercent;
        _dragEndX = xPercent;

        if (yPercent > hTop) {
          _dragStartTimestamp = DateTime.now();
          _accumulatedMs = 0;
          _remainingSeconds = _getRequiredSecondsForActiveBoard();
          _startOrResumeTimer();
          if (!_usesNativeVoiceTracking &&
              !widget.isAssistantMode &&
              _isMicEnabled) {
            _speechService.startListening();
          }
        }
      }
    });
  }

  void _updateTrackerPosition(
    double xPercent,
    double targetY,
    BoxConstraints constraints, {
    bool voiceDriven = false,
  }) {
    _lastScreenHeight = constraints.maxHeight;
    final int requiredSeconds = _getRequiredSecondsForActiveBoard();
    int currentElapsedMs = _accumulatedMs;
    if (_dragStartTimestamp != null) {
      currentElapsedMs += DateTime.now()
          .difference(_dragStartTimestamp!)
          .inMilliseconds;
    }

    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, hHeight) = _getPageBounds(pageNum);
    final double boardBottom = hTop + hHeight;
    final double trackingBottom =
        boardBottom +
        ((_greenLineBottomExtensionPx / constraints.maxHeight) * 100);

    // السماح للخط الأخضر بمتابعة السحب 20 بكسل أسفل السطر الأخير فقط.
    final double greenLineOffsetPercent =
        (_greenLineFingerOffsetPx / constraints.maxHeight) * 100;
    final double clampedY = targetY.clamp(
      hTop,
      trackingBottom + greenLineOffsetPercent,
    );
    _fingerYPercentage = _lastMaxPosition != null
        ? math.max(clampedY, _lastMaxPosition!)
        : clampedY;
    if (_lastMaxPosition == null || _fingerYPercentage! > _lastMaxPosition!) {
      _lastMaxPosition = _fingerYPercentage;
      // A finger that moves the line is reading, so it is not a silence.
      if (_voiceTrackingOn && !voiceDriven) _noteVoiceSpeech();
    }
    _dragEndX = xPercent;

    if (_maxYReached == null || clampedY > _maxYReached!)
      _maxYReached = clampedY;

    // نظام ساهر اللحظي والتراكمي
    if (_minYReached != null &&
        hHeight > 0 &&
        !(voiceDriven && _voiceCountdownPaused)) {
      final double sweptDistance =
          clampedY - (_touchStartMinY ?? _minYReached!);
      if (sweptDistance > 0) {
        final voiceTracker = voiceDriven ? _voiceTracker : null;
        final double progress =
            voiceTracker?.confirmedProgress ??
            (sweptDistance / hHeight).clamp(0.0, 1.0);

        final settings = context.read<AppConfigProvider>().settings;
        final double safeZone = settings.speedSafeZonePercent / 100.0;

        // منطقة الأمان: لا تحسب السرعة إذا كنا في منطقة الأمان
        if (progress <= safeZone) {
          final now = DateTime.now();
          _lastInstantCheckTime = now;
          _lastInstantProgress = progress;
          return;
        }

        final double expectedMs = (requiredSeconds * 1000.0) * progress;
        final double baseGrace = settings.speedBaseGraceSeconds * 1000.0;
        final double calculatedGrace =
            baseGrace * (130.0 / (_cachedWordCount > 0 ? _cachedWordCount : 1));
        final double graceMs = calculatedGrace.clamp(baseGrace, 15000.0);

        // 1. الفحص التراكمي (متوسط السرعة منذ البداية)
        // نضيف وقت منطقة الأمان إلى فترة السماح التراكمية، حتى لا يُعاقب الطالب إذا تخطى منطقة الأمان بسرعة
        final double safeZoneAllowanceMs =
            (requiredSeconds * 1000.0) * safeZone;
        // Voice moves get a latency allowance, because recognition arrives in bursts.
        final double latencyAllowanceMs = voiceDriven
            ? _voiceLatencyAllowanceMs
            : 0.0;
        if (expectedMs - currentElapsedMs >
            (graceMs + safeZoneAllowanceMs + latencyAllowanceMs)) {
          _handleSpeedViolation();
          return;
        }

        // 2. الفحص اللحظي (لمنع السحب السريع المفاجئ حتى لو انتهى الوقت)
        // Voice moves skip it: recognition bursts are latency, not fast reading.
        if (voiceDriven) return;
        final now = DateTime.now();
        if (_lastInstantCheckTime == null) {
          _lastInstantCheckTime = now;
          _lastInstantProgress = progress;
        } else {
          final int deltaMs = now
              .difference(_lastInstantCheckTime!)
              .inMilliseconds;
          if (deltaMs > 200) {
            final double deltaProgress = progress - _lastInstantProgress!;
            if (deltaProgress > 0) {
              final double instantExpectedMs =
                  (requiredSeconds * 1000.0) * deltaProgress;
              if (instantExpectedMs - deltaMs > graceMs) {
                _handleSpeedViolation();
                return;
              }
            }
            _lastInstantCheckTime = now;
            _lastInstantProgress = progress;
          }
        }
      }
    }
  }

  static const List<String> _educationalMessages = [
    'لَا تُحَرِّكْ بِهِ لِسَانَكَ لِتَعْجَلَ بِهِ • أنت تقرأ كلام الله فجود حروفه واستشعر معانيه...',
    'الله يوصيك «وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا» • فالتزم وصية ربك واستمتع بتلاوة كلامه...',
    'وَرَتَّلْنَاهُ تَرْتِيلًا • أعد المحاولة بهدوء وطمأنينة لتنال الأجر والبركة كاملاً.',
  ];

  void _handleSpeedViolation() {
    if (widget.mode == AppMode.freeReading && widget.routineTitle == null)
      return;
    final now = DateTime.now();
    if (_lastViolationTime != null &&
        now.difference(_lastViolationTime!).inSeconds < 2) {
      return; // Ignore violations during the 2-second cooldown period
    }

    _lastViolationTime = now;
    _speedViolationCount++;
    if (kDebugMode) {
      final int maxViolations = context
          .read<AppConfigProvider>()
          .settings
          .speedViolationMaxCount;
      _voiceDiag?.onSpeedViolation(
        DateTime.now(),
        count: _speedViolationCount,
        max: maxViolations,
        reset: _speedViolationCount >= maxViolations,
      );
    }

    if (_speedViolationCount >=
        context.read<AppConfigProvider>().settings.speedViolationMaxCount) {
      _isSpeedViolated = true;
      final savedY = _educationalMessageY = _fingerYPercentage;
      _resetDragVariables(clearMaxPosition: true);
      if (!_usesNativeVoiceTracking) {
        _speechService.stopListening();
      }
      _speedViolationCount = 0;

      setState(() {
        _educationalMessage = _educationalMessages[2];
        _educationalMessageY = savedY;
      });
      _educationalMessageTimer?.cancel();
      _educationalMessageTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _educationalMessage = null);
      });

      AppNotice.show(
        context,
        const SnackBar(
          content: Text(
            "مخالفة سرعة، تم إعادتك إلى خط البداية",
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 3),
        ),
      );
    } else {
      setState(() {
        _educationalMessage = _educationalMessages[_speedViolationCount - 1];
        _educationalMessageY = _fingerYPercentage;
      });
      _educationalMessageTimer?.cancel();
      _educationalMessageTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _educationalMessage = null);
      });

      AppNotice.show(
        context,
        SnackBar(
          content: Text(
            "تحذير تجاوز سرعة (إنذار $_speedViolationCount من 3)، بطّئ من سرعتك",
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          backgroundColor: Colors.yellowAccent,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  /// Pauses the countdown while tracking stops: a finger lifts in free reading,
  /// or the reader goes silent in voice tracking. The time already counted is
  /// kept, so the countdown resumes from the same point.
  void _pauseTrackingCountdown() {
    _countdownTimer?.cancel();
    if (!mounted || _dragStartTimestamp == null) return;
    setState(() {
      _accumulatedMs += DateTime.now()
          .difference(_dragStartTimestamp!)
          .inMilliseconds;
      _dragStartTimestamp = null;
    });
  }

  /// Speech ends a silence. A countdown paused by silence resumes from the same
  /// point, without a reset.
  void _noteVoiceSpeech() {
    _voiceSilence.heard(DateTime.now());
    if (_voiceCountdownPaused) _resumeVoiceCountdown();
  }

  /// Pauses the countdown once the reader has been silent for the pause length.
  void _checkVoiceSilence() {
    if (_dragStartTimestamp == null) return;
    if (!_voiceSilence.isSilentAt(DateTime.now())) return;
    _voiceCountdownPaused = true;
    if (kDebugMode) debugPrint('VOICE countdown paused: reader is silent');
    _pauseTrackingCountdown();
  }

  void _resumeVoiceCountdown() {
    _voiceCountdownPaused = false;
    if (kDebugMode) debugPrint('VOICE countdown resumed: reader speaks');
    if (!mounted || _dragStartTimestamp != null) return;
    setState(() {
      _dragStartTimestamp = DateTime.now();
    });
    _startOrResumeTimer();
  }

  Future<void> _handleFingerTrackerEnd({bool traceVoiceEnd = false}) async {
    if (_showDrawingTools || widget.isAssistantMode) return;
    final nativeVoice = _usesNativeVoiceTracking;
    if (nativeVoice && (!_syncNativeVoiceScope() || _voiceFinishing)) return;
    if (!shouldClearFingerTrackerOnRelease(
      mode: widget.mode,
      routineTitle: widget.routineTitle,
    )) {
      // Free reading keeps the line. Its countdown runs only while voice
      // tracking is on, so a release that leaves tracking off pauses it.
      if (!_voiceTrackingOn) _pauseTrackingCountdown();
      return;
    }

    // إعادة تعيين المخالفة لتبدأ من جديد بشكل طبيعي
    _isSpeedViolated = false;
    _voiceCountdownPaused = false;

    setState(() {
      if (_dragStartTimestamp != null) {
        _accumulatedMs += DateTime.now()
            .difference(_dragStartTimestamp!)
            .inMilliseconds;
        _dragStartTimestamp = null;
        if (!nativeVoice && !widget.isAssistantMode) {
          _speechService.allowAutoRestart = false;
        }
      }
    });

    final voiceTimingAttempt = kDebugMode && nativeVoice && traceVoiceEnd
        ? _voiceAttempt
        : null;
    if (kDebugMode && voiceTimingAttempt != null) {
      _logVoiceEndTiming(voiceTimingAttempt, 'approval start');
    }

    final double hLeft = _activeBoard.activeHLeft;
    final double hWidth = _activeBoard.activeHWidth;

    final int? pageNum = _activeBoard.pageNumber;
    final (hTop, hHeight) = _getPageBounds(pageNum);
    final double boardBottom = hTop + hHeight;
    final double trackingBottom =
        boardBottom + ((_greenLineBottomExtensionPx / _lastScreenHeight) * 100);

    if (_minYReached != null &&
        _maxYReached != null &&
        _dragStartX != null &&
        _dragEndX != null) {
      final double sweptStart = _minYReached!;
      final double sweptEnd = _maxYReached!;
      final int elapsedSeconds = _accumulatedMs ~/ 1000;
      final int requiredSeconds = _getRequiredSecondsForActiveBoard();

      final bool startedAtTopRight =
          (sweptStart <= (hTop + hHeight * 0.40) ||
              (hTop <= 35.0 && sweptStart <= 35.0)) &&
          (_dragStartX! >= (hLeft + hWidth * 0.65));
      final double greenLineY =
          sweptEnd - ((_greenLineFingerOffsetPx / _lastScreenHeight) * 100);
      final bool endedAtBottomRight = greenLineY >= (trackingBottom - 1.0);
      debugPrint(
        'END check: startedTopRight=$startedAtTopRight endedBottom=$endedAtBottomRight remaining=$_remainingSeconds locked=$_isSpeedViolated',
      );

      if (startedAtTopRight && endedAtBottomRight) {
        // Finishing early is judged once, at the end, with the same grace as a
        // drag. It rejects this attempt at once: no warnings and no lock.
        final settings = context.read<AppConfigProvider>().settings;
        final double baseGrace = settings.speedBaseGraceSeconds * 1000.0;
        final double requiredMs = requiredSeconds * 1000.0;
        final double endGraceMs = earlyFinishGraceMs(
          baseGraceMs: baseGrace,
          requiredMs: requiredMs,
        );
        final double elapsedMs = _accumulatedMs.toDouble();
        if (elapsedMs < requiredMs - endGraceMs) {
          final int secondsEarly = ((requiredMs - elapsedMs) / 1000).ceil();
          _resetDragVariables(clearMaxPosition: true);
          if (!nativeVoice) _speechService.stopListening();
          AppNotice.show(
            context,
            SnackBar(
              content: Text(
                "أنهيت الصفحة قبل المدة المطلوبة بنحو $secondsEarly ثانية، أعد القراءة من أول الصفحة",
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 4),
            ),
          );
        } else {
          // A voice read must cover most of the page before its end is accepted.
          final coverageTracker = _voiceTracker;
          if (!kIsWeb &&
              coverageTracker != null &&
              coverageTracker.cursor + 1 < 0.7 * coverageTracker.wordCount) {
            _resetDragVariables(clearMaxPosition: true);
            AppNotice.show(
              context,
              const SnackBar(
                content: Text(
                  "لم تُكمل الصفحة بما يكفي للاعتماد، أعد القراءة من أول الصفحة",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                duration: Duration(seconds: 4),
              ),
            );
            return;
          }
          // Browser voice reads are a demo only. They never count for approval.
          if (kIsWeb && (_webVoiceDemoRead || _voiceTrackingOn)) {
            _resetDragVariables(clearMaxPosition: true);
            AppNotice.show(
              context,
              const SnackBar(
                content: Text(
                  "تتبع الصوت على المتصفح تجريبي، ولا يُحسب للاعتماد",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                duration: Duration(seconds: 4),
              ),
            );
            return;
          }
          // Freeze the accepted swipe context before microphone/network awaits.
          // The visible board or competition can change while recognition is
          // finishing; that must not retarget this read.
          final acceptedSwipe = _captureAcceptedReadSnapshot();
          if (kDebugMode && voiceTimingAttempt != null) {
            _voiceEndTimingAttempts[acceptedSwipe] = voiceTimingAttempt;
          }
          final attempt = _voiceAttempt;
          final selectedPace = _selectedPace.name;
          var recognizedWords = _accumulatedRecognizedWords;
          // Captured before the awaits below, so a later toggle cannot change it.
          final bool micOnAtApproval = _isMicEnabled;
          // Owner rule (2026-12-01): microphone on = vocal (reading aloud),
          // microphone off = visual (silent reading), as the rules screen states.
          final bool isVocalMatch = micOnAtApproval;

          if (!widget.isAssistantMode && _isMicEnabled) {
            final segmentWords = nativeVoice
                ? await _finishNativeVoiceSpeech(voiceTimingAttempt)
                : await _speechService.stopListening();
            debugPrint("=== VOCAL TEST ===");
            debugPrint("Segment Words: '$segmentWords'");
            if (segmentWords.trim().isNotEmpty) {
              if (nativeVoice) {
                recognizedWords += ' $segmentWords';
              } else {
                _accumulatedRecognizedWords += ' $segmentWords';
              }
            }
            if (!nativeVoice) recognizedWords = _accumulatedRecognizedWords;
            debugPrint("Accumulated Words: '$recognizedWords'");
          }

          debugPrint(
            "isVocalMatch: $isVocalMatch (microphone on at approval: $micOnAtApproval)",
          );
          debugPrint("==================");

          if (nativeVoice && !mounted) return;
          _incrementRead(
            elapsedSeconds: elapsedSeconds,
            selectedPace: nativeVoice ? selectedPace : _selectedPace.name,
            minRequiredTime: requiredSeconds,
            isVocalRead: isVocalMatch,
            acceptedSwipe: acceptedSwipe,
          );
          if (!nativeVoice || attempt == _voiceAttempt) {
            _resetDragVariables(clearMaxPosition: true);
          }
        }
      } else {
        if (!startedAtTopRight) {
          _resetDragVariables();
        } else {
          setState(() {
            _showFingerIndicator = true;
          });
        }
      }
    } else {
      _resetDragVariables();
    }
  }

  // Voice-driven reading tracker. A matched word moves the same green line
  // that a touch moves, through the same handlers, so the speed check,
  // warnings, countdown and approval read one position. A finger on the page
  // always wins, and manual dragging is unchanged.

  bool get _usesNativeVoiceTracking => !kIsWeb && _voiceTrackingOn;

  ({int page, bool tadabbur, bool practice}) get _currentVoiceScope => (
    page: _activeBoard.pageNumber ?? _activeBoard.boardId,
    tadabbur: _showTadabbur,
    practice: _practiceOverlayCapturesPage,
  );

  ({int page, bool tadabbur, bool practice})? _voiceScope;
  int _voiceAttempt = 0;
  bool _voiceFinishing = false;
  bool _voiceMicReady = false;
  String _voiceTranscriptPrefix = '';
  Future<void> _voiceMicOperation = Future.value();

  // Keep debug correlation with the accepted read across background writes.
  static final _voiceEndTimingAttempts = Expando<int>();
  int? _voiceBottomTimingAttempt;

  void _logVoiceEndTiming(int attempt, String event) {
    if (kDebugMode) {
      debugPrint(
        'VOICE end timing ${DateTime.now().toUtc().toIso8601String()} '
        'viewer=${identityHashCode(this)} attempt=$attempt $event',
      );
    }
  }

  Future<T> _queueNativeVoiceMic<T>(Future<T> Function() operation) {
    final result = _voiceMicOperation.then((_) => operation());
    _voiceMicOperation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<String> _finishNativeVoiceSpeech(int? voiceTimingAttempt) async {
    _voiceFinishing = true;
    _voiceRestartTimer?.cancel();
    final prefix = _voiceTranscriptPrefix;
    final current = _speechService.recognizedTextNotifier.value;
    try {
      if (kDebugMode && voiceTimingAttempt != null) {
        _logVoiceEndTiming(voiceTimingAttempt, 'mic stop queued');
      }
      final lastSegment = await _queueNativeVoiceMic(() {
        if (kDebugMode && voiceTimingAttempt != null) {
          _logVoiceEndTiming(voiceTimingAttempt, 'mic stop started');
        }
        return _speechService.stopListening();
      }).timeout(const Duration(milliseconds: 300));
      if (kDebugMode && voiceTimingAttempt != null) {
        _logVoiceEndTiming(voiceTimingAttempt, 'mic stop returned');
      }
      return _speechService.mergeSpeechStrings(prefix, lastSegment);
    } on TimeoutException {
      if (kDebugMode && voiceTimingAttempt != null) {
        _logVoiceEndTiming(voiceTimingAttempt, 'mic stop timed out');
      }
      return _speechService.mergeSpeechStrings(
        prefix,
        _speechService.recognizedTextNotifier.value,
      );
    } catch (error) {
      if (kDebugMode) debugPrint('VOICE could not stop listening: $error');
      return _speechService.mergeSpeechStrings(prefix, current);
    }
  }

  bool _syncNativeVoiceScope() {
    if (!mounted || !_usesNativeVoiceTracking) return false;
    // The overlay changes in a separate UI path. Check its state before
    // processing a transcript, drawing a line, or finishing an attempt.
    if (_voiceScope != _currentVoiceScope) {
      _resetDragVariables(clearMaxPosition: true);
      return false;
    }
    return !_practiceOverlayCapturesPage;
  }

  bool _isCurrentVoiceAttempt(int attempt) =>
      attempt == _voiceAttempt && _syncNativeVoiceScope();

  Future<void> _restartNativeVoiceAttempt() async {
    final attempt = ++_voiceAttempt;
    final previousPage = _voiceScope?.page;
    final scope = _voiceScope = _currentVoiceScope;
    _isSpeedViolated = false;
    _lastViolationTime = null;
    _educationalMessageTimer?.cancel();
    _voiceRestartTimer?.cancel();
    _voiceClock.stop();
    _voiceTracker = null;
    _voiceSmoother = null;
    _voiceFinishing = false;
    _voiceMicReady = false;
    _voiceTranscriptPrefix = '';
    _voiceSilentRestarts = 0;
    _voiceSilence.reset();
    _voiceCountdownPaused = false;
    if (_practiceOverlayCapturesPage) return;

    final layout = await MadinahPageLayoutService.getPageLayout(scope.page);
    if (!_isCurrentVoiceAttempt(attempt)) return;
    final textLines = [
      for (final line in layout?.lines ?? const <MadinahPageLine>[])
        if (line.isText) line.words,
    ];
    final tracker = VoiceReadingTracker(
      textLines,
      followsEarlierRead: previousPage == scope.page,
    );
    if (tracker.wordCount == 0) {
      _stopVoiceTracking(message: 'تعذّر تحميل نص هذه الصفحة للتتبع الصوتي');
      return;
    }
    _voiceTracker = tracker;
    _voiceTrackerLineCount = textLines.length;
    _voiceSmoother = VoiceDisplaySmoother(
      wordsPerSecond: tracker.wordCount / _getRequiredSecondsForActiveBoard(),
    );

    await _queueNativeVoiceMic(() async {
      if (!_isCurrentVoiceAttempt(attempt) || !_voiceTrackingOn) return;
      if (_speechService.platformListening) {
        await _speechService.cancelListening();
        // Android rejects a listen that follows a cancel at once (error_client).
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      if (!_isCurrentVoiceAttempt(attempt) || !_voiceTrackingOn) return;
      tracker.reset();
      _voiceClock
        ..reset()
        ..start();
      _voiceMicReady = true;
      await _armNativeVoiceListening(attempt);
    });
  }

  Future<void> _toggleVoiceTracking() async {
    if (_voiceTrackingOn) {
      _stopVoiceTracking(message: 'تم إيقاف تتبع الخط بالصوت');
      return;
    }
    if (!_isMicEnabled) {
      // One tap is enough: the ear also switches the microphone on.
      final initialized = await _speechService.init();
      if (!mounted) return;
      setState(() => _isMicEnabled = initialized);
      if (!initialized) {
        _showVoiceNotice('تعذّر تفعيل المايك. تحقق من إذن الميكروفون.');
        return;
      }
    }
    await _startVoiceTracking(announce: true);
  }

  Future<void> _startVoiceTracking({required bool announce}) async {
    if (_voiceTrackingOn || _voiceStarting || !_isMicEnabled) return;
    if (!kIsWeb) {
      _resetDragVariables(clearMaxPosition: true, stopManualSpeech: false);
      _speechService.recognizedTextNotifier.addListener(
        _onVoiceTranscriptChanged,
      );
      _speechService.isListeningNotifier.addListener(_onVoiceListeningChanged);
      setState(() => _voiceTrackingOn = true);
      _voiceDisplayTimer = Timer.periodic(
        const Duration(milliseconds: 66),
        (_) => _onVoiceDisplayTick(),
      );
      if (kDebugMode) _attachVoiceDiagnostics();
      final starting = _restartNativeVoiceAttempt();
      final attempt = _voiceAttempt;
      await starting;
      if (announce && _isCurrentVoiceAttempt(attempt)) {
        _showVoiceNotice(
          'تتبع الخط بالصوت مفعّل. ابدأ القراءة وسيتحرك الخط مع كلماتك. '
          'الصوت يُعالج بخدمة التعرف على الكلام في جهازك.',
        );
      }
      return;
    }
    _voiceStarting = true;
    // Every voice start is a fresh read from the top, so an old position from a
    // previous read or page cannot hold the line.
    _resetDragVariables(clearMaxPosition: true);
    try {
      final int page = _activeBoard.pageNumber ?? _currentPage;
      final pageText = await QuranTextService.getPageText(page);
      if (!mounted) return;
      if (pageText.trim().isEmpty) {
        _showVoiceNotice('تعذّر تحميل نص هذه الصفحة للتتبع الصوتي');
        return;
      }

      final constraints =
          _lastTrackerConstraints ??
          BoxConstraints.tight(MediaQuery.of(context).size);
      final (hTop, hHeight) = _getPageBounds(page);
      if (constraints.maxWidth <= 0 ||
          constraints.maxHeight <= 0 ||
          hHeight <= 0) {
        _showVoiceNotice('تعذّر تحديد مساحة الصفحة للتتبع الصوتي');
        return;
      }
      final double xPercent =
          _activeBoard.activeHLeft + _activeBoard.activeHWidth * 0.75;
      const double startPercentOffset = 0.01;
      final double startYPercent = hTop + startPercentOffset;
      final meter = VoiceLevelMeterService();
      final tracker = OnsetPaceTracker(
        expectedOnsets: OnsetPaceTracker.expectedOnsetsForText(pageText),
      );
      OnsetPaceTrackingSession.attach(
        this,
        OnsetPaceTrackingSession(
          tracker: tracker,
          startMeter: meter.start,
          stopMeter: meter.stop,
        ),
      );
      _voiceSilentRestarts = 0;
      setState(() => _voiceTrackingOn = true);
      final bool micWasEnabled = _isMicEnabled;
      _isMicEnabled = false;
      try {
        _handleFingerTrackerStart(
          Offset(
            constraints.maxWidth * xPercent / 100,
            constraints.maxHeight * startYPercent / 100,
          ),
          constraints,
        );
      } finally {
        _isMicEnabled = micWasEnabled;
      }
      if (_fingerYPercentage == null) {
        _stopVoiceTracking(message: 'تعذّر بدء السحب الافتراضي للتتبع الصوتي');
        return;
      }
      await _speechService.cancelListening();
      await _armVoiceListening();
      if (_voiceTrackingOn && announce) {
        _showVoiceNotice(
          'تتبع الإيقاع الصوتي مفعّل. ابدأ القراءة وسيتحرك الخط مع النبرات.',
        );
      }
    } finally {
      _voiceStarting = false;
    }
  }

  void _stopVoiceTracking({String? message}) {
    if (!_voiceTrackingOn) return;
    if (_usesNativeVoiceTracking && _hasReachedBottom && !_voiceFinishing) {
      unawaited(_handleFingerTrackerEnd());
    }
    _voiceTrackingOn = false;
    _voiceRestartTimer?.cancel();
    final attempt = ++_voiceAttempt;
    _voiceSmoother = null;
    _voiceTracker = null;
    _detachVoiceListeners();
    final bool endsRead = _fingerYPercentage != null;
    if (kIsWeb) {
      setState(() {});
      unawaited(() async {
        await OnsetPaceTrackingSession.stopFor(this);
        await _speechService.cancelListening();
        if (endsRead) {
          _webVoiceDemoRead = true;
          try {
            await _handleFingerTrackerEnd();
          } finally {
            _webVoiceDemoRead = false;
          }
        }
      }());
    } else {
      _isSpeedViolated = false;
      _lastViolationTime = null;
      _educationalMessageTimer?.cancel();
      _resetDragVariables(clearMaxPosition: true, stopManualSpeech: false);
      if (kDebugMode) {
        debugPrint(
          'VOICE stop: attempt=$attempt '
          'platformListening=${_speechService.platformListening}',
        );
      }
      // Cancel at once, and do not depend on the attempt number: a newer
      // attempt would make a queued-only cancel skip, leaving the mic open.
      if (!_practiceOverlayCapturesPage) {
        unawaited(_speechService.cancelListening());
      }
      unawaited(
        _queueNativeVoiceMic(() async {
          if (mounted && !_practiceOverlayCapturesPage) {
            await _speechService.cancelListening();
          }
        }),
      );
    }
    if (message != null) _showVoiceNotice(message);
  }

  void _detachVoiceListeners() {
    _voiceDisplayTimer?.cancel();
    _voiceClock.stop();
    _speechService.recognizedTextNotifier.removeListener(
      _onVoiceTranscriptChanged,
    );
    _speechService.isListeningNotifier.removeListener(_onVoiceListeningChanged);
    if (kDebugMode) _detachVoiceDiagnostics();
  }

  // Debug only. Flutter asserts when a timings callback is removed while it is
  // not registered, so add and remove run only on a real state change.
  void _attachVoiceDiagnostics() {
    _voiceDiag ??= VoiceDiagnostics();
    if (_voiceDiagAttached) return;
    _voiceDiagAttached = true;
    _speechService.rawRecognitionEventsNotifier.addListener(_onVoiceDiagRaw);
    _speechService.soundLevel.addListener(_onVoiceDiagSound);
    WidgetsBinding.instance.addTimingsCallback(_onVoiceDiagFrames);
  }

  void _detachVoiceDiagnostics() {
    if (!_voiceDiagAttached) return;
    _voiceDiagAttached = false;
    _speechService.rawRecognitionEventsNotifier.removeListener(_onVoiceDiagRaw);
    _speechService.soundLevel.removeListener(_onVoiceDiagSound);
    WidgetsBinding.instance.removeTimingsCallback(_onVoiceDiagFrames);
  }

  void _onVoiceDiagRaw() {
    final events = _speechService.rawRecognitionEventsNotifier.value;
    if (events.isEmpty) return;
    final last = events.last;
    if (identical(last, _voiceDiagLastRaw)) return;
    _voiceDiagLastRaw = last;
    _voiceDiag?.onRecognition(
      DateTime.now(),
      text: last.text,
      isFinal: last.isFinal,
    );
  }

  void _onVoiceDiagSound() {
    _voiceDiag?.onSoundLevel(_speechService.soundLevel.value);
  }

  void _onVoiceDiagFrames(List<FrameTiming> timings) {
    for (final timing in timings) {
      _voiceDiag?.onFrame(
        buildMs: timing.buildDuration.inMicroseconds / 1000.0,
        rasterMs: timing.rasterDuration.inMicroseconds / 1000.0,
      );
    }
  }

  void _onVoiceTranscriptChanged() {
    final tracker = _voiceTracker;
    debugPrint(
      'VOICE transcript: on=$_voiceTrackingOn listening=${_speechService.isListening} '
      'tracker=${tracker != null} pointers=$_activePointers locked=$_isSpeedViolated '
      'fingerY=${_fingerYPercentage?.toStringAsFixed(1)}',
    );
    if (!_syncNativeVoiceScope() ||
        tracker == null ||
        !_voiceMicReady ||
        _voiceFinishing ||
        !_speechService.isListening) {
      return;
    }
    final segment = _speechService.recognizedTextNotifier.value;
    if (segment.isEmpty) return;
    if (_activePointers > 0) {
      // A finger holds the line, but the reader is still speaking.
      _noteVoiceSpeech();
      return;
    }
    _voiceSilentRestarts = 0;
    final heardBefore = tracker.wordsHeard;
    final advance = tracker.advance(
      _speechService.mergeSpeechStrings(_voiceTranscriptPrefix, segment),
    );
    if (tracker.heardLeftoverSpeech) {
      // The recognizer delivered the end of the previous read. After such a
      // final result the plugin drops this session's words, so listen again.
      if (kDebugMode) debugPrint('VOICE leftover speech ignored');
      _resetDragVariables(clearMaxPosition: true);
      return;
    }
    // Only new recognized words count as speech, not a rewrite of old ones.
    if (tracker.wordsHeard > heardBefore) _noteVoiceSpeech();
    if (kDebugMode) {
      if (advance == null) {
        _voiceDiag?.onNullAdvance();
      } else {
        _voiceDiag?.onMatch();
      }
    }
    debugPrint(
      'VOICE move: word=${advance?.wordIndex} last=${advance?.isLastWordOnPage}',
    );
    if (kDebugMode && advance?.isLastWordOnPage == true) {
      _logVoiceEndTiming(_voiceAttempt, 'last matched word');
    }
    if (advance != null) {
      final applied = _applyVoiceAdvance(advance);
      if (applied && advance.isJump) {
        if (kDebugMode) {
          debugPrint(
            'VOICE jump: to=${advance.wordIndex} skipped=${advance.skippedWords}',
          );
        }
        // Counted like a fast drag: the same warnings, then the same reset.
        _handleSpeedViolation();
      }
    }
  }

  bool _applyVoiceAdvance(VoiceReadingAdvance advance) {
    final constraints = _lastTrackerConstraints;
    if (constraints == null || !mounted || _activePointers > 0) {
      debugPrint(
        'VOICE advance blocked: pointers=$_activePointers constraints=${constraints != null}',
      );
      return false;
    }
    if (_fingerYPercentage == null) {
      // A new read starts at the top of the text, as a touch does.
      final (hTop, _) = _getPageBounds(_activeBoard.pageNumber);
      final double xPx =
          constraints.maxWidth *
          (_activeBoard.activeHLeft + _activeBoard.activeHWidth * 0.75) /
          100;
      _handleFingerTrackerStart(
        Offset(xPx, constraints.maxHeight * hTop / 100),
        constraints,
        voiceDriven: true,
      );
    }
    // The line itself is moved by _onVoiceDisplayTick, which eases toward the
    // matched word at the reader's pace instead of jumping to it.
    _voiceSmoother?.onMatch(advance.wordIndex, _voiceNowSeconds());
    return true;
  }

  double _voiceNowSeconds() => _voiceClock.elapsedMicroseconds / 1000000.0;

  /// Moves the line toward the eased word position while voice tracking is on.
  void _onVoiceDisplayTick() {
    final smoother = _voiceSmoother;
    final tracker = _voiceTracker;
    final constraints = _lastTrackerConstraints;
    if (!_syncNativeVoiceScope() ||
        _voiceFinishing ||
        smoother == null ||
        tracker == null ||
        constraints == null ||
        _fingerYPercentage == null) {
      return;
    }
    if (_activePointers > 0) {
      // Silence stops the countdown under a resting finger too.
      _checkVoiceSilence();
      return;
    }
    final attempt = _voiceAttempt;
    final isComplete = tracker.isComplete;
    final double position = smoother.displayWordAt(_voiceNowSeconds());
    if (kDebugMode) {
      _voiceDiag?.onTick(
        DateTime.now(),
        position: position,
        cursor: tracker.cursor,
        activePointers: _activePointers,
        lastPointerAt: _voiceDiagLastPointerAt,
        practiceCapture: _practiceOverlayCapturesPage,
        drawingTools: _showDrawingTools,
        listening: _speechService.isListeningNotifier.value,
        speedViolations: _speedViolationCount,
      );
    }
    if (!isComplete && position < 0) return;
    final (hTop, hHeight) = _getPageBounds(_activeBoard.pageNumber);
    final double trackingBottom =
        hTop +
        hHeight +
        ((_greenLineBottomExtensionPx / constraints.maxHeight) * 100);
    final double greenLineY;
    if (isComplete || position >= tracker.wordCount - 1) {
      // The last word goes to the bottom limit, which is the finish test.
      greenLineY = trackingBottom;
    } else {
      final spot = tracker.positionAt(position);
      greenLineY = VoiceLineGeometry.yPercent(
        topPercent: hTop,
        heightPercent: hHeight,
        lineCount: _voiceTrackerLineCount,
        lineIndex: spot.lineIndex,
        fractionInLine: spot.fractionInLine,
      );
    }
    // The finger sits below the green line, as with a touch.
    final double fingerY = greenLineY + _fingerOffsetPercent();
    final double xPx =
        constraints.maxWidth *
        (_activeBoard.activeHLeft + _activeBoard.activeHWidth * 0.75) /
        100;
    _checkVoiceSilence();
    _handleFingerTrackerUpdate(
      Offset(xPx, constraints.maxHeight * fingerY / 100),
      constraints,
      voiceDriven: true,
    );
    if (kDebugMode &&
        _voiceBottomTimingAttempt != _voiceAttempt &&
        identical(tracker, _voiceTracker) &&
        _hasReachedBottom) {
      _voiceBottomTimingAttempt = _voiceAttempt;
      _logVoiceEndTiming(_voiceAttempt, 'line at bottom');
    }
    if (isComplete &&
        _isCurrentVoiceAttempt(attempt) &&
        !_voiceFinishing &&
        _activePointers == 0 &&
        _fingerYPercentage != null &&
        _hasReachedBottom &&
        shouldClearFingerTrackerOnRelease(
          mode: widget.mode,
          routineTitle: widget.routineTitle,
        )) {
      unawaited(_handleFingerTrackerEnd(traceVoiceEnd: kDebugMode));
    }
  }

  double _fingerOffsetPercent() {
    final double height = _lastTrackerConstraints?.maxHeight ?? 0;
    return height <= 0 ? 0 : (_greenLineFingerOffsetPx / height) * 100;
  }

  void _onVoiceListeningChanged() {
    if (kDebugMode) {
      _voiceDiag?.onListeningChanged(
        DateTime.now(),
        listening: _speechService.isListeningNotifier.value,
      );
    }
    _voiceRestartTimer?.cancel();
    if (!_syncNativeVoiceScope() ||
        !_voiceMicReady ||
        _voiceFinishing ||
        _speechService.isListeningNotifier.value) {
      return;
    }

    // Give SpeechService's normal in-session restart time to recover first.
    final attempt = _voiceAttempt;
    // Android ends a session after a silent spell. That is normal, so only a
    // session that ends at once counts toward the restart limit.
    final armedAt = _voiceArmedAt;
    final quickFailure =
        armedAt == null ||
        DateTime.now().difference(armedAt) < const Duration(seconds: 3);
    _voiceRestartTimer = Timer(const Duration(milliseconds: 800), () {
      unawaited(
        _queueNativeVoiceMic(() async {
          if (!_isCurrentVoiceAttempt(attempt) ||
              _voiceFinishing ||
              _speechService.isListeningNotifier.value) {
            return;
          }
          if (!quickFailure) {
            _voiceSilentRestarts = 0;
          } else {
            if (_voiceSilentRestarts >= 5) {
              _stopVoiceTracking(
                message:
                    'توقف التعرف على الكلام عدة مرات. أعد تفعيل تتبع الخط بالصوت.',
              );
              return;
            }
            _voiceSilentRestarts++;
          }
          _voiceTranscriptPrefix = _speechService.mergeSpeechStrings(
            _voiceTranscriptPrefix,
            _speechService.recognizedTextNotifier.value,
          );
          // The session has already ended. A cancel right before a new listen
          // makes Android reject it (error_client), so only arm again.
          if (!_isCurrentVoiceAttempt(attempt) || _voiceFinishing) return;
          await _armNativeVoiceListening(attempt);
        }),
      );
    });
  }

  Future<void> _armNativeVoiceListening(int attempt) async {
    // Nothing may open the microphone while voice tracking is off.
    if (!_voiceTrackingOn) return;
    _voiceArmedAt = DateTime.now();
    try {
      // The board alone restarts voice sessions, so SpeechService must not
      // restart them too: two starts racing is what Android rejects.
      await _speechService.startListening(
        partialResults: true,
        autoRestart: false,
      );
    } catch (error) {
      if (kDebugMode) debugPrint('VOICE could not start listening: $error');
    }
    if (_isCurrentVoiceAttempt(attempt)) _onVoiceListeningChanged();
  }

  Future<void> _armVoiceListening() async {
    if (kIsWeb) {
      if (!_voiceTrackingOn || !mounted) return;
      final session = OnsetPaceTrackingSession.forOwner(this);
      if (session == null) {
        _stopVoiceTracking(message: 'تعذّر بدء مقياس الصوت للتتبع');
        return;
      }

      final constraints =
          _lastTrackerConstraints ??
          BoxConstraints.tight(MediaQuery.of(context).size);
      final int page = _activeBoard.pageNumber ?? _currentPage;
      final (hTop, hHeight) = _getPageBounds(page);
      if (constraints.maxWidth <= 0 ||
          constraints.maxHeight <= 0 ||
          hHeight <= 0) {
        _stopVoiceTracking(message: 'تعذّر تحديد مساحة الصفحة للتتبع الصوتي');
        return;
      }

      final double xPercent =
          _activeBoard.activeHLeft + _activeBoard.activeHWidth * 0.75;
      const double startPercentOffset = 0.01;
      final double startYPercent = hTop + startPercentOffset;
      final double endYPercent =
          hTop +
          hHeight +
          ((_greenLineBottomExtensionPx + _greenLineFingerOffsetPx) /
              constraints.maxHeight *
              100);
      var lastSubmittedYPercent = startYPercent;

      try {
        final started = await session.startMeter((level) {
          if (!mounted || !_voiceTrackingOn) return;
          final previousProgress = session.tracker.progress01;
          session.tracker.addLevel(level, DateTime.now());
          final progress = session.tracker.progress01;
          if (progress == previousProgress) return;

          final targetYPercent =
              startYPercent + (endYPercent - startYPercent) * progress;
          if (targetYPercent == lastSubmittedYPercent) return;
          lastSubmittedYPercent = targetYPercent;
          _handleFingerTrackerUpdate(
            Offset(
              constraints.maxWidth * xPercent / 100,
              constraints.maxHeight * targetYPercent / 100,
            ),
            constraints,
            voiceDriven: true,
          );
          if (progress >= 1) _stopVoiceTracking();
        });
        if (!mounted || !_voiceTrackingOn) {
          await session.stopMeter();
          return;
        }
        if (!started) {
          _stopVoiceTracking(message: 'تعذّر تشغيل الميكروفون للتتبع الصوتي');
        }
      } catch (_) {
        _stopVoiceTracking(message: 'تعذّر تشغيل الميكروفون للتتبع الصوتي');
      }
      return;
    }
  }

  void _showVoiceNotice(String message) {
    if (!mounted) return;
    AppNotice.show(
      context,
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _confirmCancelSession(BuildContext context) async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: _themedReaderDialog((context) => AlertDialog(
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
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(context).danger),
            child: Text(
              'نعم، إلغاء',
              style: TextStyle(color: AppPalette.of(context).onAccent),
            ),
          ),
        ],
      )),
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
            weight += (_severityWeights[m.severity] ?? 0);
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
      builder: _themedReaderDialog((dialogContext) => StatefulBuilder(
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
                              color: canCheck ? null : AppPalette.of(context).mutedText,
                              fontWeight: canCheck
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          subtitle: Text(
                            statusText,
                            style: TextStyle(color: statusColor, fontSize: 11),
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
      )),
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
      final extraOnly = session?.segments.any((segment) =>
          segment.partId == board.partId &&
          segment.allExtraBoardIds.contains(board.boardId)) ?? false;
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
      builder: _themedReaderDialog((ctx) => AlertDialog(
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
              const Text('هل أنت متأكد من إنهاء جلسة التسميع واعتماد التقييم؟'),
              const SizedBox(height: 8),
              Text(
                'ستظهر لك النتيجة التفصيلية بعد الإنهاء.',
                style: TextStyle(fontSize: 12, color: AppPalette.of(ctx).mutedText),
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
                  : (isRushed ? AppPalette.of(ctx).warning : AppPalette.of(ctx).accent),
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
      )),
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
          final mistakesList = competitionMarks
              .map((m) => m.toMap())
              .toList();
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
                weight += (_severityWeights[m.severity] ?? 0);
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
          if (sessionId.isNotEmpty &&
              evalProv.hasPendingBoardJobs(sessionId)) {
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

  Future<List<ExtraAchievementRecord>> _recordVerifiedExtraAchievements({
    required String studentUid,
    required Session session,
    required List<String> completedBoardDocIds,
    required bool isRushed,
    required bool sessionWasPerfect,
  }) async {
    final planId = session.planId;
    final planSelectionMode = session.planSelectionMode;
    if (!widget.isAssistantMode ||
        isRushed ||
        !sessionWasPerfect ||
        planId == null ||
        (planSelectionMode != 'mixed' && planSelectionMode != 'extra_only') ||
        session.startedAt == null) {
      return const <ExtraAchievementRecord>[];
    }

    final extraKindByKey = <String, String>{};
    for (final segment in session.segments) {
      for (final boardId in segment.extraNewBoardIds) {
        extraKindByKey['${segment.partId}:$boardId'] = 'new';
      }
      for (final boardId in segment.extraReviewBoardIds) {
        extraKindByKey['${segment.partId}:$boardId'] = 'review';
      }
    }
    if (extraKindByKey.isEmpty) return const <ExtraAchievementRecord>[];

    final completed = completedBoardDocIds.toSet();
    final boardByDocId = <String, Board>{
      for (final board in widget.requiredBoards ?? _allBoards)
        if (board.id != null) board.id!: board,
    };
    final evaluations = await _fetchEvaluationsByIds(studentUid, completed);
    final records = <ExtraAchievementRecord>[];

    DateTime? parseTimestamp(dynamic value) {
      if (value is Timestamp) return value.toDate();
      if (value is DateTime) return value;
      return null;
    }

    for (final board in boardByDocId.values) {
      final docId = board.id;
      if (docId == null) continue;
      final kind = extraKindByKey['${board.partId}:${board.boardId}'];
      final hasRecitationEvidence =
          completed.contains(docId) &&
          _visitedSessionBoardDocIds.contains(docId);
      if (kind == null || !hasRecitationEvidence) {
        continue;
      }

      final data = evaluations[docId];
      if (data == null) continue;
      final lastSessionAt = parseTimestamp(data['lastSessionAt']);
      final totalMistakes = (data['totalMistakes'] as num?)?.toInt() ?? 0;
      final recitationCount = (data['recitationCount'] as num?)?.toInt() ?? 0;
      final sessionCount = (data['sessionCount'] as num?)?.toInt() ?? 0;
      final hasSuccessfulEvaluation =
          sessionWasPerfect &&
          data['status'] == 'perfect' &&
          totalMistakes == 0 &&
          (recitationCount > 0 || sessionCount > 0) &&
          lastSessionAt != null &&
          !lastSessionAt.isBefore(session.startedAt!);

      final eligible = ExtraAchievementPolicy.isEligible(
        isExtraAssignment: true,
        hasRecitationEvidence: hasRecitationEvidence,
        hasSuccessfulEvaluation: hasSuccessfulEvaluation,
        assistantApproved: widget.isAssistantMode,
        isRushed: isRushed,
      );
      if (!eligible) continue;

      records.add(
        ExtraAchievementRecord(
          sessionId: session.id,
          planId: planId,
          boardDocId: docId,
          partId: board.partId,
          boardId: board.boardId,
          kind: kind,
          assistantUid: session.assistantUid,
        ),
      );
    }

    if (records.isEmpty) return const <ExtraAchievementRecord>[];
    return FirestoreService().recordVerifiedExtraAchievements(
      studentUid: studentUid,
      sessionId: session.id,
      planId: planId,
      assistantUid: session.assistantUid,
      records: records,
    );
  }

  Future<void> _advancePendingPlanAssignments({
    required List<String> completedBoardDocIds,
    required Session session,
  }) async {
    final studentUid = widget.studentUid ?? '';
    if (studentUid.isEmpty) return;

    try {
      final firestoreService = FirestoreService();
      final reading = session.planType == 'reading';
      if (!reading && completedBoardDocIds.isEmpty) return;
      final type = reading ? 'reading' : 'memorization';
      final plan = widget.isAssistantMode
          ? await firestoreService.getSessionStudyPlan(studentUid, planType: type)
          : await firestoreService.getStudyPlan(studentUid, planType: type);
      if (plan == null) return;
      if (reading) {
        _applyRefreshedPlanProgress(plan);
        return;
      }
      if (plan.positions.isEmpty) return;

      final completed = completedBoardDocIds.toSet();
      final boardByDocId = <String, Board>{
        for (final board in widget.requiredBoards ?? _allBoards)
          if (board.id != null) board.id!: board,
      };
      final scheduledBoardKeys = <String>{};
      final extraBoardKeys = <String>{};
      final extraNewBoardKeys = <String>{};
      void addBoardKeys(
        Set<String> target,
        int partId,
        Iterable<int> boardIds,
      ) {
        for (final boardId in boardIds) {
          target.add('$partId:$boardId');
        }
      }

      for (final segment in session.segments) {
        addBoardKeys(scheduledBoardKeys, segment.partId, segment.boardIds);
        addBoardKeys(
          scheduledBoardKeys,
          segment.partId,
          segment.reviewBoardIds,
        );
        addBoardKeys(
          scheduledBoardKeys,
          segment.partId,
          segment.nearReviewBoardIds,
        );
        addBoardKeys(
          scheduledBoardKeys,
          segment.partId,
          segment.reinforcementBoardIds,
        );
        addBoardKeys(extraBoardKeys, segment.partId, segment.extraNewBoardIds);
        addBoardKeys(
          extraNewBoardKeys,
          segment.partId,
          segment.extraNewBoardIds,
        );
        addBoardKeys(
          extraBoardKeys,
          segment.partId,
          segment.extraReviewBoardIds,
        );
        addBoardKeys(
          extraBoardKeys,
          segment.partId,
          segment.extraReadingBoardIds,
        );
      }
      final evaluations = await _fetchEvaluationsByIds(studentUid, completed);
      final perfectDocIds = evaluations.entries
          .where((entry) => entry.value['status'] == 'perfect')
          .map((entry) => entry.key)
          .toSet();
      final completedBoardIdsByPart = <int, Set<int>>{};
      final perfectBoardIdsByPart = <int, Set<int>>{};
      for (final docId in completed) {
        final board = boardByDocId[docId];
        if (board == null) continue;
        final key = '${board.partId}:${board.boardId}';
        final isExtraOnly = !ExtraAchievementPolicy.countsTowardPlanProgress(
          isExtraAssignment: extraBoardKeys.contains(key),
          isAlsoOfficialAssignment: scheduledBoardKeys.contains(key),
          isExtraNewAssignment: extraNewBoardKeys.contains(key),
        );
        if (isExtraOnly) continue;
        completedBoardIdsByPart
            .putIfAbsent(board.partId, () => <int>{})
            .add(board.boardId);
        if (perfectDocIds.contains(docId)) {
          perfectBoardIdsByPart
              .putIfAbsent(board.partId, () => <int>{})
              .add(board.boardId);
        }
      }
      await firestoreService.advancePendingStudyPlanAssignments(
        planId: plan.id,
        completedBoardIdsByPart: completedBoardIdsByPart,
        perfectBoardIdsByPart: perfectBoardIdsByPart,
      );
      await _refreshPlanProgressFromStore(expectedPlanId: plan.id);
    } catch (e) {
      debugPrint('Error advancing pending study-plan assignments: $e');
    }
  }

  Future<void> _updateStudentStudyPlanProgress(
    Session session, {
    List<String>? completedBoardDocIds,
  }) async {
    final studentUid = widget.studentUid ?? '';
    if (studentUid.isEmpty || widget.partId == null) return;

    if (session.planType == 'reading') {
      final readingPlan = await FirestoreService().getStudyPlan(
        studentUid,
        planType: 'reading',
      );
      if (readingPlan != null) _applyRefreshedPlanProgress(readingPlan);
      return;
    }

    try {
      debugPrint(
        'STUDY_PLAN_DEBUG: studentUid=$studentUid, partId=${widget.partId}',
      );
      final firestoreService = FirestoreService();
      final studentPlan = await firestoreService.getStudyPlan(studentUid);
      debugPrint(
        'STUDY_PLAN_DEBUG: studentPlan found=${studentPlan != null}, positions=${studentPlan?.positions.length}',
      );

      if (studentPlan != null && studentPlan.positions.isNotEmpty) {
        // A route position can own several selected parts.
        final position = studentPlan.positionForPart(widget.partId!);
        final hasPosition = position != null;
        debugPrint(
          'STUDY_PLAN_DEBUG: hasPosition=$hasPosition for partId=${widget.partId}',
        );
        debugPrint(
          'STUDY_PLAN_DEBUG: plan positions: ${studentPlan.positions.map((p) => 'partId=${p.partId}').join(', ')}',
        );
        if (position != null) {
          // Query boards from Firestore directly (don't rely on widget.allBoards)
          final boardsSnapshot = await FirebaseFirestore.instance
              .collection('boards')
              .where('partId', isEqualTo: widget.partId)
              .get();

          final boardIdByDocId = <String, int>{};
          for (final doc in boardsSnapshot.docs) {
            final boardData = doc.data();
            final boardId = boardData['boardId'] as int? ?? 0;
            boardIdByDocId[doc.id] = boardId;
          }
          debugPrint(
            'STUDY_PLAN_DEBUG: Found ${boardIdByDocId.length} boards in Firestore for partId=${widget.partId}',
          );

          // Fetch all evaluations for this student
          final evalsSnapshot = await FirebaseFirestore.instance
              .collection('students')
              .doc(studentUid)
              .collection('evaluations')
              .get();
          debugPrint(
            'STUDY_PLAN_DEBUG: Found ${evalsSnapshot.docs.length} evaluation docs',
          );

          // Fetch all completed sessions for this student to find recited boards
          final sessionsSnapshot = await FirebaseFirestore.instance
              .collection('sessions')
              .where('studentUid', isEqualTo: studentUid)
              .where('status', isEqualTo: 'completed')
              .get();

          final recitedBoardDocIds = <String>{};
          final recitedBoardIds = <int>{};
          final officialBoardKeys = <String>{};
          final extraNewBoardKeys = <String>{};
          final extraReviewBoardKeys = <String>{};
          for (final doc in sessionsSnapshot.docs) {
            final data = doc.data();
            final singleBoardDocId = data['boardDocId']?.toString();
            if (singleBoardDocId != null) {
              recitedBoardDocIds.add(singleBoardDocId);
              final bidVal = int.tryParse(singleBoardDocId);
              if (bidVal != null) {
                recitedBoardIds.add(bidVal);
              }
            }
            final segmentsList = data['segments'] as List?;
            if (segmentsList != null) {
              for (final segVal in segmentsList) {
                if (segVal is Map) {
                  final partId = (segVal['partId'] as num?)?.toInt();
                  if (partId == null) continue;

                  void addBoardIdsTo(dynamic rawIds, Set<String> target) {
                    if (rawIds is! List) return;
                    for (final bid in rawIds) {
                      final bidVal =
                          int.tryParse(bid.toString()) ??
                          (bid is num ? bid.toInt() : null);
                      if (bidVal == null) continue;
                      target.add('$partId:$bidVal');
                      if (partId == widget.partId) {
                        recitedBoardIds.add(bidVal);
                      }
                    }
                  }

                  addBoardIdsTo(segVal['boardIds'], officialBoardKeys);
                  addBoardIdsTo(segVal['reviewBoardIds'], officialBoardKeys);
                  addBoardIdsTo(
                    segVal['nearReviewBoardIds'],
                    officialBoardKeys,
                  );
                  addBoardIdsTo(
                    segVal['reinforcementBoardIds'],
                    officialBoardKeys,
                  );
                  addBoardIdsTo(segVal['extraNewBoardIds'], extraNewBoardKeys);
                  addBoardIdsTo(
                    segVal['extraReviewBoardIds'],
                    extraReviewBoardKeys,
                  );
                }
              }
            }
          }
          final extraReviewOnlyBoardKeys = extraReviewBoardKeys.difference(
            officialBoardKeys,
          );

          // Count all boards in this part with 'perfect' status
          final perfectBoardIds = <int>{};
          for (final doc in evalsSnapshot.docs) {
            final evalData = doc.data();
            final status = evalData['status'] as String?;
            final totalMistakes =
                (evalData['totalMistakes'] as num?)?.toInt() ?? 0;
            final sessionCount =
                (evalData['sessionCount'] as num?)?.toInt() ?? 0;
            final lastSessionAt = evalData['lastSessionAt'];
            final boardId = boardIdByDocId[doc.id];
            final boardKey = boardId == null
                ? null
                : '${widget.partId}:$boardId';
            final isInPart = boardId != null;
            final isExtraReviewOnly =
                boardKey != null &&
                extraReviewOnlyBoardKeys.contains(boardKey) &&
                !extraNewBoardKeys.contains(boardKey);
            if (isExtraReviewOnly) {
              continue;
            }

            bool wasRecited =
                sessionCount > 0 ||
                lastSessionAt != null ||
                evalData['lastReadAt'] != null ||
                (status != null && status != 'unread') ||
                totalMistakes > 0 ||
                recitedBoardDocIds.contains(doc.id) ||
                (boardId != null && recitedBoardIds.contains(boardId));

            bool isPerfect = false;
            if (wasRecited) {
              if (status != null) {
                isPerfect = status == 'perfect';
              } else {
                isPerfect = totalMistakes == 0;
              }
            }

            debugPrint(
              'STUDY_PLAN_DEBUG: eval doc.id=${doc.id}, status=$status, isPerfect=$isPerfect, isInPart=$isInPart',
            );
            if (isPerfect && isInPart) {
              perfectBoardIds.add(boardIdByDocId[doc.id]!);
            }
          }

          final allPerfectCount = perfectBoardIds.length;
          debugPrint(
            'STUDY_PLAN_DEBUG: perfectBoardIds=$perfectBoardIds, count=$allPerfectCount, current perfectBoardsCount=${position.perfectBoardsCount}',
          );

          final storedRotationParts =
              position.lastRotatedBoardKey?.split(':') ?? const <String>[];
          int? currentPartLastRotatedBoardId =
              storedRotationParts.length == 2 &&
                  int.tryParse(storedRotationParts[0]) == widget.partId
              ? int.tryParse(storedRotationParts[1])
              : (position.partId == widget.partId
                    ? position.lastRotatedBoardId
                    : null);
          int? newLastRotatedBoardId = currentPartLastRotatedBoardId;

          final sessionReviewBoardIds = session.segments
              .where((s) => s.partId == widget.partId)
              .expand((s) => s.reviewBoardIds)
              .toList();

          final effectiveReviewBoardIds = sessionReviewBoardIds.isNotEmpty
              ? sessionReviewBoardIds
              : (widget.reviewBoardIds ?? []);

          if (effectiveReviewBoardIds.isNotEmpty) {
            final reviewIdsInPart = effectiveReviewBoardIds
                .where((id) => boardIdByDocId.containsValue(id))
                .toList();
            if (reviewIdsInPart.isNotEmpty) {
              final allBoardIdsList = _allBoards.map((b) => b.boardId).toList()
                ..sort();
              final memorizedIds = allBoardIdsList
                  .where((id) => recitedBoardIds.contains(id))
                  .toList();

              if (memorizedIds.isNotEmpty) {
                int startIdx = 0;
                if (currentPartLastRotatedBoardId != null) {
                  final lastIdx = memorizedIds.indexOf(
                    currentPartLastRotatedBoardId,
                  );
                  if (lastIdx >= 0) {
                    startIdx = (lastIdx + 1) % memorizedIds.length;
                  }
                }

                int? trackedRotatedId;
                for (int i = 0; i < memorizedIds.length; i++) {
                  final nextIdInRotation =
                      memorizedIds[(startIdx + i) % memorizedIds.length];
                  if (reviewIdsInPart.contains(nextIdInRotation)) {
                    trackedRotatedId = nextIdInRotation;
                  } else {
                    break; // Stop advancing if there is a gap (e.g., colored board or skipped board)
                  }
                }

                if (trackedRotatedId != null) {
                  newLastRotatedBoardId = trackedRotatedId;
                }
              } else {
                // Fallback
                reviewIdsInPart.sort();
                newLastRotatedBoardId = reviewIdsInPart.last;
              }
            }
          }

          final newLastRotatedBoardKey = newLastRotatedBoardId == null
              ? null
              : '${widget.partId}:$newLastRotatedBoardId';
          if (newLastRotatedBoardKey != null &&
              newLastRotatedBoardKey != position.lastRotatedBoardKey) {
            final updatedPositions = studentPlan.positions.map((p) {
              if (p.id == position.id) {
                return p.copyWith(
                  lastRotatedBoardId: p.partId == widget.partId
                      ? newLastRotatedBoardId
                      : null,
                  lastRotatedBoardKey: newLastRotatedBoardKey,
                );
              }
              return p;
            }).toList();

            await firestoreService.updateStudyPlan(
              planId: studentPlan.id,
              positions: updatedPositions,
            );
            debugPrint(
              'STUDY_PLAN_DEBUG: Updated study plan review cursor=$newLastRotatedBoardKey',
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Error updating student study plan progress: $e');
    }
    await _refreshPlanProgressFromStore();
  }

  Future<void> _loadCompetitionEncouragementContext() async {
    final tadabburContext = widget.tadabburCompetitionContext;
    if (tadabburContext != null) {
      _competitionEncouragementTotalPages = tadabburContext.totalEligiblePages;
      _competitionEncouragementDurationDays = tadabburContext.durationDays;
      _competitionEncouragementStartDate = tadabburContext.startDate;
      _competitionEncouragementCycleId = tadabburContext.cycleId;
      _lastCompetitionEncouragementPageCount = tadabburContext.completedCount;
      _competitionProgressPercent = tadabburContext.totalEligiblePages > 0
          ? tadabburContext.completedCount *
                100 /
                tadabburContext.totalEligiblePages
          : 0;
      _competitionEncouragementReady = true;
      _initializePlanProgressBadge();
      return;
    }

    final competitionId = widget.competitionId;
    final studentUid =
        widget.studentUid ?? FirebaseAuth.instance.currentUser?.uid ?? '';
    if (competitionId == null ||
        competitionId.isEmpty ||
        studentUid.isEmpty ||
        widget.isAssistantMode) {
      _competitionEncouragementReady = true;
      return;
    }

    try {
      final competitionRef = FirebaseFirestore.instance
          .collection('competitions')
          .doc(competitionId);
      final progressRef = competitionRef.collection('progress').doc(studentUid);
      final snapshots = await Future.wait([
        competitionRef.get(),
        progressRef.get(),
      ]);
      final competitionSnapshot = snapshots[0];
      final progressSnapshot = snapshots[1];
      if (!competitionSnapshot.exists) return;

      final competition =
          competitionSnapshot.data() ?? const <String, dynamic>{};
      final startPage = (competition['startPage'] as num?)?.toInt() ?? 1;
      final endPage = (competition['endPage'] as num?)?.toInt() ?? 604;
      final totalPages = endPage - startPage + 1;
      if (totalPages <= 0) return;

      final rawStartDate = competition['startDate'];
      DateTime? startDate;
      if (rawStartDate is Timestamp) {
        startDate = rawStartDate.toDate();
      } else if (rawStartDate is DateTime) {
        startDate = rawStartDate;
      }
      if (startDate == null) return;

      final progress = progressSnapshot.data() ?? const <String, dynamic>{};
      final rawCompleted = progress['completedPages'];
      final completedPages = rawCompleted is List
          ? rawCompleted
                .whereType<num>()
                .map((page) => page.toInt())
                .where((page) => page >= startPage && page <= endPage)
                .toSet()
          : <int>{};

      _competitionEncouragementStartPage = startPage;
      _competitionEncouragementEndPage = endPage;
      _competitionEncouragementTotalPages = totalPages;
      _competitionEncouragementDurationDays =
          (competition['durationDays'] as num?)?.toInt() ?? 1;
      _competitionEncouragementStartDate = startDate;
      _competitionEncouragementCycleId = competition['cycleId'] as String?;
      final belongsToCycle = _progressBelongsToCurrentCompetitionCycle(
        progress,
        _competitionEncouragementCycleId,
      );
      final verifiedCompletedPages = belongsToCycle ? completedPages.length : 0;
      _lastCompetitionEncouragementPageCount = verifiedCompletedPages;
      _setCompetitionProgressPercent(verifiedCompletedPages * 100 / totalPages);
      if (mounted) setState(_initializePlanProgressBadge);
    } catch (error) {
      // Encouragement is optional. A read failure must never interrupt Quran
      // reading or session completion.
      debugPrint('Competition encouragement context unavailable: $error');
    } finally {
      _competitionEncouragementReady = true;
    }
  }

  Future<void> _startCompetitionProgressTicker(Future<void> bootstrap) async {
    try {
      await bootstrap;
    } catch (_) {
      // The progress ticker is optional and must not affect reading.
      return;
    }
    if (!mounted ||
        widget.isAssistantMode ||
        !_hasCompetitionProgressContext ||
        !_competitionEncouragementReady ||
        _competitionEncouragementTotalPages == null) {
      return;
    }
    _ensureCompetitionProgressTickerOverlay();
    _showCompetitionProgressTicker();
  }

  void _setCompetitionProgressPercent(double percent) {
    if (!mounted) return;
    final safePercent = percent.isFinite
        ? percent.clamp(0.0, 100.0).toDouble()
        : 0.0;
    _competitionProgressPercent = safePercent;
    final current = _competitionProgressTicker.value;
    _competitionProgressTicker.value = CompetitionProgressTickerSnapshot(
      percent: safePercent,
      isVisible: current.isVisible,
    );
    _competitionProgressTickerOverlayEntry?.markNeedsBuild();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == null || identical(route, _subscribedBoardRoute)) return;
    if (_subscribedBoardRoute != null) {
      appRouteObserver.unsubscribe(this);
    }
    _subscribedBoardRoute = route;
    appRouteObserver.subscribe(this, route);
  }

  /// Another route now covers this page, so the ticker must not float above it.
  /// It is shown again when this page becomes the top route again.
  @override
  void didPushNext() {
    _stopCompetitionProgressTicker();
    if (kDebugMode) {
      debugPrint(
        'VOICE covered: on=$_voiceTrackingOn '
        'platformListening=${_speechService.platformListening}',
      );
    }
    if (_voiceTrackingOn) {
      _stopVoiceTracking();
    } else if (!kIsWeb && !_practiceOverlayCapturesPage) {
      // The UI can show voice as off while the platform recognizer still runs.
      unawaited(_speechService.cancelListening());
    }
  }

  @override
  void didPopNext() => _showCompetitionProgressTicker();

  @override
  void didPush() {}

  @override
  void didPop() {}

  void _showCompetitionProgressTicker() {
    if (!mounted) return;
    // A covered page must not show the ticker. Retry later, when it may be current.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      _competitionProgressTickerTimer?.cancel();
      _competitionProgressTickerTimer = Timer(
        const Duration(seconds: 20),
        _showCompetitionProgressTicker,
      );
      return;
    }
    if (!mounted ||
        !_competitionEncouragementReady ||
        _competitionEncouragementTotalPages == null) {
      return;
    }
    _ensureCompetitionProgressTickerOverlay();
    _competitionProgressTicker.value = CompetitionProgressTickerSnapshot(
      percent: _competitionProgressPercent,
      isVisible: true,
    );
    _competitionProgressTickerTimer?.cancel();
    _competitionProgressTickerTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      _competitionProgressTicker.value = CompetitionProgressTickerSnapshot(
        percent: _competitionProgressPercent,
        isVisible: false,
      );
      _competitionProgressTickerTimer = Timer(
        const Duration(seconds: 18),
        _showCompetitionProgressTicker,
      );
    });
  }

  void _stopCompetitionProgressTicker() {
    _competitionProgressTickerTimer?.cancel();
    _competitionProgressTicker.value = CompetitionProgressTickerSnapshot(
      percent: _competitionProgressPercent,
      isVisible: false,
    );
  }

  void _ensureCompetitionProgressTickerOverlay() {
    if (_competitionProgressTickerOverlayEntry != null || !mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final route = ModalRoute.of(context);
    _competitionProgressTickerOverlayEntry = OverlayEntry(
      builder: (overlayContext) {
        if (route != null && !route.isCurrent) {
          return const SizedBox.shrink();
        }
        if (widget.tadabburCompetitionContext != null && !_isToolsPanelOpen) {
          return const SizedBox.shrink();
        }
        final mediaQuery = MediaQuery.of(overlayContext);
        return Positioned(
          top:
              mediaQuery.padding.top +
              (widget.showCompetitionProgressTickerAboveMushafControls ||
                      widget.tadabburCompetitionContext != null
                  ? 4
                  : 54),
          left: 0,
          right: 0,
          child: Center(
            child: SizedBox(
              width: math.min(mediaQuery.size.width - 40, 300),
              child: ValueListenableBuilder<CompetitionProgressTickerSnapshot>(
                valueListenable: _competitionProgressTicker,
                builder: (context, snapshot, _) =>
                    CompetitionProgressTicker(snapshot: snapshot),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_competitionProgressTickerOverlayEntry!);
  }

  bool _progressBelongsToCurrentCompetitionCycle(
    Map<String, dynamic> progress,
    String? activeCycleId,
  ) {
    final cleanActiveCycleId = activeCycleId?.trim() ?? '';
    final progressCycleId = (progress['cycleId'] as String?)?.trim() ?? '';
    return cleanActiveCycleId.isEmpty ||
        progressCycleId.isEmpty ||
        cleanActiveCycleId == progressCycleId;
  }

  CompetitionEncouragementEvent? _takeCompetitionEncouragementEvent(
    int currentCompletedPages,
  ) {
    final totalPages = _competitionEncouragementTotalPages;
    final startDate = _competitionEncouragementStartDate;
    final previousCompletedPages = _lastCompetitionEncouragementPageCount;
    if (!_competitionEncouragementReady ||
        totalPages == null ||
        startDate == null ||
        previousCompletedPages == null) {
      return null;
    }

    final boundedCurrent = currentCompletedPages.clamp(0, totalPages);
    final event = CompetitionEncouragementPolicy.selectEvent(
      previousCompletedPages: previousCompletedPages,
      currentCompletedPages: boundedCurrent,
      totalPages: totalPages,
      durationDays: _competitionEncouragementDurationDays ?? 1,
      startDate: startDate,
      today: DateTime.now(),
    );
    _lastCompetitionEncouragementPageCount = boundedCurrent;
    if (mounted) setState(_initializePlanProgressBadge);
    return event;
  }

  void _showCompetitionEncouragement(
    CompetitionEncouragementEvent event, {
    bool navigateToMushafAfterDismiss = false,
  }) {
    _competitionEncouragementTimer?.cancel();
    if (!mounted) return;
    _uncoverCelebration();
    _competitionProgressTicker.value = CompetitionProgressTickerSnapshot(
      percent: _competitionProgressPercent,
      isVisible: false,
    );
    _activeCompetitionEncouragementEvent = event;
    _competitionCelebrationSequence++;
    _confettiController.play();
    setState(() {
      _competitionEncouragementMessage = 'celebrating';
      _isCompetitionEncouragementVisible = true;
      _navigateAfterCompetitionEncouragement = navigateToMushafAfterDismiss;
    });
    _competitionEncouragementTimer = Timer(
      const Duration(milliseconds: 2600),
      _dismissCompetitionEncouragement,
    );
  }

  /// A video left open would cover the celebration, so it closes first.
  void _uncoverCelebration() {
    if (_isVideoPanelOpen) _closeExplanationPanel();
  }

  void _clearCompetitionEncouragement() {
    _competitionEncouragementTimer?.cancel();
    _isCompetitionEncouragementVisible = false;
    _navigateAfterCompetitionEncouragement = false;
    _competitionEncouragementMessage = null;
    _activeCompetitionEncouragementEvent = null;
  }

  void _dismissCompetitionEncouragement() {
    _competitionEncouragementTimer?.cancel();
    if (!mounted) return;
    final navigate = _navigateAfterCompetitionEncouragement;
    setState(() {
      _isCompetitionEncouragementVisible = false;
      _navigateAfterCompetitionEncouragement = false;
      _competitionEncouragementMessage = null;
      _activeCompetitionEncouragementEvent = null;
    });
    if (navigate) {
      Future<void>.delayed(const Duration(milliseconds: 320), () {
        if (mounted) MushafScreen.navigateToMushaf(context);
      });
    }
  }

  // ===========================================================================
  // Read authoritative competition progress for the existing 100% celebration.
  // ===========================================================================
  Future<({double percent, int completedPages})>
  _getCompetitionProgressSnapshot() async {
    final competitionId = widget.competitionId;
    final studentUid =
        widget.studentUid ??
        context.read<app_auth.AuthProvider>().user?.uid ??
        '';
    if (competitionId == null || studentUid.isEmpty) {
      return (percent: 0.0, completedPages: 0);
    }

    try {
      final progressRef = FirebaseFirestore.instance
          .collection('competitions')
          .doc(competitionId)
          .collection('progress')
          .doc(studentUid);

      final progressDoc = await progressRef.get();
      if (progressDoc.exists) {
        final progress = progressDoc.data() ?? const <String, dynamic>{};
        final startPage = _competitionEncouragementStartPage;
        final endPage = _competitionEncouragementEndPage;
        final rawCompleted = progress['completedPages'];
        final completedPages = rawCompleted is List
            ? rawCompleted
                  .whereType<num>()
                  .map((page) => page.toInt())
                  .where(
                    (page) =>
                        startPage == null ||
                        endPage == null ||
                        (page >= startPage && page <= endPage),
                  )
                  .toSet()
                  .length
            : 0;
        final belongsToCycle = _progressBelongsToCurrentCompetitionCycle(
          progress,
          _competitionEncouragementCycleId,
        );
        return (
          percent: belongsToCycle
              ? (progress['progressPercent'] as num?)?.toDouble() ?? 0.0
              : 0.0,
          completedPages: belongsToCycle ? completedPages : 0,
        );
      }
    } catch (e) {
      debugPrint('COMPETITION_PROGRESS: Error reading progress: $e');
    }

    return (percent: 0.0, completedPages: 0);
  }

  void _onDismissCelebration() {
    if (_isDismissingCompletionCelebration) return;
    _isDismissingCompletionCelebration = true;
    _completionConfettiController.stop();
    if (mounted) {
      setState(() => _showCompletionCelebration = false);
    }
    if (_isHifzCelebration) {
      _navigatingAway = true;
      if (mounted) {
        MushafScreen.navigateToMushaf(context);
      }
    }
  }

  // â”€â”€â”€ ظ…ط¹ط§ط¯ظ„ط© ط§ظ„طھظ‚ظٹظٹظ… ط§ظ„ط¬ط¯ظٹط¯ط© (Damping Factor) â”€â”€â”€
  static const Map<int, int> _severityWeights = {0: 3, 1: 4, 2: 6, 3: 9};

  double _computePercentage(int boardCount, Map<int, int> counts) {
    final totalWeight = counts.entries.fold<int>(
      0,
      (acc, e) => acc + (e.value * (_severityWeights[e.key] ?? 0)),
    );
    final damping = boardCount > 0 ? math.sqrt(boardCount.toDouble()) : 1.0;
    final deduction = totalWeight / damping;
    return (100.0 - deduction).clamp(0.0, 100.0);
  }

  _SessionSummaryData _computeSessionSummary({
    required Map<int, int> severityCounts,
    required int boardCount,
    required int? sessionSeconds,
    int? requiredCount,
    int? recitedCount,
    int? accreditedCount,
    List<int>? repeatPages,
  }) {
    final total = severityCounts.values.fold(0, (a, b) => a + b);
    final critical = severityCounts[3] ?? 0;
    final pct = _computePercentage(boardCount, severityCounts);

    String gradeText, gradeMessage, gradeIcon;
    Color gradeColor;

    if (pct >= 95) {
      gradeText = 'ممتاز';
      gradeMessage = 'تلاوة متقنة، بارك الله فيك!';
      gradeColor = Colors.green;
      gradeIcon = '🏆';
    } else if (pct >= 85) {
      gradeText = 'جيد جداً';
      gradeMessage = 'أداء جيد، واصل التقدم!';
      gradeColor = Colors.teal;
      gradeIcon = '⭐';
    } else if (pct >= 70) {
      gradeText = 'جيد';
      gradeMessage = 'أحسنت، ركز على مواضع التحسين';
      gradeColor = Colors.orange;
      gradeIcon = '👍';
    } else if (pct >= 50) {
      gradeText = 'يحتاج مراجعة';
      gradeMessage = 'حاول مرة أخرى، ستتحسن بإذن الله';
      gradeColor = Colors.red.shade300;
      gradeIcon = '⚠️';
    } else {
      gradeText = 'إعادة حفظ';
      gradeMessage = 'خذ وقتك في المراجعة ثم عد للتسميع';
      gradeColor = Colors.red;
      gradeIcon = '🔄';
    }

    return _SessionSummaryData(
      totalMistakes: total,
      totalCritical: critical,
      severityCounts: severityCounts,
      boardCount: boardCount,
      sessionSeconds: sessionSeconds,
      percentage: pct,
      gradeText: gradeText,
      gradeMessage: gradeMessage,
      gradeColor: gradeColor,
      gradeIcon: gradeIcon,
      requiredCount: requiredCount,
      recitedCount: recitedCount,
      accreditedCount: accreditedCount,
      repeatPages: repeatPages,
    );
  }

  Future<_SessionSummaryData> _getAggregatedSessionData(
    bool isAssistant,
  ) async {
    final isCompetition = widget.competitionId != null;
    final assistantEvalProvider = isAssistant
        ? context.read<EvaluationProvider>()
        : null;
    final counts = {0: 0, 1: 0, 2: 0, 3: 0};
    int? requiredCount;
    int? recitedCount;
    int? accreditedCount;
    List<int>? repeatPages;
    int? savedSeconds;
    int effectiveBoardCount = (widget.requiredBoards?.length ?? 1).clamp(
      1,
      999,
    );

    if (isCompetition) {
      final reqPages = (widget.requiredBoards ?? _allBoards)
          .where((b) => b.pageNumber != null)
          .map((b) => b.pageNumber!)
          .toSet()
          .toList();
      requiredCount = reqPages.isNotEmpty
          ? reqPages.length
          : (widget.requiredBoards?.length ?? 1);
      recitedCount = _visitedSessionBoardDocIds.length;

      List<int> accreditedPages = [];
      if (widget.sessionId != null) {
        try {
          final compSessionDoc = await FirebaseFirestore.instance
              .collection('competitions')
              .doc(widget.competitionId!)
              .collection('sessions')
              .doc(widget.sessionId!)
              .get();
          if (compSessionDoc.exists) {
            final sData = compSessionDoc.data();
            savedSeconds = savedSessionSeconds(sData);
            if (sData != null) {
              accreditedPages = List<int>.from(
                sData['completedPages'] as List? ?? [],
              );
              if (sData.containsKey('recitedCount')) {
                recitedCount =
                    (sData['recitedCount'] as num?)?.toInt() ?? recitedCount;
              }
              final mistakesData = sData['mistakes'] as Map<String, dynamic>?;
              final mistakesList = mistakesData?['list'] as List? ?? [];
              for (final m in mistakesList) {
                if (m is Map) {
                  final sev = (m['severity'] as num?)?.toInt() ?? 0;
                  counts[sev] = (counts[sev] ?? 0) + 1;
                }
              }
            }
          }
        } catch (_) {}
      }

      accreditedCount = accreditedPages.length;
      repeatPages = reqPages.where((p) => !accreditedPages.contains(p)).toList()
        ..sort();
      final safeAccredited = accreditedPages.length;
      final safeRecited = recitedCount ?? 0;
      effectiveBoardCount = safeAccredited > 0
          ? safeAccredited
          : (safeRecited > 0 ? safeRecited : requiredCount);
    }

    if (!isCompetition || counts.values.every((c) => c == 0)) {
      if (isAssistant) {
        // المساعد: البيانات في الذاكرة (EvaluationProvider)
        final evalProv = assistantEvalProvider!;
        for (final mistake in evalProv.allSessionMistakes) {
          if (evalProv.newMistakeIdsThisSession.contains(mistake.id)) {
            counts[mistake.severity] = (counts[mistake.severity] ?? 0) + 1;
          }
        }
      } else if (!isCompetition) {
        // الطالب في الجلسة العادية: نجلب من Firestore
        final boards = widget.requiredBoards ?? [];
        if (boards.isNotEmpty && widget.studentUid != null) {
          final futures = boards.where((b) => b.id != null).map((board) async {
            final snap = await FirebaseFirestore.instance
                .collection('students')
                .doc(widget.studentUid)
                .collection('evaluations')
                .doc(board.id)
                .collection('mistakes')
                .where('sessionId', isEqualTo: widget.sessionId)
                .get();
            for (final doc in snap.docs) {
              final sev = (doc.data()['severity'] as num?)?.toInt() ?? 0;
              counts[sev] = (counts[sev] ?? 0) + 1;
            }
          });
          await Future.wait(futures);
        }
      }
    }

    if (!isCompetition && widget.sessionId != null) {
      try {
        final saved = await _sessionDocRef.get();
        savedSeconds = savedSessionSeconds(saved.data());
        // The result counts the approved pages, not the requested ones.
        final approved = saved.data()?['completedBoardDocIds'];
        if (approved is List && approved.isNotEmpty) {
          effectiveBoardCount = approved.toSet().length;
        }
      } on FirebaseException {
        // Never substitute the local room timer for a missing final duration.
      }
    }
    return _computeSessionSummary(
      severityCounts: counts,
      boardCount: effectiveBoardCount,
      sessionSeconds: savedSeconds,
      requiredCount: requiredCount,
      recitedCount: recitedCount,
      accreditedCount: accreditedCount,
      repeatPages: repeatPages,
    );
  }

  // â”€â”€â”€ Widget ط§ظ„ط¨ط·ط§ظ‚ط© ط§ظ„ط¬ط¯ظٹط¯ط© â”€â”€â”€
  Widget _buildSessionSummaryCard(_SessionSummaryData data) =>
      Builder(builder: (context) => _summaryCard(AppPalette.of(context), data));

  Widget _summaryCard(AppPalette palette, _SessionSummaryData data) {
    final grade = switch (data.gradeColor) {
      Colors.green => palette.success,
      Colors.teal => palette.accent,
      Colors.orange => palette.warning,
      _ => palette.danger,
    };
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // â”€â”€ Header â”€â”€
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  grade.withValues(alpha: 0.12),
                  grade.withValues(alpha: 0.05),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: grade.withValues(alpha: 0.3)),
            ),
            child: Column(
              children: [
                Text(data.gradeIcon, style: const TextStyle(fontSize: 48)),
                const SizedBox(height: 8),
                Text(
                  data.gradeText,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: grade,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  data.gradeMessage,
                  style: TextStyle(
                    fontSize: 13,
                    color: grade,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // â”€â”€ ظ…ظ‚ظٹط§ط³ ط§ظ„ط¥طھظ‚ط§ظ† â”€â”€
          Row(
            children: [
              Text(
                'مقياس الإتقان',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: palette.mutedText,
                ),
              ),
              const Spacer(),
              Text(
                '${data.percentage.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: grade,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: data.percentage / 100.0,
              backgroundColor: palette.track,
              valueColor: AlwaysStoppedAnimation<Color>(grade),
              minHeight: 12,
            ),
          ),
          const SizedBox(height: 16),

          // â”€â”€ ط¯ظˆط§ط¦ط± ط§ظ„ط£ظ„ظˆط§ظ† â”€â”€
          Text(
            'أخطاء الجلسة (${data.totalMistakes})',
            style: TextStyle(fontSize: 13, color: palette.mutedText),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _ColorBadge(
                color: palette.yellow,
                count: data.severityCounts[0] ?? 0,
                label: 'أصفر',
              ),
              _ColorBadge(
                color: palette.info,
                count: data.severityCounts[1] ?? 0,
                label: 'أزرق',
              ),
              _ColorBadge(
                color: palette.brown,
                count: data.severityCounts[2] ?? 0,
                label: 'بني',
              ),
              _ColorBadge(
                color: palette.danger,
                count: data.severityCounts[3] ?? 0,
                label: 'أحمر',
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (data.requiredCount != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              decoration: BoxDecoration(
                color: palette.cardAlt,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.border),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Text(
                        'المطلوب: ${data.requiredCount}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      Text(
                        'تم تسميعه: ${data.recitedCount ?? 0}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      Text(
                        'المعتمد: ${data.accreditedCount ?? 0}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: palette.success,
                          fontFamily: 'Cairo',
                        ),
                      ),
                    ],
                  ),
                  if (data.repeatPages != null &&
                      data.repeatPages!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'تحتاج إعادة: صفحة ${data.repeatPages!.join('، ')}',
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.danger,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            decoration: BoxDecoration(
              color: palette.cardAlt,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.timer_outlined,
                  size: 16,
                  color: palette.mutedText,
                ),
                const SizedBox(width: 4),
                Text(
                  data.sessionSeconds == null
                      ? '—'
                      : _formatDuration(Duration(seconds: data.sessionSeconds!)),
                  style: TextStyle(color: palette.mutedText),
                ),
                const Spacer(),
                Icon(Icons.auto_stories, size: 16, color: palette.mutedText),
                const SizedBox(width: 4),
                Text(
                  '${data.accreditedCount ?? data.boardCount}',
                  style: TextStyle(color: palette.mutedText),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showDetailedSessionSummary(
    bool isAssistant,
    Session? session, {
    bool navigateAfterDismiss = true,
  }) async {
    if (!mounted) return;
    debugPrint(
      'DEBUG_SESSION: _showDetailedSessionSummary called, isAssistant=$isAssistant, session?.status=${session?.status}',
    );
    setState(() => _isEndingSession = true);

    if (isAssistant) await Future.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;

    final data = await _getAggregatedSessionData(isAssistant);
    if (!mounted) return;

    final isCompetitionSession = widget.competitionId != null;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: _themedReaderDialog((ctx) => AlertDialog(
        title: Text(
          isCompetitionSession
              ? 'نتيجة جلسة تسميع المنافسة'
              : 'نتيجة جلسة التسميع',
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isAssistant
                    ? (isCompetitionSession
                          ? 'تم اعتماد التسميع في المنافسة بنجاح:'
                          : 'تم إنهاء الجلسة بنجاح')
                    : (isCompetitionSession
                          ? 'تم اعتماد تسميعك في المنافسة، وهذه نتيجتك:'
                          : 'قام المساعد بإنهاء الجلسة'),
              ),
              const SizedBox(height: 16),
              Flexible(child: _buildSessionSummaryCard(data)),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('موافق'),
          ),
        ],
      )),
    );

    if (mounted && navigateAfterDismiss) {
      MushafScreen.navigateToMushaf(context);
    }
  }

  // ط¯ط§ظ„ط© ط°ظƒظٹط© ظ„ط¬ظ„ط¨ ظƒظ„ ط£ظ„ظˆط§ط­ ط§ظ„ط¬ط²ط، ظˆطھط±طھظٹط¨ظ‡ط§
  Future<void> _fetchPartData() async {
    final generation = ++_partDataLoadGeneration;
    try {
      int pId = widget.partId ?? (_initialRequestedBoard?.partId ?? 1);

      // For session mode without explicit partId, read from session doc
      if (widget.sessionMode &&
          widget.sessionId != null &&
          pId == 1 &&
          widget.partId == null) {
        final sessionDoc = await FirebaseFirestore.instance
            .collection('sessions')
            .doc(widget.sessionId!)
            .get();
        if (sessionDoc.exists) {
          final data = sessionDoc.data()!;
          final segments = data['segments'];
          if (segments is List && segments.isNotEmpty) {
            final first = segments.first;
            if (first is Map<String, dynamic>) {
              pId = (first['partId'] as int?) ?? pId;
            }
          }
        }
      }

      final query = await _loadBoardsForPart(pId);

      if (!mounted || generation != _partDataLoadGeneration) return;
      // A page jump only knows the page number, so the part's real board must
      // replace that placeholder instead of being matched against it.
      final resolvedBoard =
          _usesDuePageNavigation &&
              _allBoards.isNotEmpty &&
              !_requestedBoardIsPageAnchor
          ? _activeBoard
          : null;
      final resolvedIndex = resolvedBoard == null
          ? -1
          : query.indexWhere((board) => _isSameBoard(board, resolvedBoard));
      if (resolvedBoard != null && resolvedIndex < 0) {
        // A stale or partial catalog response cannot replace the due page.
        return;
      }
      if (resolvedBoard != null) {
        // Enrich navigation without resetting the resolved page or replacing
        // the Tadabbur content frozen in its manifest.
        final boards = List<Board>.of(query);
        boards[resolvedIndex] = resolvedBoard;
        setState(() {
          _allBoards = boards;
          _currentIndex = resolvedIndex;
          _isLoading = false;
        });
        return;
      }
      setState(() {
        if (query.isNotEmpty) {
          _allBoards = query;
          _currentIndex = _resolveRequestedIndex(_allBoards);
        }
        _isLoading = false;
      });
      _setupBoardState();
    } catch (e) {
      debugPrint("Error fetching part data: $e");
      if (mounted && generation == _partDataLoadGeneration) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<List<Board>> _loadBoardsForPart(int partId) async {
    final result = await FirestoreService().loadBoardsForParts({partId});
    final boards = result.boardsByPart[partId]!;
    boards.sort(
      (a, b) =>
          (a.pageNumber ?? a.boardId).compareTo(b.pageNumber ?? b.boardId),
    );
    return boards;
  }

  Future<void> _animateToBoard(
    int targetIndex, {
    List<Board>? targetBoards,
  }) async {
    if (widget.sessionMode && targetBoards != null) return;
    final navigationBoards = targetBoards ?? _allBoards;
    if (_isFlipping ||
        targetIndex < 0 ||
        targetIndex >= navigationBoards.length)
      return;

    if (_showTadabbur) _closeTadabburOverlay();
    // The video belongs to the page being left.
    if (_isVideoPanelOpen && _isTadabburVideoPlayback) _closeExplanationPanel();
    _stopTadabburReading();
    _readFlashTimer?.cancel();
    if (_showReadFlash) setState(() => _showReadFlash = false);

    _targetIndex = targetIndex;
    final currentBoard = _allBoards[_currentIndex];
    final targetBoard = navigationBoards[targetIndex];
    final pageNum = currentBoard.pageNumber;
    _fromImageUrl = pageNum != null
        ? _convertToDirectLink(QuranLibrary.getPageUrl(pageNum, _useMadina))
        : null;
    _fromFallbackUrl = pageNum != null
        ? _convertToDirectLink(
            QuranLibrary.getFallbackPageUrl(pageNum, _useMadina),
          )
        : null;
    _isFlipForward =
        targetBoards != null &&
            currentBoard.pageNumber != null &&
            targetBoard.pageNumber != null
        ? targetBoard.pageNumber! > currentBoard.pageNumber!
        : targetIndex > _currentIndex;
    setState(() {
      if (targetBoards != null) _allBoards = targetBoards;
      _currentIndex = _targetIndex;
      _isFlipping = true;
    });
    await _pageFlip.forward();
    if (!mounted) return;
    _resetZoom();
    setState(() {
      _isFlipping = false;
      _isBoardListExpanded = false;
    });
    _pageFlip.reset();
    _setupBoardState();
    final assignmentIndex = assignedBoardIndex(
      targetBoard,
      widget.requiredBoards,
    );
    final callbackIndex =
        widget.requiredBoards == null || widget.requiredBoards!.isEmpty
        ? _currentIndex
        : assignmentIndex;
    if (widget.sessionMode &&
        widget.isAssistantMode &&
        widget.competitionId == null &&
        widget.sessionId != null &&
        callbackIndex >= 0) {
      context.read<SessionProvider>().updateSessionBoardIndex(
        widget.sessionId!,
        callbackIndex,
      );
    }
    if (callbackIndex >= 0) widget.onBoardChanged?.call(callbackIndex);
    widget.onBoardChangedWithBoard?.call(targetBoard);
    unawaited(_applyPendingSessionBoardAssignment());
  }

  Future<void> _navigateToBoardRecord(Board targetBoard) async {
    final currentIndex = _allBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (currentIndex >= 0) {
      await _animateToBoard(currentIndex);
      return;
    }
    if (widget.sessionMode) return;

    final targetBoards = await _loadBoardsForPart(targetBoard.partId);
    if (!mounted || targetBoards.isEmpty) return;
    final targetIndex = targetBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (targetIndex < 0) return;

    final refreshedCurrentIndex = _allBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (refreshedCurrentIndex >= 0) {
      await _animateToBoard(refreshedCurrentIndex);
      return;
    }
    if (_allBoards.isEmpty) {
      // A session snapshot can arrive before the initial part query finishes.
      // Install its assigned target directly and invalidate that older query.
      _partDataLoadGeneration++;
      setState(() {
        _allBoards = targetBoards;
        _currentIndex = targetIndex;
        _isLoading = false;
        _isBoardListExpanded = false;
      });
      _setupBoardState();
      final assignmentIndex = assignedBoardIndex(
        targetBoard,
        widget.requiredBoards,
      );
      final callbackIndex =
          widget.requiredBoards == null || widget.requiredBoards!.isEmpty
          ? targetIndex
          : assignmentIndex;
      if (callbackIndex >= 0) widget.onBoardChanged?.call(callbackIndex);
      widget.onBoardChangedWithBoard?.call(targetBoard);
      unawaited(_applyPendingSessionBoardAssignment());
      return;
    }
    await _animateToBoard(targetIndex, targetBoards: targetBoards);
  }

  Future<void> _navigateToNextBoard() async {
    if (!widget.sessionMode && widget.mode == AppMode.planReading) {
      final nextUnreadBoard = await _nextUnreadReadingPlanBoard();
      if (nextUnreadBoard != null) {
        await _navigateManuallyToPlanBoard(nextUnreadBoard);
        return;
      }
    }

    final nextIndex = nextManualBoardIndex(
      mushafBoards: _allBoards,
      currentBoard: _activeBoard,
    );
    if (nextIndex != null) {
      _stopDockOnManualNavigation();
      if (_isPageSoundEnabled) {
        _sfxPlayer.stop().then(
          (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
        );
      }
      await _animateToBoard(nextIndex);
      return;
    }

    // At the end of the current part: transition to next part in Quran
    if (_allowsFreeMushafNavigation && _activeBoard.partId < 30) {
      await _navigateToNextPartStart();
    }
  }

  Future<void> _navigateToNextPartStart() async {
    final nextPartId = _activeBoard.partId + 1;
    _stopDockOnManualNavigation();
    if (_isPageSoundEnabled) {
      _sfxPlayer.stop().then(
        (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
      );
    }
    try {
      final nextPartBoards = await _loadBoardsForPart(nextPartId);
      if (nextPartBoards.isEmpty || !mounted) return;
      await _animateToBoard(0, targetBoards: nextPartBoards);
    } catch (e) {
      debugPrint('Failed to load next part: $e');
    }
  }

  Future<void> _navigateManuallyToPlanBoard(Board targetBoard) async {
    _stopDockOnManualNavigation();
    if (_isPageSoundEnabled) {
      _sfxPlayer.stop().then(
        (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
      );
    }
    final targetIndex = _allBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (targetIndex >= 0) {
      await _animateToBoard(targetIndex);
    } else {
      await _navigateToPlanPlaybackBoard(targetBoard);
    }
  }

  Future<void> _navigateToPreviousBoard() async {
    if (_currentIndex > 0) {
      _stopDockOnManualNavigation();
      if (_isPageSoundEnabled) {
        _sfxPlayer.stop().then(
          (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
        );
      }
      await _animateToBoard(_currentIndex - 1);
      return;
    }

    // At the beginning of current part: transition to end of previous part
    if (_allowsFreeMushafNavigation && _activeBoard.partId > 1) {
      await _navigateToPreviousPartEnd();
    }
  }

  Future<void> _navigateToPreviousPartEnd() async {
    final prevPartId = _activeBoard.partId - 1;
    _stopDockOnManualNavigation();
    if (_isPageSoundEnabled) {
      _sfxPlayer.stop().then(
        (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
      );
    }
    try {
      final prevPartBoards = await _loadBoardsForPart(prevPartId);
      if (prevPartBoards.isEmpty || !mounted) return;
      final targetIndex = prevPartBoards.length - 1;
      await _animateToBoard(targetIndex, targetBoards: prevPartBoards);
    } catch (e) {
      debugPrint('Failed to load previous part: $e');
    }
  }

  Future<void> _playExplanation({
    required bool isYoutube,
    String? youtubeUrl,
    bool isTadabburVideo = false,
    bool keepFullscreenDock = false,
    int? fullscreenToken,
    _FullscreenAudioMode? fullscreenMode,
  }) async {
    if (_allBoards.isEmpty) return;

    final currentBoard = _allBoards[_currentIndex];
    _isTadabburVideoPlayback = isYoutube && isTadabburVideo;

    if (!keepFullscreenDock) {
      _fullscreenAudioMode = _FullscreenAudioMode.none;
    }

    // Stop any existing playback
    if (_isVideoInitialized) {
      _videoController?.pauseVideo();
    }
    if (_isExplanationAudioInitialized) {
      await _explanationAudioPlayer.stop();
      if (isTadabburVideo && (!mounted || !_showVideo)) return;
    }

    String mediaUrl = '';

    if (isYoutube) {
      mediaUrl =
          youtubeUrl ?? (QuranLibrary.appConfig?.youtubeExplanationUrl ?? '');
      _isAudioExplanation = false;
    } else {
      final pageToUse = currentBoard.pageNumber ?? _currentPage;
      mediaUrl = _explanationUrlForPage(pageToUse);
      _isAudioExplanation = true;
    }

    if (mediaUrl.isEmpty) {
      _isVideoInitialized = false;
      _isExplanationAudioInitialized = false;
      if (mounted && isTadabburVideo) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('لا يوجد رابط مادة تدبر متاح لهذه الصفحة.'),
          ),
        );
      }
      return;
    }

    if (_isAudioExplanation) {
      // Pause recitation if playing
      if (_isPlaying) {
        await _audioPlayer.pause();
        if (mounted) setState(() => _isPlaying = false);
      }

      if (mounted) setState(() => _isExplanationAudioLoading = true);

      // It's an audio explanation
      try {
        ap.Source source;
        final service = DownloadService();
        if (kIsWeb) {
          if (service.hasFileSync(mediaUrl)) {
            final bytes = await service.getLocalFileBytes(mediaUrl);
            source = ap.BytesSource(bytes!);
          } else {
            source = ap.UrlSource(mediaUrl);
          }
        } else {
          final localPath = service.getLocalFilePathSync(mediaUrl);
          if (localPath != null) {
            source = ap.DeviceFileSource(localPath);
          } else {
            source = ap.UrlSource(mediaUrl);
          }
        }
        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }
        await _explanationAudioPlayer.setSource(source);
        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }
        await _explanationAudioPlayer.setPlaybackRate(
          _explanationPlaybackSpeed,
        );
        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }

        if (!_isExplanationAudioInitialized) {
          _explanationAudioPlayer.onPlayerStateChanged.listen((state) {
            if (mounted) {
              setState(() {
                _isVideoPlaying = state == ap.PlayerState.playing;
              });
              if (state == ap.PlayerState.playing) {
                _videoCheckTimer ??= Timer.periodic(
                  const Duration(milliseconds: 100),
                  (_) => _checkAudioPosition(),
                );
              } else {
                _videoCheckTimer?.cancel();
                _videoCheckTimer = null;
              }
            }
          });

          _explanationAudioPlayer.onDurationChanged.listen((d) {
            if (mounted) setState(() => _explanationAudioDuration = d);
          });

          _explanationAudioPlayer.onPositionChanged.listen((p) {
            if (!mounted) return;
            setState(() => _explanationAudioPosition = p);

            if (!_isAutoSyncEnabled ||
                _activeBoard.tadabburText == null ||
                !_showTadabbur) {
              return;
            }

            final paragraphs = _tadabburParagraphs(_activeBoard.tadabburText!);
            if (paragraphs.isEmpty ||
                _explanationAudioDuration.inMilliseconds <= 0) {
              return;
            }

            final totalDurationMs = _explanationAudioDuration.inMilliseconds;
            final currentMs = p.inMilliseconds;
            final totalChars = paragraphs.fold<int>(
              0,
              (acc, paragraph) => acc + paragraph.length,
            );
            if (totalChars <= 0) return;

            int accumulatedChars = 0;
            int newIndex = paragraphs.length - 1;
            for (int i = 0; i < paragraphs.length; i++) {
              accumulatedChars += paragraphs[i].length;
              final targetMs =
                  (accumulatedChars / totalChars) * totalDurationMs;
              if (currentMs <= targetMs) {
                newIndex = i;
                break;
              }
            }

            _setActiveTadabburParagraph(
              newIndex,
              paragraphCount: paragraphs.length,
              scrollRatio: currentMs / totalDurationMs,
            );
          });

          _explanationAudioPlayer.onPlayerComplete.listen((_) async {
            if (mounted) {
              if (_isExplanationLooping) {
                final int token = _fullscreenAudioToken;
                final mode = _fullscreenAudioMode;
                await _explanationAudioPlayer.seek(Duration.zero);
                if (!_isFullscreenPlaybackCurrent(token, mode)) return;
                if (_fullscreenAudioMode == _FullscreenAudioMode.explanation) {
                  await _explanationAudioPlayer.setPlaybackRate(
                    _explanationPlaybackSpeed,
                  );
                  if (!_isFullscreenPlaybackCurrent(token, mode)) return;
                }
                await _explanationAudioPlayer.resume();
              } else {
                setState(() => _isVideoPlaying = false);
                _clearActiveTadabburParagraph();
                if (widget.tadabburCompetitionContext != null &&
                    _showTadabbur) {
                  setState(() => _currentTadabburQuestionIndex = 0);
                  _startTadabburQuestions();
                }
                _explanationAudioPlayer.seek(Duration.zero);
                if (_fullscreenAudioMode == _FullscreenAudioMode.explanation &&
                    _isFullscreenContinuous) {
                  _autoAdvanceFullscreen(_FullscreenAudioMode.explanation);
                }
              }
            }
          });
        }

        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }
        if (mounted) {
          setState(() {
            _isExplanationAudioInitialized = true;
          });
        }

        // If user cancelled loading, don't resume
        if (!_isExplanationAudioLoading) return;
        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }

        // Auto play when loaded
        await _explanationAudioPlayer.resume();
        if (!_isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          return;
        }
        if (mounted) {
          setState(() {
            _isVideoPlaying = true;
            _showVideo = true;
          });
        }
      } catch (e) {
        debugPrint('Error loading explanation audio: $e');
        if (mounted &&
            _isFullscreenPlaybackCurrent(fullscreenToken, fullscreenMode)) {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text(
                'تعذر تحميل الشرح الصوتي. يرجى التأكد من الاتصال بالإنترنت.',
              ),
            ),
          );
        }
      } finally {
        if (mounted && _isFullscreenTokenCurrent(fullscreenToken)) {
          setState(() => _isExplanationAudioLoading = false);
        }
      }
    } else {
      // It's a YouTube video
      final videoId = YouTubeVideoUrl.videoId(mediaUrl) ?? '';
      if (videoId.isEmpty) {
        if (mounted) {
          if (isTadabburVideo) _closeExplanationPanel();
          AppNotice.show(
            context,
            const SnackBar(content: Text('رابط فيديو التدبر غير صالح.')),
          );
        }
        return;
      }

      // A player that left the screen reloads an empty page and drops the
      // commands sent before that, so every opening gets its own controller.
      _releaseVideoPlayer();
      final controller = YoutubePlayerController.fromVideoId(
        videoId: videoId,
        params: const YoutubePlayerParams(
          showControls: true,
          showFullscreenButton: true,
        ),
      );

      _videoController = controller;
      controller.listen((state) {
        if (_videoEnlargedLandscape &&
            _videoController == controller &&
            !controller.value.fullScreenOption.enabled) {
          _restoreVideoOrientation();
        }
        if (mounted && _videoController == controller) {
          // Note: YoutubePlayer state has its own PlayerState
          if (state.playerState == PlayerState.playing) {
            setState(() => _isVideoPlaying = true);
            _videoCheckTimer ??= Timer.periodic(
              const Duration(milliseconds: 100),
              (_) => _checkVideoPosition(),
            );
          } else {
            setState(() => _isVideoPlaying = false);
            _videoCheckTimer?.cancel();
            _videoCheckTimer = null;
            if (state.playerState == PlayerState.ended &&
                _isTadabburVideoPlayback) {
              _handleTadabburVideoEnded();
            }
          }
        }
      });
      if (!mounted) {
        controller.close();
        _videoController = null;
        return;
      }
      if (mounted) {
        setState(() {
          _isVideoInitialized = true;
        });
      }
    }
  }

  void _checkAudioPosition() async {
    if (!mounted || _isQuestionShowing) return;

    final position = await _explanationAudioPlayer.getCurrentPosition();
    final duration = await _explanationAudioPlayer.getDuration();
    if (position == null || !mounted) return;

    setState(() {
      _explanationAudioPosition = position;
      if (duration != null) {
        _explanationAudioDuration = duration;
      }
    });

    int currentSecond = position.inSeconds;
    if (currentSecond != _lastCheckedSecond) {
      _lastCheckedSecond = currentSecond;
      _checkQuestionsForAudio(currentSecond);
    }
  }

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
          builder: _themedQuestion((dialogContext, palette) => _QuestionDialog(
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
                    content: const Text('أحسنت! إجابة صحيحة، واصل بهذا التركيز'),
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
          )),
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
    if (pendingLoad != null && _activeBoard.effectiveTadabburQuestions.isEmpty) {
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
        builder: _themedQuestion((dialogContext, palette) => _QuestionDialog(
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
                  if (mounted && (_showTadabbur || _isTadabburVideoPlayback)) {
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
        )),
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
          builder: _themedQuestion((dialogContext, palette) => _QuestionDialog(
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
                    content: const Text('أحسنت! إجابة صحيحة، واصل بهذا التركيز'),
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
          )),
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

  List<int> _planRoutePartOrder(StudyPlan? plan) {
    if (plan == null) return const [];
    final seen = <int>{};
    final orderedParts = <int>[];
    for (final position in plan.routeOrderedPositions) {
      for (final partId in plan.partsForPosition(position)) {
        if (seen.add(partId)) orderedParts.add(partId);
      }
    }
    return orderedParts;
  }

  List<Board> get _contextualPlanBoardsInRouteOrder {
    final scheduledBoards = widget.contextualPlanBoards;
    if (widget.mode?.isPlan != true) {
      return const [];
    }
    return orderPlanBoardsByRoute(
      boards: scheduledBoards ?? const <Board>[],
      extraBoards: widget.contextualPlanExtraBoards,
      orderedRouteParts: _planRoutePartOrder(_planForProgressBadge),
    );
  }

  List<Board> get _scheduledPlanPlaybackBoards =>
      (widget.mode == AppMode.planReading ||
          widget.mode == AppMode.planMemorization)
      ? _contextualPlanBoardsInRouteOrder
      : const [];

  bool get _hasRoutinePlanScope =>
      widget.routineTitle != null &&
      widget.requiredBoards != null &&
      widget.requiredBoards!.isNotEmpty;

  bool get _hasContextualPlanScope =>
      (widget.mode?.isPlan == true && _planForProgressBadge != null) ||
      _hasRoutinePlanScope;

  bool get _usesScheduledPlanPlayback =>
      (widget.mode == AppMode.planReading ||
          widget.mode == AppMode.planMemorization) &&
      _continuousPlaybackSettings?.scope ==
          _ContinuousPlaybackScope.contextualPlan;

  bool _isSameBoard(Board first, Board second) =>
      first.partId == second.partId && first.boardId == second.boardId;

  String get _contextualPlanScopeLabel {
    if (_hasRoutinePlanScope) {
      return 'مقرر ${widget.routineTitle}';
    }
    switch (widget.mode) {
      case AppMode.planMemorization:
        return 'مقرر الحفظ';
      case AppMode.planReading:
        return 'مقرر التلاوة';
      default:
        return 'المقرر';
    }
  }

  int? _findPageIndex(int pageNumber) {
    for (var index = 0; index < _allBoards.length; index++) {
      if (_allBoards[index].pageNumber == pageNumber) return index;
    }
    return null;
  }

  Future<_ContinuousPlaybackSettings?> _showContinuousPlaybackDialog() async {
    if (!mounted || _allBoards.isEmpty || widget.sessionMode) return null;

    final hasPlanScope = _hasContextualPlanScope;
    var selectedScope =
        _continuousPlaybackSettings?.scope ??
        (hasPlanScope
            ? _ContinuousPlaybackScope.contextualPlan
            : _ContinuousPlaybackScope.currentPage);
    if (!hasPlanScope &&
        selectedScope == _ContinuousPlaybackScope.contextualPlan) {
      selectedScope = _ContinuousPlaybackScope.currentPage;
    }

    var repeatCount = _continuousPlaybackSettings?.repeatCount ?? 1;
    const repeatChoices = <int>[1, 2, 3, 5, 0];
    if (!repeatChoices.contains(repeatCount)) repeatCount = 1;

    final currentPage = _activeBoard.pageNumber ?? _currentPage;
    final endPageController = TextEditingController(
      text:
          _continuousPlaybackSettings?.endPageNumber?.toString() ??
          currentPage.toString(),
    );

    final result = await showDialog<_ContinuousPlaybackSettings>(
      context: context,
      barrierDismissible: true,
      builder: _themedReaderDialog((dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            String? pageError;
            final pageText = endPageController.text.trim();
            if (selectedScope == _ContinuousPlaybackScope.toPage) {
              if (pageText.isEmpty) {
                pageError = 'حدد صفحة النهاية';
              } else {
                final pageNumber = int.tryParse(pageText);
                final targetIndex = pageNumber == null
                    ? null
                    : _findPageIndex(pageNumber);
                if (pageNumber == null || targetIndex == null) {
                  pageError = 'أدخل صفحة متاحة في هذا السياق';
                } else if (targetIndex < _currentIndex) {
                  pageError = 'يجب أن تكون الصفحة بعد الصفحة الحالية';
                }
              }
            }

            final scopeItems = <DropdownMenuItem<_ContinuousPlaybackScope>>[
              const DropdownMenuItem(
                value: _ContinuousPlaybackScope.currentPage,
                child: Text('الصفحة الحالية'),
              ),
              if (hasPlanScope)
                DropdownMenuItem(
                  value: _ContinuousPlaybackScope.contextualPlan,
                  child: Text(_contextualPlanScopeLabel),
                ),
              const DropdownMenuItem(
                value: _ContinuousPlaybackScope.toPage,
                child: Text('إلى صفحة محددة'),
              ),
            ];

            return AlertDialog(
              backgroundColor: AppPalette.of(context).card,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 24,
              ),
              titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              contentPadding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
              actionsPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              title: Text(
                'إعداد التشغيل المتواصل',
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: AppPalette.of(context).text,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<_ContinuousPlaybackScope>(
                      initialValue: selectedScope,
                      isDense: true,
                      dropdownColor: AppPalette.of(context).cardAlt,
                      style: TextStyle(color: AppPalette.of(context).text, fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'النطاق',
                        labelStyle: TextStyle(color: AppPalette.of(context).mutedText),
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: AppPalette.of(context).border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: AppPalette.of(context).accent),
                        ),
                      ),
                      items: scopeItems,
                      onChanged: (value) {
                        if (value == null) return;
                        setDialogState(() => selectedScope = value);
                      },
                    ),
                    if (selectedScope == _ContinuousPlaybackScope.toPage) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: endPageController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          color: AppPalette.of(context).text,
                          fontSize: 14,
                        ),
                        decoration: InputDecoration(
                          labelText: 'صفحة النهاية',
                          labelStyle: TextStyle(color: AppPalette.of(context).mutedText),
                          errorText: pageError,
                          enabledBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: AppPalette.of(context).border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: AppPalette.of(context).accent),
                          ),
                        ),
                        onChanged: (_) => setDialogState(() {}),
                      ),
                    ],
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int>(
                      initialValue: repeatCount,
                      isDense: true,
                      dropdownColor: AppPalette.of(context).cardAlt,
                      style: TextStyle(color: AppPalette.of(context).text, fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'عدد المرات',
                        labelStyle: TextStyle(color: AppPalette.of(context).mutedText),
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: AppPalette.of(context).border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: AppPalette.of(context).accent),
                        ),
                      ),
                      items: repeatChoices
                          .map(
                            (value) => DropdownMenuItem<int>(
                              value: value,
                              child: Text(value == 0 ? 'مستمر' : '$value مرة'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setDialogState(() => repeatCount = value);
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('إلغاء'),
                ),
                FilledButton(
                  onPressed: pageError != null
                      ? null
                      : () {
                          final endPage =
                              selectedScope == _ContinuousPlaybackScope.toPage
                              ? int.tryParse(endPageController.text.trim())
                              : null;
                          Navigator.of(dialogContext).pop(
                            _ContinuousPlaybackSettings(
                              scope: selectedScope,
                              repeatCount: repeatCount,
                              endPageNumber: endPage,
                            ),
                          );
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppPalette.of(context).accent,
                    foregroundColor: AppPalette.of(context).onAccent,
                  ),
                  child: const Text('تفعيل'),
                ),
              ],
            );
          },
        );
      }),
    );
    endPageController.dispose();
    return result;
  }

  Future<void> _configureContinuousPlayback({
    bool forFullscreenRecitation = false,
  }) async {
    final settings = await _showContinuousPlaybackDialog();
    if (!mounted || settings == null || _allBoards.isEmpty) return;

    final requestedScheduledPlanScope =
        (widget.mode == AppMode.planReading ||
            widget.mode == AppMode.planMemorization) &&
        settings.scope == _ContinuousPlaybackScope.contextualPlan;
    var scheduledPlanBoards = const <Board>[];
    if (requestedScheduledPlanScope) {
      try {
        scheduledPlanBoards = await _loadPendingScheduledPlanPlaybackBoards();
      } catch (error) {
        debugPrint('Failed to refresh pending plan playback: $error');
        if (!mounted) return;
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('تعذر تحديث صفحات المقرر، حاول مرة أخرى'),
          ),
        );
        return;
      }
      if (!mounted) return;
      if (scheduledPlanBoards.isEmpty) {
        final message = widget.mode == AppMode.planReading
            ? 'لا توجد صفحات متبقية غير مقروءة في مقرر اليوم'
            : 'لا توجد صفحات متبقية غير مسمعة في مقرر اليوم';
        AppNotice.show(context, SnackBar(content: Text(message)));
        return;
      }
    }
    final usesScheduledPlanScope =
        requestedScheduledPlanScope && scheduledPlanBoards.isNotEmpty;
    final scheduledStartBoard = usesScheduledPlanScope
        ? _startingScheduledPlanPlaybackBoard(scheduledPlanBoards)
        : null;

    if (usesScheduledPlanScope && scheduledStartBoard == null) {
      AppNotice.show(
        context,
        const SnackBar(
          content: Text(
            'لا توجد صفحات متبقية بعد الصفحة الحالية في مقرر اليوم',
          ),
        ),
      );
      return;
    }

    final startIndex = settings.scope == _ContinuousPlaybackScope.contextualPlan
        ? (_hasRoutinePlanScope
              ? _currentIndex
              : (usesScheduledPlanScope
                    ? _allBoards.indexWhere(
                        (board) => _isSameBoard(board, scheduledStartBoard!),
                      )
                    : widget.mode == AppMode.planReading
                    ? _currentIndex
                    : 0))
        : _currentIndex;
    final endIndex = settings.scope == _ContinuousPlaybackScope.contextualPlan
        ? _allBoards.length - 1
        : settings.scope == _ContinuousPlaybackScope.currentPage
        ? _currentIndex
        : _findPageIndex(settings.endPageNumber ?? -1) ?? _currentIndex;
    final wasPlaying =
        _isPlaying &&
        (forFullscreenRecitation
            ? _fullscreenAudioMode == _FullscreenAudioMode.recitation
            : _fullscreenAudioMode == _FullscreenAudioMode.none);

    setState(() {
      _continuousPlaybackSettings = settings;
      _continuousPlanPlaybackBoards = usesScheduledPlanScope
          ? List<Board>.unmodifiable(scheduledPlanBoards)
          : const [];
      if (!usesScheduledPlanScope) {
        _continuousPlanPlaybackRouteParts = const [];
      }
      _continuousPlaybackStartIndex = startIndex < 0
          ? _currentIndex
          : startIndex;
      _continuousPlaybackEndIndex = endIndex;
      _continuousPlaybackCyclesCompleted = 0;
      _isRecitationLooping = false;
      if (forFullscreenRecitation) {
        _isFullscreenContinuous = true;
        _isContinuousPlay = false;
      } else {
        _isContinuousPlay = true;
        _isFullscreenContinuous = false;
      }
    });

    if (usesScheduledPlanScope) {
      final targetBoard = scheduledStartBoard!;
      if (!_isSameBoard(_activeBoard, targetBoard)) {
        if (wasPlaying) {
          await _audioPlayer.stop();
          if (mounted) setState(() => _isPlaying = false);
        }
        final navigated = await _navigateToPlanPlaybackBoard(
          targetBoard,
          fullscreenToken: forFullscreenRecitation
              ? _fullscreenAudioToken
              : null,
        );
        if (!mounted || !navigated || !wasPlaying) return;

        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        if (forFullscreenRecitation) {
          await _startFullscreenRecitation(isAutoAdvance: true);
        } else {
          await _toggleAudio();
        }
      }
      return;
    }

    if (startIndex != _currentIndex) {
      if (wasPlaying) {
        await _audioPlayer.stop();
        if (mounted) setState(() => _isPlaying = false);
      }
      await _navigateToContinuousIndex(startIndex);
      if (!mounted || !wasPlaying) return;

      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      if (forFullscreenRecitation) {
        await _startFullscreenRecitation(isAutoAdvance: true);
      } else {
        await _toggleAudio();
      }
    }
  }

  Board? _startingScheduledPlanPlaybackBoard(List<Board> orderedBoards) {
    return startingPlanBoardForPlayback(
      orderedBoards: orderedBoards,
      currentBoard: _activeBoard,
      orderedRouteParts: _continuousPlanPlaybackRouteParts.isNotEmpty
          ? _continuousPlanPlaybackRouteParts
          : _planRoutePartOrder(_planForProgressBadge),
    );
  }

  Future<List<Board>> _loadPendingScheduledPlanPlaybackBoards() async {
    final displayedPlan = _planForProgressBadge;
    if (displayedPlan == null) {
      throw StateError('The active study plan is unavailable.');
    }
    final studentUid = widget.studentUid ?? displayedPlan.studentUid;
    if (studentUid.isEmpty) {
      throw StateError('The study plan has no student.');
    }

    final now = DateTime.now();
    final studyPlanProvider = context.read<StudyPlanProvider>();
    final latestPlan = await FirestoreService().getStudyPlan(
      studentUid,
      planType: displayedPlan.planType,
      recalculateProgress: false,
    );
    if (latestPlan == null || latestPlan.id != displayedPlan.id) {
      throw StateError('The active study plan changed.');
    }
    final scheduled = await studyPlanProvider.getTodayScheduledBoards(
      studentUid: studentUid,
      plan: latestPlan,
      referenceDate: now,
    );
    if (!mounted) return const [];

    final routeParts = _planRoutePartOrder(latestPlan);
    final routeBoards = orderPlanBoardsByRoute(
      boards: scheduled.allSortedBoards,
      extraBoards: widget.contextualPlanExtraBoards,
      orderedRouteParts: routeParts,
    );
    final completedBoardKeys = <String>{};
    final today = PlanCalendar.today(
      latestPlan.calendarTimeZoneId,
      instant: now,
    );

    if (latestPlan.planType == 'reading') {
      for (final entry
          in scheduled.completedReadingBoardIdsTodayByPart.entries) {
        for (final boardId in entry.value) {
          completedBoardKeys.add(boardCompositeKey(entry.key, boardId));
        }
      }
      if (_readingPlanLocalCompletionDate == today) {
        completedBoardKeys.addAll(_readingPlanLocallyNewCompletionBoardKeys);
      }
      if (_hasCurrentReadingPlanAssignmentSnapshot(latestPlan, today)) {
        completedBoardKeys.addAll(_readingPlanExtraBoardKeys);
      }
    } else {
      final sessions = await FirebaseFirestore.instance
          .collection('sessions')
          .where('studentUid', isEqualTo: studentUid)
          .where('status', isEqualTo: 'completed')
          .get();
      final completedDocIdsToday = <String>{};
      for (final doc in sessions.docs) {
        final data = doc.data();
        if (data['planId'] != latestPlan.id ||
            (data['planType'] != null &&
                data['planType'] != latestPlan.planType)) {
          continue;
        }
        final endedAt =
            _dateFromSessionValue(data['endedAt']) ??
            _dateFromSessionValue(data['completedAt']) ??
            _dateFromSessionValue(data['requestedAt']);
        if (endedAt == null ||
            PlanCalendar.dayForInstant(
                  endedAt,
                  latestPlan.calendarTimeZoneId,
                ) !=
                today) {
          continue;
        }
        final completedDocIds = data['completedBoardDocIds'] as List?;
        if (completedDocIds == null) continue;
        completedDocIdsToday.addAll(completedDocIds.map((id) => id.toString()));
      }
      for (final board in routeBoards) {
        if (board.id != null && completedDocIdsToday.contains(board.id)) {
          completedBoardKeys.add(
            boardCompositeKey(board.partId, board.boardId),
          );
        }
      }
    }

    _continuousPlanPlaybackRouteParts = List<int>.unmodifiable(routeParts);
    return pendingPlanBoards(
      orderedBoards: routeBoards,
      completedBoardKeys: completedBoardKeys,
    );
  }

  DateTime? _dateFromSessionValue(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  Future<void> _toggleNormalContinuousPlayback() async {
    if (_isContinuousPlay) {
      if (mounted) {
        setState(() => _isContinuousPlay = false);
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('تم إيقاف التشغيل المتواصل'),
            duration: Duration(seconds: 1),
          ),
        );
      }
      return;
    }
    await _configureContinuousPlayback();
  }

  Future<void> _navigateToContinuousIndex(int targetIndex) async {
    if (!mounted || targetIndex == _currentIndex) return;
    if (targetIndex < 0 || targetIndex >= _allBoards.length) return;
    if (_isPageSoundEnabled) {
      _sfxPlayer.stop().then(
        (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
      );
    }
    await _animateToBoard(targetIndex);
  }

  bool _consumeContinuousCycle() {
    _continuousPlaybackCyclesCompleted++;
    final settings = _continuousPlaybackSettings;
    if (settings == null) return false;
    return settings.repeatCount == 0 ||
        _continuousPlaybackCyclesCompleted < settings.repeatCount;
  }

  Future<void> _continueNormalContinuousPlayback() async {
    final settings = _continuousPlaybackSettings;
    if (!_isContinuousPlay || settings == null) return;

    if (_usesScheduledPlanPlayback) {
      final targetBoard = _nextScheduledPlanPlaybackBoard();
      if (targetBoard == null) {
        if (mounted) setState(() => _isContinuousPlay = false);
        return;
      }
      final navigated = await _navigateToPlanPlaybackBoard(targetBoard);
      if (!mounted) return;
      if (!navigated) {
        setState(() => _isContinuousPlay = false);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (mounted && _isContinuousPlay && !_isPlaying) {
        await _toggleAudio();
      }
      return;
    }

    final reachedEnd = _currentIndex >= _continuousPlaybackEndIndex;
    final targetIndex = reachedEnd
        ? (_consumeContinuousCycle()
              ? _continuousPlaybackStartIndex
              : _currentIndex)
        : _currentIndex + 1;

    if (!_isContinuousPlay) return;
    if (reachedEnd && targetIndex == _currentIndex) {
      if (mounted) setState(() => _isContinuousPlay = false);
      return;
    }
    await _navigateToContinuousIndex(targetIndex);
    if (!mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (mounted && _isContinuousPlay && !_isPlaying) {
      await _toggleAudio();
    }
  }

  Future<void> _stopAudio() async {
    try {
      await _audioPlayer.stop();
      setState(() {
        _isPlaying = false;
        _showRecitationPlayer =
            false; // Add this state variable to toggle visibility of audio track UI
      });
    } catch (e) {
      debugPrint("Error stopping audio: $e");
    }
  }

  Future<void> _toggleAudio() async {
    if (_isAudioLoading) return;
    try {
      if (_isPlaying) {
        await _audioPlayer.pause();
        setState(() => _isPlaying = false);
      } else {
        setState(() {
          _showRecitationPlayer = true;
          _isAudioLoading = true;
          _fullscreenAudioMode = _FullscreenAudioMode.none;
        });
        String? finalAudioUrl;

        final reciterProvider = context.read<ReciterProvider>();
        final selectedReciter = reciterProvider.selectedReciter;
        final pageToUse = _activeBoard.pageNumber ?? _currentPage;

        if (selectedReciter != null && pageToUse > 0) {
          finalAudioUrl = selectedReciter.buildPageAudioUrl(pageToUse);
        } else {
          finalAudioUrl = _activeBoard.audioUrl;
          if (finalAudioUrl.isEmpty && pageToUse > 0) {
            finalAudioUrl = QuranLibrary.getAudioUrl(pageToUse);
          }
        }

        String directAudioUrl = _convertToDirectLink(finalAudioUrl);
        if (directAudioUrl.isNotEmpty) {
          // Pause explanation if it's playing
          if (_isVideoPlaying) {
            if (_isAudioExplanation) {
              _explanationAudioPlayer.pause();
            } else if (_isVideoInitialized) {
              _videoController?.pauseVideo();
            }
          }

          bool isCurrentPage() =>
              (_activeBoard.pageNumber ?? _currentPage) == pageToUse;
          try {
            final opened = await _openRecitation(
              directAudioUrl,
              isCurrent: isCurrentPage,
            );
            if (!opened) return;
          } catch (audioError) {
            if (!mounted || !isCurrentPage()) return;
            // محاولة احتياطية للصوت الافتراضي للمصحف في حال تعثر رابط القارئ المحدد
            if (selectedReciter != null && pageToUse > 0) {
              final defaultAudio = _convertToDirectLink(
                QuranLibrary.getAudioUrl(pageToUse),
              );
              if (defaultAudio.isNotEmpty && defaultAudio != directAudioUrl) {
                final fallbackSource = ap.UrlSource(defaultAudio);
                await _audioPlayer.play(fallbackSource);
                if (mounted) {
                  AppNotice.show(
                    context,
                    const SnackBar(
                      content: Text(
                        'تعذر تشغيل صوت القارئ المحدد، تم التبديل للصوت الافتراضي',
                      ),
                      duration: Duration(seconds: 3),
                    ),
                  );
                }
              } else {
                rethrow;
              }
            } else {
              rethrow;
            }
          }
          await _audioPlayer.setPlaybackRate(_playbackSpeed);
          if (mounted) setState(() => _isPlaying = true);
        }
      }
    } catch (e) {
      debugPrint("Recitation audio error: $e");
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text(
              "تعذر تشغيل التلاوة الصوتية، يرجى التحقق من اتصال الإنترنت",
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isAudioLoading = false);
      }
    }
  }

  void _showRecitersBottomSheet({bool showPlayerAfterSelection = false}) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: _themedReaderSheet((context) {
        return Consumer<ReciterProvider>(
          builder: (context, provider, child) {
            final reciters = provider.reciters;
            if (reciters.isEmpty) {
              return Padding(
                padding: EdgeInsets.all(20.0),
                child: Text(
                  'لا يوجد قراء متاحون حالياً.',
                  style: TextStyle(color: AppPalette.of(context).text),
                ),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Text(
                    'اختر القارئ المفضل',
                    style: TextStyle(
                      color: AppPalette.of(context).text,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: reciters.length,
                    itemBuilder: (context, index) {
                      final reciter = reciters[index];
                      final isSelected =
                          provider.selectedReciter?.id == reciter.id;
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isSelected
                              ? AppPalette.of(context).accent
                              : AppPalette.of(context).cardAlt,
                          child: Icon(
                            Icons.person,
                            color: isSelected ? AppPalette.of(context).onAccent : AppPalette.of(context).mutedText,
                          ),
                        ),
                        title: Text(
                          reciter.name,
                          style: TextStyle(color: AppPalette.of(context).text),
                        ),
                        subtitle: Text(
                          reciter.type,
                          style: TextStyle(color: AppPalette.of(context).mutedText),
                        ),
                        trailing: isSelected
                            ? Icon(
                                Icons.check_circle,
                                color: AppPalette.of(context).accent,
                              )
                            : null,
                        onTap: () async {
                          await provider.selectReciter(reciter.id);
                          if (!context.mounted) return;
                          Navigator.pop(context);
                          AppNotice.show(
                            context,
                            SnackBar(
                              content: Text(
                                'تم اختيار القارئ: ${reciter.name}',
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                          if (showPlayerAfterSelection) {
                            _startFullscreenRecitation(autoPlay: false);
                          }
                        },
                      );
                    },
                  ),
                ),
                ListTile(
                  leading: Icon(
                    Icons.restore,
                    color: AppPalette.of(context).warning,
                  ),
                  title: Text(
                    'الافتراضي (المصحف المعلم الأساسي)',
                    style: TextStyle(color: AppPalette.of(context).text),
                  ),
                  onTap: () async {
                    await provider.clearReciter();
                    if (!context.mounted) return;
                    Navigator.pop(context);
                  },
                ),
                const SizedBox(height: 10),
              ],
            );
          },
        );
      }),
    );
  }

  Future<void> _refreshReaderPosition() async {
    if (_isRefreshingReaderPosition || _isFlipping || _allBoards.isEmpty) {
      return;
    }
    setState(() => _isRefreshingReaderPosition = true);
    try {
      final tadabburCompetition = widget.tadabburCompetitionContext;
      if (tadabburCompetition != null) {
        final studentUid = widget.studentUid?.trim().isNotEmpty == true
            ? widget.studentUid!.trim()
            : FirebaseAuth.instance.currentUser?.uid.trim() ?? '';
        if (studentUid.isEmpty) {
          throw StateError('يلزم تسجيل الدخول لتحديث منافسة التدبر.');
        }
        final launch = await context
            .read<CompetitionProvider>()
            .resolveTadabburCompetitionStart(
              competitionId: tadabburCompetition.competitionId,
              studentId: studentUid,
              serverFresh: true,
            );
        if (!mounted) return;
        unawaited(
          Navigator.of(context).pushReplacement<void, void>(
            MaterialPageRoute<void>(
              builder: (_) => BoardViewerScreen(
                board: launch.board,
                partId: launch.board.partId,
                studentUid: studentUid,
                allBoards: [launch.board],
                requiredBoards: [launch.board],
                currentBoardIndex: 0,
                tadabburCompetitionContext: launch,
              ),
            ),
          ),
        );
        return;
      }
      if (widget.mode?.isCompetition == true) {
        await _pendingCompetitionProgressWrite;
      }
      if (widget.mode == AppMode.planReading) {
        await _pendingReadingPlanWrite;
        if (!mounted) return;
        final uid =
            widget.studentUid ?? context.read<app_auth.AuthProvider>().user?.uid;
        // Mushaf's refresh callback reloads the plan and replaces the viewer.
        if (uid == null) return;
        if (context.read<EvaluationProvider>().hasPendingSwipesFor(uid)) {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text('القراءات بانتظار المزامنة. حاول التحديث لاحقًا.'),
            ),
          );
          return;
        }
      }
      if (!mounted) return;
      final refreshRequested = widget.onRefreshRequested;
      if (refreshRequested != null) {
        await refreshRequested();
      } else {
        // Standalone viewers still get a fresh evaluation/mistake snapshot
        // without rebuilding the application shell.
        await _animateToBoard(_currentIndex);
      }
    } catch (error) {
      debugPrint('BoardViewerScreen: reader refresh failed: $error');
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(
            content: Text(switch (error) {
              NoTadabburPagesRemaining(:final message) => message,
              NoRecitationPagesRemaining(:final message) => message,
              _ => 'تعذر تحديث موضع القراءة. حاول مرة أخرى.',
            }),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRefreshingReaderPosition = false);
      }
    }
  }

  Future<String?> _resolveRecitationDirectUrl() async => _recitationUrlFor(
    _activeBoard,
    _activeBoard.pageNumber ?? _currentPage,
  );

  String? _recitationUrlFor(Board board, int page) {
    final selectedReciter = context.read<ReciterProvider>().selectedReciter;
    String url;
    if (selectedReciter != null && page > 0) {
      url = selectedReciter.buildPageAudioUrl(page);
    } else {
      url = board.audioUrl;
      if (url.isEmpty && page > 0) url = QuranLibrary.getAudioUrl(page);
    }
    final direct = _convertToDirectLink(url);
    return direct.isNotEmpty ? direct : null;
  }

  /// Opens a page's recitation from the device, then from the copy fetched
  /// while the previous page was playing, then from the network.
  /// [isCurrent] stops a failed copy from starting a page the reader has left;
  /// the result is then false.
  Future<bool> _openRecitation(
    String url, {
    required bool Function() isCurrent,
    bool autoPlay = true,
  }) async {
    Future<bool> open(ap.Source source) async {
      await (autoPlay
          ? _audioPlayer.play(source)
          : _audioPlayer.setSource(source));
      return true;
    }

    final service = DownloadService();
    if (kIsWeb && service.hasFileSync(url)) {
      final bytes = await service.getLocalFileBytes(url);
      if (!mounted || !isCurrent()) return false;
      return open(ap.BytesSource(bytes!));
    }
    final localPath = service.getLocalFilePathSync(url);
    if (localPath != null) return open(ap.DeviceFileSource(localPath));

    final preloaded = _recitationPreloader.bytesFor(url);
    if (preloaded != null) {
      try {
        return await open(ap.BytesSource(preloaded, mimeType: 'audio/mpeg'));
      } catch (error) {
        debugPrint('Preloaded recitation failed, streaming instead: $error');
        _recitationPreloader.forget(url);
        if (!mounted || !isCurrent()) return false;
      }
    }
    return open(ap.UrlSource(url));
  }

  /// Once the current page has played a few seconds, its own download no
  /// longer competes with the next page's.
  void _preloadNextRecitation(Duration position) {
    if (!mounted ||
        !_isPlaying ||
        _isRecitationLooping ||
        _recitationPreloader.isBusy ||
        position < const Duration(seconds: 5)) {
      return;
    }
    final next = _peekNextRecitationBoard();
    if (next == null) return;
    final url = _recitationUrlFor(next, next.pageNumber ?? 0);
    // Position events arrive many times a second; look at each page once.
    if (url == null || url == _checkedPreloadUrl) return;
    _checkedPreloadUrl = url;
    if (DownloadService().hasFileSync(url)) return;
    unawaited(_recitationPreloader.preload(url));
  }

  /// The page that follows, without consuming a repeat cycle.
  Board? _peekNextRecitationBoard() {
    final isContinuous = _isContinuousPlay || _isFullscreenContinuous;
    final settings = _continuousPlaybackSettings;
    final repeats =
        settings != null &&
        (settings.repeatCount == 0 ||
            _continuousPlaybackCyclesCompleted + 1 < settings.repeatCount);
    if (isContinuous && _usesScheduledPlanPlayback) {
      final boards = _continuousPlanPlaybackBoards.isNotEmpty
          ? _continuousPlanPlaybackBoards
          : _scheduledPlanPlaybackBoards;
      final index = boards.indexWhere(
        (board) => _isSameBoard(board, _activeBoard),
      );
      if (index < 0) return null;
      if (index < boards.length - 1) return boards[index + 1];
      return repeats ? boards.first : null;
    }
    var index = _currentIndex + 1;
    if (isContinuous &&
        settings != null &&
        _currentIndex >= _continuousPlaybackEndIndex) {
      if (!repeats) return null;
      index = _continuousPlaybackStartIndex;
    }
    return index >= 0 && index < _allBoards.length ? _allBoards[index] : null;
  }

  Future<void> _startFullscreenRecitation({
    bool isAutoAdvance = false,
    bool autoPlay = true,
  }) async {
    final int token = ++_fullscreenAudioToken;
    _dockSpaceWarningShown = false;
    if (mounted && _isFullscreenContinuous) {
      setState(() => _isRecitationLooping = false);
    }
    if (!await _preflightFullscreenSpace(token, isAutoAdvance: isAutoAdvance))
      return;
    // From here the open dock holds its own space; a failed or canceled start
    // gives the space back to the page.
    await _enqueueFullscreenOp(() async {
      try {
        await _runFullscreenRecitation(token, autoPlay);
      } finally {
        _releaseDockReservation(token);
      }
    });
  }

  Future<void> _runFullscreenRecitation(int token, bool autoPlay) async {
      if (!mounted) return;
      final selectedReciter = context.read<ReciterProvider>().selectedReciter;
      if (!_isFullscreenTokenCurrent(token)) return;
      await _resetFullscreenPlayback();
      if (!_isFullscreenTokenCurrent(token)) return;
      final String? directAudioUrl = await _resolveRecitationDirectUrl();
      if (!_isFullscreenTokenCurrent(token)) return;
      if (directAudioUrl == null) {
        if (mounted && _isFullscreenTokenCurrent(token)) {
          if (_fullscreenAudioMode != _FullscreenAudioMode.none) {
            setState(() {
              _fullscreenAudioMode = _FullscreenAudioMode.none;
              _showRecitationPlayer = false;
            });
          }
          AppNotice.show(
            context,
            const SnackBar(
              content: Text("تعذر العثور على رابط التلاوة الصوتية لهذه الصفحة"),
            ),
          );
        }
        return;
      }
      if (mounted) {
        setState(() {
          _fullscreenAudioMode = _FullscreenAudioMode.recitation;
          _showVideo = false;
          _isAudioExplanation = false;
          _showRecitationPlayer = true;
          _isPlaying = false;
          _isVideoPlaying = false;
          _isExplanationAudioLoading = false;
          _isAudioLoading = true;
        });
      }
      try {
        // Choosing a reciter opens and prepares the player, but waits for an
        // explicit play action before emitting audio.
        await _openRecitation(
          directAudioUrl,
          autoPlay: autoPlay,
          isCurrent: () => _isFullscreenPlaybackCurrent(
            token,
            _FullscreenAudioMode.recitation,
          ),
        );
        if (!_isFullscreenPlaybackCurrent(
          token,
          _FullscreenAudioMode.recitation,
        )) {
          return;
        }
        await _audioPlayer.setPlaybackRate(_playbackSpeed);
        if (!_isFullscreenPlaybackCurrent(
          token,
          _FullscreenAudioMode.recitation,
        )) {
          return;
        }
        if (mounted) setState(() => _isPlaying = autoPlay);
      } catch (e) {
        debugPrint("Fullscreen recitation audio error: $e");
        if (!_isFullscreenPlaybackCurrent(
          token,
          _FullscreenAudioMode.recitation,
        )) {
          return;
        }
        // محاولة تشغيل الصوت الافتراضي للمصحف في حال تعثر رابط القارئ المحدد
        if (selectedReciter != null) {
          try {
            final pageToUse = _activeBoard.pageNumber ?? _currentPage;
            final defaultAudioUrl = _convertToDirectLink(
              QuranLibrary.getAudioUrl(pageToUse),
            );
            if (defaultAudioUrl.isNotEmpty &&
                defaultAudioUrl != directAudioUrl) {
              final service = DownloadService();
              ap.Source fallbackSource;
              if (kIsWeb) {
                if (service.hasFileSync(defaultAudioUrl)) {
                  final bytes = await service.getLocalFileBytes(
                    defaultAudioUrl,
                  );
                  fallbackSource = ap.BytesSource(bytes!);
                } else {
                  fallbackSource = ap.UrlSource(defaultAudioUrl);
                }
              } else {
                final localPath = service.getLocalFilePathSync(defaultAudioUrl);
                if (localPath != null) {
                  fallbackSource = ap.DeviceFileSource(localPath);
                } else {
                  fallbackSource = ap.UrlSource(defaultAudioUrl);
                }
              }
              if (!_isFullscreenPlaybackCurrent(
                token,
                _FullscreenAudioMode.recitation,
              )) {
                return;
              }
              if (autoPlay) {
                await _audioPlayer.play(fallbackSource);
              } else {
                await _audioPlayer.setSource(fallbackSource);
              }
              if (!_isFullscreenPlaybackCurrent(
                token,
                _FullscreenAudioMode.recitation,
              )) {
                return;
              }
              await _audioPlayer.setPlaybackRate(_playbackSpeed);
              if (mounted) {
                setState(() => _isPlaying = autoPlay);
                AppNotice.show(
                  context,
                  const SnackBar(
                    content: Text(
                      'تعذر تشغيل صوت القارئ المحدد، تم التبديل للصوت الافتراضي',
                    ),
                    duration: Duration(seconds: 3),
                  ),
                );
              }
              return;
            }
          } catch (fallbackError) {
            debugPrint("Fallback recitation error: $fallbackError");
          }
        }

        if (!_isFullscreenPlaybackCurrent(
          token,
          _FullscreenAudioMode.recitation,
        )) {
          return;
        }
        if (mounted) {
          setState(() {
            _fullscreenAudioMode = _FullscreenAudioMode.none;
            _showRecitationPlayer = false;
          });
        }
        if (mounted) {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text(
                "تعذر تشغيل التلاوة الصوتية، يرجى التحقق من اتصال الإنترنت",
              ),
            ),
          );
        }
      } finally {
        if (mounted && _isFullscreenTokenCurrent(token)) {
          setState(() => _isAudioLoading = false);
        }
      }
  }

  Future<void> _startFullscreenExplanation({bool isAutoAdvance = false}) async {
    final int token = ++_fullscreenAudioToken;
    _dockSpaceWarningShown = false;
    if (mounted && _isFullscreenContinuous) {
      setState(() => _isExplanationLooping = false);
    }
    final hasAudio = await _hasAvailableFullscreenExplanationAudio();
    if (!hasAudio) {
      await _enqueueFullscreenOp(() async {
        if (!_isFullscreenTokenCurrent(token)) return;
        if (_fullscreenAudioMode != _FullscreenAudioMode.none) {
          await _resetFullscreenPlayback(clearMode: true);
        }
        if (!_isFullscreenTokenCurrent(token)) return;
        if (mounted && !isAutoAdvance) {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text('لم يتم إضافة التدبر بعد لهذه الصفحة'),
            ),
          );
        }
      });
      return;
    }
    if (!await _preflightFullscreenSpace(token, isAutoAdvance: isAutoAdvance))
      return;
    // From here the open dock holds its own space; a failed or canceled start
    // gives the space back to the page.
    await _enqueueFullscreenOp(() async {
      try {
        await _runFullscreenExplanation(token);
      } finally {
        _releaseDockReservation(token);
      }
    });
  }

  Future<void> _runFullscreenExplanation(int token) async {
      if (!_isFullscreenTokenCurrent(token)) return;
      await _resetFullscreenPlayback();
      if (!_isFullscreenTokenCurrent(token)) return;
      if (mounted) {
        setState(() {
          _fullscreenAudioMode = _FullscreenAudioMode.explanation;
          _isPlaying = false;
          _showRecitationPlayer = false;
          _isExplanationAudioLoading = false;
        });
      }
      await _playExplanation(
        isYoutube: false,
        keepFullscreenDock: true,
        fullscreenToken: token,
        fullscreenMode: _FullscreenAudioMode.explanation,
      );
  }

  Future<void> _closeFullscreenDock() async {
    _fullscreenAudioToken++;
    await _enqueueFullscreenOp(_closeFullscreenDockNow);
  }

  Future<void> _closeFullscreenDockNow() async {
    await _resetFullscreenPlayback(clearMode: true);
    if (mounted) {
      setState(() {
        _isFullscreenContinuous = false;
      });
    }
  }

  void _toggleFullscreenRepeat(bool isRecitation) {
    setState(() {
      if (isRecitation) {
        _isRecitationLooping = !_isRecitationLooping;
        if (_isRecitationLooping) {
          _isFullscreenContinuous = false;
        }
      } else {
        _isExplanationLooping = !_isExplanationLooping;
        if (_isExplanationLooping) {
          _isFullscreenContinuous = false;
        }
      }
    });
  }

  Future<void> _toggleFullscreenContinuous(bool isRecitation) async {
    if (isRecitation) {
      if (_isFullscreenContinuous) {
        if (mounted) setState(() => _isFullscreenContinuous = false);
      } else {
        await _configureContinuousPlayback(forFullscreenRecitation: true);
      }
      return;
    }

    setState(() {
      _isFullscreenContinuous = !_isFullscreenContinuous;
      if (_isFullscreenContinuous) {
        if (isRecitation) {
          _isRecitationLooping = false;
        } else {
          _isExplanationLooping = false;
        }
      }
    });
  }

  // Idempotent fullscreen playback reset: stops both players, pauses the
  // video, and clears the loading flags. With clearMode it also removes the
  // dock/mode state. Safe to call from the serialized queue or terminal paths.
  Future<void> _resetFullscreenPlayback({bool clearMode = false}) async {
    try {
      await _audioPlayer.stop();
      await _explanationAudioPlayer.stop();
    } catch (e) {
      debugPrint("Error resetting fullscreen audio: $e");
    }
    _videoController?.pauseVideo();
    if (!mounted) return;
    setState(() {
      _isAudioLoading = false;
      _isExplanationAudioLoading = false;
      if (clearMode) {
        _fullscreenAudioMode = _FullscreenAudioMode.none;
        _isPlaying = false;
        _isVideoPlaying = false;
        _showVideo = false;
        _showRecitationPlayer = false;
        _isAudioExplanation = false;
      }
    });
  }

  // Preflight the exact dock geometry before any fullscreen source/play
  // operation is enqueued. If the page is not yet laid out, defer the start
  // decision until after layout. On insufficient space, leaves both players
  // stopped, mode none, and no dock, and shows the established feedback.
  Future<bool> _preflightFullscreenSpace(
    int token, {
    bool isAutoAdvance = false,
  }) async {
    // An outdated start must not replace the reservation of a newer one.
    if (!_isFullscreenTokenCurrent(token)) return false;
    final alreadyReserved = _isDockReserved;
    setState(() => _dockReservation.request(token));
    if (!isAutoAdvance || !alreadyReserved) {
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!_isFullscreenTokenCurrent(token)) {
      _releaseDockReservation(token);
      return false;
    }
    if (!mounted) return false;
    if (_dockFitsBelowPage() ?? false) return true;
    _releaseDockReservation(token);
    if (!_dockSpaceWarningShown) {
      if (_fullscreenAudioMode != _FullscreenAudioMode.none) {
        _closeFullscreenDock();
      }
      _showDockSpaceWarning();
    }
    return false;
  }

  // Null while the page is not laid out yet.
  bool? _dockFitsBelowPage() {
    final page = _pageAreaKey.currentContext?.findRenderObject() as RenderBox?;
    final stack = _dockStackKey.currentContext?.findRenderObject() as RenderBox?;
    if (page == null || !page.hasSize || stack == null || !stack.hasSize) {
      return null;
    }
    return MushafDockLayout(MediaQuery.paddingOf(context).bottom).fits(
      pageHeight: page.size.height,
      pageBottom: page
          .localToGlobal(Offset(0, page.size.height), ancestor: stack)
          .dy,
      stackHeight: stack.size.height,
    );
  }

  void _showDockSpaceWarning() {
    if (_dockSpaceWarningShown) return;
    _dockSpaceWarningShown = true;
    AppNotice.show(
      context,
      const SnackBar(
        content: Text('مساحة الشاشة غير كافية لعرض المشغل أسفل الصفحة.'),
      ),
    );
  }

  void _releaseDockReservation(int token) {
    if (mounted) setState(() => _dockReservation.release(token));
  }

  bool _isFullscreenTokenCurrent(int? token) {
    if (token == null) return true;
    return mounted && token == _fullscreenAudioToken;
  }

  bool _isFullscreenPlaybackCurrent(int? token, _FullscreenAudioMode? mode) {
    if (token == null || mode == null) return true;
    return mounted &&
        token == _fullscreenAudioToken &&
        _fullscreenAudioMode == mode;
  }

  Future<void> _enqueueFullscreenOp(Future<void> Function() action) {
    final Future<void> future = _fullscreenOpTail.then((_) async {
      try {
        await action();
      } catch (e) {
        debugPrint('Fullscreen audio op error: $e');
      }
    });
    _fullscreenOpTail = future;
    return future;
  }

  void _stopDockOnManualNavigation() {
    // Invalidate every pending or active fullscreen intent, even one that has
    // not yet claimed its mode, so a queued start can never resolve against the
    // newly navigated board after the user explicitly navigated away.
    _fullscreenAudioToken++;
    if (_fullscreenAudioMode != _FullscreenAudioMode.none) {
      _closeFullscreenDock();
    }
  }

  Future<void> _autoAdvanceFullscreen(_FullscreenAudioMode mode) async {
    final int token = ++_fullscreenAudioToken;
    int targetIndex;

    if (mode == _FullscreenAudioMode.recitation &&
        _isFullscreenContinuous &&
        _usesScheduledPlanPlayback) {
      final targetBoard = _nextScheduledPlanPlaybackBoard();
      if (targetBoard == null) {
        await _closeFullscreenDock();
        return;
      }
      final navigated = await _navigateToPlanPlaybackBoard(
        targetBoard,
        fullscreenToken: token,
      );
      if (!mounted || !navigated) return;
      if (token != _fullscreenAudioToken ||
          _fullscreenAudioMode != mode ||
          !_isSameBoard(_activeBoard, targetBoard)) {
        return;
      }
      await WidgetsBinding.instance.endOfFrame;
      if (token != _fullscreenAudioToken) return;
      _startFullscreenRecitation(isAutoAdvance: true);
      return;
    }

    if (mode == _FullscreenAudioMode.recitation &&
        _continuousPlaybackSettings != null &&
        _isFullscreenContinuous) {
      final reachedEnd = _currentIndex >= _continuousPlaybackEndIndex;
      if (reachedEnd) {
        if (!_consumeContinuousCycle()) {
          await _closeFullscreenDock();
          return;
        }
        targetIndex = _continuousPlaybackStartIndex;
      } else {
        targetIndex = _currentIndex + 1;
      }
    } else {
      if (_currentIndex >= _allBoards.length - 1) {
        await _closeFullscreenDock();
        return;
      }
      targetIndex = _currentIndex + 1;
    }

    await _navigateToContinuousIndex(targetIndex);
    if (!mounted) return;
    if (token != _fullscreenAudioToken) return;
    if (_fullscreenAudioMode != mode) return;
    if (_currentIndex != targetIndex) return;

    // Explicitly wait for layout frame completion so the dock space logic isn't racing the flip.
    await WidgetsBinding.instance.endOfFrame;
    if (token != _fullscreenAudioToken) return;

    if (mode == _FullscreenAudioMode.recitation) {
      _startFullscreenRecitation(isAutoAdvance: true);
    } else {
      _startFullscreenExplanation(isAutoAdvance: true);
    }
  }

  Board? _nextScheduledPlanPlaybackBoard() {
    final boards = _continuousPlanPlaybackBoards.isNotEmpty
        ? _continuousPlanPlaybackBoards
        : _scheduledPlanPlaybackBoards;
    if (boards.isEmpty) return null;

    final currentIndex = boards.indexWhere(
      (board) => _isSameBoard(board, _activeBoard),
    );
    if (currentIndex < 0) {
      return nextPlanBoardAfter(
        orderedBoards: boards,
        currentBoard: _activeBoard,
        orderedRouteParts: _continuousPlanPlaybackRouteParts.isNotEmpty
            ? _continuousPlanPlaybackRouteParts
            : _planRoutePartOrder(_planForProgressBadge),
      );
    }
    if (currentIndex < boards.length - 1) return boards[currentIndex + 1];
    return _consumeContinuousCycle() ? boards.first : null;
  }

  Future<bool> _navigateToPlanPlaybackBoard(
    Board targetBoard, {
    int? fullscreenToken,
  }) async {
    if (!mounted || _allBoards.isEmpty) return false;
    if (fullscreenToken != null &&
        !_isFullscreenTokenCurrent(fullscreenToken)) {
      return false;
    }

    final currentPartIndex = _allBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (currentPartIndex >= 0) {
      await _navigateToContinuousIndex(currentPartIndex);
      return mounted &&
          (fullscreenToken == null ||
              _isFullscreenTokenCurrent(fullscreenToken)) &&
          _isSameBoard(_activeBoard, targetBoard);
    }

    List<Board> targetPartBoards;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('boards')
          .where('partId', isEqualTo: targetBoard.partId)
          .get();
      targetPartBoards = snapshot.docs
          .map((doc) => Board.fromFirestore(doc.id, doc.data()))
          .toList();
    } catch (error) {
      debugPrint('Failed to load plan playback part: $error');
      targetPartBoards = _contextualPlanBoardsInRouteOrder
          .where((board) => board.partId == targetBoard.partId)
          .toList();
    }
    if (!mounted ||
        (fullscreenToken != null &&
            !_isFullscreenTokenCurrent(fullscreenToken))) {
      return false;
    }

    targetPartBoards.sort((a, b) => a.boardId.compareTo(b.boardId));
    if (!targetPartBoards.any((board) => _isSameBoard(board, targetBoard))) {
      targetPartBoards.add(targetBoard);
      targetPartBoards.sort((a, b) => a.boardId.compareTo(b.boardId));
    }

    final targetIndex = targetPartBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (targetIndex < 0) return false;
    await _animateToBoard(targetIndex, targetBoards: targetPartBoards);
    return mounted &&
        (fullscreenToken == null ||
            _isFullscreenTokenCurrent(fullscreenToken)) &&
        _isSameBoard(_activeBoard, targetBoard);
  }

  bool? _knownFullscreenAudio(String url) {
    if (url.isEmpty) return false;
    if (widget.tadabburCompetitionContext != null ||
        DownloadService().hasFileSync(url)) {
      return true;
    }
    return _explanationAvailabilityCache[url];
  }

  Future<bool> _hasAvailableFullscreenExplanationAudio([
    String? selectedUrl,
  ]) async {
    final url =
        selectedUrl ??
        _explanationUrlForPage(_activeBoard.pageNumber ?? _currentPage);
    final known = _knownFullscreenAudio(url);
    if (known != null) return known;
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final client = http.Client();
    try {
      final status = await probeTadabburAudioHeaders(client, uri);
      final isAvailable = status >= 200 && status < 400;
      if (isAvailable || status == 404 || status == 410) {
        _explanationAvailabilityCache[url] = isAvailable;
      }
      return isAvailable;
    } catch (_) {
      // A transient network/CORS failure must not permanently hide a valid
      // explanation; the next chooser opening will retry the probe.
      return false;
    } finally {
      client.close();
    }
  }

  bool get _hasFullscreenTadabburText =>
      (_activeBoard.tadabburText ?? '').trim().isNotEmpty;

  String get _effectiveTadabburVideoUrl {
    final pageVideo = _activeBoard.tadabburVideoUrl.trim();
    if (YouTubeVideoUrl.isValid(pageVideo)) return pageVideo;
    final legacyPageVideo = _activeBoard.videoUrl.trim();
    return YouTubeVideoUrl.isValid(legacyPageVideo) ? legacyPageVideo : '';
  }

  String _explanationUrlForPage(int pageNumber) {
    final competition = widget.tadabburCompetitionContext;
    if (competition != null && competition.pageNumber == pageNumber) {
      return competition.explanationAudioUrl?.trim() ?? '';
    }
    return QuranLibrary.getExplanationUrl(pageNumber).trim();
  }

  // The entry point remains available so a page with no resources can explain
  // that tadabbur has not been added; the chooser performs the real audio
  // availability probe before exposing the audio option.
  bool get _hasFullscreenTadabburResource =>
      _hasFullscreenTadabburText ||
      _effectiveTadabburVideoUrl.isNotEmpty ||
      _explanationUrlForPage(
        _activeBoard.pageNumber ?? _currentPage,
      ).isNotEmpty;

  void _setTadabburReadingState({required bool active, bool paused = false}) {
    if (!mounted) return;
    setState(() {
      _isTadabburReading = active;
      _isTadabburReadingPaused = paused;
    });
  }

  List<TadabburReadingVoice> get _tadabburReadingVoicesForLanguage =>
      _availableTadabburReadingVoices
          .where(
            (voice) => voice.language
                .toLowerCase()
                .replaceAll('_', '-')
                .startsWith(_tadabburReadingLanguage == 'en' ? 'en' : 'ar'),
          )
          .toList(growable: false);

  String? get _effectiveTadabburReadingVoiceName {
    final selected = _tadabburReadingVoiceName;
    if (selected == null || selected.trim().isEmpty) return null;
    return _tadabburReadingVoicesForLanguage.any(
          (voice) => voice.name == selected,
        )
        ? selected
        : null;
  }

  Future<void> _loadTadabburReadingSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final savedLanguage = prefs.getString('tadabbur_reading_language');
    final savedVoice = prefs.getString('tadabbur_reading_voice');
    final savedRate = prefs.getDouble('tadabbur_reading_rate');
    if (mounted) {
      setState(() {
        _tadabburReadingLanguage = savedLanguage == 'en' ? 'en' : 'ar';
        _tadabburReadingVoiceName = savedVoice?.isNotEmpty == true
            ? savedVoice
            : null;
        _tadabburReadingRate = savedRate == null
            ? 1
            : savedRate.clamp(.75, 1.25).toDouble();
      });
    }

    final voices = await _tadabburReadingService.getVoices();
    if (mounted) {
      setState(() => _availableTadabburReadingVoices = voices);
    }
  }

  Future<void> _refreshTadabburReadingVoices() async {
    final voices = await _tadabburReadingService.getVoices();
    if (!mounted) return;
    final current = _availableTadabburReadingVoices;
    final changed =
        voices.length != current.length ||
        voices.asMap().entries.any(
          (entry) =>
              entry.key >= current.length ||
              entry.value.name != current[entry.key].name ||
              entry.value.language != current[entry.key].language,
        );
    if (changed) {
      setState(() => _availableTadabburReadingVoices = voices);
    }
  }

  Future<void> _saveTadabburReadingSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'tadabbur_reading_language',
      _tadabburReadingLanguage,
    );
    await prefs.setDouble('tadabbur_reading_rate', _tadabburReadingRate);
    final selectedVoice = _tadabburReadingVoiceName;
    if (selectedVoice == null || selectedVoice.isEmpty) {
      await prefs.remove('tadabbur_reading_voice');
    } else {
      await prefs.setString('tadabbur_reading_voice', selectedVoice);
    }
  }

  Future<void> _changeTadabburReadingLanguage(String language) async {
    if (language != 'ar' && language != 'en') return;
    if (language == _tadabburReadingLanguage) return;
    final restart = _isTadabburReading;
    await _tadabburReadingService.stop();
    if (!mounted) return;
    setState(() {
      _tadabburReadingLanguage = language;
      _tadabburReadingVoiceName = null;
      _isTadabburReading = false;
      _isTadabburReadingPaused = false;
    });
    await _saveTadabburReadingSettings();
    if (restart) unawaited(_speakTadabburReading());
  }

  Future<void> _selectTadabburReadingVoice(String? voiceName) async {
    final restart = _isTadabburReading;
    await _tadabburReadingService.stop();
    if (!mounted) return;
    setState(() {
      _tadabburReadingVoiceName = voiceName?.isNotEmpty == true
          ? voiceName
          : null;
      _isTadabburReading = false;
      _isTadabburReadingPaused = false;
    });
    await _saveTadabburReadingSettings();
    if (restart) unawaited(_speakTadabburReading());
  }

  void _stopTadabburReading({
    bool updateState = true,
    bool clearParagraph = true,
  }) {
    final wasReading = _isTadabburReading || _isTadabburReadingPaused;
    unawaited(_tadabburReadingService.stop());
    if (updateState && wasReading) {
      _setTadabburReadingState(active: false);
    }
    if (clearParagraph) _clearActiveTadabburParagraph();
  }

  void _stopAiTadabburReading({
    bool updateState = true,
    bool clearParagraph = true,
  }) {
    _aiTadabburRequestGeneration++;
    _isAiTadabburSequenceRunning = false;
    final completion = _aiTadabburAudioCompletion;
    _aiTadabburAudioCompletion = null;
    if (completion != null && !completion.isCompleted) {
      completion.complete();
    }
    unawaited(_aiTadabburPlayer.stop());
    if (updateState &&
        mounted &&
        (_isAiTadabburReading || _isAiTadabburLoading)) {
      setState(() {
        _isAiTadabburReading = false;
        _isAiTadabburLoading = false;
      });
    }
    if (clearParagraph) _clearActiveTadabburParagraph();
  }

  Future<void> _playAiTadabburParagraphs(String source, int generation) async {
    final paragraphs = _tadabburParagraphs(source);
    _isAiTadabburSequenceRunning = true;

    try {
      for (var index = 0; index < paragraphs.length; index++) {
        if (!mounted || generation != _aiTadabburRequestGeneration) return;

        final explanation = TadabburReadingService.extractExplanationText(
          paragraphs[index],
        );
        if (explanation.isEmpty) continue;

        await _playAiTadabburChunks(
          explanation,
          generation,
          paragraphIndex: index,
          paragraphCount: paragraphs.length,
        );
      }

      if (mounted && generation == _aiTadabburRequestGeneration) {
        setState(() {
          _isAiTadabburReading = false;
          _isAiTadabburLoading = false;
        });
        _clearActiveTadabburParagraph();
      }
    } finally {
      _isAiTadabburSequenceRunning = false;
      final completion = _aiTadabburAudioCompletion;
      _aiTadabburAudioCompletion = null;
      if (completion != null && !completion.isCompleted) {
        completion.complete();
      }
    }
  }

  List<String> _splitAiTtsText(String text, {int maxCharacters = 1800}) {
    final words = text.trim().split(RegExp(r'\s+'));
    final chunks = <String>[];
    final current = StringBuffer();
    var currentLength = 0;

    for (final word in words) {
      if (word.isEmpty) continue;
      final separatorLength = currentLength == 0 ? 0 : 1;
      if (currentLength > 0 &&
          currentLength + separatorLength + word.length > maxCharacters) {
        chunks.add(current.toString());
        current
          ..clear()
          ..write(word);
        currentLength = word.length;
      } else {
        if (separatorLength > 0) current.write(' ');
        current.write(word);
        currentLength += separatorLength + word.length;
      }
    }
    if (currentLength > 0) chunks.add(current.toString());
    return chunks;
  }

  Future<void> _playAiTadabburChunks(
    String text,
    int generation, {
    int? paragraphIndex,
    int? paragraphCount,
  }) async {
    for (final chunk in _splitAiTtsText(text)) {
      if (!mounted || generation != _aiTadabburRequestGeneration) return;

      final audio = await AiTtsService.generateSpeech(
        chunk,
        voice: _selectedAiTadabburVoice,
      );
      if (!mounted || generation != _aiTadabburRequestGeneration) return;

      final completion = Completer<void>();
      _aiTadabburAudioCompletion = completion;
      await _aiTadabburPlayer.play(
        ap.BytesSource(audio, mimeType: 'audio/wav'),
      );
      if (!mounted || generation != _aiTadabburRequestGeneration) return;

      if (_isAiTadabburLoading || !_isAiTadabburReading) {
        setState(() {
          _isAiTadabburLoading = false;
          _isAiTadabburReading = true;
        });
      }
      if (paragraphIndex != null && paragraphCount != null) {
        _setActiveTadabburParagraph(
          paragraphIndex,
          paragraphCount: paragraphCount,
        );
      }

      await completion.future;
      if (identical(_aiTadabburAudioCompletion, completion)) {
        _aiTadabburAudioCompletion = null;
      }
    }
  }

  Future<void> _toggleAiTadabburReading() async {
    if (_isAiTadabburLoading) return;
    if (_isAiTadabburReading) {
      _stopAiTadabburReading();
      return;
    }

    final source = _activeBoard.tadabburText ?? '';
    final explanation = TadabburReadingService.extractExplanationText(source);
    if (explanation.isEmpty) {
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('لا يوجد نص رمادي قابل للقراءة.')),
        );
      }
      return;
    }

    _stopTadabburReading();
    final generation = ++_aiTadabburRequestGeneration;
    if (mounted) setState(() => _isAiTadabburLoading = true);

    try {
      if (_isAutoSyncEnabled) {
        await _playAiTadabburParagraphs(source, generation);
        return;
      }

      await _playAiTadabburChunks(explanation, generation);
      if (!mounted || generation != _aiTadabburRequestGeneration) return;
      if (mounted &&
          generation == _aiTadabburRequestGeneration &&
          _isAiTadabburReading) {
        setState(() {
          _isAiTadabburLoading = false;
          _isAiTadabburReading = true;
        });
      }
    } catch (error) {
      if (!mounted || generation != _aiTadabburRequestGeneration) return;
      setState(() {
        _isAiTadabburLoading = false;
        _isAiTadabburReading = false;
      });
      _clearActiveTadabburParagraph();
      AppNotice.show(
        context,
        SnackBar(content: Text('تعذر تشغيل قارئ الذكاء الاصطناعي: $error')),
      );
    }
  }

  Future<void> _toggleTadabburReading() async {
    if (!_tadabburReadingService.supported) {
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('القراءة الصوتية غير متاحة على هذه المنصة.'),
          ),
        );
      }
      return;
    }

    if (_isTadabburReading) {
      if (_isTadabburReadingPaused) {
        await _tadabburReadingService.resume();
        _setTadabburReadingState(active: true);
      } else {
        await _tadabburReadingService.pause();
        _setTadabburReadingState(active: true, paused: true);
      }
      return;
    }

    unawaited(_speakTadabburReading());
  }

  Future<void> _speakTadabburReading() async {
    final source = _activeBoard.tadabburText ?? '';
    final readableText = TadabburReadingService.extractExplanationText(source);
    if (readableText.isEmpty) {
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('لا يوجد نص شرح قابل للقراءة بعد تجاوز الآيات.'),
          ),
        );
      }
      return;
    }

    _setTadabburReadingState(active: true);
    void handleStarted() => _setTadabburReadingState(active: true);
    void handleFinished() {
      _setTadabburReadingState(active: false);
      _clearActiveTadabburParagraph();
    }

    void handleParagraphStarted(int index) {
      _setActiveTadabburParagraph(
        index,
        paragraphCount: _tadabburParagraphs(source).length,
      );
    }

    void handleError(Object error) {
      _setTadabburReadingState(active: false);
      _clearActiveTadabburParagraph();
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text('تعذر تشغيل القراءة الصوتية: $error')),
        );
      }
    }

    if (_isAutoSyncEnabled) {
      await _tadabburReadingService.speakParagraphs(
        _tadabburParagraphs(source),
        language: _tadabburReadingLanguage,
        rate: _tadabburReadingRate,
        voiceName: _effectiveTadabburReadingVoiceName,
        onStarted: handleStarted,
        onParagraphStarted: handleParagraphStarted,
        onFinished: handleFinished,
        onError: handleError,
      );
      return;
    }

    await _tadabburReadingService.speak(
      source,
      language: _tadabburReadingLanguage,
      rate: _tadabburReadingRate,
      voiceName: _effectiveTadabburReadingVoiceName,
      onStarted: handleStarted,
      onFinished: handleFinished,
      onError: handleError,
    );
  }

  void _toggleTadabburAutoSync() {
    final enable = !_isAutoSyncEnabled;
    final restartBrowserReading = _isTadabburReading;
    final restartAiReading = _isAiTadabburReading || _isAiTadabburLoading;

    setState(() {
      _isAutoSyncEnabled = enable;
      if (!enable) _activeParagraphIndex = -1;
    });

    if (restartBrowserReading) {
      _stopTadabburReading();
      unawaited(_speakTadabburReading());
    }
    if (restartAiReading) {
      _stopAiTadabburReading();
      unawaited(_toggleAiTadabburReading());
    }
  }

  void _closeTadabburOverlay() {
    _stopTadabburReading();
    _stopAiTadabburReading();
    if (mounted) setState(() => _showTadabbur = false);
  }

  Future<void> _showFullscreenTadabburChooser() async {
    if (_isTadabburChooserBusy || !mounted) return;
    // The button shows a spinner while this check runs, so no notice is needed.
    setState(() => _isTadabburChooserBusy = true);
    final openedBoard = _activeBoard;
    bool isCurrentPage() => _isSameBoard(_activeBoard, openedBoard);

    try {
      final competition = widget.tadabburCompetitionContext;
      final pageNum = openedBoard.pageNumber ?? openedBoard.boardId;
      final audioUrl = _explanationUrlForPage(
        openedBoard.pageNumber ?? _currentPage,
      );
      final knownAudio = _knownFullscreenAudio(audioUrl);
      var pendingAudio = knownAudio == null
          ? _hasAvailableFullscreenExplanationAudio(audioUrl)
          : null;
      var hasAudio = knownAudio ?? false;

      String? text = openedBoard.tadabburText;
      String videoUrl = _effectiveTadabburVideoUrl;
      if (competition == null &&
          (text ?? '').trim().isEmpty &&
          videoUrl.isEmpty) {
        try {
          var query = await FirebaseFirestore.instance
              .collection('boards')
              .where('pageNumber', isEqualTo: pageNum)
              .limit(1)
              .get();
          if (query.docs.isEmpty) {
            query = await FirebaseFirestore.instance
                .collection('boards')
                .where('boardId', isEqualTo: pageNum)
                .limit(1)
                .get();
          }
          if (!mounted || !isCurrentPage()) return;
          if (query.docs.isNotEmpty) {
            final data = query.docs.first.data();
            text = data['tadabburText']?.toString() ?? text;
            final fetchedTadabburVideoUrl =
                data['tadabburVideoUrl']?.toString() ??
                _activeBoard.tadabburVideoUrl;
            final fetchedLegacyVideoUrl =
                data['videoUrl']?.toString() ?? _activeBoard.videoUrl;
            videoUrl = YouTubeVideoUrl.isValid(fetchedTadabburVideoUrl)
                ? fetchedTadabburVideoUrl
                : (YouTubeVideoUrl.isValid(fetchedLegacyVideoUrl)
                      ? fetchedLegacyVideoUrl
                      : '');
            _allBoards[_currentIndex] = _activeBoard.copyWith(
              tadabburText: text,
              tadabburVideoUrl: fetchedTadabburVideoUrl,
              videoUrl: fetchedLegacyVideoUrl,
              tadabburTeaser:
                  data['tadabburTeaser']?.toString() ??
                  _activeBoard.tadabburTeaser,
              // A page cached before its content was added has no questions.
              tadabburQuestions: Board.fromFirestore(
                query.docs.first.id,
                data,
              ).tadabburQuestions,
            );
          }
        } catch (e) {
          debugPrint('Error live-fetching page tadabbur resources: $e');
        }
      }
      if (!mounted || !isCurrentPage()) return;
      final hasText = (text ?? '').trim().isNotEmpty;
      final hasVideo = videoUrl.isNotEmpty;
      if (!hasText && !hasVideo && pendingAudio != null) {
        hasAudio = await pendingAudio;
        pendingAudio = null;
        if (!mounted || !isCurrentPage()) return;
      }

      final available = <String>[
        if (hasText) 'reading',
        if (hasAudio) 'audio',
        if (hasVideo) 'video',
      ];
      if (available.isEmpty) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('لم يتم إضافة التدبر بعد لهذه الصفحة')),
        );
        return;
      }
      AppNotice.hide();

      if (pendingAudio == null &&
          available.length == 1 &&
          available.single == 'reading') {
        await _openTadabburReadingWithPreQuestions();
        return;
      }

      final choice = available.length == 1 && pendingAudio == null
          ? available.single
          : await showModalBottomSheet<String>(
              context: context,
              backgroundColor: Colors.transparent,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              builder: _themedReaderSheet((context) => SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'اختر نوع التدبر',
                        style: TextStyle(
                          color: AppPalette.of(context).text,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (hasText)
                      ListTile(
                        leading: Icon(
                          Icons.menu_book,
                          color: AppPalette.of(context).warning,
                        ),
                        title: Text(
                          'تدبر قراءة',
                          style: TextStyle(color: AppPalette.of(context).text),
                        ),
                        subtitle: Text(
                          'قراءة نص التدبر المرفق',
                          style: TextStyle(color: AppPalette.of(context).mutedText),
                        ),
                        onTap: () => Navigator.pop(context, 'reading'),
                      ),
                    if (hasAudio || pendingAudio != null)
                      FutureBuilder<bool>(
                        future: pendingAudio,
                        initialData: hasAudio,
                        builder: (context, audio) {
                          if (audio.data != true)
                            return const SizedBox.shrink();
                          return ListTile(
                            leading: Icon(
                              Icons.headset,
                              color: AppPalette.of(context).accent,
                            ),
                            title: Text(
                              'تدبر صوتي',
                              style: TextStyle(color: AppPalette.of(context).text),
                            ),
                            subtitle: Text(
                              'الاستماع للشرح الصوتي للصفحة الحالية',
                              style: TextStyle(color: AppPalette.of(context).mutedText),
                            ),
                            onTap: () => Navigator.pop(context, 'audio'),
                          );
                        },
                      ),
                    if (hasVideo)
                      ListTile(
                        leading: Icon(
                          Icons.video_library_outlined,
                          color: AppPalette.of(context).danger,
                        ),
                        title: Text(
                          'تدبر فيديو',
                          style: TextStyle(color: AppPalette.of(context).text),
                        ),
                        subtitle: Text(
                          'مشاهدة الفيديو الخاص بهذه الصفحة',
                          style: TextStyle(color: AppPalette.of(context).mutedText),
                        ),
                        onTap: () => Navigator.pop(context, 'video'),
                      ),
                    const SizedBox(height: 10),
                  ],
                ),
              )),
            );
      if (!mounted || !isCurrentPage() || choice == null) return;
      if (choice == 'reading') {
        await _openTadabburReadingWithPreQuestions();
        return;
      }
      final proceed = await _showTadabburIntro();
      if (!proceed || !mounted) return;
      if (choice == 'audio') {
        if (widget.tadabburCompetitionContext != null) {
          setState(() => _showTadabbur = true);
        }
        await _startFullscreenExplanation();
      } else if (choice == 'video') {
        await _startTadabburVideo(videoUrl);
      }
    } finally {
      if (mounted) {
        setState(() => _isTadabburChooserBusy = false);
      }
    }
  }

  Future<bool> _showTadabburIntro() async {
    if (!mounted) return false;
    final teaser = _activeBoard.tadabburTeaser.trim();
    if (teaser.isNotEmpty) {
      final proceed = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: _themedReaderSheet((_) => _TadabburTeaserBottomSheet(teaser: teaser)),
      );
      return proceed == true && mounted;
    }
    if (widget.tadabburCompetitionContext == null &&
        _activeBoard.preQuestions.isNotEmpty) {
      final proceed = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: _themedReaderSheet((_) =>
            _PreQuestionsBottomSheet(preQuestions: _activeBoard.preQuestions)),
      );
      return proceed == true && mounted;
    }
    return true;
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
      final data = (await FirebaseFirestore.instance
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

  Future<void> _startTadabburVideo(String videoUrl) async {
    if (videoUrl.trim().isEmpty) return;
    _loadMissingTadabburQuestions();
    _completedTadabburQuestionIndexes.clear();
    _tadabburCompetitionSelections.clear();
    _completedQuestionSeconds.clear();
    _tadabburQuestionQueue = null;
    _tadabburQuestionQueuePosition = 0;
    _currentTadabburQuestionIndex = 0;
    _lastCheckedSecond = -1;
    _didStartTadabburVideoEndQuestions = false;
    if (!mounted || _allBoards.isEmpty) return;
    // An enlarged-mode audio dock (page recitation) must release its page
    // before the video takes over, or it keeps playing with hidden controls.
    if (_fullscreenAudioMode != _FullscreenAudioMode.none) {
      await _closeFullscreenDock();
      if (!mounted) return;
    }
    // The competition toolbar and MushafScreen both follow the tools state.
    if (!_isToolsPanelOpen) _toolsOpenedForTadabbur = true;
    _setToolsPanelOpen(true);
    setState(() {
      _showVideo = true;
      _isVideoExpanded = true;
      _isAudioExplanation = false;
    });
    await _playExplanation(
      isYoutube: true,
      youtubeUrl: videoUrl,
      isTadabburVideo: true,
    );
  }

  void _releaseVideoPlayer() {
    _videoCheckTimer?.cancel();
    _videoCheckTimer = null;
    _videoDurationSeconds = 0;
    _lastVideoPosition = -1;
    _showVideoSpeeds = false;
    final controller = _videoController;
    if (controller == null) return;
    _videoController = null;
    _isVideoInitialized = false;
    _isVideoPlaying = false;
    if (controller.value.fullScreenOption.enabled) {
      controller.exitFullScreen(lock: false);
    }
    unawaited(controller.close());
  }

  void _closeExplanationPanel() {
    if (_fullscreenAudioMode == _FullscreenAudioMode.explanation) {
      unawaited(_closeFullscreenDock());
      return;
    }
    if (_isAudioExplanation) {
      _explanationAudioPlayer.pause();
    } else {
      _releaseVideoPlayer();
    }
    _restoreVideoOrientation();
    setState(() {
      _showVideo = false;
      _isVideoExpanded = false;
    });
    if (_toolsOpenedForTadabbur) {
      _toolsOpenedForTadabbur = false;
      _setToolsPanelOpen(false);
    }
  }

  static const List<double> _videoSpeedSteps = [0.5, 0.75, ..._audioSpeedSteps];

  String _speedLabel(double speed) =>
      '${speed == speed.roundToDouble() ? speed.toInt() : speed}x';

  Widget _videoSpeedButton() {
    return TextButton(
      onPressed: () => setState(() => _showVideoSpeeds = !_showVideoSpeeds),
      style: TextButton.styleFrom(
        foregroundColor: Colors.tealAccent,
        minimumSize: const Size(44, 40),
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      child: Tooltip(
        message: 'سرعة الفيديو',
        child: Text(
          _speedLabel(_videoController?.value.playbackRate ?? 1),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  /// The choices sit above the player, not over it: on the web the player takes
  /// every tap inside its own area.
  Widget _videoSpeedChoices() {
    final current = _videoController?.value.playbackRate ?? 1;
    return Padding(
      padding: const EdgeInsets.only(left: 8, right: 8, bottom: 6),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          textDirection: TextDirection.ltr,
          children: [
            for (final speed in _videoSpeedSteps)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: ChoiceChip(
                  label: Text(_speedLabel(speed)),
                  selected: speed == current,
                  showCheckmark: false,
                  onSelected: (_) {
                    final controller = _videoController;
                    if (controller != null) {
                      unawaited(controller.setPlaybackRate(speed));
                    }
                    setState(() => _showVideoSpeeds = false);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _videoFrame(double height) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      height: _isVideoExpanded && !_isAudioExplanation ? height : 1.0,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
        child: OverflowBox(
          minHeight: 0,
          maxHeight: double.infinity,
          alignment: Alignment.topCenter,
          child: Center(
            child: SizedBox(
              height: height,
              width: _isTadabburVideoPlayback ? height * 9 / 16 : null,
              child: !_isAudioExplanation &&
                      _isVideoInitialized &&
                      _videoController != null
                  ? YoutubePlayer(
                      key: GlobalObjectKey(_videoController!),
                      controller: _videoController!,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }

  /// Enlarges the video to full screen, as YouTube's button does: the phone
  /// turns to landscape and the player fills the screen. Turning back to
  /// portrait, the exit button, or the back button ends it.
  void _enlargeVideo() {
    final controller = _videoController;
    if (controller == null) return;
    _videoEnlargedLandscape = true;
    unawaited(
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]),
    );
    controller.enterFullScreen(lock: false);
  }

  /// Gives the phone its free rotation back once an enlarged video has ended.
  void _restoreVideoOrientation() {
    if (!_videoEnlargedLandscape) return;
    _videoEnlargedLandscape = false;
    unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
  }

  Future<void> _openTadabburReadingWithPreQuestions() async {
    if (!mounted) return;
    final proceed = await _showTadabburIntro();
    if (!proceed || !mounted) return;
    _loadMissingTadabburQuestions();
    _tadabburQuestionQueue = null;
    _tadabburQuestionQueuePosition = 0;
    if (mounted) {
      setState(() => _showTadabbur = true);
    }
  }

  Widget _buildFullscreenDock() {
    final bool isRecitation =
        _fullscreenAudioMode == _FullscreenAudioMode.recitation;
    final String title = isRecitation ? 'تلاوة الصفحة' : 'تدبر صوتي';
    final bool isLoading = isRecitation
        ? _isAudioLoading
        : _isExplanationAudioLoading;
    final bool isPlaying = isRecitation ? _isPlaying : _isVideoPlaying;
    final Duration duration = isRecitation
        ? _audioDuration
        : _explanationAudioDuration;
    final double speed = isRecitation
        ? _playbackSpeed
        : _explanationPlaybackSpeed;
    final bool looping = isRecitation
        ? _isRecitationLooping
        : _isExplanationLooping;
    final ap.AudioPlayer player = isRecitation
        ? _audioPlayer
        : _explanationAudioPlayer;
    final double maxSec = duration.inSeconds.toDouble();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0F11).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.teal.withValues(alpha: 0.5)),
      ),
      child: StreamBuilder<Duration>(
        stream: player.onPositionChanged,
        initialData: isRecitation ? Duration.zero : _explanationAudioPosition,
        builder: (context, snapshot) {
          final Duration position = snapshot.data ?? Duration.zero;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 14,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 5,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 10,
                    ),
                    activeTrackColor: Colors.tealAccent,
                    inactiveTrackColor: Colors.white24,
                    thumbColor: Colors.tealAccent,
                    overlayColor: Colors.tealAccent.withValues(alpha: 0.2),
                  ),
                  child: Slider(
                    value: position.inSeconds.toDouble().clamp(
                      0.0,
                      maxSec > 0 ? maxSec : 0.0,
                    ),
                    min: 0.0,
                    max: maxSec > 0 ? maxSec : 1.0,
                    onChanged: maxSec > 0
                        ? (val) {
                            player.seek(Duration(seconds: val.toInt()));
                          }
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(
                    isRecitation ? Icons.record_voice_over : Icons.headset,
                    color: Colors.tealAccent,
                    size: 14,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${_formatDuration(position)} / ${_formatDuration(duration)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 9,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: isLoading
                        ? null
                        : () {
                            if (isPlaying) {
                              player.pause();
                              setState(() {
                                if (isRecitation) {
                                  _isPlaying = false;
                                } else {
                                  _isVideoPlaying = false;
                                }
                              });
                            } else {
                              if (isRecitation) {
                                _audioPlayer.resume();
                                setState(() => _isPlaying = true);
                              } else {
                                _explanationAudioPlayer.resume();
                                setState(() => _isVideoPlaying = true);
                              }
                            }
                          },
                    icon: isLoading
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.tealAccent,
                            ),
                          )
                        : Icon(
                            isPlaying
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_fill,
                            color: Colors.tealAccent,
                            size: 22,
                          ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: isPlaying ? 'إيقاف مؤقت' : 'تشغيل',
                  ),
                  InkWell(
                    onTap: () {
                      if (isRecitation) {
                        _changeSpeed();
                      } else {
                        setState(() {
                          _explanationPlaybackSpeed = _nextSpeedStep(
                            _explanationPlaybackSpeed,
                          );
                          _explanationAudioPlayer.setPlaybackRate(
                            _explanationPlaybackSpeed,
                          );
                        });
                      }
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: Colors.teal.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        '${speed}x',
                        style: const TextStyle(
                          color: Colors.tealAccent,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  if (!isRecitation)
                    IconButton(
                      onPressed: () => _toggleFullscreenRepeat(isRecitation),
                      icon: Icon(
                        Icons.repeat,
                        size: 16,
                        color: looping
                            ? Colors.white
                            : Colors.tealAccent.withValues(alpha: 0.5),
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      visualDensity: VisualDensity.compact,
                      tooltip: 'تكرار التدبر الصوتي',
                    ),
                  IconButton(
                    onPressed: () => _toggleFullscreenContinuous(isRecitation),
                    icon: Icon(
                      isRecitation ? Icons.repeat : Icons.skip_next,
                      size: 16,
                      color: _isFullscreenContinuous
                          ? Colors.white
                          : Colors.tealAccent.withValues(alpha: 0.5),
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: isRecitation
                        ? (_isFullscreenContinuous
                              ? 'إيقاف التشغيل المتواصل'
                              : 'إعداد التشغيل المتواصل')
                        : 'التشغيل المتواصل للتدبر التالي',
                  ),
                  IconButton(
                    onPressed: _closeFullscreenDock,
                    icon: const Icon(
                      Icons.close,
                      size: 16,
                      color: Colors.redAccent,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'إغلاق المشغل',
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFullscreenDockOverlay() {
    if (widget.sessionMode ||
        _isToolsPanelOpen ||
        _showDrawingTools ||
        _fullscreenAudioMode == _FullscreenAudioMode.none) {
      return const SizedBox.shrink();
    }
    // The screen can shrink while the dock is open (rotation, split screen).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _fullscreenAudioMode == _FullscreenAudioMode.none ||
          _dockFitsBelowPage() != false) {
        return;
      }
      _closeFullscreenDock();
      _showDockSpaceWarning();
    });
    return MushafDockLayout(MediaQuery.paddingOf(context).bottom)
        .overlay(_buildFullscreenDock());
  }

  void _playVideoAfterPlayerReturns() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _videoController?.playVideo();
      }
    });
  }

  static const List<double> _audioSpeedSteps = [1.0, 1.25, 1.5, 1.75, 2.0];

  double _nextSpeedStep(double current) {
    final index = _audioSpeedSteps.indexOf(current);
    if (index < 0) return 1.25;
    return _audioSpeedSteps[(index + 1) % _audioSpeedSteps.length];
  }

  void _changeSpeed() {
    setState(() {
      _playbackSpeed = _nextSpeedStep(_playbackSpeed);
      _audioPlayer.setPlaybackRate(_playbackSpeed);
    });
  }

  List<String> _tadabburParagraphs(String text) => text
      .split('\n')
      .where((paragraph) => paragraph.trim().isNotEmpty)
      .toList(growable: false);

  void _setActiveTadabburParagraph(
    int index, {
    required int paragraphCount,
    bool scroll = true,
    double? scrollRatio,
  }) {
    if (!mounted || paragraphCount <= 0) return;

    if (_activeParagraphIndex != index) {
      setState(() => _activeParagraphIndex = index);
    }

    if (!scroll || !_tadabburScrollController.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isAutoSyncEnabled) return;
      final paragraphContext = _tadabburParagraphKeys[index]?.currentContext;
      if (paragraphContext != null) {
        // Keep the active paragraph comfortably below the fixed toolbar rather
        // than placing its first line under the top edge of the scroll view.
        unawaited(
          Scrollable.ensureVisible(
            paragraphContext,
            alignment: 0.18,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          ),
        );
        return;
      }

      // Fallback for the first frame, before the paragraph has a RenderObject.
      final maxScroll = _tadabburScrollController.position.maxScrollExtent;
      final ratio =
          scrollRatio ??
          (paragraphCount <= 1 ? 0.0 : index / (paragraphCount - 1));
      unawaited(
        _tadabburScrollController.animateTo(
          (maxScroll * ratio).clamp(0.0, maxScroll).toDouble(),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  void _clearActiveTadabburParagraph() {
    if (mounted && _activeParagraphIndex != -1) {
      setState(() => _activeParagraphIndex = -1);
    }
  }

  Widget _buildTadabburParagraph(String text, int index) {
    bool isActive = _isAutoSyncEnabled && _activeParagraphIndex == index;

    // Regex ظ„ظ„ط¨ط­ط« ط¹ظ† ط§ظ„ط£ظ‚ظˆط§ط³ {ط§ظ„ط¢ظٹط©}
    final RegExp exp = RegExp(r'\{([^}]+)\}');
    final Iterable<RegExpMatch> matches = exp.allMatches(text);

    List<TextSpan> spans = [];
    int currentIndex = 0;

    if (matches.isNotEmpty) {
      for (final match in matches) {
        if (match.start > currentIndex) {
          spans.add(TextSpan(text: text.substring(currentIndex, match.start)));
        }
        spans.add(
          TextSpan(
            text: ' ${match.group(1)} ',
            style: TextStyle(
              color: Colors.amber,
              fontWeight: FontWeight.bold,
              fontFamily: 'Amiri',
              fontSize: _tadabburFontSize + 2,
            ),
          ),
        );
        currentIndex = match.end;
      }
    }

    if (currentIndex < text.length) {
      spans.add(TextSpan(text: text.substring(currentIndex)));
    }

    return AnimatedContainer(
      key: _tadabburParagraphKeys.putIfAbsent(index, GlobalKey.new),
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isActive
            ? Colors.tealAccent.withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: isActive
            ? Border.all(
                color: Colors.tealAccent.withValues(alpha: 0.8),
                width: 1.5,
              )
            : Border.all(color: Colors.transparent),
        boxShadow: isActive
            ? [
                BoxShadow(
                  color: Colors.tealAccent.withValues(alpha: 0.18),
                  blurRadius: 10,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: RichText(
        textAlign: TextAlign.justify,
        text: TextSpan(
          style: TextStyle(
            color: isActive ? Colors.white : Colors.white70,
            fontSize: _tadabburFontSize,
            height: 1.8,
            shadows: isActive
                ? [const Shadow(color: Colors.tealAccent, blurRadius: 2)]
                : null,
          ),
          children: spans,
        ),
      ),
    );
  }

  Widget _buildTadabburContent(String text) {
    final paragraphs = _tadabburParagraphs(text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: List.generate(paragraphs.length, (index) {
        return _buildTadabburParagraph(paragraphs[index], index);
      }),
    );
  }


  Future<void> _openTadabburCompetitionMenu() async {
    await showGeneralDialog<void>(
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
            onSurahSelected: null,
            onTadabburPromptRequested: null,
            onTadabburVideoRequested: null,
            onDownloadRequested: () {
              if (!mounted) return;
              showDialog<void>(
                context: context,
                builder: _themedReaderDialog((_) => DownloadManagerDialog(
                  currentPage: _activeBoard.pageNumber ?? 1,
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
  }

  Widget _withTadabburCompetitionToolbar(Widget body) {
    if (widget.tadabburCompetitionContext == null) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TadabburCompetitionToolbar(
          toolsPanelOpen: _isToolsPanelOpen,
          unreadCount: NotificationService().unreadCount,
          progressTicker: (ModalRoute.isCurrentOf(context) ?? true)
              ? ValueListenableBuilder<CompetitionProgressTickerSnapshot>(
                  valueListenable: _competitionProgressTicker,
                  builder: (context, snapshot, _) =>
                      CompetitionProgressTicker(snapshot: snapshot),
                )
              : const SizedBox.shrink(),
          onMenuPressed: _openTadabburCompetitionMenu,
          onNotificationsPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const NotificationsScreen()),
          ),
        ),
        Expanded(child: body),
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      ReaderSurface(child: Builder(builder: _buildReader));

  Widget _buildReader(BuildContext context) {
    final content = _buildBoardViewer(context);
    if (widget.sessionMode && !widget.isAssistantMode) return content;
    return Stack(
      children: [
        content,
        PositionedDirectional(
          bottom: 8,
          start: 8,
          child: SafeArea(
            child: widget.sessionMode
                ? const FailedSyncBanner()
                : const FailedSyncBanner(swipesOnly: true),
          ),
        ),
      ],
    );
  }

  Widget _buildBoardViewer(BuildContext context) {
    if (kDebugMode) _voiceDiag?.onRebuild();
    if (_isLoading || _allBoards.isEmpty) {
      const backgroundColor = Color(0xFF0F171A);
      return Scaffold(
        backgroundColor: backgroundColor,
        appBar: AppBar(
          backgroundColor: backgroundColor,
          foregroundColor: Colors.white,
          leading: const BackButton(),
          title: const Text('المصحف'),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isLoading) ...[
                const CircularProgressIndicator(color: Colors.teal),
                const SizedBox(height: 16),
              ],
              Text(
                _isLoading
                    ? 'جاري تجهيز الصفحات...'
                    : widget.sessionMode ? sessionBoardsError : 'تعذر تجهيز صفحات المصحف.',
                style: const TextStyle(
                  color: Colors.white70,
                  fontFamily: 'Cairo',
                ),
              ),
              if (!_isLoading && !widget.sessionMode)
                TextButton(
                  onPressed: () {
                    setState(() => _isLoading = true);
                    _fetchPartData();
                  },
                  child: const Text('حاول مرة أخرى'),
                ),
            ],
          ),
        ),
      );
    }

    // Pre-cache adjacent pages to keep transitions buttery smooth, only when index or boards count changes
    if (_lastCachedIndex != _currentIndex ||
        _lastCachedBoardsCount != _allBoards.length) {
      _lastCachedIndex = _currentIndex;
      _lastCachedBoardsCount = _allBoards.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _precacheAdjacentPages();
      });
    }

    String imageUrl = _activeBoard.pageNumber != null
        ? QuranLibrary.getPageUrl(_activeBoard.pageNumber!, _useMadina)
        : (_useMadina ? _activeBoard.imageMadina : _activeBoard.imageShamrali);
    String directImageUrl = _convertToDirectLink(imageUrl);

    String fallbackImageUrl = _activeBoard.pageNumber != null
        ? QuranLibrary.getFallbackPageUrl(_activeBoard.pageNumber!, _useMadina)
        : imageUrl;
    String directFallbackImageUrl = _convertToDirectLink(fallbackImageUrl);

    final currentMistakes = context.watch<EvaluationProvider>().currentMistakes;
    final statusResult = BoardStatusCalculator.computeStatus(
      mistakes: currentMistakes,
      recitationCount: _recitationCount,
    );

    Color getStatusColor(BoardStatus status) {
      switch (status) {
        case BoardStatus.unread:
          return Colors.grey.shade400;
        case BoardStatus.perfect:
          return const Color(0xFF4CAF50);
        case BoardStatus.yellow:
          return const Color(0xFFFFC107);
        case BoardStatus.blue:
          return const Color(0xFF2196F3);
        case BoardStatus.brown:
          return const Color(0xFF795548);
        case BoardStatus.red:
          return const Color(0xFFF44336);
      }
    }

    final boardStatusColor = getStatusColor(statusResult.status);
    final double practiceToolbarHeight =
        MushafPracticeOverlay.compactToolbarHeight;
    final double practicePageTopInset = _showDrawingTools
        ? 0.0
        : practiceToolbarHeight;

    ReadingPreferencesProvider? readPrefs;
    try {
      readPrefs = context.watch<ReadingPreferencesProvider>();
    } catch (_) {}
    final showDragHandle = readPrefs?.showDragHandle ?? true;
    final handleOpacity = readPrefs?.handleOpacity ?? 0.85;
    final trackingColor =
        readPrefs?.activeTrackingColor ?? const Color(0xFFFFD54F);
    final double trackingLineHeight = readPrefs?.trackingLineHeight ?? 4.1;
    final isFullScreen = widget.mushafLayout;
    final bool shouldExpand =
        isFullScreen && (readPrefs?.expandFullScreenMushaf ?? true);

    final mediaQuery = MediaQuery.of(context);
    final dockLayout = MushafDockLayout(mediaQuery.padding.bottom);
    final reserveDock = _isDockReserved && !widget.sessionMode &&
        !_isToolsPanelOpen && !_showDrawingTools;

    final backAction = boardBackAction(
      // The video panel is drawn only while the tools panel is open.
      panelOpen: (_isToolsPanelOpen && _showVideo) ||
          _fullscreenAudioMode == _FullscreenAudioMode.explanation,
      sessionMode: widget.sessionMode,
      endingSession: _isEndingSession,
    );
    return PopScope(
      canPop: backAction == BoardBackAction.allow,
      onPopInvokedWithResult: (didPop, result) async {
        // YoutubePlayer's nested PopScope handles this same back event.
        if (didPop || _videoController?.value.fullScreenOption.enabled == true) {
          return;
        }
        if (backAction == BoardBackAction.closePanel) {
          _closeExplanationPanel();
          return;
        }
        if (backAction != BoardBackAction.confirmSession) return;
        final shouldPop = await showDialog<bool>(
          context: context,
          builder: _themedReaderDialog((context) => AlertDialog(
            title: const Text('مغادرة الجلسة', textAlign: TextAlign.right),
            content: const Text(
              'هل أنت متأكد من مغادرة التسميع؟ سيتم إلغاء هذه الجلسة ولن يتم حفظ التقدم.',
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
                  'نعم، مغادرة وإلغاء',
                  style: TextStyle(color: AppPalette.of(context).onAccent),
                ),
              ),
            ],
          )),
        );
        if (shouldPop == true && context.mounted) {
          await _cancelSession();
        }
      },
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Scaffold(
            backgroundColor: const Color(0xFF0F171A),
            extendBodyBehindAppBar: _showDrawingTools,
            appBar: (_isToolsPanelOpen && !_showDrawingTools)
                ? AppBar(
                    foregroundColor: Colors.white,
                    centerTitle: false,
                    flexibleSpace: widget.sessionMode
                        ? SafeArea(child: Center(child: _buildSessionTimer()))
                        : null,
                    toolbarHeight: 75,
                    title: Padding(
                      padding: const EdgeInsets.only(top: 15.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [],
                      ),
                    ),
                    backgroundColor: const Color(0xFF0A0F11),
                    elevation: 0,
                    iconTheme: const IconThemeData(color: Colors.white),
                    actions: [
                      // These actions remain in the Mushaf navigation drawer
                      // on phones; keeping them here as well crowds the reader
                      // controls in narrow web and mobile layouts.
                      if (MediaQuery.sizeOf(context).width >= 600) ...[
                        IconButton(
                          icon: const Icon(
                            Icons.lightbulb,
                            color: Colors.amber,
                          ),
                          tooltip: 'نصيحة الحفظ المتقن',
                          onPressed: () => _showAdviceDialog(context),
                        ),
                        if (!widget.sessionMode)
                          IconButton(
                            icon: const Icon(
                              Icons.cloud_download,
                              color: Colors.tealAccent,
                            ),
                            tooltip: 'مدير التحميلات (Offline)',
                            onPressed: () {
                              showDialog(
                                context: context,
                                builder: _themedReaderDialog((ctx) => DownloadManagerDialog(
                                  currentPage:
                                      _activeBoard.pageNumber ?? _currentPage,
                                )),
                              );
                            },
                          ),
                      ],
                      if (widget.studentUid != null &&
                          (_isTilaawahMode ? _tilaawahReadCount : _readCount) >
                              0)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.menu_book,
                                color: _isTilaawahMode
                                    ? Colors.orangeAccent
                                    : Colors.amberAccent,
                                size: 16,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${_isTilaawahMode ? _tilaawahReadCount : _readCount}',
                                style: TextStyle(
                                  color: _isTilaawahMode
                                      ? Colors.purpleAccent
                                      : Colors.greenAccent,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),

                      // ط²ط± ط®ظٹط§ط±ط§طھ ط§ظ„ط¬ظ„ط³ط© - ظ„ظ„ظ…ط³ط§ط¹ط¯ ظپظ‚ط·
                      if (widget.sessionMode &&
                          widget.isAssistantMode &&
                          !_isEndingSession)
                        PopupMenuButton<String>(
                          icon: const Icon(
                            Icons.more_vert,
                            color: Colors.white,
                          ),
                          tooltip: 'خيارات الجلسة',
                          onSelected: (value) {
                            if (value == 'end') {
                              _endSession();
                            } else if (value == 'cancel') {
                              _confirmCancelSession(context);
                            }
                          },
                          itemBuilder: (context) => [
                            const PopupMenuItem(
                              value: 'end',
                              child: Row(
                                children: [
                                  Icon(Icons.check_circle, color: Colors.green),
                                  SizedBox(width: 8),
                                  Text('إنهاء واعتماد الجلسة'),
                                ],
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'cancel',
                              child: Row(
                                children: [
                                  Icon(Icons.cancel, color: Colors.red),
                                  SizedBox(width: 8),
                                  Text('إلغاء الجلسة (بدون حفظ)'),
                                ],
                              ),
                            ),
                          ],
                        ),
                      // ط²ط± ط§ظ„طھط¸ظ„ظٹظ„ - ظ„ظ„ظ…ط³ط§ط¹ط¯ ظپظ‚ط·
                      if (widget.sessionMode && widget.isAssistantMode)
                        IconButton(
                          icon: Icon(
                            Icons.touch_app,
                            color: _showDrawingTools
                                ? Colors.tealAccent
                                : Colors.white70,
                          ),
                          tooltip: _showDrawingTools
                              ? 'إخفاء الأداة'
                              : 'تفعيل الإخفاء',
                          onPressed: () {
                            setState(
                              () => _showDrawingTools = !_showDrawingTools,
                            );
                          },
                        ),
                      /*
          // ط²ط± ط§ظ„طھط¨ط¯ظٹظ„ ط¨ظٹظ† ط§ظ„ط±ط³ظ… ظˆط§ظ„ظ†ظ‚ط± ط§ظ„ط°ظƒظٹ
          if (false)
            IconButton(
              icon: Icon(
                _useSmartObjects ? Icons.touch_app : Icons.gesture,
                color: Colors.amberAccent,
              ),
              tooltip: _useSmartObjects ? 'الانتقال للرسم الحر' : 'الانتقال للنقر الذكي',
              onPressed: () {
                setState(() => _useSmartObjects = !_useSmartObjects);
              },
            ),
          */
                      // ط²ط± طھط±ط§ط¬ط¹ ط¹ظ† ط¢ط®ط± طھط¸ظ„ظٹظ„
                      if (widget.sessionMode &&
                          widget.isAssistantMode &&
                          _showDrawingTools)
                        Consumer<EvaluationProvider>(
                          builder: (context, evalProv, child) {
                            final lastMistake = evalProv.lastDraft;
                            if (lastMistake == null)
                              return const SizedBox.shrink();
                            return IconButton(
                              icon: const Icon(
                                Icons.undo,
                                color: Colors.orangeAccent,
                              ),
                              tooltip: 'تراجع عن آخر خطأ',
                              onPressed: () {
                                evalProv.removeMistake(
                                  studentUid: widget.studentUid!,
                                  boardDocId: _activeBoard.id!,
                                  mistakeId: lastMistake.id,
                                );
                              },
                            );
                          },
                        ),
                    ],
                  )
                : null,
            body: _withTadabburCompetitionToolbar(
              Stack(
                key: _dockStackKey,
                children: [
                  // 1. ط§ظ„ط¹ظ…ظˆط¯ ط§ظ„ط±ط¦ظٹط³ظٹ ط§ظ„ظ…طھط¬ط§ظˆط¨ ظ„طµظپط­ط© ط§ظ„ظ…طµط­ظپ ظˆط§ظ„ط£ط¯ظˆط§طھ
                  Positioned.fill(
                    child: Column(
                      children: [
                        // ط¹ظ†ط¯ ط·ظٹ ط´ط±ظٹط· ط§ظ„ط£ط¯ظˆط§طھ ظپظٹ ط¬ظ„ط³ط© ط§ظ„ظ…ط³ط§ط¹ط¯: طµظپ ظ…ط¤ظ‚طھ ط§ظ„ط¬ظ„ط³ط© ط§ظ„ظ…ط¯ظ…ط¬
                        if (!_isToolsPanelOpen &&
                            widget.sessionMode &&
                            widget.isAssistantMode &&
                            !_showDrawingTools)
                          Row(
                            children: [
                              const SizedBox(width: 40),
                              _buildSessionTimer(),
                            ],
                          ),
                        // ط­ط¬ط² ظ…ط³ط§ط­ط© ط¹ظ†ط§طµط± ط§ظ„طھط­ظƒظ… ط§ظ„ط¹ظ„ظˆظٹط© ط¹ظ†ط¯ ط·ظٹ ط´ط±ظٹط· ط§ظ„ط£ط¯ظˆط§طھ
                        if (!_isToolsPanelOpen &&
                            widget.tadabburCompetitionContext == null &&
                            !_showDrawingTools &&
                            !(widget.sessionMode && widget.isAssistantMode))
                          SizedBox(
                            height:
                                MediaQuery.of(context).padding.top +
                                ((widget.mode == AppMode.freeReading &&
                                        widget.routineTitle == null)
                                    ? 50
                                    : 60),
                          ),
                        // أ. شريط أدوات عداد القراءة العلوي (أفقي وموفر للمساحة)
                        if (!_showDrawingTools &&
                            (widget.mode != AppMode.freeReading ||
                                widget.routineTitle != null) &&
                            !(!_isToolsPanelOpen &&
                                widget.sessionMode &&
                                widget.isAssistantMode))
                          Container(
                            height: 55,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0A0F11),
                              border: Border(
                                bottom: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                // ط¹ط¯ط§ط¯ ط§ظ„طھظƒط±ط§ط± + ط²ط± ط§ظ„طھظپط±ظٹط؛
                                if (!widget.sessionMode)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF162227),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: Colors.teal.withValues(
                                              alpha: 0.3,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Text(
                                              "تكرار:",
                                              style: TextStyle(
                                                color: Colors.white70,
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            // Silent reading count
                                            Icon(
                                              Icons.visibility,
                                              color: _isTilaawahMode
                                                  ? Colors.orangeAccent
                                                  : Colors.blueAccent,
                                              size: 14,
                                            ),
                                            const SizedBox(width: 2),
                                            AnimatedSwitcher(
                                              duration: const Duration(
                                                milliseconds: 300,
                                              ),
                                              transitionBuilder:
                                                  (child, animation) =>
                                                      ScaleTransition(
                                                        scale: animation,
                                                        child: child,
                                                      ),
                                              child: Text(
                                                '${_isTilaawahMode ? _tilaawahReadCount : _silentReadCount}',
                                                key: ValueKey<int>(
                                                  _isTilaawahMode
                                                      ? _tilaawahReadCount
                                                      : _silentReadCount,
                                                ),
                                                style: TextStyle(
                                                  color: _isTilaawahMode
                                                      ? Colors.orangeAccent
                                                      : Colors.blueAccent,
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            // Vocal reading count
                                            Icon(
                                              Icons.mic,
                                              color: _isTilaawahMode
                                                  ? Colors.purpleAccent
                                                  : Colors.greenAccent,
                                              size: 14,
                                            ),
                                            const SizedBox(width: 2),
                                            AnimatedSwitcher(
                                              duration: const Duration(
                                                milliseconds: 300,
                                              ),
                                              transitionBuilder:
                                                  (child, animation) =>
                                                      ScaleTransition(
                                                        scale: animation,
                                                        child: child,
                                                      ),
                                              child: Text(
                                                '${_isTilaawahMode ? _tilaawahVoiceCount : _vocalReadCount}',
                                                key: ValueKey<int>(
                                                  _isTilaawahMode
                                                      ? _tilaawahVoiceCount
                                                      : _vocalReadCount,
                                                ),
                                                style: TextStyle(
                                                  color: _isTilaawahMode
                                                      ? Colors.purpleAccent
                                                      : Colors.greenAccent,
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                if (!(widget.sessionMode &&
                                    widget.isAssistantMode))
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      // ط³ط±ط¹ط© ط§ظ„طھظ„ط§ظˆط©
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(
                                            0xFF162227,
                                          ).withValues(alpha: 0.6),
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          border: Border.all(
                                            color: Colors.white.withValues(
                                              alpha: 0.08,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Text(
                                              "سرعة:",
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.white54,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            _buildPaceButton(
                                              RecitationPace.tarteel,
                                              "ت",
                                            ),
                                            const SizedBox(width: 4),
                                            _buildPaceButton(
                                              RecitationPace.tadweer,
                                              "د",
                                            ),
                                            const SizedBox(width: 4),
                                            _buildPaceButton(
                                              RecitationPace.hadr,
                                              "ح",
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),

                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: () {
                              /*
                      // ظ…ط¤ظ‚طھط§ظ‹ طھظ… ط¥ظٹظ‚ط§ظپ ط¹ط±ط¶ ط±ط³ط§ظ„ط© طھظپط§طµظٹظ„ ط§ظ„ط£ط®ط·ط§ط، ظ„ظ„ظˆط­ط©
                      final evalProv = context.read<EvaluationProvider>();
                      final allLoaded = evalProv.currentMistakes;
                      final mistakesForPage = allLoaded.where((m) => m.pageNumber == _currentPage).toList();
                      final otherPages = allLoaded.where((m) => m.pageNumber != _currentPage).toList();

      final msg = 'إجمالي الأخطاء المحملة بالصفحة: ${allLoaded.length}\nأخطاء تطابق صفحة $_currentPage: ${mistakesForPage.length}\nأخطاء مسجلة بصفحات أخرى: ${otherPages.length} (أرقامها: ${otherPages.map((e) => e.pageNumber).toSet().join(',')})';
                      AppNotice.show(context, SnackBar(
                        content: Text(msg, textDirection: TextDirection.rtl, style: const TextStyle(fontWeight: FontWeight.bold)),
                        duration: const Duration(seconds: 6),
                        backgroundColor: Colors.teal.shade800,
                      ));
                      */
                            },
                            child: Container(
                              padding: isFullScreen
                                  ? EdgeInsets.only(bottom: reserveDock
                                      ? dockLayout.reserved : dockLayout.band + 8)
                                  : _showDrawingTools
                                  ? EdgeInsets.zero
                                  : EdgeInsets.symmetric(
                                      vertical: mediaQuery.size.height < 750 ? 20 : 50,
                                      horizontal: 4,
                                    ).copyWith(bottom: reserveDock ? dockLayout.reserved : null),
                              child: Center(
                                child: MushafPageSlot(
                                  expand: shouldExpand,
                                  builder: (bleedInset) => AspectRatio(
                                        key: _pageAreaKey,
                                        aspectRatio: 0.65,
                                        child: CompositedTransformTarget(
                                          link: _practiceLayerLink,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    isFullScreen ? 0 : 12,
                                                  ),
                                              boxShadow: isFullScreen
                                                  ? const []
                                                  : [
                                                      BoxShadow(
                                                        color: Colors.black
                                                            .withValues(
                                                              alpha: 0.5,
                                                            ),
                                                        blurRadius: 20,
                                                        spreadRadius: 2,
                                                      ),
                                                    ],
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: LayoutBuilder(
                                              builder: (context, constraints) {
                                                _lastTrackerConstraints =
                                                    constraints;
                                                _rememberPracticePageSize(
                                                  constraints.biggest,
                                                );
                                                final double cornerSlotSize =
                                                    (constraints.maxWidth *
                                                            0.07)
                                                        .clamp(24.0, 36.0);
                                                final double resumeHandSize =
                                                    (constraints.maxWidth *
                                                            0.06)
                                                        .clamp(18.0, 28.0);
                                                // Center five 48 dp slots, normally starting at x = 48.
                                                final marginOffset = isFullScreen
                                                    ? (constraints.maxWidth - 7 * 48) / 2
                                                    : 0.0;
                                                return Stack(
                                                  clipBehavior: Clip.none,
                                                  children: [
                                                    Positioned.fill(
                                                      child: InteractiveViewer(
                                                        transformationController:
                                                            _transformationController,
                                                        minScale: 1.0,
                                                        maxScale: 4.0,
                                                        panEnabled:
                                                            !_isFlipping &&
                                                            !_practiceOverlayCapturesPage,
                                                        scaleEnabled:
                                                            !_isFlipping &&
                                                            !_practiceOverlayCapturesPage,
                                                        onInteractionUpdate: (details) {
                                                          final double scale =
                                                              _transformationController
                                                                  .value
                                                                  .getMaxScaleOnAxis();
                                                          if (scale !=
                                                              _currentScale) {
                                                            setState(() {
                                                              _currentScale =
                                                                  scale;
                                                            });
                                                          }
                                                        },
                                                        child: Listener(
                                                          onPointerDown:
                                                              (_showDrawingTools ||
                                                                  _practiceOverlayCapturesPage ||
                                                                  widget
                                                                      .isAssistantMode)
                                                              ? null
                                                              : (event) {
                                                                  if (kDebugMode)
                                                                    _voiceDiagLastPointerAt =
                                                                        DateTime.now();
                                                                  _activePointers++;
                                                                  if (_activePointers ==
                                                                      1) {
                                                                    _handleFingerTrackerStart(
                                                                      event
                                                                          .localPosition,
                                                                      constraints,
                                                                    );
                                                                  } else {
                                                                    // ط¥ط°ط§ ظƒط§ظ† ظ‡ظ†ط§ظƒ ط£ظƒط«ط± ظ…ظ† ط¥طµط¨ط¹طŒ ظپظ‡ط°ط§ ظٹط¹ظ†ظٹ ط£ظ† ط§ظ„ظ…ط³طھط®ط¯ظ… ظٹط­ط§ظˆظ„ ط§ظ„طھظƒط¨ظٹط±
                                                                    // ظٹط¬ط¨ ط¥ظٹظ‚ط§ظپ ط§ظ„طھطھط¨ط¹ ظپظˆط±ط§ظ‹
                                                                    _resetDragVariables();
                                                                  }
                                                                },
                                                          onPointerMove:
                                                              (_showDrawingTools ||
                                                                  _practiceOverlayCapturesPage ||
                                                                  widget
                                                                      .isAssistantMode)
                                                              ? null
                                                              : (event) {
                                                                  if (_activePointers ==
                                                                      1) {
                                                                    _handleFingerTrackerUpdate(
                                                                      event
                                                                          .localPosition,
                                                                      constraints,
                                                                    );
                                                                  }
                                                                },
                                                          onPointerUp:
                                                              (_showDrawingTools ||
                                                                  _practiceOverlayCapturesPage ||
                                                                  widget
                                                                      .isAssistantMode)
                                                              ? null
                                                              : (event) {
                                                                  if (kDebugMode)
                                                                    _voiceDiagLastPointerAt =
                                                                        DateTime.now();
                                                                  _activePointers--;
                                                                  if (_activePointers ==
                                                                      0) {
                                                                    _handleFingerTrackerEnd();
                                                                  }
                                                                },
                                                          onPointerCancel:
                                                              (_showDrawingTools ||
                                                                  _practiceOverlayCapturesPage ||
                                                                  widget
                                                                      .isAssistantMode)
                                                              ? null
                                                              : (event) {
                                                                  if (kDebugMode)
                                                                    _voiceDiagLastPointerAt =
                                                                        DateTime.now();
                                                                  _activePointers =
                                                                      0;
                                                                  _handleFingerTrackerEnd();
                                                                },
                                                          behavior:
                                                              HitTestBehavior
                                                                  .opaque,
                                                          child: Stack(
                                                            children: [
                                                              Positioned.fill(
                                                                child: () {
                                                                  if (widget
                                                                          .sessionMode &&
                                                                      !widget
                                                                          .isAssistantMode) {
                                                                    return Container(
                                                                      color: Colors
                                                                          .white,
                                                                      alignment:
                                                                          Alignment
                                                                              .center,
                                                                      child: Container(
                                                                        padding: const EdgeInsets.symmetric(
                                                                          horizontal:
                                                                              24,
                                                                          vertical:
                                                                              24,
                                                                        ),
                                                                        decoration: BoxDecoration(
                                                                          color: Colors
                                                                              .teal
                                                                              .shade50,
                                                                          borderRadius: BorderRadius.circular(
                                                                            24,
                                                                          ),
                                                                          border: Border.all(
                                                                            color:
                                                                                Colors.teal.shade300,
                                                                            width:
                                                                                2,
                                                                          ),
                                                                          boxShadow: [
                                                                            BoxShadow(
                                                                              color: Colors.teal.withValues(
                                                                                alpha: 0.1,
                                                                              ),
                                                                              blurRadius: 20,
                                                                              spreadRadius: 5,
                                                                            ),
                                                                          ],
                                                                        ),
                                                                        child: Column(
                                                                          mainAxisSize:
                                                                              MainAxisSize.min,
                                                                          children: [
                                                                            const Icon(
                                                                              Icons.mic,
                                                                              color: Colors.teal,
                                                                              size: 56,
                                                                            ),
                                                                            const SizedBox(
                                                                              height: 16,
                                                                            ),
                                                                            const Text(
                                                                              "جاري التسميع...",
                                                                              style: TextStyle(
                                                                                fontSize: 26,
                                                                                fontWeight: FontWeight.bold,
                                                                                color: Colors.teal,
                                                                              ),
                                                                            ),
                                                                            const SizedBox(
                                                                              height: 8,
                                                                            ),
                                                                            Text(
                                                                              "الصفحة ${_activeBoard.pageNumber ?? _activeBoard.boardId}",
                                                                              style: const TextStyle(
                                                                                fontSize: 16,
                                                                                color: Colors.teal,
                                                                              ),
                                                                            ),
                                                                          ],
                                                                        ),
                                                                      ),
                                                                    );
                                                                  }
                                                                  return directImageUrl
                                                                          .isNotEmpty
                                                                      ? OfflineAwareImage(
                                                                          imageUrl:
                                                                              directImageUrl,
                                                                          fallbackUrl:
                                                                              directFallbackImageUrl,
                                                                        )
                                                                      : const Center(
                                                                          child: Text(
                                                                            "لا توجد صورة",
                                                                          ),
                                                                        );
                                                                }(),
                                                              ),

                                                              () {
                                                                final int?
                                                                pageNum =
                                                                    _activeBoard
                                                                        .pageNumber;
                                                                final (
                                                                  hTop,
                                                                  _,
                                                                ) = _getPageBounds(
                                                                  pageNum,
                                                                );
                                                                final List<
                                                                  Widget
                                                                >
                                                                guideChildren =
                                                                    [];

                                                                if (!widget.sessionMode && _planProgressBadge !=
                                                                    null) {
                                                                  guideChildren.add(
                                                                    Positioned(
                                                                      top: 4,
                                                                      left: 0,
                                                                      right: 0,
                                                                      child: Align(
                                                                        alignment:
                                                                            Alignment.topCenter,
                                                                        child: Transform.translate(
                                                                          offset: const Offset(
                                                                            _planProgressBadgeHorizontalOffsetPx,
                                                                            0,
                                                                          ),
                                                                          child:
                                                                              _buildPlanProgressBadge(),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  );
                                                                }

                                                                final planBoardLabel =
                                                                    _activeBoardPlanLabel();
                                                                if (planBoardLabel !=
                                                                    null) {
                                                                  guideChildren.add(
                                                                    Positioned(
                                                                      top: 35,
                                                                      left: 0,
                                                                      right: 0,
                                                                      child: Align(
                                                                        alignment:
                                                                            Alignment.topCenter,
                                                                        child: _buildPlanBoardContextBadge(
                                                                          planBoardLabel,
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  );
                                                                }

                                                                if (!_showDrawingTools &&
                                                                    !widget
                                                                        .isAssistantMode &&
                                                                    !widget
                                                                        .sessionMode &&
                                                                    _lastMaxPosition ==
                                                                        null) {
                                                                  final double
                                                                  guideTop =
                                                                      constraints
                                                                          .maxHeight *
                                                                      (hTop /
                                                                          100);

                                                                  guideChildren.add(
                                                                    Positioned(
                                                                      top:
                                                                          guideTop,
                                                                      right:
                                                                          bleedInset,
                                                                      child: IgnorePointer(
                                                                        child: SizedBox(
                                                                          width:
                                                                              20,
                                                                          child: DragGuideIcon(
                                                                            showGuide:
                                                                                true,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  );
                                                                }

                                                                if (showDragHandle &&
                                                                    _showFingerIndicator &&
                                                                    _lastMaxPosition !=
                                                                        null &&
                                                                    !_showDrawingTools &&
                                                                    !widget
                                                                        .isAssistantMode &&
                                                                    !widget
                                                                        .sessionMode) {
                                                                  final double
                                                                  lineTop =
                                                                      constraints
                                                                              .maxHeight *
                                                                          (_lastMaxPosition! /
                                                                              100) -
                                                                      _greenLineFingerOffsetPx -
                                                                      2;
                                                                  final double
                                                                  fingerTop =
                                                                      (lineTop +
                                                                              4 +
                                                                              _resumeHandTipGapPx -
                                                                              _resumeHandGlyphTopInsetPx)
                                                                          .clamp(
                                                                            0.0,
                                                                            constraints.maxHeight -
                                                                                resumeHandSize,
                                                                          );
                                                                  guideChildren.add(
                                                                    Positioned(
                                                                      top:
                                                                          fingerTop,
                                                                      right:
                                                                          bleedInset,
                                                                      child: Icon(
                                                                        Icons
                                                                            .touch_app,
                                                                        color: Colors
                                                                            .white
                                                                            .withValues(
                                                                              alpha: handleOpacity,
                                                                            ),
                                                                        size:
                                                                            resumeHandSize,
                                                                        shadows: const [
                                                                          Shadow(
                                                                            color:
                                                                                Colors.black87,
                                                                            blurRadius:
                                                                                2.0,
                                                                          ),
                                                                        ],
                                                                      ),
                                                                    ),
                                                                  );
                                                                }

                                                                final bool
                                                                isFullscreenPlanMemorization =
                                                                    !widget
                                                                        .sessionMode &&
                                                                    widget.competitionId ==
                                                                        null &&
                                                                    widget.mode ==
                                                                        AppMode
                                                                            .planMemorization;
                                                                if (widget.categoryMap !=
                                                                        null &&
                                                                    (widget.sessionMode ||
                                                                        (!_showDrawingTools &&
                                                                            !_isToolsPanelOpen &&
                                                                            _fingerYPercentage == null &&
                                                                            !isFullscreenPlanMemorization))) {
                                                                  final key = boardCompositeKey(
                                                                    _activeBoard
                                                                        .partId,
                                                                    _activeBoard
                                                                        .boardId,
                                                                  );
                                                                  final category =
                                                                      widget
                                                                          .categoryMap![key];
                                                                  final isPlanOrSession =
                                                                      widget.mode ==
                                                                          AppMode
                                                                              .planMemorization ||
                                                                      (widget.sessionMode &&
                                                                          widget
                                                                              .categoryMap!
                                                                              .isNotEmpty);
                                                                  if (category !=
                                                                          null &&
                                                                      isPlanOrSession) {
                                                                    final double
                                                                    guideTop =
                                                                        constraints
                                                                            .maxHeight *
                                                                        (hTop /
                                                                            100);
                                                                    final bool
                                                                    preTrackingGuideCollides =
                                                                        !widget
                                                                            .sessionMode &&
                                                                        !widget
                                                                            .isAssistantMode &&
                                                                        _lastMaxPosition ==
                                                                            null &&
                                                                        guideTop <
                                                                            54;
                                                                    if (!preTrackingGuideCollides) {
                                                                      final (
                                                                        String
                                                                        label,
                                                                        Color
                                                                        color,
                                                                        String
                                                                        semantics,
                                                                      ) = switch (category) {
                                                                        BoardCategory.newMemorization => (
                                                                          'ج',
                                                                          const Color(
                                                                            0xFF388E3C,
                                                                          ),
                                                                          'حفظ جديد',
                                                                        ),
                                                                        BoardCategory.review => (
                                                                          'م',
                                                                          const Color(
                                                                            0xFFFF8F00,
                                                                          ),
                                                                          'مراجعة',
                                                                        ),
                                                                        BoardCategory.nearReview => (
                                                                          'ق',
                                                                          const Color(
                                                                            0xFF3949AB,
                                                                          ),
                                                                          'مراجعة قريبة',
                                                                        ),
                                                                        BoardCategory.reinforcement => (
                                                                          'ت',
                                                                          const Color(
                                                                            0xFFD32F2F,
                                                                          ),
                                                                          'تثبيت',
                                                                        ),
                                                                      };
                                                                      guideChildren.add(
                                                                        Positioned(
                                                                          top:
                                                                              36,
                                                                          right:
                                                                              bleedInset,
                                                                          child: IgnorePointer(
                                                                            child: Semantics(
                                                                              label: semantics,
                                                                              child: Container(
                                                                                width: 20,
                                                                                height: 20,
                                                                                alignment: Alignment.center,
                                                                                decoration: BoxDecoration(
                                                                                  color: color,
                                                                                  shape: BoxShape.circle,
                                                                                  border: Border.all(
                                                                                    color: Colors.white,
                                                                                    width: 1.5,
                                                                                  ),
                                                                                ),
                                                                                child: Text(
                                                                                  label,
                                                                                  style: const TextStyle(
                                                                                    color: Colors.white,
                                                                                    fontSize: 11,
                                                                                    fontWeight: FontWeight.bold,
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            ),
                                                                          ),
                                                                        ),
                                                                      );
                                                                    }
                                                                  }
                                                                }

                                                                return Positioned.fill(
                                                                  child: Stack(
                                                                    children:
                                                                        guideChildren,
                                                                  ),
                                                                );
                                                              }(),

                                                              Positioned.fill(
                                                                child: LayoutBuilder(
                                                                  builder:
                                                                      (
                                                                        context,
                                                                        constraintsSpot,
                                                                      ) {
                                                                        double
                                                                        hTop = _activeBoard
                                                                            .activeHTop;
                                                                        double
                                                                        hLeft =
                                                                            _activeBoard.activeHLeft;
                                                                        double
                                                                        hWidth =
                                                                            _activeBoard.activeHWidth;
                                                                        double
                                                                        hHeight =
                                                                            _activeBoard.activeHHeight;
                                                                        return Stack(
                                                                          children: [
                                                                            Positioned(
                                                                              top: 0,
                                                                              left: 0,
                                                                              right: 0,
                                                                              height:
                                                                                  constraintsSpot.maxHeight *
                                                                                  (hTop /
                                                                                      100),
                                                                              child: Container(
                                                                                color: Colors.black.withValues(
                                                                                  alpha: 0.75,
                                                                                ),
                                                                              ),
                                                                            ),
                                                                            Positioned(
                                                                              top:
                                                                                  constraintsSpot.maxHeight *
                                                                                  ((hTop +
                                                                                          hHeight) /
                                                                                      100),
                                                                              left: 0,
                                                                              right: 0,
                                                                              bottom: 0,
                                                                              child: Container(
                                                                                color: Colors.black.withValues(
                                                                                  alpha: 0.75,
                                                                                ),
                                                                              ),
                                                                            ),
                                                                            Positioned(
                                                                              top:
                                                                                  constraintsSpot.maxHeight *
                                                                                  (hTop /
                                                                                      100),
                                                                              left: 0,
                                                                              width:
                                                                                  constraintsSpot.maxWidth *
                                                                                  (hLeft /
                                                                                      100),
                                                                              height:
                                                                                  constraintsSpot.maxHeight *
                                                                                  (hHeight /
                                                                                      100),
                                                                              child: Container(
                                                                                color: Colors.black.withValues(
                                                                                  alpha: 0.75,
                                                                                ),
                                                                              ),
                                                                            ),
                                                                            Positioned(
                                                                              top:
                                                                                  constraintsSpot.maxHeight *
                                                                                  (hTop /
                                                                                      100),
                                                                              left:
                                                                                  constraintsSpot.maxWidth *
                                                                                  ((hLeft +
                                                                                          hWidth) /
                                                                                      100),
                                                                              right: 0,
                                                                              height:
                                                                                  constraintsSpot.maxHeight *
                                                                                  (hHeight /
                                                                                      100),
                                                                              child: Container(
                                                                                color: Colors.black.withValues(
                                                                                  alpha: 0.75,
                                                                                ),
                                                                              ),
                                                                            ),
                                                                            if (_isFlipping &&
                                                                                _fromImageUrl !=
                                                                                    null)
                                                                              Positioned.fill(
                                                                                child: PageFlipWidget(
                                                                                  animation: _pageFlip.animation,
                                                                                  alignment: _isFlipForward
                                                                                      ? Alignment.centerRight
                                                                                      : Alignment.centerLeft,
                                                                                  clip: true,
                                                                                  getAngle:
                                                                                      (
                                                                                        v,
                                                                                      ) => _isFlipForward
                                                                                      ? -v *
                                                                                            math.pi /
                                                                                            2
                                                                                      : v *
                                                                                            math.pi /
                                                                                            2,
                                                                                  child: Container(
                                                                                    color: Colors.white,
                                                                                    child: OfflineAwareImage(
                                                                                      imageUrl: _fromImageUrl!,
                                                                                      fallbackUrl:
                                                                                          _fromFallbackUrl ??
                                                                                          '',
                                                                                    ),
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                          ],
                                                                        );
                                                                      },
                                                                ),
                                                              ),

                                                              Positioned.fill(
                                                                child: IgnorePointer(
                                                                  child: RepaintBoundary(
                                                                    child: HeatmapOverlay(
                                                                      mistakes:
                                                                          currentMistakes,
                                                                      currentBoardId:
                                                                          _activeBoard
                                                                              .id ??
                                                                          '',
                                                                      currentBoardNumber:
                                                                          _activeBoard
                                                                              .boardId,
                                                                      currentPageNumber:
                                                                          _activeBoard
                                                                              .pageNumber ??
                                                                          1,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),

                                                              if (_showDrawingTools &&
                                                                  !_useSmartObjects)
                                                                Positioned.fill(
                                                                  child: DrawingCanvas(
                                                                    onDrawingComplete: (paths) {
                                                                      context.read<EvaluationProvider>().addMistake(paths);
                                                                    },
                                                                    drawingColor:
                                                                        _drawingColor,
                                                                    brushSize:
                                                                        _brushSize,
                                                                    blurIntensity:
                                                                        _blurIntensity,
                                                                  ),
                                                                ),

                                                              if (_showDrawingTools &&
                                                                  _useSmartObjects)
                                                                Positioned.fill(
                                                                  child: InteractiveMistakeCanvas(
                                                                    mistakes:
                                                                        currentMistakes,
                                                                    studentUid:
                                                                        widget
                                                                            .studentUid,
                                                                    boardDocId:
                                                                        _activeBoard
                                                                            .id,
                                                                    sessionMode:
                                                                        widget
                                                                            .sessionMode,
                                                                  ),
                                                                ),

                                                              if (_fingerYPercentage !=
                                                                  null)
                                                                () {
                                                                  final int?
                                                                  pageNum =
                                                                      _activeBoard
                                                                          .pageNumber;
                                                                  final double
                                                                  boardTop =
                                                                      (pageNum ==
                                                                          1
                                                                      ? 30.0
                                                                      : (pageNum ==
                                                                                2
                                                                            ? 25.0
                                                                            : 8.0));
                                                                  final double
                                                                  hLeft = _activeBoard
                                                                      .activeHLeft;
                                                                  final double
                                                                  hWidth =
                                                                      _activeBoard
                                                                          .activeHWidth;
                                                                  final double
                                                                  clampedY =
                                                                      (_fingerYPercentage! -
                                                                              ((_greenLineFingerOffsetPx /
                                                                                      constraints.maxHeight) *
                                                                                  100))
                                                                          .clamp(
                                                                            boardTop,
                                                                            100.0,
                                                                          );
                                                                  return Positioned(
                                                                    top:
                                                                        constraints
                                                                            .maxHeight *
                                                                        (boardTop /
                                                                            100),
                                                                    left:
                                                                        constraints
                                                                            .maxWidth *
                                                                        (hLeft /
                                                                            100),
                                                                    width:
                                                                        constraints
                                                                            .maxWidth *
                                                                        (hWidth /
                                                                            100),
                                                                    bottom:
                                                                        constraints
                                                                            .maxHeight *
                                                                        (1.0 -
                                                                            (clampedY /
                                                                                100.0)),
                                                                    child: IgnorePointer(
                                                                      child: Container(
                                                                        decoration: BoxDecoration(
                                                                          color: trackingColor.withValues(
                                                                            alpha:
                                                                                (0.25 *
                                                                                        (handleOpacity /
                                                                                            0.85))
                                                                                    .clamp(
                                                                                      0.05,
                                                                                      0.45,
                                                                                    ),
                                                                          ),
                                                                          borderRadius:
                                                                              BorderRadius.circular(
                                                                                4,
                                                                              ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  );
                                                                }(),

                                                              if (_fingerYPercentage !=
                                                                  null)
                                                                () {
                                                                  final int?
                                                                  pageNum =
                                                                      _activeBoard
                                                                          .pageNumber;
                                                                  final double
                                                                  boardTop =
                                                                      (pageNum ==
                                                                          1
                                                                      ? 30.0
                                                                      : (pageNum ==
                                                                                2
                                                                            ? 25.0
                                                                            : 8.0));
                                                                  final double
                                                                  hLeft = _activeBoard
                                                                      .activeHLeft;
                                                                  final double
                                                                  hWidth =
                                                                      _activeBoard
                                                                          .activeHWidth;
                                                                  return Positioned(
                                                                    top:
                                                                        (constraints.maxHeight *
                                                                                    (_fingerYPercentage! /
                                                                                        100) -
                                                                                _greenLineFingerOffsetPx)
                                                                            .clamp(
                                                                              constraints.maxHeight *
                                                                                  (boardTop /
                                                                                      100),
                                                                              constraints.maxHeight,
                                                                            ) -
                                                                        trackingLineHeight /
                                                                            2,
                                                                    left:
                                                                        constraints
                                                                            .maxWidth *
                                                                        (hLeft /
                                                                            100),
                                                                    width:
                                                                        constraints
                                                                            .maxWidth *
                                                                        (hWidth /
                                                                            100),
                                                                    child: IgnorePointer(
                                                                      child: Container(
                                                                        height:
                                                                            trackingLineHeight,
                                                                        decoration: BoxDecoration(
                                                                          color: trackingColor.withValues(
                                                                            alpha:
                                                                                (0.95 *
                                                                                        (handleOpacity /
                                                                                            0.85))
                                                                                    .clamp(
                                                                                      0.2,
                                                                                      1.0,
                                                                                    ),
                                                                          ),
                                                                          borderRadius:
                                                                              BorderRadius.circular(
                                                                                2,
                                                                              ),
                                                                          boxShadow: [
                                                                            BoxShadow(
                                                                              color: trackingColor.withValues(
                                                                                alpha:
                                                                                    (0.8 *
                                                                                            (handleOpacity /
                                                                                                0.85))
                                                                                        .clamp(
                                                                                          0.15,
                                                                                          1.0,
                                                                                        ),
                                                                              ),
                                                                              blurRadius: 10,
                                                                              spreadRadius: 2,
                                                                            ),
                                                                          ],
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  );
                                                                }(),

                                                              if (_educationalMessage !=
                                                                      null &&
                                                                  _educationalMessageY !=
                                                                      null)
                                                                () {
                                                                  final double
                                                                  hLeft = _activeBoard
                                                                      .activeHLeft;
                                                                  final double
                                                                  hWidth =
                                                                      _activeBoard
                                                                          .activeHWidth;
                                                                  final double
                                                                  msgTop =
                                                                      _fingerYPercentage !=
                                                                          null
                                                                      ? (constraints.maxHeight *
                                                                                    (_fingerYPercentage! /
                                                                                        100) -
                                                                                200)
                                                                            .clamp(
                                                                              8.0,
                                                                              constraints.maxHeight -
                                                                                  120.0,
                                                                            )
                                                                      : constraints.maxHeight *
                                                                            0.35;
                                                                  return Positioned(
                                                                    top: msgTop,
                                                                    left:
                                                                        constraints
                                                                            .maxWidth *
                                                                        (hLeft /
                                                                            100),
                                                                    width:
                                                                        constraints
                                                                            .maxWidth *
                                                                        (hWidth /
                                                                            100),
                                                                    child: IgnorePointer(
                                                                      child: Container(
                                                                        padding: const EdgeInsets.symmetric(
                                                                          horizontal:
                                                                              14,
                                                                          vertical:
                                                                              10,
                                                                        ),
                                                                        decoration: BoxDecoration(
                                                                          color: Colors.black.withValues(
                                                                            alpha:
                                                                                0.88,
                                                                          ),
                                                                          border: Border.all(
                                                                            color: Colors.amberAccent.withValues(
                                                                              alpha: 0.6,
                                                                            ),
                                                                          ),
                                                                          borderRadius: BorderRadius.circular(
                                                                            12,
                                                                          ),
                                                                        ),
                                                                        child: Column(
                                                                          mainAxisSize:
                                                                              MainAxisSize.min,
                                                                          children: [
                                                                            Text(
                                                                              _educationalMessage!,
                                                                              style: const TextStyle(
                                                                                color: Colors.white,
                                                                                fontSize: 13,
                                                                                fontWeight: FontWeight.w600,
                                                                              ),
                                                                              textAlign: TextAlign.center,
                                                                              textDirection: TextDirection.rtl,
                                                                            ),
                                                                            const SizedBox(
                                                                              height: 4,
                                                                            ),
                                                                            Icon(
                                                                              Icons.arrow_downward,
                                                                              color: Colors.amberAccent.withValues(
                                                                                alpha: 0.7,
                                                                              ),
                                                                              size: 14,
                                                                            ),
                                                                          ],
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  );
                                                                }(),
                                                            ],
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    if (!widget.sessionMode &&
                                                        widget.mode !=
                                                            null) ...[
                                                        Builder(
                                                          builder: (context) {
                                                            final refreshSize =
                                                                constraints
                                                                        .maxWidth <
                                                                    420
                                                                ? 20.0
                                                                : 24.0;
                                                            return Positioned(
                                                              top: 0,
                                                              left:
                                                                  cornerSlotSize +
                                                                  4,
                                                              child: SizedBox(
                                                                width:
                                                                    refreshSize,
                                                                height:
                                                                    refreshSize,
                                                                child: IconButton(
                                                                  onPressed:
                                                                      (_isRefreshingReaderPosition ||
                                                                          _isFlipping)
                                                                      ? null
                                                                      : _refreshReaderPosition,
                                                                  tooltip:
                                                                      'تحديث موضع القراءة',
                                                                  padding:
                                                                      EdgeInsets
                                                                          .zero,
                                                                  constraints:
                                                                      BoxConstraints.tightFor(
                                                                        width:
                                                                            refreshSize,
                                                                        height:
                                                                            refreshSize,
                                                                      ),
                                                                  style: IconButton.styleFrom(
                                                                    foregroundColor:
                                                                        Colors
                                                                            .tealAccent,
                                                                    backgroundColor:
                                                                        const Color(
                                                                          0xDD0F171A,
                                                                        ),
                                                                    side: BorderSide(
                                                                      color: Colors
                                                                          .tealAccent
                                                                          .withValues(
                                                                            alpha:
                                                                                0.55,
                                                                          ),
                                                                    ),
                                                                    shape:
                                                                        const CircleBorder(),
                                                                  ),
                                                                  icon:
                                                                      _isRefreshingReaderPosition
                                                                      ? const SizedBox(
                                                                          width:
                                                                              14,
                                                                          height:
                                                                              14,
                                                                          child: CircularProgressIndicator(
                                                                            strokeWidth:
                                                                                2,
                                                                            color:
                                                                                Colors.tealAccent,
                                                                          ),
                                                                        )
                                                                      : const Icon(
                                                                          Icons
                                                                              .refresh_rounded,
                                                                          size:
                                                                              17,
                                                                        ),
                                                                ),
                                                              ),
                                                            );
                                                          },
                                                        ),
                                                      if (widget.mode ==
                                                              AppMode
                                                                  .planMemorization &&
                                                          widget.categoryMap !=
                                                              null &&
                                                          !_showDrawingTools &&
                                                          !_isToolsPanelOpen) ...[
                                                        () {
                                                          final key =
                                                              boardCompositeKey(
                                                                _activeBoard
                                                                    .partId,
                                                                _activeBoard
                                                                    .boardId,
                                                              );
                                                          final category = widget
                                                              .categoryMap![key];
                                                          if (category == null)
                                                            return const SizedBox.shrink();
                                                          final (
                                                            String label,
                                                            Color color,
                                                            String semantics,
                                                          ) = switch (category) {
                                                            BoardCategory
                                                                .newMemorization =>
                                                              (
                                                                'ج',
                                                                const Color(
                                                                  0xFF388E3C,
                                                                ),
                                                                'حفظ جديد',
                                                              ),
                                                            BoardCategory
                                                                .review =>
                                                              (
                                                                'م',
                                                                const Color(
                                                                  0xFFFF8F00,
                                                                ),
                                                                'مراجعة',
                                                              ),
                                                            BoardCategory
                                                                .nearReview =>
                                                              (
                                                                'ق',
                                                                const Color(
                                                                  0xFF3949AB,
                                                                ),
                                                                'مراجعة قريبة',
                                                              ),
                                                            BoardCategory
                                                                .reinforcement =>
                                                              (
                                                                'ت',
                                                                const Color(
                                                                  0xFFD32F2F,
                                                                ),
                                                                'تثبيت',
                                                              ),
                                                          };
                                                          // Top-right corner slot: the tadabbur heart button uses
                                                          // it when enabled, so the letter moves left of it then.
                                                          return Positioned(
                                                            top: 0,
                                                            right:
                                                                Env.tadabburAiEnabled
                                                                ? cornerSlotSize +
                                                                      4
                                                                : 0,
                                                            child: IgnorePointer(
                                                              child: Semantics(
                                                                label:
                                                                    semantics,
                                                                child: Container(
                                                                  width: 20,
                                                                  height: 20,
                                                                  alignment:
                                                                      Alignment
                                                                          .center,
                                                                  decoration: BoxDecoration(
                                                                    color:
                                                                        color,
                                                                    shape: BoxShape
                                                                        .circle,
                                                                    border: Border.all(
                                                                      color: Colors
                                                                          .white,
                                                                      width:
                                                                          1.5,
                                                                    ),
                                                                  ),
                                                                  child: Text(
                                                                    label,
                                                                    style: const TextStyle(
                                                                      color: Colors
                                                                          .white,
                                                                      fontSize:
                                                                          11,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .bold,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          );
                                                        }(),
                                                      ],
                                                      if (Env.tadabburAiEnabled)
                                                        Positioned(
                                                          top: 0,
                                                          right: 0,
                                                          child: TadabburFloatingButton(
                                                            activeBoard:
                                                                _activeBoard,
                                                            isStatic: true,
                                                            staticCornerSize:
                                                                cornerSlotSize,
                                                          ),
                                                        ),
                                                    ],
                                                    if (_hasTadaburCrown ||
                                                        statusResult.status ==
                                                            BoardStatus.perfect)
                                                      Positioned(
                                                        top: cornerSlotSize + 4,
                                                        left: 0,
                                                        child: IgnorePointer(
                                                          child: _BoardAchievementBadges(
                                                            hasTadabburCrown:
                                                                _hasTadaburCrown,
                                                            isHafiz:
                                                                statusResult
                                                                    .status ==
                                                                BoardStatus
                                                                    .perfect,
                                                            size:
                                                                cornerSlotSize,
                                                          ),
                                                        ),
                                                      ),
                                                    if (!isFullScreen) ...[
                                                      Positioned(
                                                        bottom: 0,
                                                        left: 0,
                                                        child:
                                                            _canShowNextButton
                                                            ? PageCurlButton(
                                                                isLeft: true,
                                                                label: 'التالي',
                                                                size:
                                                                    (constraints.maxWidth *
                                                                            0.11)
                                                                        .clamp(
                                                                          48.0,
                                                                          64.0,
                                                                        ),
                                                                onTap:
                                                                    _navigateToNextBoard,
                                                              )
                                                            : const SizedBox.shrink(),
                                                      ),
                                                      Positioned(
                                                        bottom: 0,
                                                        right: 0,
                                                        child:
                                                            _canShowPreviousButton
                                                            ? PageCurlButton(
                                                                isLeft: false,
                                                                label: 'السابق',
                                                                size:
                                                                    (constraints.maxWidth *
                                                                            0.11)
                                                                        .clamp(
                                                                          48.0,
                                                                          64.0,
                                                                        ),
                                                                onTap:
                                                                    _navigateToPreviousBoard,
                                                              )
                                                            : const SizedBox.shrink(),
                                                      ),
                                                    ],
                                                      Positioned(
                                                        bottom: -8,
                                                        left: 48 + marginOffset,
                                                        child: IconButton(
                                                          onPressed: () {
                                                            setState(() {
                                                              _isPageSoundEnabled =
                                                                  !_isPageSoundEnabled;
                                                            });
                                                          },
                                                          icon: Icon(
                                                            _isPageSoundEnabled
                                                                ? Icons
                                                                      .volume_up
                                                                : Icons
                                                                      .volume_off,
                                                            size: 16,
                                                            color:
                                                                _isPageSoundEnabled
                                                                ? Colors.teal
                                                                : Colors.grey,
                                                          ),
                                                          tooltip:
                                                              "صوت التقليب",
                                                          padding:
                                                              const EdgeInsets.all(
                                                                8,
                                                              ),
                                                          style: IconButton.styleFrom(
                                                            backgroundColor:
                                                                Colors.white
                                                                    .withValues(
                                                                      alpha:
                                                                          0.85,
                                                                    ),
                                                            shape:
                                                                const CircleBorder(),
                                                            shadowColor:
                                                                Colors.black26,
                                                            elevation: 2,
                                                          ),
                                                        ),
                                                      ),
                                                      if (!widget.sessionMode &&
                                                          !widget
                                                              .isAssistantMode)
                                                        Positioned(
                                                          bottom: -8,
                                                          left: 96 + marginOffset,
                                                          child: IconButton(
                                                            onPressed: () async {
                                                              if (_voiceTrackingOn)
                                                                _stopVoiceTracking();
                                                              final enabling =
                                                                  !_isMicEnabled;
                                                              if (!enabling) {
                                                                await _speechService
                                                                    .cancelListening();
                                                              } else {
                                                                final initialized =
                                                                    await _speechService
                                                                        .init();
                                                                if (!mounted)
                                                                  return;
                                                                setState(
                                                                  () => _isMicEnabled =
                                                                      initialized,
                                                                );
                                                              }
                                                              if (!context
                                                                  .mounted) {
                                                                return;
                                                              }
                                                              if (!enabling) {
                                                                setState(
                                                                  () =>
                                                                      _isMicEnabled =
                                                                          false,
                                                                );
                                                              }
                                                              AppNotice.show(
                                                                context,
                                                                SnackBar(
                                                                  content: Text(
                                                                    _isMicEnabled
                                                                        ? 'تم تفعيل المايك (${!_isTilaawahMode ? 'تثبيت جهري' : 'تلاوة جهري'})'
                                                                        : 'تم إيقاف المايك (${!_isTilaawahMode ? 'تثبيت بصري' : 'تلاوة بصري'})',
                                                                  ),
                                                                  duration:
                                                                      const Duration(
                                                                        seconds:
                                                                            2,
                                                                      ),
                                                                  backgroundColor:
                                                                      _isMicEnabled
                                                                      ? Colors
                                                                            .green
                                                                      : Colors
                                                                            .grey[800],
                                                                ),
                                                              );
                                                            },
                                                            icon: Icon(
                                                              _isMicEnabled
                                                                  ? Icons.mic
                                                                  : Icons
                                                                        .mic_off,
                                                              size: 16,
                                                              color:
                                                                  _isMicEnabled
                                                                  ? Colors.green
                                                                  : Colors
                                                                        .black54,
                                                            ),
                                                            tooltip:
                                                                _isMicEnabled
                                                                ? "إيقاف المايك (${!_isTilaawahMode ? 'تثبيت بصري' : 'تلاوة بصري'})"
                                                                : "تفعيل المايك (${!_isTilaawahMode ? 'تثبيت جهري' : 'تلاوة جهري'})",
                                                            padding:
                                                                const EdgeInsets.all(
                                                                  8,
                                                                ),
                                                            style: IconButton.styleFrom(
                                                              backgroundColor:
                                                                  Colors.white,
                                                              shape:
                                                                  const CircleBorder(),
                                                              shadowColor:
                                                                  Colors
                                                                      .black26,
                                                              elevation: 2,
                                                            ),
                                                          ),
                                                        ),

                                                      // ط²ط± ط§ط®طھظٹط§ط± ط§ظ„ظ‚ط§ط±ط¦ (طھظ„ط§ظˆط© ط§ظ„ظ„ظˆط­) - ظ…ظ„ط­ظ‚ ط¨ظˆط¶ط¹ ظ…ظ„ط، ط§ظ„ط´ط§ط´ط©
                                                      // The ear is always shown: one tap starts voice tracking and
                                                      // switches the microphone on.
                                                      if (!widget.sessionMode &&
                                                          !widget
                                                              .isAssistantMode)
                                                        Positioned(
                                                          bottom: -8,
                                                          left: 240 + marginOffset,
                                                          child: IconButton(
                                                            tooltip:
                                                                _voiceTrackingOn
                                                                ? 'إيقاف تتبع الخط بالصوت'
                                                                : 'تتبع الخط بالصوت',
                                                            onPressed: () =>
                                                                _toggleVoiceTracking(),
                                                            icon: Icon(
                                                              _voiceTrackingOn
                                                                  ? Icons
                                                                        .graphic_eq
                                                                  : Icons
                                                                        .hearing,
                                                              color:
                                                                  _voiceTrackingOn
                                                                  ? Colors.teal
                                                                  : Colors
                                                                        .grey
                                                                        .shade700,
                                                            ),
                                                            padding:
                                                                const EdgeInsets.all(
                                                                  8,
                                                                ),
                                                            style: IconButton.styleFrom(
                                                              backgroundColor:
                                                                  Colors.white,
                                                              shape:
                                                                  const CircleBorder(),
                                                              shadowColor:
                                                                  Colors
                                                                      .black26,
                                                              elevation: 2,
                                                            ),
                                                          ),
                                                        ),

                                                      if (!widget.sessionMode &&
                                                          !widget
                                                              .isAssistantMode &&
                                                          !_showDrawingTools)
                                                        Positioned(
                                                          bottom: -8,
                                                          left: 144 + marginOffset,
                                                          child: IconButton(
                                                            onPressed: () {
                                                              _showRecitersBottomSheet(
                                                                showPlayerAfterSelection:
                                                                    true,
                                                              );
                                                            },
                                                            icon: const Icon(
                                                              Icons
                                                                  .record_voice_over,
                                                              size: 16,
                                                              color: Colors
                                                                  .black54,
                                                            ),
                                                            tooltip:
                                                                "تلاوة الصفحة",
                                                            padding:
                                                                const EdgeInsets.all(
                                                                  8,
                                                                ),
                                                            style: IconButton.styleFrom(
                                                              backgroundColor:
                                                                  Colors.white,
                                                              shape:
                                                                  const CircleBorder(),
                                                              shadowColor:
                                                                  Colors
                                                                      .black26,
                                                              elevation: 2,
                                                            ),
                                                          ),
                                                        ),

                                                      // ط²ط± ط§ظ„طھط¯ط¨ط± ط§ظ„طµظˆطھظٹ/ط§ظ„ظ‚ط±ط§ط¦ظٹ - ظ…ظ„ط­ظ‚ ط¨ظˆط¶ط¹ ظ…ظ„ط، ط§ظ„ط´ط§ط´ط©
                                                      if (!widget.sessionMode &&
                                                          !widget
                                                              .isAssistantMode &&
                                                          !_showDrawingTools &&
                                                          _hasFullscreenTadabburResource)
                                                        Positioned(
                                                          bottom: -8,
                                                          left: 192 + marginOffset,
                                                          child: IconButton(
                                                            onPressed:
                                                                _isTadabburChooserBusy
                                                                ? null
                                                                : _showFullscreenTadabburChooser,
                                                            icon:
                                                                _isTadabburChooserBusy
                                                                ? const SizedBox(
                                                                    width: 16,
                                                                    height: 16,
                                                                    child: CircularProgressIndicator(
                                                                      strokeWidth:
                                                                          2,
                                                                      color: Colors
                                                                          .teal,
                                                                    ),
                                                                  )
                                                                : const Icon(
                                                                    Icons
                                                                        .psychology_alt,
                                                                    size: 16,
                                                                    color: Colors
                                                                        .black54,
                                                                  ),
                                                            tooltip:
                                                                _isTadabburChooserBusy
                                                                ? 'جارٍ التحقق من التدبر'
                                                                : 'التدبر',
                                                            padding:
                                                                const EdgeInsets.all(
                                                                  8,
                                                                ),
                                                            style: IconButton.styleFrom(
                                                              backgroundColor:
                                                                  Colors.white,
                                                              shape:
                                                                  const CircleBorder(),
                                                              shadowColor:
                                                                  Colors
                                                                      .black26,
                                                              elevation: 2,
                                                            ),
                                                          ),
                                                        ),

                                                    // ظ…ط¤ط´ط± ط§ظ„طµظˆطھ ط§ظ„ط±ط£ط³ظٹ (VU Meter) ظ„ظ„ظ…ط§ظٹظƒ
                                                    if (!widget.sessionMode &&
                                                        !widget
                                                            .isAssistantMode &&
                                                        _isMicEnabled)
                                                      Positioned(
                                                        left: 292 + marginOffset,
                                                        bottom: -4,
                                                        child: VerticalMicIndicatorWidget(
                                                          soundLevel:
                                                              _speechService
                                                                  .soundLevel,
                                                          height: 40,
                                                          width: 6,
                                                          isListening:
                                                              _voiceTrackingOn,
                                                        ),
                                                      ),
                                                  ],
                                                );
                                              },
                                            ),
                                          ), // end Container
                                        ), // end CompositedTransformTarget
                                      ), // end AspectRatio
                                ), // end MushafPageSlot
                              ), // end Center
                            ), // end Container
                          ), // end GestureDetector
                        ), // end Expanded
                        // ط¬. ظ„ظˆط­ط© ط§ظ„طھط­ظƒظ… ط§ظ„ط³ظپظ„ظٹط© ط§ظ„ظ…ط¯ظ…ط¬ط© (ظ…ط¹ SafeArea ظ„طھط¬ظ†ط¨ طھط¯ط§ط®ظ„ظ‡ط§ ظ…ط¹ ط£ط²ط±ط§ط± ط§ظ„ظ‡ط§طھظپ)
                        // Hidden while the Tadabbur video opened the tools for
                        // itself: recitation controls are not wanted there.
                        if (_isToolsPanelOpen &&
                            !_showDrawingTools &&
                            !_toolsOpenedForTadabbur)
                          Container(
                            constraints: const BoxConstraints(minHeight: 85),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0A0F11),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.5),
                                  blurRadius: 15,
                                  offset: const Offset(0, -3),
                                ),
                              ],
                            ),
                            padding: EdgeInsets.fromLTRB(
                              16,
                              8,
                              16,
                              math.max(
                                32.0,
                                MediaQuery.of(context).padding.bottom + 16.0,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!(widget.sessionMode &&
                                        widget.isAssistantMode) &&
                                    _showRecitationPlayer &&
                                    _audioDuration.inSeconds > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8.0),
                                    child: StreamBuilder<Duration>(
                                      stream: _audioPlayer.onPositionChanged,
                                      initialData: Duration.zero,
                                      builder: (context, snapshot) {
                                        final position =
                                            snapshot.data ?? Duration.zero;
                                        return Row(
                                          children: [
                                            Text(
                                              _formatDuration(position),
                                              style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 12,
                                              ),
                                            ),
                                            Expanded(
                                              child: SliderTheme(
                                                data: SliderTheme.of(context).copyWith(
                                                  trackHeight: 2.0,
                                                  thumbShape:
                                                      const RoundSliderThumbShape(
                                                        enabledThumbRadius: 6.0,
                                                      ),
                                                  overlayShape:
                                                      const RoundSliderOverlayShape(
                                                        overlayRadius: 14.0,
                                                      ),
                                                  activeTrackColor:
                                                      Colors.tealAccent,
                                                  inactiveTrackColor:
                                                      Colors.white24,
                                                  thumbColor: Colors.tealAccent,
                                                ),
                                                child: Slider(
                                                  min: 0.0,
                                                  max: _audioDuration.inSeconds
                                                      .toDouble(),
                                                  value: position.inSeconds
                                                      .toDouble()
                                                      .clamp(
                                                        0.0,
                                                        _audioDuration.inSeconds
                                                            .toDouble(),
                                                      ),
                                                  onChanged: (val) {
                                                    _audioPlayer.seek(
                                                      Duration(
                                                        seconds: val.toInt(),
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ),
                                            ),
                                            Text(
                                              _formatDuration(_audioDuration),
                                              style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 12,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            InkWell(
                                              onTap: _changeSpeed,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 4,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: Colors.teal.withValues(
                                                    alpha: 0.2,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color: Colors.teal
                                                        .withValues(alpha: 0.5),
                                                  ),
                                                ),
                                                child: Text(
                                                  "${_playbackSpeed}x",
                                                  style: const TextStyle(
                                                    color: Colors.tealAccent,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            InkWell(
                                              onTap: _stopAudio,
                                              child: Container(
                                                padding: const EdgeInsets.all(
                                                  4,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.red.withValues(
                                                    alpha: 0.15,
                                                  ),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.red
                                                        .withValues(alpha: 0.3),
                                                  ),
                                                ),
                                                child: const Icon(
                                                  Icons.close,
                                                  size: 16,
                                                  color: Colors.redAccent,
                                                ),
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 12,
                                  runSpacing: 10,
                                  children: [
                                    // طھظ…طھ ط¥ط²ط§ظ„ط© ط²ط± "╪ح╪«┘╪د╪ة ╪د┘╪ز╪╕┘┘è┘" ط§ظ„ط¨ط±طھظ‚ط§ظ„ظٹ ظ„ط£ظ†ظ‡ طھظ… ط¯ظ…ط¬ظ‡ ظپظٹ ط§ظ„ط´ط±ظٹط· ط§ظ„ط¹ظ„ظˆظٹ ط§ظ„ط¹ط§ط¦ظ…
                                    if (!widget.sessionMode) ...[
                                      IconButton(
                                        onPressed:
                                            _toggleNormalContinuousPlayback,
                                        icon: Icon(
                                          _isContinuousPlay
                                              ? Icons.repeat
                                              : Icons.repeat_one,
                                          size: 18,
                                          color: _isContinuousPlay
                                              ? Colors.tealAccent
                                              : Colors.white54,
                                        ),
                                        tooltip: _isContinuousPlay
                                            ? "إيقاف التشغيل المتواصل"
                                            : "إعداد التشغيل المتواصل",
                                        constraints: const BoxConstraints(
                                          minWidth: 36,
                                          minHeight: 36,
                                        ),
                                        padding: EdgeInsets.zero,
                                        style: IconButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xFF162227,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          side: BorderSide(
                                            color: _isContinuousPlay
                                                ? Colors.tealAccent.withValues(
                                                    alpha: 0.3,
                                                  )
                                                : Colors.transparent,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          ElevatedButton.icon(
                                            onPressed: _isAudioLoading
                                                ? null
                                                : _toggleAudio,
                                            icon: _isAudioLoading
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color:
                                                              Colors.tealAccent,
                                                        ),
                                                  )
                                                : Icon(
                                                    _isPlaying
                                                        ? Icons.pause
                                                        : Icons.play_arrow,
                                                    size: 16,
                                                  ),
                                            label: Text(
                                              _isAudioLoading
                                                  ? "تحميل..."
                                                  : _isPlaying
                                                  ? "إيقاف"
                                                  : "تلاوة الصفحة",
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF162227,
                                              ),
                                              foregroundColor:
                                                  Colors.tealAccent,
                                              shape:
                                                  const RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.horizontal(
                                                          right:
                                                              Radius.circular(
                                                                20,
                                                              ),
                                                        ),
                                                  ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 16,
                                                    vertical: 10,
                                                  ),
                                            ),
                                          ),
                                          Container(
                                            height: 36,
                                            width: 1,
                                            color: Colors.teal.withValues(
                                              alpha: 0.3,
                                            ),
                                          ),
                                          IconButton(
                                            onPressed: _showRecitersBottomSheet,
                                            icon: const Icon(
                                              Icons.record_voice_over,
                                              size: 16,
                                              color: Colors.tealAccent,
                                            ),
                                            style: IconButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF162227,
                                              ),
                                              shape:
                                                  const RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.horizontal(
                                                          left: Radius.circular(
                                                            20,
                                                          ),
                                                        ),
                                                  ),
                                            ),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 36,
                                              minHeight: 36,
                                            ),
                                            tooltip: "تغيير القارئ",
                                          ),
                                        ],
                                      ),
                                      if (_activeBoard
                                                  .tadabburText
                                                  ?.isNotEmpty ==
                                              true &&
                                          !_isVideoPanelOpen)
                                        ElevatedButton.icon(
                                          onPressed: () {
                                            setState(() {
                                              if (_showVideo &&
                                                  _isAudioExplanation) {
                                                _showVideo = false;
                                                _explanationAudioPlayer.pause();
                                              } else if (_isExplanationAudioLoading) {
                                                _isExplanationAudioLoading =
                                                    false;
                                                _explanationAudioPlayer.stop();
                                              } else {
                                                _isExplanationFlashing = false;
                                                _playExplanation(
                                                  isYoutube: false,
                                                );
                                              }
                                            });
                                          },
                                          icon: _isExplanationAudioLoading
                                              ? const SizedBox(
                                                  width: 16,
                                                  height: 16,
                                                  child:
                                                      CircularProgressIndicator(
                                                        color:
                                                            Colors.tealAccent,
                                                        strokeWidth: 2,
                                                      ),
                                                )
                                              : const Icon(
                                                  Icons.audio_file,
                                                  size: 16,
                                                ),
                                          label: Text(
                                            _isExplanationAudioLoading
                                                ? "تحميل..."
                                                : (_showVideo &&
                                                      _isAudioExplanation)
                                                ? "إخفاء الشرح"
                                                : "شرح الصفحة",
                                            style: const TextStyle(
                                              fontSize: 11,
                                            ),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                _isExplanationFlashing
                                                ? Colors.redAccent
                                                : const Color(0xFF162227),
                                            foregroundColor:
                                                _isExplanationFlashing
                                                ? Colors.white
                                                : Colors.tealAccent,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 16,
                                              vertical: 10,
                                            ),
                                          ),
                                        ),
                                      if (_activeBoard
                                                  .tadabburText
                                                  ?.isNotEmpty ==
                                              true &&
                                          (QuranLibrary
                                                      .appConfig
                                                      ?.youtubeExplanationUrl ??
                                                  '')
                                              .isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        ElevatedButton.icon(
                                          onPressed: () {
                                            if (_isVideoPanelOpen &&
                                                _isTadabburVideoPlayback) {
                                              _closeExplanationPanel();
                                              return;
                                            }
                                            if (_isVideoPanelOpen) {
                                              // Ordinary video: hide only, keep its expanded frame.
                                              setState(() => _showVideo = false);
                                              _videoController?.pauseVideo();
                                              return;
                                            }
                                            setState(() {
                                              _showVideo = true;
                                              _isExplanationFlashing = false;
                                              _playExplanation(isYoutube: true);
                                            });
                                          },
                                          icon: const Icon(
                                            Icons.video_library,
                                            size: 16,
                                          ),
                                          label: Text(
                                            (_showVideo && !_isAudioExplanation)
                                                ? "إخفاء اليوتيوب"
                                                : "شرح مرئي",
                                            style: const TextStyle(
                                              fontSize: 11,
                                            ),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFF162227,
                                            ),
                                            foregroundColor: Colors.redAccent,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 16,
                                              vertical: 10,
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (_activeBoard.tadabburText != null &&
                                          _activeBoard
                                              .tadabburText!
                                              .isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        ElevatedButton.icon(
                                          onPressed: () {
                                            if (_showTadabbur) {
                                              _closeTadabburOverlay();
                                            } else {
                                              _openTadabburReadingWithPreQuestions();
                                            }
                                          },
                                          icon: const Icon(
                                            Icons.menu_book,
                                            size: 16,
                                          ),
                                          label: Text(
                                            _showTadabbur
                                                ? "إخفاء التدبر"
                                                : "قراءة للتدبر",
                                            style: const TextStyle(
                                              fontSize: 11,
                                            ),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFF162227,
                                            ),
                                            foregroundColor:
                                                Colors.orangeAccent,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 16,
                                              vertical: 10,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),

                  if (!widget.sessionMode && _planProgressBadge?.remainingCount != null)
                    CompositedTransformFollower(
                      link: _practiceLayerLink,
                      targetAnchor: Alignment.topCenter,
                      followerAnchor: Alignment.bottomCenter,
                      offset: Offset(_planProgressBadgeHorizontalOffsetPx, 0),
                      showWhenUnlinked: false,
                      child: _buildPlanProgressCount(),
                    ),

                  // ط£ط¯ظˆط§طھ ط§ظ„ظ…ط³ط§ط¹ط¯ ط§ظ„ط¹ط§ط¦ظ…ط© ط¹ظ†ط¯ ط·ظٹ ط´ط±ظٹط· ط§ظ„ط£ط¯طوط§طھ (B5.2)
                  if (!_isToolsPanelOpen &&
                      widget.sessionMode &&
                      widget.isAssistantMode &&
                      !_showDrawingTools &&
                      !_isEndingSession)
                    Positioned(
                      top: MediaQuery.of(context).padding.top + 8,
                      left: 16,
                      child: SafeArea(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Consumer<EvaluationProvider>(
                              builder: (context, evalProv, child) {
                                final lastMistake = evalProv.lastDraft;
                                if (lastMistake == null)
                                  return const SizedBox.shrink();
                                return _buildControlCircle(
                                  icon: Icons.undo,
                                  color: Colors.orangeAccent,
                                  tooltip: 'تراجع عن آخر خطأ',
                                  onPressed: () {
                                    evalProv.removeMistake(
                                      studentUid: widget.studentUid!,
                                      boardDocId: _activeBoard.id!,
                                      mistakeId: lastMistake.id,
                                    );
                                  },
                                );
                              },
                            ),
                            const SizedBox(width: 8),
                            _buildControlCircle(
                              icon: Icons.touch_app,
                              color: Colors.tealAccent,
                              tooltip: 'تفعيل الإخفاء',
                              onPressed: () =>
                                  setState(() => _showDrawingTools = true),
                            ),
                            const SizedBox(width: 8),
                            _buildControlCircle(
                              icon: Icons.cancel,
                              color: Colors.redAccent,
                              tooltip: 'إلغاء الجلسة',
                              onPressed: () => _confirmCancelSession(context),
                            ),
                            const SizedBox(width: 8),
                            _buildControlCircle(
                              icon: Icons.check_circle,
                              color: Colors.greenAccent,
                              tooltip: 'إنهاء واعتماد الجلسة',
                              onPressed: () => _endSession(),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // ط¯. ط§ظ„ط²ط± ط§ظ„ط¹ط§ط¦ظ… ظ„طھظˆط³ظٹط¹/ط·ظٹ ظ‚ط§ط¦ظ…ط© ط§ظ„ط£ظ„ظˆط§ط­
                  if (_isToolsPanelOpen && !widget.sessionMode)
                    Positioned(
                      left: 12,
                      top: 80,
                      child: GestureDetector(
                        onTap: () => setState(
                          () => _isBoardListExpanded = !_isBoardListExpanded,
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          width: _isBoardListExpanded ? 44 : 22,
                          height: _isBoardListExpanded ? 44 : 22,
                          decoration: BoxDecoration(
                            color: _isBoardListExpanded
                                ? Colors.teal
                                : (statusResult.status == BoardStatus.unread
                                      ? const Color(0xFF0A0F11)
                                      : boardStatusColor.withValues(
                                          alpha: 0.15,
                                        )),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _isBoardListExpanded
                                  ? Colors.tealAccent
                                  : boardStatusColor.withValues(alpha: 0.8),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: _isBoardListExpanded
                                    ? Colors.teal.withValues(alpha: 0.3)
                                    : boardStatusColor.withValues(alpha: 0.3),
                                blurRadius: 8,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: Center(
                            child: _isBoardListExpanded
                                ? Icon(
                                    Icons.close,
                                    color: Colors.white,
                                    size: _isBoardListExpanded ? 14 : 10,
                                  )
                                : Text(
                                    "${_activeBoard.boardId}",
                                    style: TextStyle(
                                      color:
                                          statusResult.status ==
                                              BoardStatus.unread
                                          ? Colors.tealAccent
                                          : boardStatusColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: _isBoardListExpanded ? 14 : 9,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),

                  // ظ‡ظ€. ط§ظ„ط¹ظ…ظˆط¯ ط§ظ„ط¹ط§ط¦ظ… ظ„ط£ط±ظ‚ط§ظ… ط§ظ„ط£ظ„ظˆط§ط­ (ط§ظ„طھظ†ظ‚ظ„ ط§ظ„ط³ط±ظٹط¹) - ظٹط·ظپظˆ ظپظˆظ‚ ط§ظ„ط¬ط§ظ†ط¨ ط§ظ„ط£ظٹط³ط± ظ„طµظپط­ط© ط§ظ„ظ…طµط­ظپ ظˆظٹط¯ط¹ظ… ط§ظ„طھظ…ط¯ط¯ ظˆط§ظ„ط·ظٹ
                  if (_isToolsPanelOpen)
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                      left: _isBoardListExpanded ? 12 : -60,
                      top: 135,
                      bottom: 110,
                      width: 44,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF0A0F11,
                          ).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(22),
                          child: SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            child: Column(
                              children: () {
                                return _allBoards.asMap().entries.map((entry) {
                                  final board = entry.value;
                                  final navIndex = entry.key;
                                  final isCurrent = navIndex == _currentIndex;

                                  return GestureDetector(
                                    onTap: navIndex >= 0 && !_isFlipping
                                        ? () {
                                            _stopDockOnManualNavigation();
                                            _animateToBoard(navIndex);
                                            if (_showVideo) {
                                              _playExplanation(
                                                isYoutube: !_isAudioExplanation,
                                              );
                                            }
                                          }
                                        : null,
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 200,
                                      ),
                                      margin: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      width: 28,
                                      height: 28,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: isCurrent
                                            ? Colors.teal
                                            : Colors.orange.withValues(alpha: 0.15),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isCurrent
                                              ? Colors.tealAccent
                                              : Colors.orange,
                                          width: isCurrent ? 2 : 1,
                                        ),
                                        boxShadow: isCurrent
                                            ? [
                                                BoxShadow(
                                                  color: Colors.teal.withValues(
                                                    alpha: 0.6,
                                                  ),
                                                  blurRadius: 6,
                                                  spreadRadius: 1,
                                                ),
                                              ]
                                            : null,
                                      ),
                                      child: Text(
                                        "${board.boardId}",
                                        style: TextStyle(
                                          color: isCurrent
                                              ? Colors.white
                                              : Colors.orange,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList();
                              }(),
                            ),
                          ),
                        ),
                      ),
                    ),

                  // 3. ط§ظ„طھظ†ط¨ظٹظ‡ط§طھ ط§ظ„ظ…ظ†ط¨ط«ظ‚ط© ظˆط§ظ„ط·ط¨ظ‚ط§طھ ط§ظ„ط¥ط¶ط§ظپظٹط© ط§ظ„طھظٹ طھط؛ط·ظٹ ظƒط§ظ…ظ„ ط§ظ„ط´ط§ط´ط© ط¹ظ†ط¯ ط§ظ„ط­ط§ط¬ط©

                  // ط¥ظٹظ…ط§ط،ط© ط§ظ„طھظ…ط±ظٹط± ظ„طھط³ط¬ظٹظ„ ط§ظ„ظ‚ط±ط§ط،ط© ظ„ظ„ظ…ط³ط§ط¹ط¯
                  if (widget.isAssistantMode &&
                      widget.studentUid != null &&
                      !_showDrawingTools)
                    Positioned.fill(
                      child: GestureDetector(
                        onHorizontalDragEnd: (details) {
                          final velocity = details.primaryVelocity ?? 0;
                          if (velocity > 100) _incrementRead();
                        },
                        behavior: HitTestBehavior.translucent,
                        child: Container(),
                      ),
                    ),

                  // ظˆظ…ظٹط¶ ط®ط§ط·ظپ ط¹ظ†ط¯ ط²ظٹط§ط¯ط© ط§ظ„ط¹ط¯ط§ط¯ ط¨ظ†ط¬ط§ط­
                  if (_showReadFlash)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Container(
                          color: _isVocalReadFlash
                              ? Colors.green.withValues(alpha: 0.18)
                              : Colors.blueAccent.withValues(alpha: 0.18),
                          child: Center(
                            child: Icon(
                              _isVocalReadFlash ? Icons.mic : Icons.visibility,
                              color: _isVocalReadFlash
                                  ? Colors.greenAccent
                                  : Colors.lightBlueAccent,
                              size: 64,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // طھظ†ط¨ظٹظ‡ ط§ظ„ط³ط±ط¹ط© ط§ظ„ظ…ظپط±ط·ط© ط¹ظ†ط¯ ط§ظ„ط³ط­ط¨
                  if (_currentScale > 1.01)
                    Positioned(
                      top: 80,
                      left: 20,
                      child: GestureDetector(
                        onTap: _resetZoom,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.tealAccent,
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.zoom_in_map,
                                color: Colors.white,
                                size: 16,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${(_currentScale * 100).round()}%',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // ط¥ط´ط¹ط§ط± ط§ظ„ط·ط§ظ„ط¨ ط§ظ„ظ†ط´ط· ط¨ط¬ظ„ط³ط© ط§ظ„طھط³ظ…ظٹط¹
                  if (widget.sessionMode && !widget.isAssistantMode)
                    Positioned(
                      top: 20,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.orange.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                'جاري التسميع',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                              if (_sessionSeconds >=
                                  context
                                          .read<AppConfigProvider>()
                                          .settings
                                          .studentAutoEndSessionTimeoutPerBoard *
                                      (widget.requiredBoards?.isNotEmpty == true
                                          ? widget.requiredBoards!.length
                                          : 1)) ...[
                                const SizedBox(width: 12),
                                InkWell(
                                  onTap: _endSession,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.redAccent,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Text(
                                      'إغلاق الجلسة',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),

                  /*
          // ظ…ظ†ط²ظ„ظ‚ط§طھ ط§ظ„طھط­ظƒظ… ط¨ط­ط¬ظ… ظˆط´ظپط§ظپظٹط© ط§ظ„طھط¸ظ„ظٹظ„ (ظ„ظ„ظ…ط³ط§ط¹ط¯)
          if (false)
            Positioned(
              left: 10,
              top: 100,
              child: Container(
                width: 44,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A0F11).withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.circle, size: 14, color: Colors.white70),
                    const Text('حجم', style: TextStyle(fontSize: 8, color: Colors.white70)),
                    RotatedBox(
                      quarterTurns: 3,
                      child: SizedBox(
                        height: 100,
                        child: Slider(
                          value: _brushSize,
                          min: 2,
                          max: 20,
                          divisions: 9,
                          activeColor: _drawingColor,
                          onChanged: (value) => setState(() => _brushSize = value),
                        ),
                      ),
                    ),
                    const Divider(color: Colors.white24, height: 12),
                    const Icon(Icons.blur_on, size: 14, color: Colors.white70),
                    const Text('شدة', style: TextStyle(fontSize: 8, color: Colors.white70)),
                    RotatedBox(
                      quarterTurns: 3,
                      child: SizedBox(
                        height: 100,
                        child: Slider(
                          value: _blurIntensity,
                          min: 2,
                          max: 30,
                          divisions: 7,
                          activeColor: _drawingColor,
                          onChanged: (value) => setState(() => _blurIntensity = value),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          */

                  // ط´ط§ط´ط© ط§ظ„طھط¹طھظٹظ… ط¹ظ†ط¯ ط­ظپط¸ ظˆطھط®ط²ظٹظ† ط§ظ„ط¬ظ„ط³ط©
                  if (_isEndingSession && !_navigatingAway)
                    Positioned.fill(
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.75),
                        child: const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(
                                color: Colors.tealAccent,
                              ),
                              SizedBox(height: 16),
                              Text(
                                'جاري مراجعة التقييم ... انتظر قليلا',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // ط´ط§ط´ط© ط§ظ†طھط¸ط§ط± ط¯ط®ظˆظ„ ط§ظ„ط·ط§ظ„ط¨ (ظ„ط¬ظ„ط³ط§طھ ط§ظ„ظ…ظ†ط§ظپط³ط©)
                  if (_isWaitingForStudent)
                    Positioned.fill(
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.8),
                        child: const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(
                                color: Colors.tealAccent,
                              ),
                              SizedBox(height: 24),
                              Text(
                                'في انتظار الطالب',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'لم يدخل الطالب الغرفة بعد ...',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // ظˆط§ط¬ظ‡ط© ط§ظ„ظ‚ط±ط§ط،ط© ظ„ظ„طھط¯ط¨ط± (Tadabbur Overlay)
                  if (_activeBoard.tadabburText != null &&
                      _activeBoard.tadabburText!.isNotEmpty)
                    Positioned.fill(
                      top: 70, // ط£ط³ظپظ„ ط§ظ„ظ‡ظٹط¯ط±
                      bottom: 100, // ط£ط¹ظ„ظ‰ ط´ط±ظٹط· ط§ظ„طھط­ظƒظ…
                      child: Offstage(
                        offstage: !_showTadabbur,
                        child: Container(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF121A1D,
                            ).withValues(alpha: 0.98),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.orange.withValues(alpha: 0.4),
                            ),
                            boxShadow: const [
                              BoxShadow(
                                blurRadius: 15,
                                color: Colors.black87,
                                offset: Offset(0, 5),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              // ط´ط±ظٹط· ط§ظ„ط¹ظ†ظˆط§ظ† ظˆط£ط²ط±ط§ط± ط§ظ„طھط­ظƒظ… ط¨ط§ظ„ط®ط·
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF0A0F11),
                                  borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(16),
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerRight,
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.menu_book,
                                              color: Colors.orangeAccent,
                                              size: 20,
                                            ),
                                            SizedBox(width: 8),
                                            Text(
                                              "القراءة للتدبر",
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Colors.white,
                                                fontSize: 16,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: _isAiTadabburLoading
                                              ? const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color:
                                                            Colors.amberAccent,
                                                      ),
                                                )
                                              : Icon(
                                                  _isAiTadabburReading
                                                      ? Icons
                                                            .stop_circle_outlined
                                                      : Icons.auto_awesome,
                                                  color: _isAiTadabburReading
                                                      ? Colors.redAccent
                                                      : Colors.amberAccent,
                                                ),
                                          style: IconButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            minimumSize: const Size(36, 36),
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          ),
                                          onPressed: _isAiTadabburLoading
                                              ? null
                                              : _toggleAiTadabburReading,
                                          tooltip: _isAiTadabburLoading
                                              ? 'جاري تجهيز الصوت...'
                                              : (_isAiTadabburReading
                                                    ? 'إيقاف قارئ الذكاء الاصطناعي'
                                                    : 'قارئ AI للشرح الرمادي'),
                                        ),
                                        PopupMenuButton<String>(
                                          tooltip: 'لغة الصوت',
                                          onSelected:
                                              _changeTadabburReadingLanguage,
                                          itemBuilder: (_) => const [
                                            PopupMenuItem(
                                              value: 'ar',
                                              child: Text('العربية'),
                                            ),
                                            PopupMenuItem(
                                              value: 'en',
                                              child: Text('English'),
                                            ),
                                          ],
                                          child: Icon(
                                            Icons.language,
                                            color:
                                                _tadabburReadingLanguage == 'ar'
                                                ? Colors.tealAccent
                                                : Colors.white70,
                                          ),
                                        ),
                                        PopupMenuButton<String>(
                                          enabled:
                                              _tadabburReadingService
                                                  .supported &&
                                              _tadabburReadingVoicesForLanguage
                                                  .isNotEmpty,
                                          onOpened: () => unawaited(
                                            _refreshTadabburReadingVoices(),
                                          ),
                                          tooltip:
                                              _tadabburReadingVoicesForLanguage
                                                  .isEmpty
                                              ? 'لا توجد أصوات متاحة لهذه اللغة'
                                              : 'اختيار صوت القارئ',
                                          onSelected: (value) =>
                                              _selectTadabburReadingVoice(
                                                value.isEmpty ? null : value,
                                              ),
                                          itemBuilder: (_) => [
                                            const PopupMenuItem<String>(
                                              value: '',
                                              child: Text('تلقائي'),
                                            ),
                                            for (final voice
                                                in _tadabburReadingVoicesForLanguage)
                                              PopupMenuItem<String>(
                                                value: voice.name,
                                                child: SizedBox(
                                                  width: 300,
                                                  child: Text(
                                                    voice.label,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ),
                                          ],
                                          child: Icon(
                                            Icons.record_voice_over_outlined,
                                            color:
                                                _effectiveTadabburReadingVoiceName ==
                                                    null
                                                ? Colors.white70
                                                : Colors.tealAccent,
                                          ),
                                        ),
                                        IconButton(
                                          icon: Icon(
                                            _isTadabburReading
                                                ? (_isTadabburReadingPaused
                                                      ? Icons.play_arrow
                                                      : Icons.pause)
                                                : Icons.volume_up_outlined,
                                            color: _isTadabburReading
                                                ? Colors.tealAccent
                                                : Colors.white70,
                                          ),
                                          style: IconButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            minimumSize: const Size(36, 36),
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          ),
                                          onPressed:
                                              _tadabburReadingService.supported
                                              ? _toggleTadabburReading
                                              : null,
                                          tooltip: _isTadabburReading
                                              ? (_isTadabburReadingPaused
                                                    ? 'استئناف القراءة'
                                                    : 'إيقاف مؤقت')
                                              : 'قراءة النص الرمادي صوتيًا',
                                        ),
                                        if (_isTadabburReading)
                                          IconButton(
                                            icon: const Icon(
                                              Icons.stop_circle_outlined,
                                              color: Colors.redAccent,
                                            ),
                                            style: IconButton.styleFrom(
                                              padding: EdgeInsets.zero,
                                              minimumSize: const Size(36, 36),
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            onPressed: _stopTadabburReading,
                                            tooltip: 'إيقاف القراءة',
                                          ),
                                        IconButton(
                                          icon: Icon(
                                            _isAutoSyncEnabled
                                                ? Icons.auto_awesome
                                                : Icons.auto_awesome_outlined,
                                            color: _isAutoSyncEnabled
                                                ? Colors.tealAccent
                                                : Colors.white54,
                                          ),
                                          style: IconButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            minimumSize: const Size(36, 36),
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          ),
                                          onPressed: _toggleTadabburAutoSync,
                                          tooltip: _isAutoSyncEnabled
                                              ? "إيقاف التزامن التلقائي"
                                              : "تفعيل التزامن التلقائي",
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.zoom_out,
                                            color: Colors.white70,
                                          ),
                                          style: IconButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            minimumSize: const Size(36, 36),
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          ),
                                          onPressed: () {
                                            if (_tadabburFontSize > 14)
                                              setState(
                                                () => _tadabburFontSize -= 2,
                                              );
                                          },
                                          tooltip: "تصغير الخط",
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.zoom_in,
                                            color: Colors.white70,
                                          ),
                                          style: IconButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            minimumSize: const Size(36, 36),
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          ),
                                          onPressed: () {
                                            if (_tadabburFontSize < 40)
                                              setState(
                                                () => _tadabburFontSize += 2,
                                              );
                                          },
                                          tooltip: "تكبير الخط",
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.cancel,
                                            color: Colors.redAccent,
                                          ),
                                          style: IconButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            minimumSize: const Size(36, 36),
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          ),
                                          onPressed: _closeTadabburOverlay,
                                          tooltip: "إغلاق",
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              // ط§ظ„ظ†طµ
                              Expanded(
                                child: Scrollbar(
                                  controller: _tadabburScrollController,
                                  thumbVisibility: true,
                                  child: SingleChildScrollView(
                                    controller: _tadabburScrollController,
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      28,
                                      20,
                                      20,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _buildTadabburContent(
                                          _activeBoard.tadabburText!,
                                        ),
                                        const SizedBox(height: 20),
                                        if (_activeBoard
                                                .effectiveTadabburQuestions
                                                .any(
                                                  (question) =>
                                                      question.isMandatory,
                                                ) &&
                                            (widget.tadabburCompetitionContext ==
                                                    null ||
                                                _isAssignedBoard(_activeBoard)))
                                          ElevatedButton.icon(
                                            icon: const Icon(
                                              Icons.workspace_premium,
                                              color: Colors.amber,
                                            ),
                                            label: Text(
                                              "قيم نفسك للحصول على تاج التدبر",
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16,
                                              ),
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  Colors.teal.shade800,
                                              disabledBackgroundColor: Colors
                                                  .teal
                                                  .shade800
                                                  .withValues(alpha: 0.65),
                                              foregroundColor: Colors.white,
                                              disabledForegroundColor:
                                                  Colors.white70,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 16,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                            onPressed: _isQuestionShowing
                                                ? null
                                                : _startTadabburQuestions,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // ط´ط±ظٹط· ظ…ط´ط؛ظ„ ط´ط±ط­ ط§ظ„ظ„ظˆط­ (ظ…طµط؛ط± ط£ط³ظپظ„ ط§ظ„ط´ط§ط´ط© ط£ظˆ ظ…ظˆط³ط¹)
                  if (!_practicePageSize.isEmpty)
                    Positioned(
                      width: _practicePageSize.width,
                      height: _practicePageSize.height + practicePageTopInset,
                      child: CompositedTransformFollower(
                        link: _practiceLayerLink,
                        showWhenUnlinked: false,
                        targetAnchor: Alignment.topLeft,
                        followerAnchor: Alignment.topLeft,
                        offset: Offset(0, -practicePageTopInset),
                        child: MushafPracticeOverlay(
                          key: ValueKey(
                            _activeBoard.id ?? 'board-${_activeBoard.boardId}',
                          ),
                          toolbarHeight: practiceToolbarHeight,
                          pageTopInset: practicePageTopInset,
                          // Keep the page number clear: move the page-progress
                          // badge right and this 24 px control left of center.
                          openButtonCenterOffsetFromPageCenter: -48,
                          showOpenButton: !_showTadabbur,
                          pageNumber: _activeBoard.pageNumber,
                          enablePageWordValidation: _useMadina,
                          speechService: _speechService,
                          onCaptureChanged: _setPracticeOverlayCapture,
                        ),
                      ),
                    ),

                  if (_isToolsPanelOpen &&
                      (_isVideoInitialized || _isExplanationAudioInitialized))
                    Positioned(
                      top: _isTadabburVideoPlayback ? 0 : null,
                      bottom:
                          120, // طھظ…ظˆط¶ط¹ ظپظˆظ‚ ط´ط±ظٹط· ط§ظ„ط£ظ„ظˆط§ط­ ط§ظ„ظ…طھطھط§ظ„ظٹط© ظˆط£ط¯ظˆط§طھ ط§ظ„طھط­ظƒظ…
                      left: 16,
                      right: 16,
                      child: Offstage(
                        offstage: !_showVideo,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          heightFactor: 1,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF162227,
                            ).withValues(alpha: 0.95),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: const [
                              BoxShadow(
                                blurRadius: 15,
                                color: Colors.black87,
                                offset: Offset(0, 5),
                              ),
                            ],
                            border: Border.all(
                              color: Colors.teal.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // ط´ط±ظٹط· ط§ظ„طھط­ظƒظ… ط§ظ„ظ…طµط؛ط±
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerRight,
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.music_video,
                                              color: Colors.tealAccent,
                                              size: 20,
                                            ),
                                            const SizedBox(width: 8),
                                            const Text(
                                              "تدبر",
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Colors.white,
                                                fontSize: 13,
                                              ),
                                            ),
                                            if (_isAudioExplanation)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  right: 8.0,
                                                  left: 4.0,
                                                ),
                                                child: Builder(
                                                  builder: (context) {
                                                    var remaining =
                                                        _explanationAudioDuration -
                                                        _explanationAudioPosition;
                                                    if (remaining.isNegative)
                                                      remaining = Duration.zero;
                                                    final minutes = remaining
                                                        .inMinutes
                                                        .remainder(60)
                                                        .toString()
                                                        .padLeft(2, '0');
                                                    final seconds = remaining
                                                        .inSeconds
                                                        .remainder(60)
                                                        .toString()
                                                        .padLeft(2, '0');
                                                    return Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .center,
                                                      children: [
                                                        Text(
                                                          "$minutes:$seconds",
                                                          style: const TextStyle(
                                                            color: Colors
                                                                .amberAccent,
                                                            fontSize: 13,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                          ),
                                                          textDirection:
                                                              TextDirection.ltr,
                                                        ),
                                                        Text(
                                                          "${_explanationAudioPosition.inSeconds}",
                                                          style:
                                                              const TextStyle(
                                                                color: Colors
                                                                    .white70,
                                                                fontSize: 11,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                              ),
                                                          textDirection:
                                                              TextDirection.ltr,
                                                        ),
                                                      ],
                                                    );
                                                  },
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        // Loop Button (only for audio)
                                        if (_isAudioExplanation)
                                          IconButton(
                                            icon: Icon(
                                              Icons.repeat,
                                              color: _isExplanationLooping
                                                  ? Colors.white
                                                  : Colors.tealAccent
                                                        .withValues(alpha: 0.5),
                                              size: 20,
                                            ),
                                            onPressed: () {
                                              setState(() {
                                                _isExplanationLooping =
                                                    !_isExplanationLooping;
                                              });
                                            },
                                            tooltip: "تكرار",
                                          ),

                                        // Speed Button (only for audio)
                                        if (_isAudioExplanation)
                                          InkWell(
                                            onTap: () {
                                              setState(() {
                                                _explanationPlaybackSpeed =
                                                    _nextSpeedStep(
                                                      _explanationPlaybackSpeed,
                                                    );
                                                _explanationAudioPlayer
                                                    .setPlaybackRate(
                                                      _explanationPlaybackSpeed,
                                                    );
                                              });
                                            },
                                            child: Container(
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 4,
                                                  ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 4,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: Colors.teal.withValues(
                                                  alpha: 0.2,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                border: Border.all(
                                                  color: Colors.teal.withValues(
                                                    alpha: 0.5,
                                                  ),
                                                ),
                                              ),
                                              child: Text(
                                                "${_explanationPlaybackSpeed}x",
                                                style: const TextStyle(
                                                  color: Colors.tealAccent,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ),

                                        if (!_isAudioExplanation)
                                          _videoSpeedButton(),

                                        // Play/Pause Button
                                        _isExplanationAudioLoading
                                            ? const Padding(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 12.0,
                                                ),
                                                child: SizedBox(
                                                  width: 20,
                                                  height: 20,
                                                  child: CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    valueColor:
                                                        AlwaysStoppedAnimation(
                                                          Colors.tealAccent,
                                                        ),
                                                  ),
                                                ),
                                              )
                                            : IconButton(
                                                icon: Icon(
                                                  _isVideoPlaying
                                                      ? Icons
                                                            .pause_circle_filled
                                                      : Icons.play_circle_fill,
                                                  color: Colors.tealAccent,
                                                  size: 28,
                                                ),
                                                onPressed: () {
                                                  if (_isVideoPlaying) {
                                                    if (_isAudioExplanation) {
                                                      _explanationAudioPlayer
                                                          .pause();
                                                    } else {
                                                      _videoController
                                                          ?.pauseVideo();
                                                    }
                                                  } else {
                                                    if (_isPlaying) {
                                                      _audioPlayer.pause();
                                                      setState(
                                                        () =>
                                                            _isPlaying = false,
                                                      );
                                                    }
                                                    if (_isAudioExplanation) {
                                                      _explanationAudioPlayer
                                                          .resume();
                                                    } else {
                                                      _videoController
                                                          ?.playVideo();
                                                    }
                                                  }
                                                },
                                                tooltip: _isVideoPlaying
                                                    ? "إيقاف مؤقت"
                                                    : "تشغيل",
                                              ),
                                        // Enlarge button, as on YouTube: the player's own full-screen mode.
                                        if (!_isAudioExplanation &&
                                            !_isTadabburVideoPlayback)
                                          IconButton(
                                            icon: const Icon(
                                              Icons.fullscreen,
                                              color: Colors.white,
                                            ),
                                            onPressed: _enlargeVideo,
                                            tooltip: "تكبير الفيديو",
                                          ),
                                        // Expand/Collapse Button
                                        IconButton(
                                          icon: Icon(
                                            _isVideoExpanded
                                                ? Icons.keyboard_arrow_down
                                                : Icons.keyboard_arrow_up,
                                            color: Colors.white,
                                          ),
                                          onPressed: () => setState(
                                            () => _isVideoExpanded =
                                                !_isVideoExpanded,
                                          ),
                                          tooltip: _isVideoExpanded
                                              ? "طي الفيديو"
                                              : "توسيع الفيديو",
                                        ),
                                        // Close Button
                                        IconButton(
                                          icon: const Icon(
                                            Icons.cancel,
                                            color: Colors.redAccent,
                                          ),
                                          onPressed: _closeExplanationPanel,
                                          tooltip: "إغلاق الشرح",
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),

                              if (_isAudioExplanation)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: SizedBox(
                                    height: 24, // Keep it compact
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 2.0,
                                        thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 6.0,
                                        ),
                                        overlayShape:
                                            const RoundSliderOverlayShape(
                                              overlayRadius: 14.0,
                                            ),
                                      ),
                                      child: Slider(
                                        value: _explanationAudioPosition
                                            .inSeconds
                                            .toDouble()
                                            .clamp(
                                              0.0,
                                              _explanationAudioDuration
                                                  .inSeconds
                                                  .toDouble(),
                                            ),
                                        min: 0.0,
                                        max:
                                            _explanationAudioDuration.inSeconds
                                                    .toDouble() >
                                                0
                                            ? _explanationAudioDuration
                                                  .inSeconds
                                                  .toDouble()
                                            : 1.0,
                                        activeColor: Colors.tealAccent,
                                        inactiveColor: Colors.white24,
                                        onChanged: (val) {
                                          _explanationAudioPlayer.seek(
                                            Duration(seconds: val.toInt()),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),

                              // ط§ظ„ظپظٹط¯ظٹظˆ ط§ظ„ظ…ط®ظپظٹ ط£ظˆ ط§ظ„ظ…ط¹ط±ظˆط¶
                              if (_showVideoSpeeds && !_isAudioExplanation)
                                _videoSpeedChoices(),
                              if (_isTadabburVideoPlayback)
                                Flexible(
                                  child: LayoutBuilder(
                                    builder: (_, bounds) => _videoFrame(
                                      tadabburVideoHeight(
                                        bounds.maxWidth,
                                        bounds.maxHeight,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                _videoFrame((mediaQuery.size.width - 32) * 9 / 16),
                            ],
                          ),
                        ),
                        ),
                      ),
                    ),

                  //ط£ط²ط±ط§ط± ط§ظ„ط§ظ†طھظ‚ط§ظ„ ط§ظ„ظ…ط¨ط§ط´ط± ط¨ظٹظ† ط§ظ„ط£ظ„ظˆط§ط­ ط§ظ„ظ…طھطھط§ظ„ظٹط© ظپظٹ ظˆط¶ط¹ ط§ظ„ط¬ظ„ط³ط©
                  if ((_isToolsPanelOpen || _showDrawingTools) &&
                      widget.sessionMode &&
                      _allBoards.length > 1)
                    Positioned(
                      bottom: _showDrawingTools
                          ? 6
                          : 95, // طھظ…ظˆط¶ط¹ ظ…ط«ط§ظ„ظٹ ظپظˆظ‚ ط´ط±ظٹط· ط§ظ„طھط­ظƒظ… ط§ظ„ط³ظپظ„ظٹ ظ…ط¨ط§ط´ط±ط©
                      left: 16,
                      right: 16,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ElevatedButton.icon(
                                onPressed:
                                    _canShowPreviousButton && !_isFlipping
                                    ? () {
                                        if (_isPageSoundEnabled) {
                                          _sfxPlayer.stop().then(
                                            (_) => _sfxPlayer.play(
                                              AssetSource(
                                                'audio/page-flip.mp3',
                                              ),
                                            ),
                                          );
                                        }
                                        _navigateToPreviousBoard();
                                      }
                                    : null,
                                icon: const Icon(Icons.arrow_back, size: 16),
                                label: const Text(
                                  'السابق',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.teal,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.teal.withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: Colors.tealAccent.withValues(
                                      alpha: 0.5,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  '${_currentIndex + 1} / ${_allBoards.length}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          ElevatedButton.icon(
                            onPressed: _canShowNextButton && !_isFlipping
                                ? () {
                                    if (_isPageSoundEnabled) {
                                      _sfxPlayer.stop().then(
                                        (_) => _sfxPlayer.play(
                                          AssetSource('audio/page-flip.mp3'),
                                        ),
                                      );
                                    }
                                    _navigateToNextBoard();
                                  }
                                : null,
                            icon: const Icon(Icons.arrow_forward, size: 16),
                            label: const Text(
                              'التالي',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Moved floating widgets to outer stack
                  Align(
                    alignment: Alignment.center,
                    child: ConfettiWidget(
                      confettiController: _confettiController,
                      blastDirectionality: BlastDirectionality.explosive,
                      shouldLoop: false,
                      colors: const [Colors.amber, Colors.green, Colors.blue],
                    ),
                  ),

                  if (_competitionEncouragementMessage != null)
                    _buildCompetitionEncouragementBanner(),

                  // Competition completion celebration overlay
                  if (_showCompletionCelebration) _buildCompletionCelebration(),

                  // 2. Floating Back Button when tools are closed
                  if (!_isToolsPanelOpen &&
                      widget.tadabburCompetitionContext == null &&
                      !widget.hideFloatingBackButton &&
                      !widget.sessionMode)
                    Positioned(
                      top: MediaQuery.of(context).padding.top + 10,
                      right: 16,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          icon: const Icon(
                            Icons.arrow_forward,
                            color: Colors.white,
                          ),
                          onPressed: () => Navigator.of(context).maybePop(),
                          tooltip: 'رجوع',
                        ),
                      ),
                    ),

                  // 2. Custom Floating Header for Highlighting Mode
                  if (_showDrawingTools &&
                      widget.sessionMode &&
                      widget.isAssistantMode)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        bottom: false,
                        child: Container(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 0,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF162227).withValues(
                              alpha: 0.95,
                            ), // ظ„ظˆظ† ظ‡ظˆظٹط© ط§ظ„طھط·ط¨ظٹظ‚
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.tealAccent.withValues(alpha: 0.3),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.5),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // ط£ط²ط±ط§ط± ط§ظ„طھط­ظƒظ… ظپظٹ ط§ظ„ظٹظ…ظٹظ† (ظ„ط£ظ† ط§ظ„طھط·ط¨ظٹظ‚ RTL)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(
                                      Icons.cancel,
                                      color: Colors.redAccent,
                                      size: 20,
                                    ),
                                    tooltip: 'إلغاء الجلسة',
                                    onPressed: () =>
                                        _confirmCancelSession(context),
                                    padding: const EdgeInsets.all(2),
                                    constraints: const BoxConstraints(),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.check_circle,
                                      color: Colors.greenAccent,
                                      size: 20,
                                    ),
                                    tooltip: 'إنهاء الجلسة',
                                    onPressed: _endSession,
                                    padding: const EdgeInsets.all(2),
                                    constraints: const BoxConstraints(),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    icon: Icon(
                                      Icons.touch_app,
                                      color: _showDrawingTools
                                          ? Colors.tealAccent
                                          : Colors.white70,
                                      size: 20,
                                    ),
                                    tooltip: 'إخفاء الأداة',
                                    onPressed: () => setState(
                                      () => _showDrawingTools = false,
                                    ),
                                    padding: const EdgeInsets.all(2),
                                    constraints: const BoxConstraints(),
                                  ),
                                  const SizedBox(width: 8),
                                  Consumer<EvaluationProvider>(
                                    builder: (context, evalProv, child) {
                                      final lastMistake = evalProv.lastDraft;
                                      if (lastMistake == null)
                                        return const SizedBox.shrink();
                                      return IconButton(
                                        icon: const Icon(
                                          Icons.undo,
                                          color: Colors.orangeAccent,
                                          size: 20,
                                        ),
                                        tooltip: 'تراجع عن آخر خطأ',
                                        onPressed: () {
                                          evalProv.removeMistake(
                                            studentUid: widget.studentUid!,
                                            boardDocId: _activeBoard.id!,
                                            mistakeId: lastMistake.id,
                                          );
                                        },
                                        padding: const EdgeInsets.all(2),
                                        constraints: const BoxConstraints(),
                                      );
                                    },
                                  ),
                                ],
                              ),
                              // ط§ظ„ظ†طµ ظ‡ظ†ط§ ظپظٹ ط§ظ„ظ…ظ†طھطµظپ
                              if (_useSmartObjects)
                                Expanded(
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _drawingColor.withValues(
                                          alpha: 0.2,
                                        ),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: _drawingColor.withValues(
                                            alpha: 0.5,
                                          ),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.info_outline,
                                            color: _drawingColor,
                                            size: 12,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'لتحديد أخطاء الطالب، فعّل أداة الإخفاء',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: _drawingColor,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              // ط§ظ„ط¹ط¯ط§ط¯ ط§ظ„ط²ظ…ظ†ظٹ ظپظٹ ط§ظ„ظٹط³ط§ط±
                              _buildSessionTimer(),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // 3. Sliding Drag Handle at the bottom
                  if (widget.sessionMode && !_showDrawingTools)
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: GestureDetector(
                        onVerticalDragUpdate: (details) {
                          if (details.primaryDelta! > 2) {
                            _setToolsPanelOpen(false);
                          } else if (details.primaryDelta! < -2) {
                            _setToolsPanelOpen(true);
                          }
                        },
                        onTap: () {
                          _setToolsPanelOpen(!_isToolsPanelOpen);
                        },
                        child: Container(
                          height: 40,
                          color: Colors
                              .transparent, // ظ…ظ†ط·ظ‚ط© ظ†ظ‚ط± ط´ظپط§ظپط©
                          alignment: Alignment.center,
                          child: Container(
                            width: 50,
                            height: 5,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: const [
                                BoxShadow(color: Colors.black54, blurRadius: 4),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  if (_fingerYPercentage != null &&
                      (_remainingSeconds > 0 ||
                          widget.mode != AppMode.freeReading ||
                          widget.routineTitle != null))
                    () {
                      final double statusBarHt = MediaQuery.of(
                        context,
                      ).padding.top;
                      final double bodyHt =
                          MediaQuery.of(context).size.height - statusBarHt - 56;
                      final double boardHt = bodyHt - 60;
                      final double greenLineStackY =
                          60 +
                          (boardHt * (_fingerYPercentage! / 100) -
                              _greenLineFingerOffsetPx);
                      const double countdownHt = 55;
                      const double fourLineHt = 100;
                      final double maxCountdownTop =
                          greenLineStackY - fourLineHt - countdownHt;
                      final double originalTop =
                          statusBarHt +
                          60 +
                          (_fingerYPercentage! / 100) *
                              (MediaQuery.of(context).size.height -
                                  statusBarHt -
                                  160);
                      final double minTop = statusBarHt + 60;
                      final double safeMaxTop = maxCountdownTop > minTop
                          ? maxCountdownTop
                          : minTop;
                      final double clampedTop = originalTop.clamp(
                        minTop,
                        safeMaxTop,
                      );
                      return Positioned(
                        left: 8,
                        top: clampedTop,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0.0, end: 1.0),
                          duration: const Duration(milliseconds: 300),
                          builder: (context, val, child) {
                            return Opacity(
                              opacity: val,
                              child: Transform.translate(
                                offset: Offset(0, -10 * (1 - val)),
                                child: child,
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: _remainingSeconds > 0
                                  ? Colors.orange.withValues(alpha: 0.9)
                                  : (!_hasReachedBottom
                                        ? Colors.blue.withValues(alpha: 0.9)
                                        : Colors.green.withValues(alpha: 0.9)),
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black45,
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _remainingSeconds > 0
                                      ? Icons.timer
                                      : (!_hasReachedBottom
                                            ? Icons.arrow_downward
                                            : Icons.check_circle),
                                  color: Colors.white,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _remainingSeconds > 0
                                      ? 'تبقى $_remainingSeconds ثانية'
                                      : (!_hasReachedBottom
                                            ? 'أكمل القراءة لنهاية الصفحة'
                                            : 'يمكنك إنهاء التلاوة الآن'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }(),
                  // 3. ط¥ط±ط´ط§ط¯ ط§ظ„ظ…ط³ط§ط¹ط¯ ظ„ط§ط³طھط®ط¯ط§ظ… ط£ط¯ط§ط© ط§ظ„طھط¸ظ„ظٹظ„ (B5-R2 â€” five-second entry hint)
                  if (!_isToolsPanelOpen &&
                      widget.sessionMode &&
                      widget.isAssistantMode &&
                      !_showDrawingTools &&
                      _showHighlightHint)
                    Positioned(
                      top: MediaQuery.of(context).padding.top + 60,
                      right: 16,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.0, end: 1.0),
                        duration: const Duration(milliseconds: 800),
                        builder: (context, val, child) {
                          return Opacity(
                            opacity: val,
                            child: Transform.translate(
                              offset: Offset(0, 10 * (1 - val)),
                              child: child,
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.tealAccent.withValues(alpha: 0.5),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.tealAccent.withValues(alpha: 0.1),
                                blurRadius: 10,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'اضغط على أداة التظليل لتحديد مواضع الخطأ',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(width: 8),
                              Icon(
                                Icons.draw,
                                color: Colors.tealAccent,
                                size: 18,
                              ),
                              SizedBox(width: 8),
                              Icon(
                                Icons.arrow_upward,
                                color: Colors.amberAccent,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  // 4. Session Communication Tools (Mic & Chat) - Floating Draggable Right
                  if (widget.sessionMode && widget.sessionId != null)
                    Builder(
                      builder: (context) {
                        final screenSize = MediaQuery.of(context).size;
                        final dx =
                            _sessionToolsPosition?.dx ??
                            (screenSize.width - 50.0);
                        final dy =
                            _sessionToolsPosition?.dy ??
                            (screenSize.height / 2 - 80.0);
                        final safeDx = dx.clamp(
                          0.0,
                          math.max(0.0, screenSize.width - 45.0).toDouble(),
                        );
                        final safeDy = dy.clamp(
                          0.0,
                          math.max(0.0, screenSize.height - 120.0).toDouble(),
                        );

                        return Positioned(
                          left: safeDx,
                          top: safeDy,
                          child: GestureDetector(
                            onPanUpdate: (details) {
                              setState(() {
                                _sessionToolsPosition = Offset(
                                  (_sessionToolsPosition?.dx ??
                                          (screenSize.width - 50.0)) +
                                      details.delta.dx,
                                  (_sessionToolsPosition?.dy ??
                                          (screenSize.height / 2 - 80.0)) +
                                      details.delta.dy,
                                );
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.tealAccent.withValues(
                                    alpha: 0.3,
                                  ),
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black45,
                                    blurRadius: 4,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Chat Button
                                  if (sessionTextChatEnabled)
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        IconButton(
                                          padding: const EdgeInsets.all(4),
                                          constraints: const BoxConstraints(
                                            minWidth: 36,
                                            minHeight: 36,
                                          ),
                                          icon: const Icon(
                                            Icons.chat_bubble_outline,
                                            color: Colors.white,
                                            size: 22,
                                          ),
                                          tooltip: 'محادثة التنسيق',
                                          onPressed: _openSessionChat,
                                        ),
                                        if (_unreadMessagesCount > 0)
                                          Positioned(
                                            right: 4,
                                            top: 4,
                                            child: Container(
                                              padding: const EdgeInsets.all(4),
                                              decoration: const BoxDecoration(
                                                color: Colors.red,
                                                shape: BoxShape.circle,
                                              ),
                                              child: Text(
                                                '$_unreadMessagesCount',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  const SizedBox(height: 8),
                                  Container(
                                    height: 1,
                                    width: 30,
                                    color: Colors.white24,
                                  ),
                                  const SizedBox(height: 8),
                                  // Audio Call Button
                                  Visibility(
                                    visible: Env.voiceCallsEnabled,
                                    child: Consumer<AudioCallService>(
                                      builder: (context, audioService, child) {
                                        IconData iconData;
                                        Color iconColor;
                                        String tooltip;

                                        switch (audioService.status) {
                                          case AudioCallStatus.connected:
                                            iconData = audioService.isMuted
                                                ? Icons.mic_off
                                                : Icons.mic;
                                            iconColor = audioService.isMuted
                                                ? Colors.orange
                                                : Colors.green;
                                            tooltip = audioService.isMuted
                                                ? 'إلغاء كتم الصوت'
                                                : 'كتم الصوت';
                                            break;
                                          case AudioCallStatus.connecting:
                                            iconData = Icons.more_horiz;
                                            iconColor = Colors.yellow;
                                            tooltip = 'جاري الاتصال الصوتي...';
                                            break;
                                          case AudioCallStatus.error:
                                            iconData = Icons.mic_external_off;
                                            iconColor = Colors.red;
                                            tooltip = 'خطأ في الاتصال الصوتي';
                                            break;
                                          case AudioCallStatus.disconnected:
                                            iconData = Icons.mic_none;
                                            iconColor = Colors.grey;
                                            tooltip = 'غير متصل';
                                            break;
                                          case AudioCallStatus.webUnsupported:
                                            iconData = Icons.phonelink_erase;
                                            iconColor = Colors.redAccent;
                                            tooltip = 'غير مدعوم على المتصفح';
                                            break;
                                        }

                                        return IconButton(
                                          padding: const EdgeInsets.all(4),
                                          constraints: const BoxConstraints(
                                            minWidth: 36,
                                            minHeight: 36,
                                          ),
                                          icon: Icon(
                                            iconData,
                                            color: iconColor,
                                            size: 22,
                                          ),
                                          tooltip: tooltip,
                                          onPressed: () {
                                            if (audioService.status ==
                                                AudioCallStatus.connected) {
                                              audioService.toggleMute();
                                              if (!widget.isAssistantMode) {
                                                _sessionDocRef
                                                    .update({
                                                      'isStudentMuted':
                                                          audioService.isMuted,
                                                    })
                                                    .catchError((_) {});
                                              }
                                            } else if (audioService.status ==
                                                    AudioCallStatus
                                                        .disconnected ||
                                                audioService.status ==
                                                    AudioCallStatus.error) {
                                              if (!widget.isAssistantMode) {
                                                AppNotice.show(
                                                  context,
                                                  const SnackBar(
                                                    content: Text(
                                                      'المساعد هو من يقوم ببدء الاتصال الصوتي',
                                                    ),
                                                  ),
                                                );
                                                return;
                                              }
                                              showDialog(
                                                context: context,
                                                builder: _themedReaderDialog((ctx) => AlertDialog(
                                                  title: Row(
                                                    children: [
                                                      Icon(
                                                        Icons.mic,
                                                        color: AppPalette.of(ctx).accent,
                                                      ),
                                                      SizedBox(width: 8),
                                                      Text(
                                                        'بدء التسميع الصوتي',
                                                        style: TextStyle(
                                                          fontSize: 16,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  content: const Text(
                                                    'لأفضل جودة للتسميع الحي نوصي باستخدام برامج الاتصال المرئية مثل ماسنجر أو زووم، وفي حال عدم توفرها لأي سبب يمكنك تفعيل المايك لإجراء اتصال داخل التطبيق.',
                                                    style: TextStyle(
                                                      height: 1.5,
                                                    ),
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                      onPressed: () =>
                                                          Navigator.pop(ctx),
                                                      child: const Text(
                                                        'إلغاء',
                                                      ),
                                                    ),
                                                    ElevatedButton(
                                                      onPressed: () {
                                                        Navigator.pop(ctx);
                                                        _sessionDocRef
                                                            .update({
                                                              'isMicRequested':
                                                                  true,
                                                            })
                                                            .catchError((_) {});
                                                        final uid = context
                                                            .read<
                                                              app_auth.AuthProvider
                                                            >()
                                                            .user
                                                            ?.uid;
                                                        final int numericUid =
                                                            uid?.hashCode ?? 0;
                                                        final settings = context
                                                            .read<
                                                              AppConfigProvider
                                                            >()
                                                            .settings;
                                                        final agoraAppId =
                                                            settings.agoraAppId;
                                                        audioService
                                                            .initEngineAndJoin(
                                                              widget.sessionId ??
                                                                  '',
                                                              numericUid,
                                                              agoraAppId,
                                                            );
                                                      },
                                                      style:
                                                          ElevatedButton.styleFrom(
                                                            backgroundColor:
                                                                AppPalette.of(ctx).accent,
                                                            foregroundColor:
                                                                AppPalette.of(ctx).onAccent,
                                                          ),
                                                      child: const Text(
                                                        'تفعيل المايك',
                                                      ),
                                                    ),
                                                  ],
                                                )),
                                              );
                                            } else if (audioService.status ==
                                                AudioCallStatus
                                                    .webUnsupported) {
                                              showDialog(
                                                context: context,
                                                builder: _themedReaderDialog((ctx) => AlertDialog(
                                                  title: Text(
                                                    'غير مدعوم على المتصفح',
                                                    style: TextStyle(
                                                      color: AppPalette.of(ctx).danger,
                                                    ),
                                                  ),
                                                  content: const Text(
                                                    'عذراً، ميزة الاتصال الصوتي المباشر داخل التطبيق غير مدعومة حالياً على متصفحات الويب.\n\n'
                                                    'يرجى استخدام التطبيق على الهاتف (أندرويد أو آيفون) لتجربة أفضل، أو التنسيق مع المساعد لاستخدام أداة اتصال خارجية (مثل مكالمات الهاتف العادية أو تطبيقات أخرى).',
                                                    textAlign: TextAlign.center,
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                      onPressed: () =>
                                                          Navigator.pop(ctx),
                                                      child: const Text(
                                                        'حسناً',
                                                      ),
                                                    ),
                                                  ],
                                                )),
                                              );
                                            }
                                          },
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ), // Column
                            ), // Container
                          ), // GestureDetector
                        ); // Positioned
                      }, // builder
                    ), // Builder
                  _buildFullscreenDockOverlay(),
                ],
              ),
            ),
          ),
          // Chat top-banner notification
          if (sessionTextChatEnabled &&
              widget.sessionMode &&
              _chatBannerVisible)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: AnimatedSlide(
                  offset: _chatBannerVisible
                      ? Offset.zero
                      : const Offset(0, -1),
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: _chatBannerVisible ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 300),
                    child: GestureDetector(
                      onTap: _openSessionChat,
                      child: Container(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF00695C), Color(0xFF004D40)],
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(
                                0xFF00BFA5,
                              ).withValues(alpha: 0.45),
                              blurRadius: 18,
                              spreadRadius: 2,
                              offset: const Offset(0, 4),
                            ),
                          ],
                          border: Border.all(
                            color: const Color(
                              0xFF80CBC4,
                            ).withValues(alpha: 0.5),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.chat_bubble_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    widget.isAssistantMode
                                        ? 'رسالة من القارئ'
                                        : 'رسالة من المساعد',
                                    style: const TextStyle(
                                      color: Color(0xFF80CBC4),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _chatBannerText,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.close_rounded,
                              color: Colors.white.withValues(alpha: 0.6),
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (isFullScreen) ...[
            if (_canShowNextButton)
              dockLayout.arrow(
                PulsingNavArrow(
                  isLeft: true,
                  label: 'التالي',
                  onTap: () {
                    if (_isPageSoundEnabled) {
                      _sfxPlayer.stop().then(
                        (_) =>
                            _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
                      );
                    }
                    _navigateToNextBoard();
                  },
                ),
              ),
            if (_canShowPreviousButton)
              dockLayout.arrow(
                PulsingNavArrow(
                  isLeft: false,
                  label: 'السابق',
                  onTap: () {
                    if (_isPageSoundEnabled) {
                      _sfxPlayer.stop().then(
                        (_) =>
                            _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
                      );
                    }
                    _navigateToPreviousBoard();
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildPaceButton(RecitationPace pace, String shortcut) {
    final isSelected = _selectedPace == pace;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedPace = pace;
        });
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "${_getRequiredSecondsForActiveBoard(pace)} ث",
            style: TextStyle(
              fontSize: 8,
              fontWeight: FontWeight.bold,
              color: isSelected ? Colors.tealAccent : Colors.white54,
            ),
          ),
          const SizedBox(height: 2),
          Tooltip(
            message: pace.name,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected ? Colors.tealAccent : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? Colors.tealAccent : Colors.white24,
                  width: 1,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: Colors.tealAccent.withValues(alpha: 0.4),
                          blurRadius: 6,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Text(
                shortcut,
                style: TextStyle(
                  color: isSelected ? const Color(0xFF0F171A) : Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showStudentMicRequestDialog() {
    showDialog(
      context: context,
      barrierDismissible: true /* changed for safety */,
      builder: _themedReaderDialog((ctx) => AlertDialog(
        title: Text(
          'طلب بدء التسميع',
          style: TextStyle(color: AppPalette.of(ctx).accent),
        ),
        content: const Text('يطلب المساعد تفعيل المايك للبدء بالتسميع.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
            },
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final audioService = context.read<AudioCallService>();
              final uid = context.read<app_auth.AuthProvider>().user?.uid;
              final int numericUid = uid?.hashCode ?? 0;
              final settings = context.read<AppConfigProvider>().settings;
              final agoraAppId = settings.agoraAppId;
              await audioService.initEngineAndJoin(
                widget.sessionId ?? '',
                numericUid,
                agoraAppId,
              );

              if (mounted &&
                  audioService.status == AudioCallStatus.webUnsupported) {
                showDialog(
                  context: context,
                  builder: _themedReaderDialog((ctx) => AlertDialog(
                    title: Text(
                      'غير مدعوم على المتصفح',
                      style: TextStyle(color: AppPalette.of(ctx).danger),
                    ),
                    content: const Text(
                      'عذراً، ميزة الاتصال الصوتي المباشر داخل التطبيق غير مدعومة حالياً على متصفحات الويب.\n\n'
                      'يرجى استخدام التطبيق على الهاتف (أندرويد أو آيفون) لتجربة أفضل، أو التنسيق مع المساعد عبر الرسائل النصية لاستخدام وسيلة اتصال خارجية.',
                      textAlign: TextAlign.center,
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('حسناً'),
                      ),
                    ],
                  )),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPalette.of(ctx).accent,
              foregroundColor: AppPalette.of(ctx).onAccent,
            ),
            child: const Text('تفعيل المايك'),
          ),
        ],
      )),
    );
  }

  static Future<void> showAdviceDialog(BuildContext context) async {
    final firestoreService = FirestoreService();
    String? currentAdvice = await firestoreService.getAppAdvice();

    currentAdvice ??= '''💎 خطوات الحفظ المتقن:
 🔹 الفهم والتدبر: استمع أولاً لشرح الآيات وأجب عن التدريبات المصاحبة لضمان فهم المعنى.
 🔹 الاستماع والتصحيح: استمع لتلاوة الصفحة بالسرعة العادية، وكرر خلف القارئ أكثر من مرة.
 🔹 تسريع التكرار: قم بزيادة سرعة التلاوة واختر نمط (الحدر)، ثم استمع وكرر خلف القارئ.
 🔹 التسميع الذاتي: جرب التسميع غيباً لنفسك، ثم اقرأ من المصحف مرات عديدة حتى تتقن.

 💡 تنويه تقني هام:
 استخدم دائماً المؤشر الأخضر التفاعلي. اضغط واسحب ببطء للأسفل متزامناً مع قراءتك. استخدام المؤشر هو الطريقة الوحيدة لتسجيل عدد مرات التكرار في التطبيق!

 ❤️ الوصية الأهم:
 القرآن كلام الله المحفوظ، ﴿لَا تُحَرِّكْ بِهِ لِسَانَكَ لِتَعْجَلَ بِهِ﴾. لا تجعل همك مجرد إنهاء الحفظ، بل اجعل غايتك أن يرى الله صدقك وحبك لتلاوة كلامه. ثابر واقرأ بحب ويقين.''';

    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: _themedReaderDialog((context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.lightbulb, color: AppPalette.of(context).yellow, size: 28),
            SizedBox(width: 8),
            Text(
              'نصيحة الحفظ المتقن',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: _buildFormattedText(context, currentAdvice ?? ''),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'إغلاق',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      )),
    );
  }

  void _showAdviceDialog(BuildContext context) {
    BoardViewerScreen.showAdviceDialog(context);
  }

  static Widget _buildFormattedText(BuildContext context, String text) {
    final List<TextSpan> spans = [];
    final RegExp exp = RegExp(r'\*\*(.*?)\*\*');
    int lastMatchEnd = 0;

    for (final match in exp.allMatches(text)) {
      if (match.start > lastMatchEnd) {
        spans.add(TextSpan(text: text.substring(lastMatchEnd, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(1),
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: AppPalette.of(context).accent,
          ),
        ),
      );
      lastMatchEnd = match.end;
    }

    if (lastMatchEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastMatchEnd)));
    }

    return RichText(
      text: TextSpan(
        style: DefaultTextStyle.of(
          context,
        ).style.copyWith(fontSize: 15, height: 1.6),
        children: spans,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final plan = _planForProgressBadge;
      if (plan?.planType == 'reading') {
        unawaited(
          _loadReadingPlanAssignmentProgress(planOverride: plan, force: true),
        );
      } else if (plan?.planType == 'memorization') {
        unawaited(
          _loadMemorizationPlanAssignmentProgress(
            planOverride: plan,
            force: true,
          ),
        );
      }
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (_isPlaying) {
        _audioPlayer.pause();
        setState(() => _isPlaying = false);
      }
      // Pause explanation audio if it exists and was playing
      _explanationAudioPlayer.pause();
    }
  }

  void _openSessionChat() {
    if (_isChatOpen) return;
    _chatBannerTimer?.cancel();
    setState(() {
      _unreadMessagesCount = 0;
      _chatBannerVisible = false;
      _isChatOpen = true;
    });
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: _themedReaderDialog((context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.8,
          ),
          decoration: BoxDecoration(
            color: AppPalette.of(context).card,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppPalette.of(context).accent.withValues(alpha: .12),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.chat, color: AppPalette.of(context).accent),
                    const SizedBox(width: 8),
                    Text(
                      'محادثة التنسيق',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppPalette.of(context).accent,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(Icons.close, color: AppPalette.of(context).accent),
                      onPressed: () {
                        FocusScope.of(context).unfocus();
                        Navigator.pop(context);
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SessionChatWidget(
                  onTermsAccepted: () => unawaited(_listenForApprovedChat()),
                  sessionId: widget.sessionId!,
                  competitionId: widget.competitionId,
                ),
              ),
            ],
          ),
        ),
      )),
    ).whenComplete(() {
      if (mounted) {
        setState(() {
          _isChatOpen = false;
        });
        unawaited(_listenForApprovedChat());
      }
    });
  }

  void _showChatAlert(String text, {bool generic = false}) {
    if (!mounted || _isChatOpen) return;
    setState(() {
      _unreadMessagesCount = generic ? 1 : _unreadMessagesCount + 1;
      _chatBannerText = text;
      _chatBannerVisible = true;
    });
    HapticFeedback.mediumImpact();
    _chatBannerTimer?.cancel();
    _chatBannerTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _chatBannerVisible = false);
    });
  }

  final _chatActivity = SessionChatActivity();

  void _checkChatActivity() {
    if (_chatActivity.takeAlert()) {
      _showChatAlert('رسالة جديدة في محادثة الجلسة', generic: true);
    }
  }

  void _initChatListener() {
    if (widget.sessionId == null) return;

    _sessionDocSubscription = _sessionDocRef
        .snapshots(includeMetadataChanges: true)
        .listen(
      (snapshot) {
        if (!mounted) return;
        if (!snapshot.exists) return;
        final data = snapshot.data();
        if (data == null) return;
        if (sessionTextChatEnabled &&
            !snapshot.metadata.isFromCache) {
          _chatActivity.observe(data, _currentUid);
          _checkChatActivity();
        }
        debugPrint(
          'DEBUG_SESSION: _sessionDocSubscription snapshot status=${data['status']}',
        );

        final audioService = context.read<AudioCallService>();

        if (!widget.isAssistantMode) {
          final isMicRequested = data['isMicRequested'] as bool? ?? false;
          if (Env.voiceCallsEnabled &&
              isMicRequested &&
              !_lastMicRequestedState &&
              audioService.status == AudioCallStatus.disconnected) {
            _showStudentMicRequestDialog();
          } else if (!isMicRequested &&
              _lastMicRequestedState &&
              audioService.status == AudioCallStatus.connected) {
            audioService.leaveChannel();
          }
          _lastMicRequestedState = isMicRequested;
        }

        if (widget.isAssistantMode) {
          // ظƒط´ظپ ط¥ظ„ط؛ط§ط، ط§ظ„ط¬ظ„ط³ط© ظ…ظ† ظ‚ط¨ظ„ ط§ظ„ط·ط§ظ„ط¨
          final status = data['status'] as String?;
          debugPrint(
            'DEBUG_SESSION: _sessionDocSubscription assistant status=$status _isEndingSession=$_isEndingSession',
          );
          if (status == 'cancelled' && !_navigatingAway) {
            _draftProvider?.discardMistakeSession(this);
            final cancelledBy = data['cancelledBy'] as String?;
            if (cancelledBy == _currentUid)
              return; // ط£ظ†ط§ ظ…ظ† ط£ظ„ط؛ظٹطھطŒ ظ„ط§ طھط¸ظ‡ط± ط±ط³ط§ظ„ط©
            _navigatingAway = true;
            AppNotice.show(
              context,
              const SnackBar(content: Text('تم إلغاء الجلسة من قبل الطالب')),
            );
            MushafScreen.navigateToMushafFromNavigatorKey(
              navigatorKey.currentState,
            );
            return;
          }

          // ط­ط§ظ„ط© ط§ظ†طھط¸ط§ط± ط¯ط®ظˆظ„ ط§ظ„ط·ط§ظ„ط¨ ظ„ط¬ظ„ط³ط§طھ ط§ظ„ظ…ظ†ط§ظپط³ط© (ظپظ‚ط· ظ„ظ„ط¬ظ„ط³ط§طھ ط§ظ„ظ…ط­ط¯ظ‘ط«ط© ط°ط§طھ ط§ظ„ط¹ظ„ط§ظ…ط©)
          if (widget.competitionId != null &&
              !_navigatingAway &&
              !_isEndingSession) {
            final trackingEnabled =
                data['studentJoinTrackingEnabled'] as bool? ?? false;
            final studentJoined = data['studentJoinedAt'] != null;
            if (trackingEnabled && status == 'active' && !studentJoined) {
              if (!_isWaitingForStudent) {
                setState(() => _isWaitingForStudent = true);
              }
            } else if (_isWaitingForStudent) {
              setState(() => _isWaitingForStudent = false);
            }
          }

          final isStudentMuted = data['isStudentMuted'] as bool? ?? false;
          if (isStudentMuted && !_lastStudentMutedState) {
            AppNotice.show(
              context,
              const SnackBar(content: Text('الطالب قام بكتم المايك مؤقتاً')),
            );
          }
          _lastStudentMutedState = isStudentMuted;
        }
      },
      onError: (error) {
        debugPrint('DEBUG_SESSION: _sessionDocSubscription error: $error');
      },
      onDone: () {
        debugPrint('DEBUG_SESSION: _sessionDocSubscription stream done');
      },
    );

    if (sessionTextChatEnabled) {
      unawaited(_listenForApprovedChat());
    }
  }

  Future<void> _listenForApprovedChat() async {
    if (!sessionTextChatEnabled ||
        _currentUid.isEmpty ||
        _chatSubscription != null) {
      return;
    }
    final currentTimestamp = Timestamp.now();
    Map<String, dynamic>? agreement;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(_currentUid)
          .collection('agreements')
          .doc('sessionChat')
          .get(const GetOptions(source: Source.server));
      agreement = snapshot.data();
    } on FirebaseException {
      // A failed agreement lookup never permits reading messages.
    }
    if (!mounted || _chatSubscription != null) return;
    _chatActivity.approved = hasCurrentSessionChatAgreement(agreement);
    _checkChatActivity();
    if (_chatActivity.approved != true) return;
    _chatSubscription = _sessionDocRef
        .collection('messages')
        .where('createdAt', isGreaterThan: currentTimestamp)
        .snapshots()
        .listen(
          (snapshot) {
            if (!mounted ||
                snapshot.metadata.isFromCache ||
                !hasCurrentSessionChatAgreement(agreement)) {
              return;
            }
            for (var change in snapshot.docChanges) {
              if (change.type == DocumentChangeType.added) {
                final data = change.doc.data();
                if (data != null && data['senderUid'] != _currentUid) {
                  final text = data['text'];
                  _showChatAlert(text is String ? text : 'رسالة جديدة');
                }
              }
            }
          },
          onError: (Object error) {
            _chatBannerTimer?.cancel();
            if (mounted) {
              setState(() {
                _unreadMessagesCount = 0;
                _chatBannerText = '';
                _chatBannerVisible = false;
              });
            }
          },
        );
  }

  @override
  void dispose() {
    _draftProvider?.discardMistakeSession(this);
    _cancelPlanSwipeListener?.call();
    if (kDebugMode) _detachVoiceDiagnostics();
    appRouteObserver.unsubscribe(this);
    _mistakeLoadGeneration++;
    _activeMistakeUid = null;
    _sessionDocSubscription?.cancel();
    if (widget.sessionMode &&
        widget.sessionId != null &&
        widget.isAssistantMode) {
      _sessionDocRef.update({'isMicRequested': false}).catchError((_) {});
    }
    _chatSubscription?.cancel();
    _chatBannerTimer?.cancel();
    _competitionEncouragementTimer?.cancel();
    _competitionProgressTickerTimer?.cancel();
    _clearCompetitionEncouragement();
    _competitionProgressTickerOverlayEntry?.remove();
    _competitionProgressTickerOverlayEntry?.dispose();
    _competitionProgressTickerOverlayEntry = null;
    _competitionProgressTicker.dispose();
    _highlightHintTimer?.cancel();
    _readFlashTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _transformationController.dispose();
    _tadabburScrollController.dispose();
    _mistakesSubscription?.cancel();
    _pageController.dispose();
    _videoCheckTimer?.cancel();
    _sessionDurationTimer?.cancel();
    _restoreVideoOrientation();
    _videoController?.close();
    _videoController = null;
    _stopTadabburReading(updateState: false, clearParagraph: false);
    _stopAiTadabburReading(updateState: false, clearParagraph: false);
    _voiceRestartTimer?.cancel();
    _countdownTimer?.cancel();
    _detachVoiceListeners();
    // Release the web microphone meter (no-op on mobile). Its level timer must
    // not keep running after this screen is gone.
    unawaited(OnsetPaceTrackingSession.stopFor(this));
    _speechService.cancelListening();
    _recordingTimer?.cancel();
    _audioPlayer.dispose();
    _recitationPreloader.dispose();
    _explanationAudioPlayer.dispose();
    _aiTadabburPlayer.dispose();
    _pageFlip.dispose();
    _confettiController.dispose();
    _completionConfettiController.dispose();
    _sfxPlayer.dispose();
    _educationalMessageTimer?.cancel();
    if (_audioCallService != null && _audioCallService!.isJoined) {
      _audioCallService!.leaveChannel();
    }
    if (widget.sessionMode) {
      _sessionProvider?.removeListener(_onSessionUpdated);
      _competitionSessionSub?.cancel();
    }
    super.dispose();
  }

  Widget _buildControlCircle({
    required IconData icon,
    required Color color,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: CircleAvatar(
        backgroundColor: Colors.black54,
        child: IconButton(
          icon: Icon(icon, color: color, size: 20),
          onPressed: onPressed,
        ),
      ),
    );
  }

  Widget _buildSessionTimer() {
    final minutes = (_sessionSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_sessionSeconds % 60).toString().padLeft(2, '0');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.timer, color: Colors.redAccent, size: 14),
          const SizedBox(width: 4),
          Text(
            "$minutes:$seconds",
            style: const TextStyle(
              color: Colors.redAccent,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompetitionEncouragementBanner() {
    final event = _activeCompetitionEncouragementEvent;
    if (event == null || !_isCompetitionEncouragementVisible) {
      return const SizedBox.shrink();
    }
    return Positioned.fill(
      child: CompetitionCelebrationMotion(
        key: ValueKey(_competitionCelebrationSequence),
        isFinal: false,
        completedPages: event.completedPages,
        totalPages: event.totalPages,
        milestonePercent: event.milestonePercent,
        actualPercent: event.actualPercent,
        reachedDailyGoal: event.reachedDailyGoal,
        dayNumber: event.dayNumber,
        dailyTargetPages: event.dailyTargetPages,
      ),
    );
  }

  Widget _buildCompletionCelebration() {
    return Positioned.fill(
      child: Stack(
        children: [
          const AbsorbPointer(
            child: DecoratedBox(
              decoration: BoxDecoration(color: Colors.black54),
            ),
          ),
          Positioned.fill(
            child: ConfettiWidget(
              confettiController: _completionConfettiController,
              blastDirectionality: BlastDirectionality.explosive,
              maxBlastForce: 20,
              minBlastForce: 5,
              emissionFrequency: 0.04,
              colors: const [
                Colors.amber,
                Colors.green,
                Colors.blue,
                Colors.tealAccent,
              ],
              shouldLoop: false,
            ),
          ),
          Positioned.fill(
            child: CompetitionCelebrationMotion(
              key: ValueKey('final-$_competitionCelebrationSequence'),
              isFinal: true,
              completedPages:
                  _lastCompetitionEncouragementPageCount ??
                  _competitionEncouragementTotalPages ??
                  0,
              totalPages: _competitionEncouragementTotalPages ?? 0,
              actualPercent: 100,
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GiftBox(onOpened: () => _completionConfettiController.play()),
                const SizedBox(height: 16),
                const Text(
                  'مبارك! لقد أتممت المسابقة',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    fontFamily: 'Cairo',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'الحمد لله الذي بنعمته تتم الصالحات',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.white70,
                    fontFamily: 'Cairo',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _onDismissCelebration,
                  icon: const Icon(Icons.check_circle),
                  label: const Text(
                    'الحمد لله',
                    style: TextStyle(fontFamily: 'Cairo'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps taps on [child] from reaching a web video below it. The browser gives
/// them to the video's own frame unless an element stands between the two.
class _WebTapShield extends StatelessWidget {
  final Widget child;

  const _WebTapShield({required this.child});

  @override
  Widget build(BuildContext context) => !kIsWeb
      ? child
      : Stack(
          children: [
            Positioned.fill(
              child: HtmlElementView.fromTagName(
                tagName: 'div',
                isVisible: false,
              ),
            ),
            child,
          ],
        );
}

class _QuestionDialog extends StatefulWidget {
  final Question question;
  final Future<bool> Function(int selectedIndex) onCheckAnswer;
  final Function(bool) onAnswered;

  /// False in a tadabbur competition: the choice is only highlighted.
  final bool revealCorrectness;

  const _QuestionDialog({
    required this.question,
    required this.onCheckAnswer,
    required this.onAnswered,
    this.revealCorrectness = true,
  });

  @override
  State<_QuestionDialog> createState() => _QuestionDialogState();
}

class _QuestionDialogState extends State<_QuestionDialog> {
  int? _selectedIndex;
  int? _feedbackIndex;
  bool _answered = false;
  bool _isChecking = false;
  bool? _answerCorrect;

  List<String> get _options => widget.question.options;

  Future<void> _handleAnswer(int index) async {
    if (_answered || _isChecking) return;
    final stopwatch = Stopwatch()..start();
    setState(() {
      _selectedIndex = index;
      _isChecking = true;
    });
    try {
      final isCorrect = await widget.onCheckAnswer(index);
      if (stopwatch.elapsedMilliseconds > 3000) {
        debugPrint(
          'Tadabbur answer latency: ${stopwatch.elapsedMilliseconds} ms',
        );
      }
      if (!mounted) return;
      setState(() {
        _feedbackIndex = widget.revealCorrectness ? index : null;
        _answerCorrect = widget.revealCorrectness ? isCorrect : null;
        _answered = true;
        _isChecking = false;
      });
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (mounted) widget.onAnswered(isCorrect);
    } catch (error) {
      final code = error is FirebaseFunctionsException ? error.code : 'local';
      debugPrint(
        'Tadabbur answer error: $code (${stopwatch.elapsedMilliseconds} ms)',
      );
      if (!mounted) return;
      setState(() => _isChecking = false);
      final message = switch (code) {
        'unauthenticated' => 'انتهت جلسة الدخول. سجّل الدخول مرة أخرى.',
        'permission-denied' => 'حسابك غير مخوّل لتصحيح هذا السؤال.',
        'failed-precondition' || 'invalid-argument' || 'not-found' =>
          'تعذر تصحيح هذا السؤال. أعد فتح التدبر للصفحة، وبلّغ الدعم إن تكرر الخطأ.',
        'resource-exhausted' =>
          'الطلبات كثيرة الآن. انتظر قليلًا وحاول مرة أخرى.',
        'unavailable' || 'deadline-exceeded' || 'network-request-failed' =>
          'تعذر الاتصال بخدمة التصحيح. تحقق من الاتصال ثم حاول مرة أخرى.',
        _ => 'تعذر تصحيح الإجابة الآن. حاول مرة أخرى.',
      };
      AppNotice.show(
        context,
        SnackBar(backgroundColor: AppPalette.of(context).danger, content: Text(message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: _WebTapShield(child: Container(
        constraints: const BoxConstraints(maxWidth: 400),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              decoration: BoxDecoration(
                color: palette.accent,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.onAccent.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.lightbulb_outline_rounded,
                      color: palette.onAccent,
                      size: 32,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    "سؤال تدبري",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: palette.onAccent,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Question Text
                  Text(
                    widget.question.questionText,
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: palette.text,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 32),

                  if (_isChecking) ...[
                    const LinearProgressIndicator(minHeight: 3),
                    const SizedBox(height: 14),
                  ],

                  // Options
                  ...List.generate(_options.length, (index) {
                    bool isSelected = _selectedIndex == index;
                    bool isCorrect =
                        _answerCorrect == true && _feedbackIndex == index;
                    bool showFeedback = _answered && _feedbackIndex == index;

                    Color getCardColor() {
                      if (!showFeedback) {
                        return isSelected ? palette.accent.withValues(alpha: .12) : palette.card;
                      }
                      return isCorrect
                          ? palette.success
                          : palette.danger;
                    }

                    Color getBorderColor() {
                      if (!showFeedback) {
                        return isSelected ? palette.accent : palette.border;
                      }
                      return isCorrect
                          ? palette.success
                          : palette.danger;
                    }

                    Color getTextColor() {
                      if (!showFeedback) {
                        return isSelected
                            ? palette.accent
                            : palette.text;
                      }
                      return palette.onAccent;
                    }

                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: getCardColor(),
                        border: Border.all(
                          color: getBorderColor(),
                          width: isSelected ? 2 : 1.5,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: InkWell(
                        onTap: (_answered || _isChecking)
                            ? null
                            : () => _handleAnswer(index),
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 16,
                          ),
                          child: Row(
                            textDirection: TextDirection.rtl,
                            children: [
                              // Number or Icon
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: showFeedback
                                      ? palette.onAccent.withValues(alpha: 0.2)
                                      : (isSelected
                                            ? palette.accent
                                            : palette.cardAlt),
                                  shape: BoxShape.circle,
                                  border: !showFeedback && !isSelected
                                      ? Border.all(color: palette.border)
                                      : null,
                                ),
                                child: Center(
                                  child: showFeedback
                                      ? Icon(
                                          isCorrect
                                              ? Icons.check_rounded
                                              : Icons.close_rounded,
                                          color: palette.onAccent,
                                          size: 20,
                                        )
                                      : Text(
                                          '${index + 1}',
                                          style: TextStyle(
                                            color: isSelected
                                                ? palette.onAccent
                                                : palette.mutedText,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 16),
                              // Text
                              Expanded(
                                child: Text(
                                  _options[index].toString(),
                                  textAlign: TextAlign.right,
                                  textDirection: TextDirection.rtl,
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: getTextColor(),
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),

                  // Competition answers are graded per page on the server, so
                  // no right/wrong banner is shown per question.
                  if (_answered && widget.revealCorrectness) ...[
                    const SizedBox(height: 24),
                    AnimatedOpacity(
                      opacity: _answered ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 480),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 16,
                        ),
                        decoration: BoxDecoration(
                          color: _answerCorrect == true
                              ? palette.success.withValues(alpha: .12)
                              : palette.danger.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _answerCorrect == true
                                ? palette.success
                                : palette.danger,
                          ),
                        ),
                        child: Row(
                          textDirection: TextDirection.rtl,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _answerCorrect == true
                                  ? Icons.sentiment_very_satisfied_rounded
                                  : Icons.info_outline_rounded,
                              color: _answerCorrect == true
                                  ? palette.success
                                  : palette.danger,
                              size: 24,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _answerCorrect == true
                                    ? 'أحسنت! إجابة صحيحة، واصل بهذا التركيز'
                                    : 'إجابة غير صحيحة، حاول مرة أخرى',
                                textAlign: TextAlign.right,
                                textDirection: TextDirection.rtl,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: _answerCorrect == true
                                      ? palette.success
                                      : palette.danger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      )),
    );
  }
}

class DragGuideIcon extends StatefulWidget {
  final bool showGuide;
  const DragGuideIcon({super.key, required this.showGuide});

  @override
  State<DragGuideIcon> createState() => _DragGuideIconState();
}

class _DragGuideIconState extends State<DragGuideIcon>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _opacityAnimation;
  late Animation<double> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _scaleAnimation = Tween<double>(
      begin: 0.85,
      end: 1.25,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

    _opacityAnimation = Tween<double>(
      begin: 0.4,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

    _slideAnimation = Tween<double>(
      begin: 0.0,
      end: -3.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DownwardArrowPainter(),
      child: Padding(
        padding: const EdgeInsets.only(left: 0, right: 0, top: 4, bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return Transform.translate(
                  offset: Offset(_slideAnimation.value, 0),
                  child: Transform.scale(
                    scale: _scaleAnimation.value,
                    child: Opacity(
                      opacity: _opacityAnimation.value,
                      child: const Icon(
                        Icons.touch_app,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 2),
            if (widget.showGuide)
              const RotatedBox(
                quarterTurns: 3,
                child: Text(
                  "اسحب للتتبع",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DownwardArrowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    double arrowHeight = 10.0;
    double radius = 8.0;

    Path path = Path()
      ..moveTo(radius, 0)
      ..lineTo(size.width - radius, 0)
      ..arcToPoint(Offset(size.width, radius), radius: Radius.circular(radius))
      ..lineTo(size.width, size.height - arrowHeight)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(0, size.height - arrowHeight)
      ..lineTo(0, radius)
      ..arcToPoint(Offset(radius, 0), radius: Radius.circular(radius))
      ..close();

    Paint fillPaint = Paint()
      ..color = const Color(0xFF162227).withValues(alpha: 0.95)
      ..style = PaintingStyle.fill;

    Paint borderPaint = Paint()
      ..color = Colors.tealAccent.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    canvas.drawShadow(path, Colors.black, 4, false);
    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class GiftBox extends StatefulWidget {
  final VoidCallback onOpened;
  const GiftBox({super.key, required this.onOpened});

  @override
  State<GiftBox> createState() => _GiftBoxState();
}

class _GiftBoxState extends State<GiftBox> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  bool _lidOpen = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) {
        setState(() => _lidOpen = false);
      }
    });
    _controller.forward();
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) {
        setState(() => _lidOpen = true);
        widget.onOpened();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double scale = _controller.value;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.scale(
          scale: scale < 0.5
              ? 4.0 * scale * scale
              : 1.0 + 0.2 * (1.0 - (scale - 0.5) / 0.5),
          child: SizedBox(
            width: 100,
            height: 100,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Box body
                Container(
                  width: 100,
                  height: 80,
                  decoration: BoxDecoration(
                    color: Colors.amber,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                // Box interior (revealed when lid opens)
                if (_lidOpen)
                  Positioned(
                    top: 12,
                    left: 0,
                    right: 0,
                    child: Container(
                      height: 68,
                      decoration: const BoxDecoration(
                        color: Colors.tealAccent,
                        borderRadius: BorderRadius.vertical(
                          bottom: Radius.circular(8),
                        ),
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        color: Colors.white,
                        size: 36,
                      ),
                    ),
                  ),
                // Left ribbon
                Positioned(
                  left: 0,
                  top: 0,
                  child: Container(
                    width: 12,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Colors.amber.shade800,
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(_lidOpen ? 0 : 8),
                      ),
                    ),
                  ),
                ),
                // Right ribbon
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    width: 12,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Colors.amber.shade800,
                      borderRadius: BorderRadius.horizontal(
                        right: Radius.circular(_lidOpen ? 0 : 8),
                      ),
                    ),
                  ),
                ),
                // Lid
                Positioned(
                  top: _lidOpen ? -24 : 0,
                  left: 0,
                  right: 0,
                  child: Transform.rotate(
                    angle: _lidOpen ? -0.15 : 0.0,
                    child: Container(
                      height: 12,
                      decoration: BoxDecoration(
                        color: Colors.amber.shade800,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                // Rising icons when open
                if (_lidOpen) ...[
                  _buildRisingIcon(Icons.thumb_up, 200, 0),
                  _buildRisingIcon(Icons.star, 400, 1),
                  _buildRisingIcon(Icons.favorite, 600, 2),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildRisingIcon(IconData icon, int delayMs, int index) {
    return Positioned(
      top: -40.0 - (index * 28.0),
      left: 20.0 + (index * 30.0),
      child: _DelayedIcon(
        icon: icon,
        delay: Duration(milliseconds: delayMs),
        color: index == 0
            ? Colors.amber
            : index == 1
            ? Colors.tealAccent
            : Colors.redAccent,
      ),
    );
  }
}

class _DelayedIcon extends StatefulWidget {
  final IconData icon;
  final Duration delay;
  final Color color;
  const _DelayedIcon({
    required this.icon,
    required this.delay,
    required this.color,
  });

  @override
  State<_DelayedIcon> createState() => _DelayedIconState();
}

class _DelayedIconState extends State<_DelayedIcon>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _opacity;
  late Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _opacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.5)),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, 10),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
    Future.delayed(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: _slide,
      child: FadeTransition(
        opacity: _opacity,
        child: Icon(widget.icon, color: widget.color, size: 20),
      ),
    );
  }
}

class _TadabburTeaserBottomSheet extends StatelessWidget {
  final String teaser;

  const _TadabburTeaserBottomSheet({required this.teaser});

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.lightbulb_outline_rounded,
                    color: palette.yellow,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'وقفة تشويقية قبل مادة التدبر',
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    onPressed: () => Navigator.pop(context, false),
                    icon: Icon(Icons.close, color: palette.mutedText),
                  ),
                ],
              ),
              Divider(color: palette.border),
              Flexible(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      teaser,
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 18,
                        height: 1.8,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('الانتقال إلى مادة التدبر'),
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.onAccent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreQuestionsBottomSheet extends StatefulWidget {
  final List<Question> preQuestions;

  const _PreQuestionsBottomSheet({required this.preQuestions});

  @override
  State<_PreQuestionsBottomSheet> createState() =>
      _PreQuestionsBottomSheetState();
}

class _PreQuestionsBottomSheetState extends State<_PreQuestionsBottomSheet> {
  final Map<int, int?> _selectedAnswers = {};

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: palette.yellow.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.lightbulb_outline,
                    color: palette.yellow,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'وقفة قبلية لتشويق القلب 💫',
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      Text(
                        'تأمل وجداني خفيف لاستشعار هداية الآيات قبل قراءتها',
                        style: TextStyle(color: palette.mutedText, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: palette.mutedText),
                  onPressed: () => Navigator.pop(context, true),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(color: palette.border),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: widget.preQuestions.length,
                separatorBuilder: (ctx, idx) => const SizedBox(height: 16),
                itemBuilder: (context, qIdx) {
                  final q = widget.preQuestions[qIdx];
                  final selectedOpt = _selectedAnswers[qIdx];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: palette.yellow,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${qIdx + 1}',
                              style: TextStyle(
                                color: palette.onAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              q.questionText,
                              style: TextStyle(
                                color: palette.text,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ...q.options.asMap().entries.map((optEntry) {
                        final optIdx = optEntry.key;
                        final optText = optEntry.value;
                        final isSelected = selectedOpt == optIdx;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: InkWell(
                            onTap: () {
                              setState(() => _selectedAnswers[qIdx] = optIdx);
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? palette.accent.withValues(alpha: .12)
                                    : palette.cardAlt,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isSelected
                                      ? palette.accent
                                      : palette.border,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isSelected
                                        ? Icons.check_circle
                                        : Icons.radio_button_unchecked,
                                    color: isSelected
                                        ? palette.accent
                                        : palette.mutedText,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      optText,
                                      style: TextStyle(
                                        color: isSelected
                                            ? palette.text
                                            : palette.mutedText,
                                        fontSize: 13,
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.menu_book, size: 18),
              label: const Text(
                'الانتقال إلى قراءة التدبر 📖',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.onAccent,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                'تخطي مباشرة إلى التدبر',
                style: TextStyle(color: palette.mutedText, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

WidgetBuilder _themedReaderDialog(WidgetBuilder builder) =>
    (_) => AppThemed(child: Builder(builder: builder));

WidgetBuilder _themedReaderSheet(WidgetBuilder builder) =>
    _themedReaderDialog((context) => Material(
      color: AppPalette.of(context).card,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: Builder(builder: builder),
    ));

WidgetBuilder _themedQuestion(
  Widget Function(BuildContext, AppPalette) builder,
) => _themedReaderDialog((context) => builder(context, AppPalette.of(context)));
