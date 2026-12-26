import 'package:alsheikh_app/core/ui/app_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> mountOverlay(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: Overlay(key: AppNotice.overlayKey)));
    addTearDown(AppNotice.hide);
  }

  testWidgets('a notice can expire before its first frame', (tester) async {
    await mountOverlay(tester);
    AppNotice.showGlobal(const SnackBar(content: Text('expired')));

    await tester.binding.delayed(const Duration(seconds: 10));
    await tester.pump();

    expect(find.text('expired'), findsNothing);
  });

  testWidgets('replacement before the first frame only shows the new notice',
      (tester) async {
    await mountOverlay(tester);
    AppNotice.showGlobal(const SnackBar(content: Text('first')));
    AppNotice.showGlobal(const SnackBar(content: Text('second')));

    await tester.pump();
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);

    await tester.pump(const Duration(seconds: 10));
    expect(find.text('second'), findsNothing);
  });
}
