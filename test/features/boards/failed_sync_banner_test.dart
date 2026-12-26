import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:alsheikh_app/core/offline/sync_queue_service.dart';
import 'package:alsheikh_app/features/boards/widgets/failed_sync_banner.dart';
import 'package:alsheikh_app/providers/evaluation_provider.dart';

class FakeEvaluationProvider extends ChangeNotifier
    implements EvaluationProvider {
  List<SyncQueueItem> items;
  final List<String> retried = <String>[];
  final List<String> discarded = <String>[];

  FakeEvaluationProvider(this.items);

  @override
  List<SyncQueueItem> get failedSyncItems => items;

  @override
  Future<void> retryFailedSyncItem(String itemId) async {
    retried.add(itemId);
    items = <SyncQueueItem>[];
    notifyListeners();
  }

  @override
  Future<void> discardSyncItem(String itemId) async {
    discarded.add(itemId);
    items = <SyncQueueItem>[];
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Widget _wrap(FakeEvaluationProvider provider) =>
    ChangeNotifierProvider<EvaluationProvider>.value(
      value: provider,
      child: const MaterialApp(home: Scaffold(body: FailedSyncBanner())),
   );

SyncQueueItem _item() => SyncQueueItem(
  id: 'item-1',
  action: SyncAction.finalizeBoard,
  studentUid: 'student-1',
  boardDocId: 'board-1',
  payload: const <String, dynamic>{},
  createdAt: DateTime(2026, 12, 12, 9, 30),
  ownerUid: 'assistant-1',
);

void main() {
  testWidgets('reading view retries only failed swipes', (tester) async {
    final provider = FakeEvaluationProvider([
      _item(),
      SyncQueueItem(
        id: 'swipe|1',
        ownerUid: 'student-1',
        action: SyncAction.recordSwipe,
        studentUid: 'student-1',
        boardDocId: 'board-1',
        payload: const {'pageNumber': 12},
        createdAt: DateTime(2026, 12, 12, 9, 30),
      ),
    ]);
    await tester.pumpWidget(ChangeNotifierProvider<EvaluationProvider>.value(
      value: provider,
      child: const MaterialApp(
        home: Scaffold(body: FailedSyncBanner(swipesOnly: true)),
      ),
    ));
    await tester.tap(find.text('قراءات لم تُحفظ (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('قراءة صفحة 12'), findsOneWidget);
    expect(find.textContaining('تقييم اللوحة'), findsNothing);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(provider.retried, ['swipe|1']);
  });

  testWidgets('empty failed list renders nothing', (tester) async {
    await tester.pumpWidget(_wrap(FakeEvaluationProvider(const [])));
    expect(find.textContaining('تقييمات لم تُحفظ'), findsNothing);
  });

  testWidgets('one item shows count and opens a dialog', (tester) async {
    await tester.pumpWidget(_wrap(FakeEvaluationProvider([_item()])));
    expect(find.text('تقييمات لم تُحفظ (1)'), findsOneWidget);

    await tester.tap(find.text('تقييمات لم تُحفظ (1)'));
    await tester.pumpAndSettle();

    expect(find.text('تقييمات لم تُحفظ'), findsOneWidget);
    expect(
      find.textContaining('تقييم اللوحة board-1 — 12/12/2026 - 09:30'),
      findsOneWidget,
    );
    expect(find.text('إغلاق'), findsOneWidget);
  });

  testWidgets('retry calls the provider method and the dialog updates',
      (tester) async {
    final provider = FakeEvaluationProvider([_item()]);
    await tester.pumpWidget(_wrap(provider));

    await tester.tap(find.text('تقييمات لم تُحفظ (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(provider.retried, ['item-1']);
    expect(find.text('لا توجد تقييمات معلقة.'), findsOneWidget);
  });

  testWidgets('confirmed discard calls the provider method', (tester) async {
    final provider = FakeEvaluationProvider([_item()]);
    await tester.pumpWidget(_wrap(provider));

    await tester.tap(find.text('تقييمات لم تُحفظ (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حذف').first);
    await tester.pumpAndSettle();

    expect(
      find.text('سيُلغى هذا الحفظ المعلق ولن يُعاد تلقائيًا.'),
      findsOneWidget,
    );
    await tester.tap(find.text('حذف').last);
    await tester.pumpAndSettle();

    expect(provider.discarded, ['item-1']);
  });
}
