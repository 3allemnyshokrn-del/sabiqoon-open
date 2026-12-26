import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/core/models/user_routine_plan.dart';
import 'package:alsheikh_app/core/ui/app_notice.dart';
import 'package:alsheikh_app/features/mushaf/widgets/mode_selector_dialog.dart';
import 'package:alsheikh_app/features/sessions/widgets/plan_chooser_dialog.dart';
import 'package:alsheikh_app/providers/auth_provider.dart' as app_auth;
import 'package:alsheikh_app/providers/competition_provider.dart';
import 'package:alsheikh_app/providers/study_plan_provider.dart';
import 'package:alsheikh_app/providers/user_routines_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAuthProvider extends ChangeNotifier
    implements app_auth.AuthProvider {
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

class _NoPlans extends ChangeNotifier implements StudyPlanProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<UserRoutinesProvider> _pump(
  WidgetTester tester,
  void Function(BuildContext) open,
) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(AppNotice.hide);
  final routines = UserRoutinesProvider();
  await routines.saveRoutine(
    UserRoutinePlan.defaultPresets()
        .firstWhere((p) => p.id == 'daily_tadabbur')
        .copyWith(
          startPage: 582,
          endPage: 604,
          currentPage: 582,
          isEnabled: true,
        ),
  );
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<app_auth.AuthProvider>(
          create: (_) => _StubAuthProvider(),
        ),
        ChangeNotifierProvider<CompetitionProvider>(
          create: (_) => _StubCompetitionProvider(),
        ),
        ChangeNotifierProvider<StudyPlanProvider>(create: (_) => _NoPlans()),
        ChangeNotifierProvider<UserRoutinesProvider>.value(value: routines),
      ],
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return routines;
}

void _openSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => const ModeSelectorDialog(currentMode: AppMode.freeReading),
);

final _edit = find.byKey(const ValueKey('plan-details-tadabbur'));

void main() {
  testWidgets('intent sheet edits the running tadabbur plan', (tester) async {
    final routines = await _pump(tester, _openSheet);

    await tester.ensureVisible(_edit);
    await tester.tap(_edit);
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '1');
    await tester.enterText(fields.at(1), '5');
    await tester.tap(find.text('حفظ وتفعيل الورد'));
    await tester.pumpAndSettle();

    final plan = routines.getRoutine('daily_tadabbur')!;
    expect([plan.startPage, plan.endPage, plan.currentPage], [1, 5, 1]);
    expect(plan.isEnabled, isTrue);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('a new start page starts the range over', (tester) async {
    final routines = await _pump(tester, _openSheet);

    await tester.ensureVisible(_edit);
    await tester.tap(_edit);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '500');
    await tester.tap(find.text('حفظ وتفعيل الورد'));
    await tester.pumpAndSettle();

    final plan = routines.getRoutine('daily_tadabbur')!;
    expect([plan.startPage, plan.endPage, plan.currentPage], [500, 604, 500]);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('a current page typed with the new start is kept', (
    tester,
  ) async {
    final routines = await _pump(tester, _openSheet);

    await tester.ensureVisible(_edit);
    await tester.tap(_edit);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '500');
    await tester.enterText(find.byType(TextField).at(2), '590');
    await tester.tap(find.text('حفظ وتفعيل الورد'));
    await tester.pumpAndSettle();

    final plan = routines.getRoutine('daily_tadabbur')!;
    expect([plan.startPage, plan.currentPage], [500, 590]);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('tadabbur plan can be stopped and keeps its range', (
    tester,
  ) async {
    final routines = await _pump(tester, _openSheet);

    await tester.ensureVisible(_edit);
    await tester.tap(_edit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('إيقاف الخطة'));
    await tester.pumpAndSettle();

    final plan = routines.getRoutine('daily_tadabbur')!;
    expect(plan.isEnabled, isFalse);
    expect(plan.startPage, 582);
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('ليس لديك خطة تدبر'), findsOneWidget);
    expect(_edit, findsNothing);
  });

  testWidgets('plans and routines list no longer holds the tadabbur plan', (
    tester,
  ) async {
    await _pump(tester, PlanChooserDialog.show);

    expect(find.textContaining('سورة الكهف'), findsWidgets);
    expect(find.textContaining('التدبر اليومي'), findsNothing);
  });
}
