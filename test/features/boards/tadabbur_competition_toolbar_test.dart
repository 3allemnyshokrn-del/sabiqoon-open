import 'package:alsheikh_app/core/ui/app_notice.dart';
import 'package:alsheikh_app/core/ui/app_share_action.dart';
import 'package:alsheikh_app/features/boards/widgets/tadabbur_competition_toolbar.dart';
import 'package:alsheikh_app/features/competitions/widgets/competition_progress_widgets.dart';
import 'package:alsheikh_app/features/home/widgets/hijri_date_banner.dart';
import 'package:alsheikh_app/providers/reading_preferences_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('fixed date fits between tools and live progress', (tester) async {
    SharedPreferences.setMockInitialValues({
      'reading_pref_show_hijri_banner': true,
      'reading_pref_fixed_hijri_banner': true,
    });
    final prefs = ReadingPreferencesProvider();
    final toolbar = _ToolbarHarness();
    await toolbar.open(tester, preferences: prefs);
    await tester.pump(const Duration(seconds: 67));
    final banner = find.byType(HijriDateBanner);
    expect(tester.widget<HijriDateBanner>(banner).fixed, isTrue);
    final date = tester.getRect(banner);
    expect(tester.getRect(find.byTooltip('الإشعارات')).bottom, lessThanOrEqualTo(date.top));
    final ticker = tester.getRect(find.byType(CompetitionProgressTicker));
    expect(date.bottom, lessThan(ticker.top));
    await tester.tap(find.byIcon(Icons.fullscreen));
    await tester.pump();
    expect(banner, findsNothing);
    await toolbar.close(tester);
    prefs.dispose();
  });

  testWidgets('shows the tools, routes taps and preserves the unread count', (
    tester,
  ) async {
    final toolbar = _ToolbarHarness();
    await toolbar.open(tester);

    expect(find.byIcon(Icons.menu), findsOneWidget);
    expect(find.byIcon(Icons.notifications), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_exit), findsNothing);
    expect(find.byType(AppShareIconButton), findsOneWidget);
    expect(find.byTooltip('رجوع'), findsOneWidget);
    expect(find.byType(HijriDateBannerOverlay), findsOneWidget);
    expect(find.text('7'), findsOneWidget);

    await tester.tap(find.byTooltip('القائمة'));
    expect(toolbar.menuTaps, 1);

    await tester.tap(find.byTooltip('الإشعارات'));
    await tester.pumpAndSettle();
    expect(find.text('notifications route'), findsOneWidget);
    expect(toolbar.unreadCount.value, 7);

    toolbar.navigator.currentState!.pop();
    await tester.pumpAndSettle();
    toolbar.unreadCount.value = 0;
    await tester.pump();
    expect(find.text('7'), findsNothing);
    await tester.tap(find.byTooltip('رجوع'));
    await tester.pumpAndSettle();
    expect(find.byType(TadabburCompetitionToolbar), findsNothing);
    expect(toolbar.navigator.currentState!.canPop(), isFalse);
    await toolbar.close(tester);
  });

  testWidgets('fullscreen and tools-panel visibility stay local', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = ReadingPreferencesProvider();
    final toolbar = _ToolbarHarness();
    await toolbar.open(tester, preferences: preferences);
    var preferenceChanges = 0;
    preferences.addListener(() => preferenceChanges++);
    final originalHeight = tester
        .getSize(find.byType(TadabburCompetitionToolbar))
        .height;

    await tester.tap(find.byIcon(Icons.fullscreen));
    await tester.pump();
    expect(find.byType(AppShareIconButton), findsNothing);
    expect(find.byType(HijriDateBannerOverlay), findsNothing);
    expect(find.byIcon(Icons.menu), findsNothing);
    expect(find.byIcon(Icons.notifications), findsNothing);
    expect(find.byTooltip('رجوع'), findsNothing);
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
    expect(
      tester.getTopLeft(find.byTooltip('الخروج من ملء الشاشة')),
      const Offset(8, 8),
    );
    expect(
      tester.getSize(find.byType(TadabburCompetitionToolbar)).height,
      lessThan(originalHeight),
    );
    expect(preferences.expandFullScreenMushaf, isTrue);

    toolbar.toolsPanelOpen.value = true;
    await tester.pump();
    expect(find.byIcon(Icons.fullscreen_exit), findsNothing);
    toolbar.toolsPanelOpen.value = false;
    await tester.pump();
    await tester.tap(find.byIcon(Icons.fullscreen_exit));
    await tester.pump();
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsOneWidget);
    expect(preferenceChanges, 0);
    expect(preferences.expandFullScreenMushaf, isTrue);
    await toolbar.close(tester);
    preferences.dispose();
  });

  for (final width in [360.0, 412.0]) {
    for (final topInset in [0.0, 24.0]) {
      testWidgets('fits without overlap at $width with inset $topInset', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        tester.view.padding = FakeViewPadding(top: topInset);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetPadding);

        final toolbar = _ToolbarHarness();
        await toolbar.open(tester);
        final bell = tester.getRect(find.byTooltip('الإشعارات'));
        final date = tester.getRect(find.byType(HijriDateBanner));
        final ticker = tester.getRect(find.byType(CompetitionProgressTicker));
        final board = tester.getRect(find.byKey(_boardStripKey));

        expect(bell.top, topInset + 4);
        expect(date.top, topInset + 54);
        expect(bell.bottom, lessThanOrEqualTo(date.top));
        expect(date.bottom, lessThan(ticker.top));
        expect(ticker.bottom, lessThanOrEqualTo(board.top));
        for (final bounds in [bell, date, ticker, board]) {
          expect(bounds.left, greaterThanOrEqualTo(0));
          expect(bounds.right, lessThanOrEqualTo(width));
        }
        expect(tester.takeException(), isNull);
        await toolbar.close(tester);
      });
    }
  }
}

const _boardStripKey = ValueKey('board strip');

class _RouteCounter extends NavigatorObserver {
  int pushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}

class _ToolbarHarness {
  final navigator = GlobalKey<NavigatorState>();
  final observer = _RouteCounter();
  final unreadCount = ValueNotifier(7);
  final toolsPanelOpen = ValueNotifier(false);
  int menuTaps = 0;

  Future<void> open(
    WidgetTester tester, {
    ReadingPreferencesProvider? preferences,
  }) async {
    final app = MaterialApp(
      navigatorKey: navigator,
      navigatorObservers: [observer],
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const Scaffold(),
    );
    await tester.pumpWidget(
      preferences == null
          ? app
          : ChangeNotifierProvider.value(value: preferences, child: app),
    );
    navigator.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: toolsPanelOpen,
                builder: (context, panelOpen, _) => TadabburCompetitionToolbar(
                  toolsPanelOpen: panelOpen,
                  unreadCount: unreadCount,
                  progressTicker: const CompetitionProgressTicker(
                    snapshot: CompetitionProgressTickerSnapshot(
                      percent: 42,
                      isVisible: true,
                    ),
                  ),
                  onMenuPressed: () => menuTaps++,
                  onNotificationsPressed: () =>
                      navigator.currentState!.push<void>(
                        MaterialPageRoute(
                          builder: (_) => const Scaffold(
                            body: Center(child: Text('notifications route')),
                          ),
                        ),
                      ),
                ),
              ),
              const SizedBox(key: _boardStripKey, height: 55),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    AppNotice.hide();
    await tester.pumpWidget(const SizedBox.shrink());
    unreadCount.dispose();
    toolsPanelOpen.dispose();
  }
}
