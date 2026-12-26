import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/core/models/user_routine_plan.dart';
import 'package:alsheikh_app/providers/auth_provider.dart' as app_auth;
import 'package:alsheikh_app/providers/competition_provider.dart';
import 'package:alsheikh_app/providers/user_routines_provider.dart';
import 'package:alsheikh_app/features/mushaf/widgets/mode_selector_dialog.dart';

class _FakeAuthProvider extends ChangeNotifier
    implements app_auth.AuthProvider {
  @override
  AppUser? get user => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCompetitionProvider extends ChangeNotifier
    implements CompetitionProvider {
  @override
  List<Competition> get userCompetitions => const [];

  @override
  bool get isLoading => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() => SharedPreferences.setMockInitialValues({}));

  group('Cross-Device Routines Synchronization & Multi-Routine Retention Tests', () {
    test(
      'Device A multi-routine activation keeps all routines in the full map without overwriting',
      () async {
        final providerA = UserRoutinesProvider();

        // 1. Activate Friday Kahf
        await providerA.toggleRoutine('friday_kahf', true);
        // 2. Activate Night Mulk
        await providerA.toggleRoutine('night_mulk', true);
        // 3. Customize and activate Daily Tadabbur
        final tadabbur = providerA.getRoutine('daily_tadabbur')!;
        final customTadabbur = tadabbur.copyWith(
          isEnabled: true,
          startPage: 1,
          endPage: 604,
          currentPage: 50,
          dailyPages: 2,
          activeDays: [1, 2, 3, 4, 5],
        );
        await providerA.saveRoutine(customTadabbur);

        // Verify that all 3 are enabled in providerA simultaneously
        expect(providerA.getRoutine('friday_kahf')?.isEnabled, isTrue);
        expect(providerA.getRoutine('night_mulk')?.isEnabled, isTrue);
        expect(providerA.getRoutine('daily_tadabbur')?.isEnabled, isTrue);

        // Now simulate Device B reading this data from Firestore snapshot.data()['routines']
        final firestoreData = <String, dynamic>{
          'friday_kahf': providerA.getRoutine('friday_kahf')!.toMap(),
          'night_mulk': providerA.getRoutine('night_mulk')!.toMap(),
          'daily_tadabbur': providerA.getRoutine('daily_tadabbur')!.toMap(),
        };

        // Device B starts fresh with defaults (all disabled)
        final providerB = UserRoutinesProvider();
        expect(providerB.getRoutine('friday_kahf')?.isEnabled, isFalse);
        expect(providerB.getRoutine('night_mulk')?.isEnabled, isFalse);
        expect(providerB.getRoutine('daily_tadabbur')?.isEnabled, isFalse);

        // Simulate Device B receiving the Firestore snapshot
        firestoreData.forEach((key, val) {
          if (val is Map) {
            final plan = UserRoutinePlan.fromMap(
              key,
              Map<String, dynamic>.from(val),
            );
            providerB.saveRoutine(plan);
          }
        });

        // Verify that Device B now has all 3 enabled with matching configs
        expect(providerB.getRoutine('friday_kahf')?.isEnabled, isTrue);
        expect(providerB.getRoutine('night_mulk')?.isEnabled, isTrue);
        expect(providerB.getRoutine('daily_tadabbur')?.isEnabled, isTrue);
        expect(providerB.getRoutine('daily_tadabbur')?.currentPage, 50);
        expect(providerB.getRoutine('daily_tadabbur')?.dailyPages, 2);
      },
    );

    testWidgets(
      'ModeSelectorDialog renders active routines with a visible scrollbar',
      (tester) async {
        final routinesProv = UserRoutinesProvider();
        addTearDown(routinesProv.dispose);
        final authProv = _FakeAuthProvider();
        addTearDown(authProv.dispose);
        final competitionProv = _FakeCompetitionProvider();
        addTearDown(competitionProv.dispose);
        await routinesProv.toggleRoutine('friday_kahf', true);
        await routinesProv.toggleRoutine('night_mulk', true);
        await routinesProv.toggleRoutine('daily_tadabbur', true);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<UserRoutinesProvider>.value(
                value: routinesProv,
              ),
              ChangeNotifierProvider<app_auth.AuthProvider>.value(
                value: authProv,
              ),
              ChangeNotifierProvider<CompetitionProvider>.value(
                value: competitionProv,
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () {
                      showModalBottomSheet(
                        context: ctx,
                        isScrollControlled: true,
                        builder: (_) => const ModeSelectorDialog(
                          currentMode: AppMode.freeReading,
                        ),
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // Verify Scrollbar widget is present with thumbVisibility true
        final scrollbarFinder = find.byType(Scrollbar);
        expect(scrollbarFinder, findsOneWidget);
        final scrollbarWidget = tester.widget<Scrollbar>(scrollbarFinder);
        expect(scrollbarWidget.thumbVisibility, isTrue);

        // Friday and night routines only render inside their live time windows.
        final friday = routinesProv.getRoutine('friday_kahf')!;
        final night = routinesProv.getRoutine('night_mulk')!;
        expect(
          find.text('نور الجمعة — سورة الكهف'),
          findsNWidgets(routinesProv.isRoutineCurrentlyActive(friday) ? 1 : 0),
        );
        expect(
          find.text('منجيات الليل — السجدة وتَبارَك'),
          findsNWidgets(routinesProv.isRoutineCurrentlyActive(night) ? 1 : 0),
        );
        expect(find.text('خطة التدبر'), findsOneWidget);
        expect(find.text('أضف أو عدّل خطة'), findsOneWidget);
      },
    );
  });
}
