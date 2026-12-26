import 'package:alsheikh_app/core/theme/app_palette.dart';
import 'dart:async';

import 'package:alsheikh_app/core/models/part_info.dart';
import 'package:alsheikh_app/features/social/student_parts_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'status stream factory is called once across parent rebuilds',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = StreamController<Map<int, PartInfo>>.broadcast();
      var factoryCalls = 0;
      late StateSetter rebuildParent;

      Stream<Map<int, PartInfo>> statusStreamFactory(String studentUid) {
        factoryCalls++;
        return controller.stream;
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: AppPalette.lightTheme(),
          home: StatefulBuilder(
            builder: (context, setState) {
              rebuildParent = setState;
              return StudentPartsScreen(
                studentUid: 'student-1',
                studentName: 'طالب',
                statusStreamFactory: statusStreamFactory,
              );
            },
          ),
        ),
      );

      expect(factoryCalls, 1);
    controller.add({1: PartInfo(partId: 1, status: PartStatus.inProgress,
        boardCount: 4, completedBoards: 2, inProgressBoards: 1)});
    await tester.pump();
    await tester.pump();
    expect(find.text('أُنجز 2 من 4 صفحة'), findsOneWidget);
    final bars = tester.widgetList<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator));
    expect(bars.take(2).map((bar) => bar.value), [.75, .5]);

      rebuildParent(() {});
      await tester.pump();
      rebuildParent(() {});
      await tester.pump();

      expect(factoryCalls, 1);

      await controller.close();
    },
  );
}
