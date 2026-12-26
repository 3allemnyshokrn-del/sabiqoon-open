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

part 'board_viewer/reader_data.dart';
part 'board_viewer/reader_badges.dart';
part 'board_viewer/offline_aware_image.dart';
part 'board_viewer/mushaf_page_layout.dart';
part 'board_viewer/question_dialog.dart';
part 'board_viewer/drag_guide.dart';
part 'board_viewer/gift_box.dart';
part 'board_viewer/tadabbur_sheets.dart';
part 'board_viewer/plan_assignments.dart';
part 'board_viewer/plan_progress_badge.dart';
part 'board_viewer/board_setup.dart';
part 'board_viewer/accepted_reads.dart';
part 'board_viewer/finger_tracking.dart';
part 'board_viewer/voice_tracking.dart';
part 'board_viewer/session_completion.dart';
part 'board_viewer/plan_completion.dart';
part 'board_viewer/competition_encouragement.dart';
part 'board_viewer/session_summary.dart';
part 'board_viewer/page_navigation.dart';
part 'board_viewer/explanation_playback.dart';
part 'board_viewer/tadabbur_questions.dart';
part 'board_viewer/continuous_playback.dart';
part 'board_viewer/fullscreen_playback.dart';
part 'board_viewer/fullscreen_dock.dart';
part 'board_viewer/tadabbur_reading.dart';
part 'board_viewer/reader_layout.dart';
part 'board_viewer/reader_page_layers.dart';
part 'board_viewer/reader_tools_panel.dart';
part 'board_viewer/reader_overlays.dart';
part 'board_viewer/session_communication.dart';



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

  DateTime? _lastInstantCheckTime;
  double? _lastInstantProgress;

  static const List<String> _educationalMessages = [
    'لَا تُحَرِّكْ بِهِ لِسَانَكَ لِتَعْجَلَ بِهِ • أنت تقرأ كلام الله فجود حروفه واستشعر معانيه...',
    'الله يوصيك «وَرَتِّلِ الْقُرْآنَ تَرْتِيلًا» • فالتزم وصية ربك واستمتع بتلاوة كلامه...',
    'وَرَتَّلْنَاهُ تَرْتِيلًا • أعد المحاولة بهدوء وطمأنينة لتنال الأجر والبركة كاملاً.',
  ];

  ({int page, bool tadabbur, bool practice})? _voiceScope;
  int _voiceAttempt = 0;
  bool _voiceFinishing = false;
  bool _voiceMicReady = false;
  String _voiceTranscriptPrefix = '';
  Future<void> _voiceMicOperation = Future.value();

  // Keep debug correlation with the accepted read across background writes.
  static final _voiceEndTimingAttempts = Expando<int>();
  int? _voiceBottomTimingAttempt;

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

  Future<void> _closeFullscreenDockNow() async {
    await _resetFullscreenPlayback(clearMode: true);
    if (mounted) {
      setState(() {
        _isFullscreenContinuous = false;
      });
    }
  }

  static const List<double> _videoSpeedSteps = [0.5, 0.75, ..._audioSpeedSteps];

  static const List<double> _audioSpeedSteps = [1.0, 1.25, 1.5, 1.75, 2.0];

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

  final _chatActivity = SessionChatActivity();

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
}
