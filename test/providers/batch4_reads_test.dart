import 'dart:async';
import 'dart:io';

import 'package:alsheikh_app/core/models/board_category.dart';
import 'package:alsheikh_app/core/utils/plan_board_navigation.dart';
import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:alsheikh_app/core/offline/offline.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:alsheikh_app/core/services/notification_service.dart';
import 'package:alsheikh_app/core/services/study_plan_progress_calculator.dart';
import 'package:alsheikh_app/features/sessions/session_boards.dart';
import 'package:alsheikh_app/core/models/recitation_request.dart';
import 'package:alsheikh_app/features/notifications/notifications_screen.dart';
import 'package:alsheikh_app/providers/evaluation_provider.dart';
import 'package:alsheikh_app/providers/notification_provider.dart';
import 'package:alsheikh_app/providers/study_plan_provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../support/competition_ui_firestore.dart';

class _MadePlan extends Fake implements StudyPlan {
  @override
  String get id => 'p';
  @override
  String get studentUid => 's';
  @override
  String get planType => 'memorization';
}

class _FailingPlans extends FirestoreService {
  _FailingPlans(CompetitionUiFirestore store) : super(firestore: store);
  bool fail = true;

  @override
  Future<void> deactivateStudyPlan(String planId) async {}

  @override
  Future<StudyPlan?> getStudyPlan(
    String studentUid, {
    String planType = 'memorization',
    bool recalculateProgress = true,
    StudyPlanEvaluations? evaluations,
    bool Function()? canWriteProgress,
  }) async => fail ? throw StateError('offline') : null;
}

class _Inbox extends FirestoreService {
  _Inbox(this.store) : super(firestore: store);
  final CompetitionUiFirestore store;
  final checked = <String>[];
  Completer<bool>? blocked;

  @override
  Future<bool> isSessionStale(String refId) async {
    checked.add(refId);
    return blocked?.future ?? Future.value(refId == '104');
  }

  @override
  Future<void> deleteNotification(String notificationId) async {
    store.documents.remove('notifications/$notificationId');
  }
}

void main() {
  late CompetitionUiFirestore db;
  setUp(() => db = CompetitionUiFirestore());

  group('inbox', () {
    late _Inbox service;
    late NotificationProvider provider;
    setUp(() {
      for (var i = 0; i < 106; i++) {
        db.documents['notifications/$i'] = {
          'recipientUid': i == 105 ? 'other' : 's',
          'createdAt': Timestamp(i, 0),
          'status': 'unread',
          'type': 'sessionRequest',
          'referenceId': '$i',
        };
      }
      service = _Inbox(db);
      provider = NotificationProvider(
        firestoreService: service,
        notificationService: NotificationService.forTesting(db),
      )..initialize('s');
      addTearDown(provider.dispose);
    });

    test(
      'each opening rechecks the visible 50 without overlapping',
      () async {
        await Future<void>.delayed(Duration.zero);
        expect(provider.notifications, hasLength(50));
        expect(provider.notifications.first.id, '104');
        expect(provider.notifications.last.id, '55');
        expect(provider.unreadCount, 100);
        expect(
          db.calls,
          containsAll(['orderBy:createdAt', 'limit:50', 'limit:100']),
        );
        expect(service.checked, isEmpty);
        final newest = [for (var i = 104; i >= 55; i--) '$i'];
        service.blocked = Completer<bool>();
        provider.onInboxOpened();
        provider.onInboxOpened();
        expect(service.checked, ['104']);
        service.blocked!.complete(false);
        await Future<void>.delayed(Duration.zero);
        expect(service.checked, [...newest, ...newest]);
        expect(db.documents.containsKey('notifications/104'), isTrue);
        service.blocked = null;
        provider.onInboxOpened();
        await Future<void>.delayed(Duration.zero);
        expect(service.checked, [...newest, ...newest, ...newest]);
        expect(db.documents.containsKey('notifications/104'), isFalse);
      },
    );

    test(
      'early open waits for inbox, reset cancels stale deletion',
      () async {
        service.blocked = Completer<bool>();
        provider.onInboxOpened();
        await Future<void>.delayed(Duration.zero);
        expect(service.checked, ['104']);
        final reset = provider.reset();
        service.blocked!.complete(true);
        await reset;
        expect(db.documents.containsKey('notifications/104'), isTrue);
        service.blocked = null;
        provider.initialize('s');
        provider.onInboxOpened();
        await Future<void>.delayed(Duration.zero);
        expect(service.checked.where((id) => id == '104'), hasLength(2));
        expect(db.documents.containsKey('notifications/104'), isFalse);
      },
    );
  });

  test(
    'competition pages are unique, sparse, range clipped and sorted',
    () async {
      for (var i = 1; i <= 30; i++) {
        db.documents['boards/$i'] = {'pageNumber': i};
      }
      final pages = [for (var i = 30; i > 0; i -= 2) i, 8];
      final boards = await competitionSessionBoards(db, 4, 26, pages);
      expect(boards.map((b) => b.pageNumber), [
        for (var i = 4; i <= 26; i += 2) i,
      ]);
      expect(db.calls.where((c) => c == 'getQuery:boards'), hasLength(2));
      expect(await competitionSessionBoards(db, 4, 26, []), isEmpty);
    },
  );

  test('a failed plan load is never taken for a missing plan', () async {
    final service = _FailingPlans(db);
    final provider = StudyPlanProvider(firestoreService: service);
    addTearDown(provider.dispose);
    await provider.loadStudyPlan('s');
    expect(provider.hasLoadedPlansFor('s'), isFalse);
    service.fail = false;
    // Clears the error without loading the visible plans.
    await provider.loadPlanForScheduling('s', planType: 'memorization');
    expect(provider.error, isNull);
    expect(provider.hasLoadedPlansFor('s'), isFalse);
    await provider.loadStudyPlan('s');
    expect(provider.hasLoadedPlansFor('s'), isTrue);
    expect(provider.hasLoadedPlansFor('other'), isFalse);
    await provider.reset();
    expect(provider.hasLoadedPlansFor('s'), isFalse);
  });

  test('a plan made after a failed load can still be cancelled', () async {
    final provider = StudyPlanProvider(firestoreService: _FailingPlans(db));
    addTearDown(provider.dispose);
    await provider.loadStudyPlan('s');
    // What a successful creation leaves behind.
    provider.applyProgressSnapshot(_MadePlan());
    expect(provider.hasLoadedPlansFor('s'), isFalse);
    expect(await provider.deactivateCurrentPlan(), isTrue);
    expect(provider.currentPlan, isNull);
    expect(provider.hasLoadedPlansFor('s'), isTrue);
    await provider.reset();
    expect(provider.hasLoadedPlansFor('s'), isFalse);
  });

  group('plan reads', () {
    late StudyPlanProvider provider;
    late FirestoreService service;
    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('plan-reads-');
      Hive.init(dir.path);
      for (final name in [
        HiveBoxes.boardParts,
        HiveBoxes.evaluations,
        HiveBoxes.mistakes,
      ]) {
        await Hive.openBox<Map>(name);
      }
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      db.documents['metadata/boards_catalog'] = {'epoch': 1};
      for (var i = 1; i <= 4; i++) {
        db.documents['boards/b$i'] = {'boardId': i, 'partId': i == 4 ? 2 : 1};
      }
      service = FirestoreService(firestore: db);
      provider = StudyPlanProvider(firestoreService: service);
      addTearDown(provider.dispose);
    });

    test(
      'accepted session keeps sparse composite keys in request order',
      () async {
        db.documents['boards/other'] = {'partId': 2, 'boardId': 1};
        Future<List<String?>> ids() async => (await loadRequestedSessionBoards([
          RequestSegment(partId: 2, boardIds: [1]),
          RequestSegment(partId: 1, boardIds: [3], reviewBoardIds: [1]),
        ], service: service)).boards.map((board) => board.id).toList();
        expect(await ids(), ['other', 'b3', 'b1']);
        db.calls.clear();
        expect(await ids(), ['other', 'b3', 'b1']);
        expect(db.calls, isEmpty);
      },
    );

    test(
      'segment order, categories and manual extras survive a round trip',
      () async {
        final segments = [
          RequestSegment(partId: 2, boardIds: [], nearReviewBoardIds: [4]),
          RequestSegment(
            partId: 1,
            boardIds: [3],
            reviewBoardIds: [1],
            reinforcementBoardIds: [2],
            extraReviewBoardIds: [5],
          ),
          RequestSegment(
            partId: 1,
            boardIds: [],
            extraNewBoardIds: [7],
            extraReadingBoardIds: [6],
            extraReviewBoardIds: [5],
          ),
        ];
        for (final id in [5, 6, 7]) {
          db.documents['boards/b$id'] = {'boardId': id, 'partId': 1};
        }
        final pages = await loadRequestedSessionBoards(
          segments.map((s) => RequestSegment.fromMap(s.toMap())).toList(),
          service: service,
        );
        expect(pages.boards.map((b) => b.boardId), [4, 3, 1, 2, 5, 7, 6]);
        expect(pages.categories, {
          '2-4': BoardCategory.nearReview,
          '1-3': BoardCategory.newMemorization,
          '1-1': BoardCategory.review,
          '1-2': BoardCategory.reinforcement,
          '1-5': BoardCategory.review,
          '1-7': BoardCategory.newMemorization,
          '1-6': BoardCategory.newMemorization,
        });
        for (final entry in pages.boards.asMap().entries) {
          expect(
            nextManualBoardIndex(
              mushafBoards: pages.boards,
              currentBoard: entry.value,
            ),
            entry.key == 6 ? null : entry.key + 1,
          );
        }
      },
    );

    test('empty and partially unresolved requests fail closed', () async {
      for (final ids in [
        <int>[],
        [2, 99],
      ]) {
        await expectLater(
          loadRequestedSessionBoards([
            RequestSegment(partId: 1, boardIds: ids),
          ], service: service),
          throwsStateError,
        );
      }
    });

    test('result uses only saved start and end timestamps', () {
      final data = {'startedAt': Timestamp(100, 900000000)};
      expect(savedSessionSeconds(data), isNull);
      data['endedAt'] = Timestamp(111, 100000000);
      expect(savedSessionSeconds(data), 10);
    });

    test(
      'memorization reuses only the subscribed student?s approvals',
      () async {
        StudyPlan plan(String uid) => StudyPlan(
          id: 'p',
          studentUid: uid,
          createdAt: DateTime.utc(2024),
          calendarTimeZoneId: 'UTC',
          positions: [
            MemorizationPosition(
              id: 'a',
              partId: 1,
              startBoardId: 1,
              perfectBoardsCount: 1,
            ),
          ],
        );
        db.documents['studyPlans/p'] = plan('s').toMap();
        db.documents['students/s/evaluations/b1'] = {'status': 'perfect'};
        final current = (await provider.loadStudyPlan('s'))!;
        db.calls.clear();
        final own = await provider.getNextBoardForPlan(
          studentUid: 's',
          plan: current,
        );
        expect(own?.id, 'b2');
        expect(db.calls, isEmpty);
        final other = await provider.getNextBoardForPlan(
          studentUid: 'other',
          plan: plan('other'),
        );
        expect(other?.id, 'b1');
        expect(db.calls, contains('getQuery:students/other/evaluations'));
        expect(db.calls, isNot(contains('getQuery:sessions')));
      },
    );

    for (final route in [false, true]) {
      test(
        'reading route=$route refreshes sessions and reuses boards and evaluations',
        () async {
          StudyPlan plan(String id) => StudyPlan(
            id: id,
            studentUid: 's',
            planType: 'reading',
            createdAt: DateTime.utc(2024),
            calendarTimeZoneId: 'UTC',
            targetParts: route ? [1, 2] : [],
            positions: [
              MemorizationPosition(
                id: 'a',
                partId: 1,
                startBoardId: 1,
                readBoardsCount: 2,
                schedule: [],
              ),
            ],
          );
          final date = Timestamp.fromDate(DateTime.utc(2025));
          db.documents['studyPlans/p'] = plan('p').toMap();
          db.documents['students/s/evaluations/b1'] = {
            'readCount': 1,
            'lastReadAt': date,
          };
          db.documents['sessions/one'] = {
            'studentUid': 's',
            'status': 'completed',
            'endedAt': date,
            'completedBoardDocIds': ['b2'],
          };
          await provider.loadStudyPlan('s');
          final current = provider.readingPlan!;
          expect(provider.liveEvaluationsFor('other'), isNull);
          db.calls.clear();
          Future<String?> next(StudyPlan p, {bool fresh = false}) async =>
              (await provider.getNextBoardForPlan(
                studentUid: 's',
                plan: p,
                serverFresh: fresh,
              ))?.id;
          expect(await next(current), 'b3');
          // Another device completes a session without a local write.
          db.documents['sessions/two'] = {
            ...db.documents['sessions/one']!,
            'completedBoardDocIds': ['b3'],
          };
          final today = await provider.getTodayScheduledBoards(
            studentUid: 's',
            plan: current,
          );
          expect(today.completedReadingBoardIdsByPart[1], {1, 2, 3});
          expect(db.calls.where((c) => c.startsWith('getQuery:')), [
            'getQuery:sessions',
            'getQuery:sessions',
          ]);
          db.documents.remove('sessions/two');

          // Simulate a completed save before the next listener callback.
          db.documents['students/s/evaluations/b3'] = {
            'readCount': 1,
            'lastReadAt': date,
          };
          FirestoreService.evaluationRevision++;
          expect(await next(current), route ? 'b4' : null);
          expect(db.calls, contains('getQuery:students/s/evaluations'));
          db.calls.clear();
          await next(plan('other'));
          expect(
            db.calls,
            containsAll([
              'getQuery:students/s/evaluations',
              'getQuery:sessions',
            ]),
          );
          db.calls.clear();
          await next(current, fresh: true);
          expect(
            db.calls,
            containsAll([
              'getQuery:boards',
              'getQuery:students/s/evaluations',
              'getQuery:sessions',
            ]),
          );
          await provider.reset();
          expect(provider.liveEvaluationsFor('s'), isNull);
        },
      );
    }

    test(
      'dashboard shares one snapshot across summaries and mistakes',
      () async {
        await provider.loadStudyPlan('s');
        final dashboard = EvaluationProvider(
          firestoreService: service,
          isOnline: () => true,
          currentAccountUid: () => null,
          accountChanges: const Stream.empty(),
          connectivityChanges: const Stream.empty(),
        );
        addTearDown(dashboard.dispose);
        for (final uid in ['s', 'other']) {
          db.calls.clear();
          var snapshot = provider.liveEvaluationsFor(uid);
          await dashboard.loadAllEvaluations(
            uid,
            live: snapshot,
            onSnapshot: (s) => snapshot = s,
          );
          expect(snapshot, isNotNull);
          await dashboard.loadAllMistakes(uid, evaluations: snapshot);
          expect(
            db.calls.where((c) => c == 'getQuery:students/$uid/evaluations'),
            hasLength(uid == 's' ? 0 : 1),
          );
        }
      },
    );
  });
}
