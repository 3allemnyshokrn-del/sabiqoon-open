import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:alsheikh_app/core/models/user_routine_plan.dart';
import 'package:alsheikh_app/features/mushaf/widgets/mode_selector_dialog.dart';
import 'package:alsheikh_app/providers/auth_provider.dart' as app_auth;
import 'package:alsheikh_app/providers/competition_provider.dart';
import 'package:alsheikh_app/providers/study_plan_provider.dart';
import 'package:alsheikh_app/providers/user_routines_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _StubAuthProvider extends ChangeNotifier implements app_auth.AuthProvider {
  @override
  AppUser? get user => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubCompetitionProvider extends ChangeNotifier
    implements CompetitionProvider {
  @override
  List<Competition> get userCompetitions => const [];

  @override
  bool get isLoading => false;

  @override
  void init(String userId) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubStudyPlanProvider extends ChangeNotifier
    implements StudyPlanProvider {
  _StubStudyPlanProvider({
    StudyPlan? currentPlan,
    StudyPlan? readingPlan,
  }) : _currentPlan = currentPlan,
       _readingPlan = readingPlan;

  StudyPlan? _currentPlan;
  StudyPlan? _readingPlan;

  @override
  StudyPlan? get currentPlan => _currentPlan;

  @override
  StudyPlan? get readingPlan => _readingPlan;

  void updatePlans({StudyPlan? currentPlan, StudyPlan? readingPlan}) {
    _currentPlan = currentPlan;
    _readingPlan = readingPlan;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubUserRoutinesProvider extends ChangeNotifier
    implements UserRoutinesProvider {
  @override
  UserRoutinePlan? getRoutine(String id) => null;

  @override
  bool get hasSolarLocation => false;

  @override
  bool get isFridayScheduleActive => false;

  @override
  bool isRoutineCurrentlyActive(UserRoutinePlan plan, [DateTime? at]) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

StudyPlan _memorizationPlan(int completedPages) => StudyPlan(
  id: 'memorization-plan',
  studentUid: 'student',
  createdAt: DateTime(2026, 12, 1),
  targetParts: const [2],
  positions: [
    MemorizationPosition(
      id: 'part-2',
      partId: 2,
      startBoardId: 22,
      perfectBoardsCount: completedPages,
    ),
  ],
);

Future<void> _pumpModeSelector(
  WidgetTester tester, {
  required _StubStudyPlanProvider? studyPlanProvider,
  StudyPlan? currentPlan,
}) async {
  final authProvider = _StubAuthProvider();
  final competitionProvider = _StubCompetitionProvider();
  final routinesProvider = _StubUserRoutinesProvider();
  addTearDown(authProvider.dispose);
  addTearDown(competitionProvider.dispose);
  addTearDown(routinesProvider.dispose);
  if (studyPlanProvider != null) addTearDown(studyPlanProvider.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<app_auth.AuthProvider>.value(
          value: authProvider,
        ),
        ChangeNotifierProvider<CompetitionProvider>.value(
          value: competitionProvider,
        ),
        ChangeNotifierProvider<UserRoutinesProvider>.value(
          value: routinesProvider,
        ),
        if (studyPlanProvider != null)
          ChangeNotifierProvider<StudyPlanProvider>.value(
            value: studyPlanProvider,
          ),
      ],
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => ModeSelectorDialog(
                      currentMode: AppMode.freeReading,
                      currentPlan: currentPlan,
                    ),
                  );
                },
                child: const Text('Open mode selector'),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('Open mode selector'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('mode sheet follows memorization plan updates while open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final provider = _StubStudyPlanProvider(
      currentPlan: _memorizationPlan(4),
    );
    await _pumpModeSelector(
      tester,
      studyPlanProvider: provider,
      currentPlan: _memorizationPlan(1),
    );

    expect(find.textContaining('أتقنت 4/20 صفحة'), findsOneWidget);
    expect(find.textContaining('أتقنت 1/20 صفحة'), findsNothing);

    provider.updatePlans(currentPlan: _memorizationPlan(7));
    await tester.pump();

    expect(find.textContaining('أتقنت 7/20 صفحة'), findsOneWidget);
    expect(find.textContaining('أتقنت 4/20 صفحة'), findsNothing);
    expect(find.text('🎯 ماذا تنوي الآن؟'), findsOneWidget);
  });

  testWidgets('mode sheet keeps constructor plan when provider is absent', (
    tester,
  ) async {
    await _pumpModeSelector(
      tester,
      studyPlanProvider: null,
      currentPlan: _memorizationPlan(3),
    );

    expect(find.textContaining('أتقنت 3/20 صفحة'), findsOneWidget);
  });
}
