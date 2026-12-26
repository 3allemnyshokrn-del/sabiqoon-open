// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:alsheikh_app/core/theme/app_themed.dart';
import 'package:alsheikh_app/features/home/widgets/appeal_dialog.dart';
import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/core/models/mistake.dart';
import 'package:alsheikh_app/core/models/recitation_competition_launch_context.dart';
import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:alsheikh_app/core/offline/sync_queue_service.dart';
import 'package:alsheikh_app/core/services/audio_call_service.dart';
import 'package:alsheikh_app/features/boards/board_viewer_screen.dart';
import 'package:alsheikh_app/features/mushaf/mushaf_screen.dart';
import 'package:alsheikh_app/providers/app_config_provider.dart';
import 'package:alsheikh_app/providers/app_mode_provider.dart';
import 'package:alsheikh_app/providers/auth_provider.dart';
import 'package:alsheikh_app/providers/board_provider.dart';
import 'package:alsheikh_app/providers/competition_provider.dart';
import 'package:alsheikh_app/providers/evaluation_provider.dart';
import 'package:alsheikh_app/providers/notification_provider.dart';
import 'package:alsheikh_app/providers/reading_preferences_provider.dart';
import 'package:alsheikh_app/providers/reciter_provider.dart';
import 'package:alsheikh_app/providers/session_provider.dart';
import 'package:alsheikh_app/providers/settings_provider.dart';
import 'package:alsheikh_app/providers/study_plan_provider.dart';
import 'package:alsheikh_app/providers/user_routines_provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/competition_ui_firestore.dart';
import 'competition_details_ui_test.dart' show StubSessionProvider;
import 'competition_entry_ui_test.dart' show challenge;

class _FirebaseCoreHostApi implements TestFirebaseCoreHostApi {
  @override
  Future<CoreInitializeResponse> initializeApp(
    String appName,
    CoreFirebaseOptions initializeAppRequest,
  ) async {
    return CoreInitializeResponse(
      name: appName,
      options: initializeAppRequest,
      pluginConstants: <String, Object?>{},
    );
  }

  @override
  Future<List<CoreInitializeResponse>> initializeCore() async =>
      <CoreInitializeResponse>[];

  @override
  Future<CoreFirebaseOptions> optionsFromResource() async {
    return CoreFirebaseOptions(
      apiKey: 'test-api-key',
      appId: 'test-app-id',
      messagingSenderId: 'test-sender-id',
      projectId: 'test-project-id',
    );
  }
}

class MushafUiAuth extends ChangeNotifier implements AuthProvider {
  bool suspended = false;
  @override
  bool get isLoggedIn => true;
  @override
  AppUser get user => AppUser(
    isSuspended: suspended,
    uid: 'me',
    email: 'me@test.invalid',
    fullName: 'عبد الرحمن محمد',
    username: 'me',
    gender: 'male',
    role: UserRole.student,
    createdAt: DateTime(2026),
    scheduleCompleted: true,
  );
  @override
  bool get isAdmin => false;
  @override
  bool get isAssistant => false;
  @override
  bool get canCreateCompetitions => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class StubStudyPlanProvider extends ChangeNotifier
    implements StudyPlanProvider {
  bool loaded = false;
  @override
  bool get isLoading => false;
  @override
  bool hasLoadedPlansFor(String uid) => loaded;
  void finishLoading() {
    loaded = true;
    notifyListeners();
  }

  @override
  StudyPlan? get currentPlan => null;
  @override
  StudyPlan? get readingPlan => null;
  @override
  Future<StudyPlan?> loadStudyPlan(String uid) async => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class StubNotificationProvider extends ChangeNotifier
    implements NotificationProvider {
  @override
  void initialize(String uid) {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class StubEvaluationProvider extends ChangeNotifier
    implements EvaluationProvider {
  @override
  List<Mistake> get currentMistakes => [];
  @override
  int get currentSeverity => 1;
  @override
  void setBoard(
    String boardDocId, {
    required String studentUid,
    int pageNumber = 1,
    int boardNumber = 1,
  }) {}
  @override
  void setPageNumber(int pageNumber) {}
  @override
  void clearSessionData() {}
  @override
  Future<void> loadExistingMistakesToBoard(
    String studentUid,
    String boardDocId, {
    bool notify = true,
  }) async {}
  @override
  Stream<List<Mistake>> mistakesStream({
    required String studentUid,
    required String boardDocId,
  }) => Stream.value([]);
  @override
  void updateLocalMistakesForBoard(
    String studentUid,
    String boardDocId,
    List<Mistake> mistakes,
  ) {}

  @override
  void clearActiveMistakeScope() {}

  @override
  void ensureSyncReplay() {}

  @override
  bool hasPendingSwipesFor(String studentUid) => false;

  @override
  Stream<({String studentUid, int total})> get swipeTotals =>
      const Stream.empty();

  @override
  List<SyncQueueItem> get failedSyncItems => const [];

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class StubCompetitionProvider extends ChangeNotifier
    implements CompetitionProvider {
  final List<Competition> _userCompetitions;
  StubCompetitionProvider([this._userCompetitions = const []]);
  int? nextHifzPage;
  final hifzRefreshes = <bool>[];

  @override
  List<Competition> get userCompetitions => _userCompetitions;
  @override
  List<Competition> get allCompetitions => _userCompetitions;
  @override
  bool get isLoading => false;
  @override
  void init(String userId) {}

  @override
  Future<RecitationCompetitionLaunchContext> resolveHifzCompetitionStart({
    required String competitionId,
    required String studentId,
    bool serverFresh = false,
  }) async {
    hifzRefreshes.add(serverFresh);
    final firstPendingPage =
        nextHifzPage ?? (competitionId == 'c_hifz' ? 3 : 1);
    final board = Board.fromFirestore('b$firstPendingPage', {
      'pageNumber': firstPendingPage,
      'partId': 1,
    });
    return RecitationCompetitionLaunchContext(
      competitionId: competitionId,
      studentId: studentId,
      orderedBoards: [board],
      currentBoardIndex: 0,
    );
  }

  @override
  Future<RecitationCompetitionLaunchContext> resolveRecitationCompetitionStart({
    required String competitionId,
    required String studentId,
    bool serverFresh = false,
  }) async {
    final board = Board.fromFirestore('b1', {'pageNumber': 1, 'partId': 1});
    return RecitationCompetitionLaunchContext(
      competitionId: competitionId,
      studentId: studentId,
      orderedBoards: [board],
      currentBoardIndex: 0,
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Widget mushafHarness({
  required CompetitionUiFirestore db,
  required SessionProvider sessionProvider,
  required AppModeProvider modeProvider,
  CompetitionProvider? competitionProvider,
  RecitationCompetitionLaunchContext? initialCompetitionContext,
  StubStudyPlanProvider? studyPlans,
  AppMode initialMode = AppMode.compMemorization,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>(create: (_) => MushafUiAuth()),
      ChangeNotifierProvider<SessionProvider>.value(value: sessionProvider),
      ChangeNotifierProvider<AppModeProvider>.value(value: modeProvider),
      ChangeNotifierProvider<StudyPlanProvider>(
        create: (_) => studyPlans ?? StubStudyPlanProvider(),
      ),
      ChangeNotifierProvider<NotificationProvider>(
        create: (_) => StubNotificationProvider(),
      ),
      ChangeNotifierProvider<ReadingPreferencesProvider>(
        create: (_) => ReadingPreferencesProvider(),
      ),
      ChangeNotifierProvider<CompetitionProvider>.value(
        value: competitionProvider ?? StubCompetitionProvider(),
      ),
      ChangeNotifierProvider<AppConfigProvider>(
        create: (_) => AppConfigProvider(),
      ),
      ChangeNotifierProvider<AudioCallService>(
        create: (_) => AudioCallService(),
      ),
      ChangeNotifierProvider<EvaluationProvider>(
        create: (_) => StubEvaluationProvider(),
      ),
      ChangeNotifierProvider<ReciterProvider>(create: (_) => ReciterProvider()),
      ChangeNotifierProvider<SettingsProvider>(
        create: (_) => SettingsProvider(),
      ),
      ChangeNotifierProvider<UserRoutinesProvider>(
        create: (_) => UserRoutinesProvider(),
      ),
      ChangeNotifierProvider<BoardProvider>(create: (_) => BoardProvider()),
    ],
    child: MaterialApp(
      theme: ThemeData.dark(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: MushafScreen(
          firestore: db,
          initialCompetitionContext: initialCompetitionContext,
          initialMode: initialMode,
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestFirebaseCoreHostApi.setUp(_FirebaseCoreHostApi());
    await Firebase.initializeApp();
  });

  testWidgets('Mushaf Next turns the page; only refresh reopens the due page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final competition = challenge('c_hifz', type: 'hifz');
    final db = CompetitionUiFirestore();
    db.documents['competitions/c_hifz'] = competition.toFirestore();
    final provider = StubCompetitionProvider([competition])..nextHifzPage = 2;
    final mode = AppModeProvider();
    await mode.saveLastPosition(
      mode: AppMode.compMemorization,
      compId: 'c_hifz',
    );
    final board3 = Board.fromFirestore('b3', {'pageNumber': 3, 'partId': 1});
    await tester.pumpWidget(
      mushafHarness(
        db: db,
        sessionProvider: StubSessionProvider(),
        modeProvider: mode,
        competitionProvider: provider,
        initialCompetitionContext: RecitationCompetitionLaunchContext(
          competitionId: 'c_hifz',
          studentId: 'me',
          orderedBoards: [board3],
          currentBoardIndex: 0,
        ),
      ),
    );
    Future<void> render() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }

    int? visiblePage() => tester
        .widget<BoardViewerScreen>(find.byType(BoardViewerScreen))
        .board
        ?.pageNumber;
    final refresh = find.byTooltip('تحديث موضع القراءة');
    final next = find.text('التالي').hitTestable().first;

    await render();
    expect(visiblePage(), 3);
    await tester.tap(next);
    await render();
    // Next is manual navigation: it must not reload the due page.
    expect(visiblePage(), 3);
    await tester.tap(refresh);
    await render();
    expect(visiblePage(), 2);

    provider.nextHifzPage = 4;
    await tester.tap(refresh);
    await render();
    expect(visiblePage(), 4);
    await tester.tap(next);
    await render();
    expect(visiblePage(), 4);
    // Only the two explicit refresh taps resolve the due page again.
    expect(provider.hifzRefreshes.where((fresh) => fresh), hasLength(2));
  });

  testWidgets(
    'MushafScreen in competition mode resolves pendingRecitationPages directly and opens dialog',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'lastCompId': 'c',
        'lastMode': AppMode.compMemorization.name,
      });
      final db = CompetitionUiFirestore();
      final competition = challenge('c', type: 'hifz');
      db.documents['competitions/c'] = competition.toFirestore();
      db.documents['users/me'] = {'assistants': []};
      db.documents['competitions/c/progress/me'] = {
        'rank': 1,
        'completedPages': [1],
        'pendingRecitationPages': [2, 3, 4, 5],
        'cycleId': 'c',
      };

      final stubSession = StubSessionProvider();
      final modeProv = AppModeProvider();
      await modeProv.saveLastPosition(
        mode: AppMode.compMemorization,
        compId: 'c',
      );

      await tester.pumpWidget(
        mushafHarness(
          db: db,
          sessionProvider: stubSession,
          modeProvider: modeProv,
        ),
      );
      // First pump triggers postFrameCallback
      await tester.pump();
      // Second pump lets async _initFromState complete
      await tester.pump(const Duration(milliseconds: 500));
      // Third pump renders the rebuilt widget after setState
      await tester.pump();

      final reader = find.byType(BoardViewerScreen);
      expect(tester.widget<BoardViewerScreen>(reader).mushafLayout, isTrue);
      final prefs = tester.element(reader).read<ReadingPreferencesProvider>();
      for (final tool in MushafTool.values) {
        await prefs.setTool(tool, false);
      }
      await tester.pump();
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.text(AppMode.compMemorization.label), findsOneWidget);
      expect(find.byTooltip('ملء الشاشة'), findsNothing);
      expect(find.text('تصغير'), findsNothing);
      expect(find.text('خروج'), findsNothing);
      expect(find.text('انتقال'), findsNothing);
      expect(find.byIcon(Icons.notifications), findsNothing);
      expect(find.text('طلب تسميع'), findsNothing);
      await prefs.setTool(MushafTool.recitation, true);
      await tester.pump();

      // Find the recitation request button in BottomControls
      final recitationButton = find.text('طلب تسميع');
      expect(recitationButton, findsOneWidget);

      final auth = tester.element(reader).read<AuthProvider>() as MushafUiAuth;
      auth.suspended = true;
      await tester.tap(recitationButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AppealDialog), findsOneWidget);
      expect(stubSession.findActiveCalls, 0);
      Navigator.pop(tester.element(find.byType(AppealDialog)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      auth.suspended = false;

      await tester.tap(recitationButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Verify that showHifzRequestDialog was opened with re-recitation pages
      expect(find.text('إعادة تسميع:'), findsOneWidget);
      expect(find.text('2، 3، 4، 5'), findsOneWidget);
      expect(stubSession.findActiveCalls, 1);
    },
  );

  for (final leaves in [false, true]) {
    testWidgets('Back keeps a loading request, leaving drops it ($leaves)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final db = CompetitionUiFirestore();
      db.documents['competitions/c'] = challenge(
        'c',
        type: 'hifz',
      ).toFirestore();
      db.documents['users/me'] = {'assistants': []};
      db.documents['competitions/c/progress/me'] = {
        'rank': 1,
        'completedPages': [1],
        'pendingRecitationPages': [2, 3],
        'cycleId': 'c',
      };
      final mode = AppModeProvider();
      await mode.saveLastPosition(mode: AppMode.compMemorization, compId: 'c');
      await tester.pumpWidget(
        mushafHarness(
          db: db,
          sessionProvider: StubSessionProvider(),
          modeProvider: mode,
        ),
      );
      Future<void> render() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
      }

      await render();
      await tester
          .element(find.byType(BoardViewerScreen))
          .read<ReadingPreferencesProvider>()
          .setTool(MushafTool.recitation, true);
      await tester.pump();
      final hold = db.holds['competitions/c'] = Completer<void>();
      await tester.tap(find.text('طلب تسميع'));
      await render();
      final spinner = find.byWidgetPredicate(
        (w) => w is PopScope && w.child is AppThemed,
      );
      expect(spinner, findsOneWidget);
      await tester.binding.handlePopRoute();
      await render();
      expect(spinner, findsOneWidget);

      final profile = db.holds['users/me'] = Completer<void>();
      hold.complete();
      await render();
      expect(spinner, findsNothing);
      final reader = find.byType(BoardViewerScreen);
      expect(reader, findsOneWidget);
      if (leaves) {
        unawaited(
          Navigator.of(tester.element(reader)).push(
            MaterialPageRoute<void>(builder: (_) => const Text('another')),
          ),
        );
        await render();
      }
      profile.complete();
      await render();
      expect(find.text('إعادة تسميع:'), leaves ? findsNothing : findsOneWidget);
    });
  }

  for (final covered in [false, true]) {
    testWidgets(
      'a cancelled plan returns to free reading (covered: $covered)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final mode = AppModeProvider();
        await mode.saveLastPosition(
          mode: AppMode.planMemorization,
          planId: 'p',
        );
        final plans = StubStudyPlanProvider();
        await tester.pumpWidget(
          mushafHarness(
            db: CompetitionUiFirestore(),
            sessionProvider: StubSessionProvider(),
            modeProvider: mode,
            studyPlans: plans,
            initialMode: AppMode.planMemorization,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        BoardViewerScreen viewer() =>
            tester.widget<BoardViewerScreen>(find.byType(BoardViewerScreen));
        expect(viewer().mode, AppMode.planMemorization);
        viewer().onToolsPanelChanged!(true);
        await tester.pump();
        expect(find.text(AppMode.planMemorization.label), findsNothing);

        // A reader opened above this one saved the competition it shows.
        if (covered) {
          await mode.saveLastPosition(
            mode: AppMode.compMemorization,
            compId: 'c',
          );
        }
        plans.finishLoading();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(viewer().mode, AppMode.freeReading);
        expect(find.text(AppMode.freeReading.label), findsOneWidget);
        expect(
          mode.currentMode,
          covered ? AppMode.compMemorization : AppMode.freeReading,
        );
      },
    );
  }

  testWidgets(
    'active competitions open Mushaf in the selected mode and pending position',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({
        'lastCompId': 'c_hifz',
        'lastMode': AppMode.compMemorization.name,
      });
      final db = CompetitionUiFirestore();
      final hifzComp = challenge('c_hifz', type: 'hifz');
      final recComp = challenge('c_recitation', type: 'recitation');
      db.documents['competitions/c_hifz'] = hifzComp.toFirestore();
      db.documents['competitions/c_recitation'] = recComp.toFirestore();
      db.documents['users/me'] = {'assistants': []};
      db.documents['competitions/c_hifz/progress/me'] = {
        'rank': 1,
        'cycleId': 'c_hifz',
      };
      db.documents['competitions/c_recitation/progress/me'] = {
        'rank': 1,
        'cycleId': 'c_recitation',
      };

      final stubSession = StubSessionProvider();
      final modeProv = AppModeProvider();
      final compProv = StubCompetitionProvider([hifzComp, recComp]);
      await modeProv.saveLastPosition(
        mode: AppMode.compMemorization,
        compId: 'c_hifz',
      );

      await tester.pumpWidget(
        mushafHarness(
          db: db,
          sessionProvider: stubSession,
          modeProvider: modeProv,
          competitionProvider: compProv,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      // Find mode selector badge and tap it
      final modeBadge = find.text('منافسة الحفظ');
      expect(modeBadge, findsOneWidget);
      await tester.tap(modeBadge);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // In ModeSelectorDialog, find the active recitation challenge card
      final recCard = find.byKey(
        const ValueKey('open-competition-c_recitation'),
      );
      expect(recCard, findsOneWidget);

      // Tap active recitation challenge card
      await tester.ensureVisible(recCard);
      await tester.tap(recCard);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      // Verify that MushafScreen has transitioned to compReading mode
      expect(modeProv.currentMode, AppMode.compReading);
      expect(modeProv.lastCompId, 'c_recitation');
      final readingBadge = find.text('منافسة التلاوة');
      expect(readingBadge, findsOneWidget);

      await tester.tap(readingBadge);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final hifzCard = find.byKey(const ValueKey('open-competition-c_hifz'));
      await tester.ensureVisible(hifzCard);
      await tester.tap(hifzCard);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      expect(modeProv.currentMode, AppMode.compMemorization);
      expect(modeProv.lastCompId, 'c_hifz');
      final viewer = tester.widget<BoardViewerScreen>(
        find.byType(BoardViewerScreen),
      );
      expect(viewer.competitionId, 'c_hifz');
      expect(viewer.board?.pageNumber, 3);
    },
  );
}
