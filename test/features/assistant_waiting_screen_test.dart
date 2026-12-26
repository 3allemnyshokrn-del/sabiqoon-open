import 'dart:async';

import 'package:alsheikh_app/features/sessions/widgets/assistant_waiting_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const cancelled = 'تم إلغاء الطلب من قبل الطالب';
const gone = 'هذا الطلب لم يعد متاحاً';

RequestState server(Map<String, dynamic> data) =>
    (data: data, fromCache: false);
RequestState cached(Map<String, dynamic> data) => (data: data, fromCache: true);

const open = {'status': 'open'};
const accepted = {
  'status': 'open',
  'pendingAcceptance': {'assistantUid': 'a'},
};

void main() {
  Future<StreamController<RequestState>> pumpScreen(WidgetTester tester) async {
    final states = StreamController<RequestState>();
    addTearDown(states.close);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Scaffold()),
    );
    navigator.currentState!.push(
      MaterialPageRoute(
        builder: (_) => AssistantWaitingScreen(
          requestId: 'r',
          assistantUid: 'a',
          assistantName: 'مساعد',
          studentName: 'طالب',
          requestStates: states.stream,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return states;
  }

  Future<void> emit(
    WidgetTester tester,
    StreamController<RequestState> states,
    RequestState state,
  ) async {
    states.add(state);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  void expectStillWaiting() {
    expect(find.byType(AssistantWaitingScreen), findsOneWidget);
    expect(find.text(cancelled), findsNothing);
    expect(find.text(gone), findsNothing);
  }

  testWidgets('a cached copy from before the accept changes nothing', (
    tester,
  ) async {
    final states = await pumpScreen(tester);
    await emit(tester, states, cached(open));
    expectStillWaiting();
    await emit(tester, states, server(accepted));
    await emit(tester, states, cached(open));
    expectStillWaiting();
  });

  testWidgets('a real cancellation still closes the screen', (tester) async {
    final states = await pumpScreen(tester);
    await emit(tester, states, server(accepted));
    await emit(tester, states, server({'status': 'cancelled'}));
    expect(find.text(cancelled), findsOneWidget);
    expect(find.byType(AssistantWaitingScreen), findsNothing);
    // Let the notice expire.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });
}
