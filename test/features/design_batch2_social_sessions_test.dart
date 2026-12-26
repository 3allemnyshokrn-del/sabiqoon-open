import 'package:alsheikh_app/core/theme/app_palette.dart';
import 'package:alsheikh_app/core/theme/app_themed.dart';
import 'package:alsheikh_app/features/auth/privacy_policy_screen.dart';
import 'package:alsheikh_app/features/evaluation/widgets/mastery_progress_ring.dart';
import 'package:alsheikh_app/features/sessions/session_summary_utils.dart';
import 'package:alsheikh_app/features/sessions/widgets/local_schedule_location_dialog.dart';
import 'package:alsheikh_app/features/sessions/widgets/severity_selector.dart';
import 'package:alsheikh_app/features/social/social_screen.dart';
import 'package:alsheikh_app/providers/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Social and session contrast at 320px in ${mode.name}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({'app_theme_mode': mode.name});
      final provider = ThemeProvider();
      await provider.ready;
      addTearDown(provider.dispose);
      final theme = mode == ThemeMode.light ? appLightTheme : appDarkTheme;
      final palette = theme.extension<AppPalette>()!;

      Future<void> pump(Widget home) async {
        await tester.pumpWidget(ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.3)),
              child: Directionality(textDirection: TextDirection.rtl, child: child!),
            ),
            home: home,
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      void contrast(String label, Color surface) {
        final finder = find.text(label);
        final text = tester.widget<Text>(finder);
        final color = text.style!.color!;
        final a = Color.alphaBlend(color, surface).computeLuminance();
        final b = surface.computeLuminance();
        expect(((a > b ? a : b) + .05) / ((a > b ? b : a) + .05),
            greaterThanOrEqualTo(4.5), reason: label);
      }

      await pump(const PrivacyPolicyScreen());
      contrast('شروط الاستخدام', theme.scaffoldBackgroundColor);
      final data = SessionSummaryUtils.computeSessionSummary(
        severityCounts: const {0: 1, 1: 2, 2: 3, 3: 4},
        boardCount: 1,
        sessionSeconds: 60,
      );
      await pump(Scaffold(
        backgroundColor: palette.card,
        body: Column(children: [
          const MasteryProgressRing(masteryPercent: 85),
          SeveritySelector(selectedSeverity: 3, onSeverityChanged: (_) {}),
          Expanded(child: SessionSummaryUtils.buildSessionSummaryCard(data)),
        ]),
      ));
      contrast('إتقان', palette.card);
      contrast('حرج', palette.danger);
      contrast(data.gradeText, Color.alphaBlend(
        palette.danger.withValues(alpha: .10), palette.card,
      ));

      await pump(const ReaderSurface(child: Scaffold(body: SizedBox())));
      final reader = tester.element(find.byType(Scaffold));
      showScheduleRequiredDialog(reader);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final dialog = find.byType(AlertDialog);
      expect(AppPalette.of(tester.element(dialog)), palette);
      contrast('تنبيه هام', palette.card);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      final result = LocalScheduleLocationDialog.showPicker(reader);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(AppPalette.of(tester.element(dialog)), palette);
      contrast('توقيت محلي حسب الشمس', palette.card);
      Navigator.of(tester.element(dialog)).pop();
      await tester.pumpAndSettle();
      expect(await result, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
