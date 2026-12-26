import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/core/ui/app_notice.dart';
import 'package:alsheikh_app/core/services/competition_notification_gateway.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:alsheikh_app/features/competitions/hifz_request_dialog.dart';
import 'package:alsheikh_app/providers/competition_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../support/competition_request_firestore.dart';

class _RecordingNotificationGateway implements CompetitionNotificationGateway {
  final List<List<Map<String, dynamic>>> calls = [];

  @override
  Future<void> sendNotifications(
    List<Map<String, dynamic>> notifications,
  ) async {
    calls.add(
      notifications
          .map((notification) => Map<String, dynamic>.from(notification))
          .toList(),
    );
  }
}

void main() {
  late CompetitionRequestFirestore db;
  late _RecordingNotificationGateway notificationGateway;
  tearDown(AppNotice.hide);

  setUp(() {
    db = CompetitionRequestFirestore();
    notificationGateway = _RecordingNotificationGateway();
    db.documents.addAll({
      'users/student': {
        'fullName': 'Student',
        'assistants': ['assistant-a', 'assistant-b'],
      },
      'users/assistant-a': {
        'fullName': 'Assistant One',
        'username': 'assistant-one',
        'email': 'private-assistant@example.test',
      },
      'users/assistant-b': {'fullName': 'Assistant Two'},
      'users/peer-a': {
        'fullName': 'Competitor One',
        'username': 'competitor-one',
        'email': 'private-peer@example.test',
      },
      'users/peer-b': {'fullName': 'Competitor Two'},
      // Names shown in the dialog come from publicProfiles (no email there).
      'publicProfiles/student': {'fullName': 'Student'},
      'publicProfiles/assistant-a': {
        'fullName': 'Assistant One',
        'username': 'assistant-one',
      },
      'publicProfiles/assistant-b': {'fullName': 'Assistant Two'},
      'publicProfiles/peer-a': {
        'fullName': 'Competitor One',
        'username': 'competitor-one',
      },
      'publicProfiles/peer-b': {'fullName': 'Competitor Two'},
      'competitions/challenge': {
        'title': 'Test challenge',
        'defaultVerificationRoute': 'peers',
        'participants': ['student', 'peer-a', 'peer-b'],
        'cycleId': 'cycle-1',
      },
    });
  });

  Future<void> open(WidgetTester tester, String route) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final provider = CompetitionProvider(
      service: CompetitionService(
        firestore: db,
        notificationGateway: notificationGateway,
      ),
    );
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          builder: (context, child) => Overlay(
            key: AppNotice.overlayKey,
            initialEntries: [
              OverlayEntry(
                builder: (_) => child ?? const SizedBox.shrink(),
              ),
            ],
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showHifzRequestDialog(
                  context: context,
                  competition: Competition(
                    id: 'challenge',
                    title: 'Test challenge',
                    creatorId: 'student',
                    type: 'hifz',
                    verificationType: 'peer',
                    defaultVerificationRoute: route,
                    participants: const ['student', 'peer-a', 'peer-b'],
                    startPage: 1,
                    endPage: 20,
                    startDate: DateTime(2026),
                    endDate: DateTime(2027),
                  ),
                  studentId: 'student',
                  suggestedStartPage: 1,
                  firestore: db,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester, String key, String name) async {
    await tester.ensureVisible(find.byKey(ValueKey(key)));
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
    expect(find.textContaining('private-'), findsNothing);
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester) async {
    final button = find.byKey(const ValueKey('hifz-submit-request'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  for (final route in ['assistants', 'peers']) {
    for (final targeted in [false, true]) {
      testWidgets(
        '$route ${targeted ? 'specific' : 'broadcast'} from actual dialog',
        (tester) async {
          await open(tester, route);
          if (targeted) {
            await select(
              tester,
              route == 'peers'
                  ? 'hifz-competitor-target'
                  : 'hifz-assistant-target',
              route == 'peers'
                  ? 'Competitor One (@competitor-one)'
                  : 'Assistant One (@assistant-one)',
            );
          }
          await send(tester);
          expect(tester.takeException(), isNull);
          expect(db.commits, hasLength(1));
          final writes = db.commits.single;
          final session = writes.entries
              .singleWhere((e) => e.key.startsWith('competitions/'))
              .value;
          final recipients = notificationGateway.calls
              .expand((notifications) => notifications)
              .map((notification) => notification['recipientUid'])
              .toList();
          final first = route == 'peers' ? 'peer-a' : 'assistant-a';
          final second = route == 'peers' ? 'peer-b' : 'assistant-b';
          expect(
            recipients,
            unorderedEquals(targeted ? [first] : [first, second]),
          );
          expect(session['verificationRoute'], route);
          expect(
            session[route == 'peers' ? 'targetPeerUid' : 'targetAssistantUid'],
            targeted ? first : isNull,
          );
        await tester.pump(const Duration(seconds: 4));
        },
      );
    }

    testWidgets(
      '$route losing eligibility while dialog is open saves nothing',
      (tester) async {
        await open(tester, route);
        await select(
          tester,
          route == 'peers' ? 'hifz-competitor-target' : 'hifz-assistant-target',
          route == 'peers'
              ? 'Competitor One (@competitor-one)'
              : 'Assistant One (@assistant-one)',
        );
        if (route == 'peers') {
          db.documents['competitions/challenge']!['participants'] = [
            'student',
            'peer-b',
          ];
        } else {
          db.documents['users/student']!['assistants'] = ['assistant-b'];
        }
        await send(tester);
        expect(db.commits, isEmpty);
        expect(
          find.byKey(const ValueKey('hifz-submit-request')),
          findsOneWidget,
        );
        expect(find.textContaining('لم يعد'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 4));
      },
    );
  }

  test('service rejects crossed categories, self and two targets', () async {
    final service = CompetitionService(firestore: db);
    for (final targets in [
      {'route': 'peers', 'assistant': 'assistant-a'},
      {'route': 'assistants', 'peer': 'peer-a'},
      {'route': 'peers', 'peer': 'student'},
      {'route': 'peers', 'peer': 'peer-a', 'assistant': 'assistant-a'},
    ]) {
      await expectLater(
        service.requestSession(
          competitionId: 'challenge',
          studentId: 'student',
          startPage: 1,
          endPage: 5,
          verificationRoute: targets['route'],
          targetAssistantUid: targets['assistant'],
          targetPeerUid: targets['peer'],
        ),
        throwsA(anyOf(isA<ArgumentError>(), isA<StateError>())),
      );
    }
    expect(db.commits, isEmpty);
  });
}
