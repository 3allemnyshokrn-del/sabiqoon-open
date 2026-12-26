import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:alsheikh_app/core/ui/app_notice.dart';
import 'package:alsheikh_app/core/models/user_routine_plan.dart';
import 'package:alsheikh_app/providers/user_routines_provider.dart';
import 'package:alsheikh_app/features/sessions/widgets/tadabbur_routine_setup_dialog.dart';

void main() {
  tearDown(AppNotice.hide);

  group('TadabburRoutineSetupDialog Widget Tests', () {
    test('normalizeArabicDigits correctly converts Eastern Arabic and Persian numerals', () {
      expect(normalizeArabicDigits('١٢٣٤٥٦٧٨٩٠'), '1234567890');
      expect(normalizeArabicDigits('۵۶۷۸'), '5678');
      expect(normalizeArabicDigits('صفحة ١٥'), 'صفحة 15');
    });

    testWidgets('renders all preset chips, numeric quota chips and handles Arabic digits', (tester) async {
      addTearDown(AppNotice.hide);
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const routine = UserRoutinePlan(
        id: 'daily_tadabbur',
        title: 'التدبر اليومي',
        subtitle: '',
        type: 'daily_tadabbur',
        startPage: 1,
        endPage: 604,
        currentPage: 1,
        dailyPages: 1,
        isEnabled: false,
      );

      final routinesProv = UserRoutinesProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<UserRoutinesProvider>.value(value: routinesProv),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: TadabburRoutineSetupDialog(routine: routine),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify header
      expect(find.text('تخصيص ورد التدبر اليومي'), findsOneWidget);

      // Verify preset chips
      expect(find.text('المصحف كاملاً (1 - 604)'), findsOneWidget);
      expect(find.text('المفصّل (ق إلى الناس 518 - 604)'), findsOneWidget);
      expect(find.text('جزء عمّ (582 - 604)'), findsOneWidget);

      // Verify daily quota title
      expect(find.text('المقدار اليومي (بالصفحات):'), findsOneWidget);

      // Verify numeric quota chips
      expect(find.text('2'), findsWidgets);
      expect(find.text('4'), findsWidgets);

      // Verify save button
      expect(find.text('حفظ وتفعيل الورد'), findsOneWidget);

      // Tap on preset "جزء عمّ"
      await tester.tap(find.text('جزء عمّ (582 - 604)'));
      await tester.pumpAndSettle();

      // Tap on chip '2'
      await tester.tap(find.widgetWithText(ActionChip, '2'));
      await tester.pumpAndSettle();

      // Tap save
      await tester.tap(find.text('حفظ وتفعيل الورد'));
      await tester.pumpAndSettle();

      final saved = routinesProv.getRoutine('daily_tadabbur');
      expect(saved, isNotNull);
      expect(saved!.startPage, 582);
      expect(saved.endPage, 604);
      expect(saved.dailyPages, 2);
      expect(saved.isEnabled, isTrue);
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
