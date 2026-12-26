import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/providers/reading_preferences_provider.dart';
import 'package:alsheikh_app/features/boards/widgets/pulsing_nav_arrow.dart';
import 'package:alsheikh_app/features/settings/widgets/app_settings_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Hijri choices wrap on narrow screens and update preferences', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = ReadingPreferencesProvider();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: prefs,
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(320, 800),
              textScaler: TextScaler.linear(1.6),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: AppSettingsDialog(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final (label, mode, subtitle) in [
      ('ظهور ثابت', HijriBannerMode.fixed, 'يظل ظاهرًا أعلى الشاشة'),
      ('إخفاء', HijriBannerMode.hidden, 'مخفي من كل الشاشات'),
      ('إظهار', HijriBannerMode.cycle, 'يظهر لمدة ٥ ثوانٍ كل ٢٠ ثانية'),
    ]) {
      final choice = find.text(label);
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(prefs.hijriBannerMode, mode);
      expect(find.text(subtitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  group('ReadingPreferencesProvider Unit Tests', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('Initializes with authentic defaults', () async {
      final provider = ReadingPreferencesProvider();
      await Future<void>.delayed(Duration.zero);

      expect(provider.showDragHandle, isTrue);
      expect(provider.handleOpacity, closeTo(0.85, 0.01));
      expect(provider.trackingColor, 'golden');
      expect(provider.activeTrackingColor, const Color(0xFFFFD54F));
      expect(provider.trackingLineThickness, 0.35);
      expect(provider.trackingLineHeight, closeTo(4.1, 0.001));
      expect(provider.showHijriBanner, isTrue);
      expect(provider.hijriBannerMode, HijriBannerMode.cycle);
    });

    test('Toggles and persists showDragHandle', () async {
      final provider = ReadingPreferencesProvider();
      await Future<void>.delayed(Duration.zero);

      bool notified = false;
      provider.addListener(() => notified = true);

      await provider.setShowDragHandle(false);
      expect(provider.showDragHandle, isFalse);
      expect(notified, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('reading_pref_show_drag_handle'), isFalse);
    });

    test('Updates and clamps handleOpacity within [0.2, 1.0]', () async {
      final provider = ReadingPreferencesProvider();
      await Future<void>.delayed(Duration.zero);

      await provider.setHandleOpacity(0.5);
      expect(provider.handleOpacity, closeTo(0.5, 0.01));

      // Test lower clamp
      await provider.setHandleOpacity(0.05);
      expect(provider.handleOpacity, closeTo(0.2, 0.01));

      // Test upper clamp
      await provider.setHandleOpacity(1.5);
      expect(provider.handleOpacity, closeTo(1.0, 0.01));
    });

    test('Clamps and persists tracking line thickness within [0, 1]', () async {
      final provider = ReadingPreferencesProvider();
      await Future<void>.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      const key = 'reading_pref_tracking_line_thickness';

      await provider.setTrackingLineThickness(-0.1);
      expect(provider.trackingLineThickness, 0.0);
      expect(prefs.getDouble(key), 0.0);

      await provider.setTrackingLineThickness(1.1);
      expect(provider.trackingLineThickness, 1.0);
      expect(prefs.getDouble(key), 1.0);

      final reloaded = ReadingPreferencesProvider();
      await Future<void>.delayed(Duration.zero);
      expect(reloaded.trackingLineThickness, 1.0);
    });

    test('legacy visibility migrates and fixed still saves visible', () async {
      const key = 'reading_pref_show_hijri_banner';
      for (final visible in [false, true]) {
        SharedPreferences.setMockInitialValues({key: visible});
        final prefs = ReadingPreferencesProvider();
        await Future<void>.delayed(Duration.zero);
        expect(
          prefs.hijriBannerMode,
          visible ? HijriBannerMode.cycle : HijriBannerMode.hidden,
        );
        await prefs.setHijriBannerMode(HijriBannerMode.fixed);
        expect((await SharedPreferences.getInstance()).getBool(key), isTrue);
        final restored = ReadingPreferencesProvider();
        await Future<void>.delayed(Duration.zero);
        expect(restored.hijriBannerMode, HijriBannerMode.fixed);
      }
    });

    test('Toggles and persists Hijri banner visibility', () async {
      final provider = ReadingPreferencesProvider();
      await Future<void>.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      const key = 'reading_pref_show_hijri_banner';

      await provider.setShowHijriBanner(false);
      expect(provider.showHijriBanner, isFalse);
      expect(prefs.getBool(key), isFalse);

      final reloaded = ReadingPreferencesProvider();
      await Future<void>.delayed(Duration.zero);
      expect(reloaded.showHijriBanner, isFalse);

      await reloaded.setShowHijriBanner(true);
      expect(reloaded.showHijriBanner, isTrue);
      expect(prefs.getBool(key), isTrue);
    });

    test('Updates trackingColor and resolves corresponding Color values', () async {
      final provider = ReadingPreferencesProvider();
      await Future<void>.delayed(Duration.zero);

      await provider.setTrackingColor('golden');
      expect(provider.trackingColor, 'golden');
      expect(provider.activeTrackingColor, const Color(0xFFFFD54F));

      await provider.setTrackingColor('cyan');
      expect(provider.trackingColor, 'cyan');
      expect(provider.activeTrackingColor, const Color(0xFF26C6DA));

      await provider.setTrackingColor('emerald');
      expect(provider.trackingColor, 'emerald');
      expect(provider.activeTrackingColor, const Color(0xFF00E676));

      final reloaded = ReadingPreferencesProvider();
      await Future<void>.delayed(Duration.zero);
      expect(reloaded.trackingColor, 'emerald');
    });

    test(
      'width defaults, legacy preference and explicit tool choices',
      () async {
        SharedPreferences.setMockInitialValues({
          'reading_pref_fullscreen_mushaf': true,
        });
        final prefs = ReadingPreferencesProvider();
        await Future<void>.delayed(Duration.zero);
        for (final tool in MushafTool.values) {
          final basic = ![MushafTool.share, MushafTool.counter].contains(tool);
          expect(prefs.showsTool(tool, 599), basic);
          expect(prefs.showsTool(tool, 600), true);
          await prefs.setTool(tool, !basic);
        }
        final loaded = ReadingPreferencesProvider();
        await Future<void>.delayed(Duration.zero);
        for (final tool in MushafTool.values) {
          expect(loaded.showsTool(tool, 320), !tool.essential);
          expect(loaded.showsTool(tool, 800), !tool.essential);
        }
      },
    );

    testWidgets('tool switches and presets', (tester) async {
      final prefs = ReadingPreferencesProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: prefs,
          child: const MaterialApp(home: Scaffold(body: AppSettingsDialog())),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder item) async {
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      for (final tool in MushafTool.values) {
        await tap(find.byKey(ValueKey(tool)));
        expect(prefs.showsTool(tool, 800), false);
      }
      for (final all in [true, false]) {
        await tap(find.text(all ? 'إظهار الكل' : 'الأساسي فقط'));
        final loaded = ReadingPreferencesProvider();
        await tester.pump();
        for (final tool in MushafTool.values) {
          expect(
            loaded.showsTool(tool, all ? 344 : 800),
            all || tool.essential,
          );
        }
      }
    });

    test('Toggles and persists expandFullScreenMushaf', () async {
      final provider = ReadingPreferencesProvider();
      await Future<void>.delayed(Duration.zero);

      expect(provider.expandFullScreenMushaf, isTrue);

      await provider.setExpandFullScreenMushaf(false);
      expect(provider.expandFullScreenMushaf, isFalse);

      await provider.setExpandFullScreenMushaf(true);
      expect(provider.expandFullScreenMushaf, isTrue);
    });

    test('AppMode labels are concise', () {
      expect(AppMode.planMemorization.label, 'خطة الحفظ');
      expect(AppMode.planMemorization.icon, '🧠');
      expect(AppMode.compMemorization.label, 'منافسة الحفظ');
      expect(AppMode.planReading.label, 'خطة التلاوة');
      expect(AppMode.compReading.label, 'منافسة التلاوة');
    });

    test('PulsingNavArrow instantiates correctly with callbacks', () {
      bool tapped = false;
      final arrowNext = PulsingNavArrow(
        isLeft: true,
        label: 'التالي',
        onTap: () => tapped = true,
      );

      expect(arrowNext.isLeft, isTrue);
      expect(arrowNext.label, 'التالي');
      arrowNext.onTap();
      expect(tapped, isTrue);

      final arrowPrev = PulsingNavArrow(
        isLeft: false,
        label: 'السابق',
        onTap: () {},
      );
      expect(arrowPrev.isLeft, isFalse);
      expect(arrowPrev.label, 'السابق');
    });

    test('AppSettingsDialog instantiates correctly as a const widget', () {
      const dialog = AppSettingsDialog();
      expect(dialog, isNotNull);
    });
  });
}
