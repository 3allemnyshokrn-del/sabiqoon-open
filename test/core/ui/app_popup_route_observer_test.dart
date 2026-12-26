import 'package:alsheikh_app/core/ui/app_popup_route_observer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tracks modal routes until they are dismissed', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [appPopupRouteObserver],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const ValueKey('open-dialog'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  content: const Text('حوار'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('إغلاق'),
                    ),
                  ],
                ),
              ),
              child: const Text('فتح'),
            ),
          ),
        ),
      ),
    );

    expect(appPopupRouteObserver.hasPopupRoute.value, isFalse);

    await tester.tap(find.byKey(const ValueKey('open-dialog')));
    await tester.pumpAndSettle();
    expect(appPopupRouteObserver.hasPopupRoute.value, isTrue);

    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();
    expect(appPopupRouteObserver.hasPopupRoute.value, isFalse);
  });
}
