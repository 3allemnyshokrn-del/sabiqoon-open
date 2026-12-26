import 'dart:math' as math;

import 'package:alsheikh_app/core/theme/app_palette.dart';
import 'package:alsheikh_app/core/theme/app_themed.dart';
import 'package:alsheikh_app/features/boards/admin_tools_hub_screen.dart';
import 'package:alsheikh_app/features/boards/widgets/admin_tadabbur_video_dialog.dart';
import 'package:alsheikh_app/features/boards/widgets/download_manager_dialog.dart';
import 'package:alsheikh_app/features/mushaf/widgets/quick_jump_dialog.dart';
import 'package:alsheikh_app/features/mushaf/widgets/surah_index_dialog.dart';
import 'package:alsheikh_app/providers/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Reader and admin text at 320px and 130% in ${mode.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({'app_theme_mode': mode.name});
      final provider = ThemeProvider();
      addTearDown(provider.dispose);
      await provider.ready;
      final palette = mode == ThemeMode.light ? AppPalette.light : AppPalette.dark;

      Future<void> pump(Widget home) async {
        await tester.pumpWidget(ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            theme: appLightTheme,
            darkTheme: appDarkTheme,
            themeMode: mode,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.3),
              ),
              child: Directionality(textDirection: TextDirection.rtl, child: child!),
            ),
            home: home,
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      void check(Finder finder) {
        final context = tester.element(finder);
        expect(AppPalette.of(context).card, palette.card);
        final text = tester.widget<Text>(finder);
        final color = text.style?.color ?? DefaultTextStyle.of(context).style.color!;
        final fg = Color.alphaBlend(color, palette.card).computeLuminance();
        final bg = palette.card.computeLuminance();
        final ratio = (math.max(fg, bg) + .05) / (math.min(fg, bg) + .05);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: text.data);
      }

      await pump(const AdminToolsHubScreen());
      check(find.text('إدارة التطبيق'));
      await pump(const ReaderSurface(child: AppThemed(
        child: AdminTadabburVideoDialog(),
      )));
      check(find.textContaining('رقم الصفحة مطلوب'));
      await pump(const ReaderSurface(child: AppThemed(
        child: DownloadManagerDialog(currentPage: 1),
      )));
      check(find.text('مدير التحميلات (Offline)'));
      await pump(ReaderSurface(child: AppThemed(
        child: SurahIndexDialog(onSurahSelected: (_) {}),
      )));
      check(find.text('فهرس السور الكريمة'));
      await pump(ReaderSurface(child: Material(child: Builder(
        builder: (context) => TextButton(
          onPressed: () => QuickJumpDialog.show(context, onJumpToPage: (_) {}),
          child: const Text('فتح'),
        ),
      ))));
      await tester.tap(find.text('فتح'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      check(find.text('انتقال سريع في المصحف'));
      check(find.text('أدخل رقم الصفحة (1 - 604):'));
    });
  }
}
