import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/features/boards/board_viewer_screen.dart';
import 'package:alsheikh_app/features/boards/widgets/pulsing_nav_arrow.dart';
import 'package:alsheikh_app/features/home/widgets/hijri_date_banner.dart';
import 'package:alsheikh_app/features/mushaf/widgets/bottom_controls.dart';
import 'package:alsheikh_app/features/mushaf/widgets/top_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('page survives size changes that turn the bleed on and off', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final page = GlobalKey();
    var reserved = 56.0;
    late StateSetter update;
    await tester.binding.setSurfaceSize(const Size(360, 640));
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return Padding(
              padding: EdgeInsets.only(top: 50, bottom: reserved),
              child: Center(
                child: MushafPageSlot(
                  expand: true,
                  builder: (_) => AspectRatio(
                    key: page,
                    aspectRatio: 0.65,
                    child: LayoutBuilder(
                      builder: (_, _) => const ColoredBox(color: Colors.white),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    for (final size in const [
      Size(412, 892),
      Size(717, 863),
      Size(344, 882),
      Size(360, 640),
    ]) {
      await tester.binding.setSurfaceSize(size);
      for (final space in [132.0, 56.0]) {
        update(() => reserved = space);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byKey(page)).aspectRatio, closeTo(0.65, 0.01));
      }
    }
  });
  test('dock needs a usable page above it', () {
    const layout = MushafDockLayout(0);
    bool fits(double height, double bottom) => layout.fits(
      pageHeight: height,
      pageBottom: bottom,
      stackHeight: 640,
    );
    expect(fits(400, 640 - layout.reserved), isTrue);
    expect(fits(400, 641 - layout.reserved), isFalse);
    expect(fits(20, 300), isFalse);
  });

  test('dock space follows the start that asked for it', () {
    final space = MushafDockReservation();
    bool held(int current, {bool open = false}) =>
        space.holds(currentToken: current, dockOpen: open);

    space.request(1);
    expect(held(1), isTrue);
    expect(held(1, open: true), isTrue);
    // Navigation or close invalidates token 1 before the dock opens.
    expect(held(2), isFalse);

    // A newer start is not released by the older one finishing late.
    space.request(3);
    space.release(1);
    expect(held(3), isTrue);
    expect(held(3, open: true), isTrue);

    // Failure: the start ends with no dock open.
    space.release(3);
    expect(held(3), isFalse);
    // Success: the open dock alone keeps the space until it closes.
    expect(held(3, open: true), isTrue);
    expect(held(4), isFalse);
  });
  testWidgets('add is only for memorization and mode stays accessible', (
    tester,
  ) async {
    for (final mode in AppMode.values) {
      var taps = 0;
      for (final added in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TopControls(
                mode: mode,
                onModeTap: () => taps++,
                showAddExtraPage: true,
                isCurrentPageExtra: added,
                onAddExtraPage: () {},
              ),
            ),
          ),
        );
        await tester.tap(find.text(mode.label));
        expect(taps, added ? 2 : 1);
        expect(
          find.text(added ? 'أُضيفت للتسميع' : 'أضف للتسميع'),
          mode == AppMode.planMemorization ? findsOneWidget : findsNothing,
        );
      }
    }
  });
  for (final size in const [
    Size(344, 882),
    Size(360, 640),
    Size(375, 667),
    Size(360, 800),
    Size(390, 844),
    Size(412, 915),
    Size(717, 863),
    Size(800, 1280),
  ]) {
    testWidgets('reader dock and page $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const page = Key('page'), dock = Key('dock');
      for (final header in [50.0, 115.0]) {
        for (final fixed in [false, true]) {
          for (final expand in [false, true]) {
            for (final inset in [0.0, 48.0]) {
              final layout = MushafDockLayout(inset);
              double bleed = 0;
              await tester.pumpWidget(
                MaterialApp(
                  home: Material(
                    child: HijriReaderLayout(
                      fixed: fixed,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            top: header,
                            bottom: layout.reserved,
                            child: Center(
                              child: MushafPageSlot(
                                expand: expand,
                                builder: (value) {
                                  bleed = value;
                                  return const AspectRatio(
                                    key: page,
                                    aspectRatio: 0.65,
                                    child: ColoredBox(color: Colors.white),
                                  );
                                },
                              ),
                            ),
                          ),
                          layout.overlay(const SizedBox.expand(key: dock)),
                          for (final left in [true, false])
                            layout.arrow(
                              PulsingNavArrow(
                                isLeft: left,
                                label: left ? 'التالي' : 'السابق',
                                onTap: () {},
                              ),
                            ),
                          Positioned(
                            bottom: inset + 4,
                            left: 90,
                            right: 90,
                            height: 40,
                            child: BottomControls(
                              isRecitationLoading: expand,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
              expect(tester.takeException(), isNull);
              final d = tester.getRect(find.byKey(dock)),
                  p = tester.getRect(find.byKey(page));
              final slot = tester.getRect(find.byType(MushafPageSlot));
              expect(p.top, greaterThanOrEqualTo(slot.top - 0.001));
              expect(p.bottom, lessThanOrEqualTo(slot.bottom + 0.001));
              expect(
                p.width,
                lessThanOrEqualTo(size.width * (expand ? 1.10 : 1) + 0.001),
              );
              expect(
                p.width > size.width ? (p.width - size.width) / 2 : 0,
                closeTo(bleed, 0.001),
              );
              expect(d.top, greaterThanOrEqualTo(p.bottom + 11.99));
              expect(d.bottom, size.height - inset - 48);
              expect(d.left, greaterThanOrEqualTo(0));
              expect(d.right, lessThanOrEqualTo(size.width));
              final button = tester.getRect(
                find.text(expand ? 'جارٍ التجهيز…' : 'طلب تسميع'),
              );
              expect(button.top, greaterThanOrEqualTo(d.bottom));
              for (final arrow in find.byType(PulsingNavArrow).evaluate()) {
                final rect = tester.getRect(find.byWidget(arrow.widget));
                expect(rect.top, greaterThanOrEqualTo(d.bottom));
                expect(rect.overlaps(button), isFalse);
              }
            }
          }
        }
      }
    });
  }
}
