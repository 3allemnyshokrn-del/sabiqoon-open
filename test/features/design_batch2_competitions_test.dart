import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/core/theme/app_palette.dart';
import 'package:alsheikh_app/features/competitions/competition_rules_screen.dart';
import 'package:alsheikh_app/features/home/widgets/competition_progress_dialog.dart';
import 'package:alsheikh_app/providers/competition_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _EmptyCompetitions extends ChangeNotifier implements CompetitionProvider {
  @override
  List<Competition> get userCompetitions => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _checkContrast(WidgetTester tester, String label, Color surface) {
  final text = tester.widget<Text>(find.text(label).first);
  final foreground = text.style!.color!;
  final ratio = (foreground.computeLuminance() + 0.05) /
      (surface.computeLuminance() + 0.05);
  expect(ratio > 1 ? ratio : 1 / ratio, greaterThanOrEqualTo(4.5));
}

void main() {
  for (final dark in [false, true]) {
    testWidgets('Competition rules and empty progress at 320px, dark=$dark',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final palette = dark ? AppPalette.dark : AppPalette.light;
      Widget app(Widget child) => ChangeNotifierProvider<CompetitionProvider>.value(
        value: _EmptyCompetitions(),
        child: MaterialApp(
          theme: dark ? AppPalette.darkTheme() : AppPalette.lightTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: child,
        ),
      );

      await tester.pumpWidget(app(const CompetitionRulesScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      _checkContrast(tester, '📖 قواعد المنافسات', palette.background);
      await tester.tap(find.text('📖 منافسة التلاوة'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(app(
        const Scaffold(body: CompetitionProgressDialog(currentUserId: 'test')),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      _checkContrast(tester, 'لا توجد منافسات نشطة', palette.card);
    });
  }
}
