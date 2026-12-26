import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/utils/quran_metadata.dart';
import 'package:alsheikh_app/features/mushaf/widgets/quick_jump_dialog.dart';
import 'package:alsheikh_app/features/mushaf/widgets/top_controls.dart';

void main() {
  group('اختبارات منطق الانتقال السريع (صفحة / سورة / جزء / حزب)', () {
    test('حساب بداية الأجزاء juzToPage يعمل بدقة في مصحف المدينة', () {
      expect(juzToPage(1), 1);
      expect(juzToPage(2), 22);
      expect(juzToPage(3), 42);
      expect(juzToPage(15), 282);
      expect(juzToPage(30), 582);
    });

    test('حساب بداية الأحزاب hizbToPage يعمل بدقة لمصحف المدينة', () {
      expect(hizbToPage(1), 1);
      expect(hizbToPage(2), 11);
      expect(hizbToPage(3), 22);
      expect(hizbToPage(29), 282);
      expect(hizbToPage(30), 292);
      expect(hizbToPage(60), 591);
    });

    test('بيانات السور في QuranMetadata تتطابق بدقة مع صفحات المصحف', () {
      final fatihah = QuranMetadata.surahs.firstWhere((s) => s.number == 1);
      expect(fatihah.startPage, 1);

      final baqarah = QuranMetadata.surahs.firstWhere((s) => s.number == 2);
      expect(baqarah.startPage, 2);

      final kahf = QuranMetadata.surahs.firstWhere((s) => s.number == 18);
      expect(kahf.startPage, 293);

      final nas = QuranMetadata.surahs.firstWhere((s) => s.number == 114);
      expect(nas.startPage, 604);
    });
  });

  group('اختبارات واجهة نافذة الانتقال QuickJumpDialog والزر الجديد في TopControls', () {
    testWidgets('TopControls يعرض زر "انتقال" الصغير في نفس مستوى القائمة المنسدلة', (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool quickJumpTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TopControls(
              mode: AppMode.freeReading,
              onModeTap: () {},
              onQuickJumpTap: () => quickJumpTapped = true,
            ),
          ),
        ),
      );

      // التأكد من ظهور كلمة "انتقال"
      expect(find.text('انتقال'), findsOneWidget);
      expect(find.byIcon(Icons.near_me_outlined), findsOneWidget);

      // النقر على الزر يستدعي الـ Callback
      await tester.tap(find.text('انتقال'));
      await tester.pumpAndSettle();

      expect(quickJumpTapped, isTrue);
    });

    testWidgets('QuickJumpDialog يعرض التبويبات الأربعة وينتقل إلى الصفحة المطلوبة', (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int? jumpedPage;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  QuickJumpDialog.show(
                    context,
                    onJumpToPage: (page) => jumpedPage = page,
                  );
                },
                child: const Text('فتح'),
              ),
            ),
          ),
        ),
      );

      // فتح النافذة
      await tester.tap(find.text('فتح'));
      await tester.pumpAndSettle();

      // التحقق من ظهور العنوان والتبويبات الأربعة
      expect(find.text('انتقال سريع في المصحف'), findsOneWidget);
      expect(find.text('صفحة'), findsOneWidget);
      expect(find.text('سورة'), findsOneWidget);
      expect(find.text('جزء'), findsOneWidget);
      expect(find.text('حزب'), findsOneWidget);

      // 1. اختبار الانتقال إلى صفحة
      await tester.enterText(find.byType(TextField), '293');
      await tester.tap(find.text('انتقال إلى الصفحة'));
      await tester.pumpAndSettle();

      expect(jumpedPage, 293);
    });

    testWidgets('QuickJumpDialog يتيح الانتقال إلى سورة من القائمة المنسدلة', (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int? jumpedPage;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  QuickJumpDialog.show(
                    context,
                    onJumpToPage: (page) => jumpedPage = page,
                  );
                },
                child: const Text('فتح'),
              ),
            ),
          ),
        ),
      );

      // فتح النافذة
      await tester.tap(find.text('فتح'));
      await tester.pumpAndSettle();

      // التبديل لتبويب "سورة"
      await tester.tap(find.text('سورة'));
      await tester.pumpAndSettle();

      // اختيار سورة الفاتحة ينتقل مباشرة إلى صفحة بدايتها.
      expect(find.text('سورة الفاتحة'), findsOneWidget);
      await tester.tap(find.text('سورة الفاتحة'));
      await tester.pumpAndSettle();

      expect(jumpedPage, 1);
    });

    testWidgets('QuickJumpDialog يتيح الانتقال إلى جزء', (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int? jumpedPage;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  QuickJumpDialog.show(
                    context,
                    onJumpToPage: (page) => jumpedPage = page,
                  );
                },
                child: const Text('فتح'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('فتح'));
      await tester.pumpAndSettle();

      // التبديل لتبويب "جزء"
      await tester.tap(find.text('جزء'));
      await tester.pumpAndSettle();

      // كتابة الجزء 15 (صفحة 282)
      await tester.enterText(find.byType(TextField), '15');
      await tester.tap(find.text('انتقال إلى الجزء'));
      await tester.pumpAndSettle();

      expect(jumpedPage, 282);
    });

    testWidgets('QuickJumpDialog يتيح الانتقال إلى حزب', (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int? jumpedPage;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  QuickJumpDialog.show(
                    context,
                    onJumpToPage: (page) => jumpedPage = page,
                  );
                },
                child: const Text('فتح'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('فتح'));
      await tester.pumpAndSettle();

      // التبديل لتبويب "حزب"
      await tester.tap(find.text('حزب'));
      await tester.pumpAndSettle();

      // كتابة الحزب 30 (صفحة 292)
      await tester.enterText(find.byType(TextField), '30');
      await tester.tap(find.text('انتقال إلى الحزب'));
      await tester.pumpAndSettle();

      expect(jumpedPage, 292);
    });
  });
}
