// The firebase_core_platform_interface test mocks are pinned transitively by
// firebase_core; declared here only for the test harness to avoid a pubspec change.
// ignore_for_file: depend_on_referenced_packages

import 'package:alsheikh_app/core/models/models.dart';
import 'package:alsheikh_app/features/mushaf/widgets/hamburger_menu.dart';
import 'package:alsheikh_app/features/sessions/study_plan_setup_screen.dart';
import 'package:alsheikh_app/providers/app_config_provider.dart';
import 'package:alsheikh_app/providers/auth_provider.dart';
import 'package:alsheikh_app/providers/study_plan_provider.dart';
import 'package:alsheikh_app/providers/user_routines_provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class _Student extends AuthProvider {
  _Student(this.suspended);
  final bool suspended;
  @override
  AppUser get user => AppUser(
    uid: 'me',
    email: 'me@test.invalid',
    fullName: 'طالب',
    username: 'me',
    gender: 'male',
    role: UserRole.student,
    createdAt: DateTime(2026),
    isSuspended: suspended,
  );
}

Future<void> _pumpHarness(
  WidgetTester tester, {
  VoidCallback? onExit,
  AuthProvider? auth,
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(
          value: auth ?? AuthProvider(),
        ),
        ChangeNotifierProvider<AppConfigProvider>.value(
          value: AppConfigProvider(),
        ),
        ChangeNotifierProvider<StudyPlanProvider>.value(
          value: StudyPlanProvider(),
        ),
        ChangeNotifierProvider<UserRoutinesProvider>(
          create: (_) => UserRoutinesProvider(),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    barrierColor: Colors.black54,
                    builder: (ctx) => Align(
                      alignment: Alignment.centerRight,
                      child: HamburgerMenu(onExit: onExit),
                    ),
                  );
                },
                child: const Text('open menu'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _openMenuAndCreatePlanDialog(WidgetTester tester) async {
  await _pumpHarness(tester);
  await tester.tap(find.text('open menu'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('الخطط والأوراد القرآنية'));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  expect(find.text('إعداد خطة حفظ جديدة'), findsOneWidget);
  expect(find.text('إعداد خطة تلاوة جديدة'), findsOneWidget);
}

Future<void> _choosePlanType(
  WidgetTester tester,
  String expectedPlanType,
  String expectedTitle,
) async {
  final setupButtons = find.text('إعداد الآن');
  final setupButton = expectedPlanType == 'memorization'
      ? setupButtons.first
      : setupButtons.last;
  await tester.ensureVisible(setupButton);
  await tester.tap(setupButton);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  expect(find.byType(StudyPlanSetupScreen), findsOneWidget);
  expect(
    tester
        .widget<StudyPlanSetupScreen>(find.byType(StudyPlanSetupScreen))
        .planType,
    expectedPlanType,
  );
  expect(find.text(expectedTitle), findsOneWidget);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestFirebaseCoreHostApi.setUp(_FirebaseCoreHostApi());
    Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'test-api-key',
        appId: 'test-app-id',
        messagingSenderId: 'test-sender-id',
        projectId: 'test-project-id',
      ),
    );
  });

  testWidgets('help is available without action callbacks', (tester) async {
    await _pumpHarness(tester);
    await tester.tap(find.text('open menu'));
    await tester.pumpAndSettle();
    for (final label in ['تفاصيل الإتقان', 'المساعدة', 'دليل المستخدم', 'شارك التطبيق', 'شاركنا باقتراح']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('إجراءات'), findsNothing);
    expect(find.text('قائمة الأجزاء'), findsNothing);
  });

  testWidgets(
    'HamburgerMenu: الخطط والأوراد -> إعداد خطة حفظ opens setup screen',
    (tester) async {
      await _openMenuAndCreatePlanDialog(tester);
      await _choosePlanType(tester, 'memorization', 'إنشاء خطة حفظ');
    },
  );

  testWidgets(
    'HamburgerMenu: الخطط والأوراد -> إعداد خطة تلاوة opens setup screen',
    (tester) async {
      await _openMenuAndCreatePlanDialog(tester);
      await _choosePlanType(tester, 'reading', 'إنشاء خطة ورد القراءة');
    },
  );

  testWidgets('only a suspended student is offered an appeal', (tester) async {
    for (final suspended in [false, true]) {
      await _pumpHarness(tester, auth: _Student(suspended));
      await tester.tap(find.text('open menu'));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.text('شارك التطبيق'),
        find.byType(ListView),
        const Offset(0, -80),
      );
      expect(
        find.text('طلب استئناف'),
        suspended ? findsOneWidget : findsNothing,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('exit is optional, last, and requires confirmation', (
    tester,
  ) async {
    var exits = 0;
    for (final enabled in [false, true]) {
      await _pumpHarness(tester, onExit: enabled ? () => exits++ : null);
      await tester.tap(find.text('open menu'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(find.text('خروج'), enabled ? findsOneWidget : findsNothing);
      if (!enabled) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    }
    expect(
      tester.widget<ListTile>(find.byType(ListTile).last).title,
      isA<Text>().having((t) => t.data, 'label', 'خروج'),
    );
    for (final confirm in [false, true]) {
      await tester.tap(find.text('خروج'));
      await tester.pumpAndSettle();
      expect(find.textContaining('تسجيل خروجك'), findsOneWidget);
      await tester.tap(find.text(confirm ? 'تسجيل الخروج' : 'إلغاء'));
      await tester.pumpAndSettle();
      expect(exits, confirm ? 1 : 0);
    }
  });
}
