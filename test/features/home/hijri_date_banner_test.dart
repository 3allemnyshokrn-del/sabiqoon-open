import 'package:alsheikh_app/features/home/widgets/hijri_date_banner.dart';
import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/features/mushaf/widgets/top_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Finder _opacityOf() => find.descendant(
  of: find.byType(HijriDateBanner),
  matching: find.byType(AnimatedOpacity),
);

double _shownOpacity(WidgetTester tester) =>
    tester.widget<AnimatedOpacity>(_opacityOf()).opacity;

void main() {
  testWidgets('fixed date stays above the reader and jump button', (tester) async {
    var jumps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HijriReaderLayout(
            fixed: true,
            child: Stack(
              children: [
                const Positioned.fill(child: ColoredBox(color: Colors.white)),
                Positioned(
                  top: 4,
                  left: 96,
                  right: 104,
                  child: TopControls(
                    mode: AppMode.freeReading,
                    onModeTap: () {},
                    onQuickJumpTap: () => jumps++,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    for (final seconds in [0, 7, 15, 5, 40]) {
      await tester.pump(Duration(seconds: seconds));
      expect(_shownOpacity(tester), 1);
    }
    final date = tester.getRect(find.byType(HijriDateBanner));
    expect(date.bottom, lessThanOrEqualTo(tester.getTopLeft(find.byType(TopControls)).dy));
    await tester.tap(find.text('انتقال'));
    expect(jumps, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('HijriDateCycle', () {
    test('shows only from second 2 up to second 7 of each 20 second cycle', () {
      expect(HijriDateCycle.isVisibleAt(Duration.zero), isFalse);
      expect(
        HijriDateCycle.isVisibleAt(const Duration(milliseconds: 1999)),
        isFalse,
      );
      expect(HijriDateCycle.isVisibleAt(const Duration(seconds: 2)), isTrue);
      expect(
        HijriDateCycle.isVisibleAt(const Duration(milliseconds: 6999)),
        isTrue,
      );
      expect(HijriDateCycle.isVisibleAt(const Duration(seconds: 7)), isFalse);
      expect(
        HijriDateCycle.isVisibleAt(const Duration(seconds: 21)),
        isFalse,
      );
      // Next cycle.
      expect(HijriDateCycle.isVisibleAt(const Duration(seconds: 22)), isTrue);
      expect(HijriDateCycle.isVisibleAt(const Duration(seconds: 27)), isFalse);
      expect(HijriDateCycle.isVisibleAt(const Duration(seconds: 62)), isTrue);
    });

    test('never overlaps the progress indicator (seconds 0 to 2 of each cycle)', () {
      for (var ms = 0; ms < 60000; ms += 50) {
        final elapsed = Duration(milliseconds: ms);
        final indicatorVisible = (ms % 20000) < 2000;
        if (indicatorVisible) {
          expect(
            HijriDateCycle.isVisibleAt(elapsed),
            isFalse,
            reason: 'banner must stay hidden at ${ms}ms',
          );
        }
      }
    });
  });

  testWidgets('follows the 5 s visible / 15 s hidden cycle on screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            HijriDateBannerOverlay(today: DateTime(2024, 3, 11)),
          ],
        ),
      ),
    );

    // Hidden in the first 2 seconds.
    expect(_shownOpacity(tester), 0);
    await tester.pump(const Duration(milliseconds: 1990));
    expect(_shownOpacity(tester), 0);

    // Visible from second 2 to second 7.
    await tester.pump(const Duration(milliseconds: 10));
    expect(_shownOpacity(tester), 1);
    await tester.pump(const Duration(milliseconds: 4990));
    expect(_shownOpacity(tester), 1);

    // Hidden from second 7 to second 22.
    await tester.pump(const Duration(milliseconds: 10));
    expect(_shownOpacity(tester), 0);
    await tester.pump(const Duration(seconds: 14, milliseconds: 980));
    expect(_shownOpacity(tester), 0);

    // Visible again at second 22.
    await tester.pump(const Duration(milliseconds: 20));
    expect(_shownOpacity(tester), 1);
    await tester.pump(const Duration(seconds: 5));
    expect(_shownOpacity(tester), 0);

    // Remove the widget so its timers are cancelled.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows the Arabic Hijri label and never blocks taps', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            HijriDateBannerOverlay(today: DateTime(2024, 3, 11)),
          ],
        ),
      ),
    );

    expect(find.text('الاثنين 1 رمضان 1445 هـ'), findsOneWidget);
    final pointerBlocker = tester.widget<IgnorePointer>(
      find.descendant(
        of: find.byType(HijriDateBanner),
        matching: find.byType(IgnorePointer),
      ),
    );
    expect(pointerBlocker.ignoring, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
