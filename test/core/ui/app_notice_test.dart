import 'package:alsheikh_app/core/ui/app_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(AppNotice.hide);

  testWidgets('notice is above app overlays and leaves other taps available', (
    tester,
  ) async {
    var taps = 0;

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => Overlay(
          key: AppNotice.overlayKey,
          initialEntries: [
            OverlayEntry(
              builder: (_) => Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  const IgnorePointer(
                    child: ColoredBox(color: Color(0x22000000)),
                  ),
                ],
              ),
            ),
          ],
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomLeft,
            child: TextButton(
              key: const ValueKey('underlying-action'),
              onPressed: () => taps++,
              child: const Text('تنفيذ'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('underlying-action')));
    await tester.pump();
    expect(taps, 1);

    AppNotice.show(
      tester.element(find.byKey(const ValueKey('underlying-action'))),
      const SnackBar(
        content: Text('رسالة ظاهرة'),
        duration: Duration(seconds: 1),
      ),
    );
    await tester.pump();
    expect(find.text('رسالة ظاهرة'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('underlying-action')));
    await tester.pump();
    expect(taps, 2);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('رسالة ظاهرة'), findsNothing);
  });
}
