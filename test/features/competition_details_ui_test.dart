import 'package:alsheikh_app/core/theme/app_palette.dart';
import 'package:alsheikh_app/core/models/recitation_request.dart';
import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/ui/app_notice.dart';
import 'package:alsheikh_app/features/competitions/competition_details_screen.dart';
import 'package:alsheikh_app/features/competitions/competition_standings_source.dart';
import 'package:alsheikh_app/features/competitions/competitions_screen.dart';
import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/providers/auth_provider.dart';
import 'package:alsheikh_app/providers/competition_provider.dart';
import 'package:alsheikh_app/providers/app_config_provider.dart';
import 'package:alsheikh_app/providers/session_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/competition_ui_firestore.dart';
import 'competition_entry_ui_test.dart' show challenge;

class StubSessionProvider extends ChangeNotifier implements SessionProvider {
  @override
  bool get isInLiveSession => false;
  @override
  Stream<List<RecitationRequest>> openRecitationRequestsForStudent(String studentUid) => const Stream.empty();
  @override
  Stream<List<RecitationRequest>> upcomingScheduledSessionsForUser(String uid, {DateTime? from}) => const Stream.empty();

  String? activeTokenToReturn;
  Object? errorToThrow;
  int findActiveCalls = 0;

  @override
  Future<String?> findActiveRecitationRequest(String userId) async {
    findActiveCalls++;
    if (errorToThrow != null) throw errorToThrow!;
    return activeTokenToReturn;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class CompetitionUiAuth extends ChangeNotifier implements AuthProvider {
  @override
  AppUser get user => AppUser(
    uid: 'me',
    email: 'me@test.invalid',
    fullName: 'عبد الرحمن محمد',
    username: 'me',
    gender: 'male',
    role: UserRole.student,
    createdAt: DateTime(2026),
    scheduleCompleted: true,
  );
  @override
  bool get isAdmin => false;
  @override
  bool get isAssistant => false;
  @override
  bool get canCreateCompetitions => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class CompetitionUiProvider extends ChangeNotifier
    implements CompetitionProvider {
  @override
  List<Competition> get allCompetitions => [
    challenge('حفظ'),
    challenge('تلاوة', type: 'recitation'),
  ];
  @override
  List<Competition> get userCompetitions => allCompetitions;
  @override
  bool get isLoading => false;
  @override
  void init(String userId) {}

  @override
  void attachCatalog(
    String uid, {
    required List<String> assistantIds,
    required bool isAdmin,
  }) {}

  @override
  void detachCatalog() {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

CompetitionUiFirestore detailsDatabase({
  String type = 'hifz',
  bool renewing = false,
}) {
  final db = CompetitionUiFirestore();
  final competition = challenge('c', type: type);
  db.documents['competitions/c'] = {
    ...competition.toFirestore(),
    if (renewing) 'renewalState': {'phase': 'progress'},
  };
  db.documents['users/creator'] = {'fullName': 'معلم الحلقة'};
  db.documents['competitions/c/progress/me'] = {
    'rank': 137,
    'rankScore': 1,
    'completedCount': 4,
    'completedPages': [1, 2, 4, 5],
    'cycleId': 'c',
    'pageScores': {'1': 100, '2': 95, '4': 100, '5': 90},
  };
  for (int i = 1; i <= 55; i++) {
    db.documents['users/u$i'] = {'fullName': 'المتنافس $i'};
    db.documents['competitions/c/progress/u$i'] = {
      'rank': i,
      'rankScore': 140 - i,
      'completedCount': 5,
      'completedPages': [1, 2, 3, 4, 5],
      'cycleId': 'c',
    };
  }
  return db;
}

Widget detailsHarness(
  CompetitionUiFirestore db, {
  SessionProvider? sessionProvider,
  CompetitionProvider? competitionProvider,
}) => MultiProvider(
  providers: [
    ChangeNotifierProvider<AuthProvider>(create: (_) => CompetitionUiAuth()),
    ChangeNotifierProvider<SessionProvider>(
      create: (_) => sessionProvider ?? StubSessionProvider(),
    ),
    ChangeNotifierProvider<CompetitionProvider>(
      create: (_) => competitionProvider ?? CompetitionUiProvider(),
    ),
  ],
  child: MaterialApp(
    theme: ThemeData.dark(),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: CompetitionDetailsScreen(
        competitionId: 'c',
        firestore: db,
        rankResolver: (_) async =>
            db.documents['competitions/c/progress/me']?['rank'] as int?,
      ),
    ),
  ),
);

CompetitionUiFirestore standingsDatabase({String type = 'hifz'}) {
  final db = CompetitionUiFirestore();
  db.documents['competitions/c'] = {
    ...challenge('c', type: type).toFirestore(),
    'endPage': 20,
    'participants': ['leader', 'second', 'third', 'fourth', 'me'],
    'participantsCount': 5,
  };
  db.documents['competitions/c/progress/leader'] = {
    'rank': 1,
    'rankScore': 20,
    'completedCount': 5,
    'cycleId': 'c',
    'completedPages': [1, 2, 3, 4, 5],
    'qualitySessionCount': 1,
    'qualityScoreAccumulated': 99,
  };
  db.documents['competitions/c/progress/second'] = {
    'rank': 2,
    'rankScore': 15,
    'completedCount': 4,
    'cycleId': 'c',
    'completedPages': [1, 2, 3, 4],
  };
  db.documents['competitions/c/progress/third'] = {
    'rank': 3,
    'rankScore': 10,
    'completedCount': 3,
    'cycleId': 'c',
    'completedPages': [1, 2, 3],
  };
  db.documents['competitions/c/progress/fourth'] = {
    'rank': 4,
    'rankScore': 0,
    'completedCount': 0,
    'cycleId': 'c',
    'completedPages': <int>[],
  };
  db.documents['competitions/c/progress/me'] = {
    'rank': 5,
    'rankScore': 30,
    'completedCount': 10,
    'cycleId': 'c',
    'completedPages': List.generate(10, (index) => index + 1),
    'qualitySessionCount': 1,
    'qualityScoreAccumulated': 99,
  };
  return db;
}

void main() {
  tearDown(AppNotice.hide);

  testWidgets(
    'cycle renewal pauses the partial leaderboard with a clear message',
    (tester) async {
      final db = detailsDatabase(renewing: true);
      await tester.pumpWidget(detailsHarness(db));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.textContaining('يجري تجديد دورة المنافسة'), findsOneWidget);
      expect(
        db.calls.where(
          (call) => call.startsWith('query:competitions/c/progress'),
        ),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'browse opens the requested type without an automatic progress dialog',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>(
              create: (_) => CompetitionUiAuth(),
            ),
            ChangeNotifierProvider<CompetitionProvider>(
              create: (_) => CompetitionUiProvider(),
            ),
            ChangeNotifierProvider<AppConfigProvider>(
              create: (_) => AppConfigProvider(),
            ),
          ],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: CompetitionsScreen(initialType: 'recitation'),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('منافسة تلاوة'), findsOneWidget);
      expect(find.text('منافسة حفظ'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      await tester.tap(find.byKey(const ValueKey('competition-type-hifz')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('منافسة حفظ'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('competition-type-tadabbur')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final tadabburLabel = tester.widget<Text>(find.text('تدبر'));
      expect(tadabburLabel.style?.color, AppPalette.light.accent);
      expect(find.text('قريبًا'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test(
    'actual standings adapter reads at most fifty and uses a document cursor',
    () async {
      final db = detailsDatabase();
      final source = FirestoreCompetitionStandings(
        challenge('c'),
        firestore: db,
        rankResolver: (_) async => 137,
      );
      final first = await source.watchLeaders().first;
      expect(first.entries.length, 50);
      expect(first.entries.first.rank, 1);
      expect(first.entries.last.rank, 50);
      expect(first.hasMore, isTrue);
      final own = await source.watchUser('me').first;
      expect(own!.rank, 137);
      expect(own.completedPages, 4);
      final next = await source.loadMore(first.cursor!);
      expect(next.entries.map((e) => e.rank), [51, 52, 53, 54, 55, 56]);
      expect(next.hasMore, isFalse);
      expect(db.calls, contains('where:cycleId:null'));
      expect(db.calls, contains('limit:50'));
      expect(db.calls, contains('cursor:u50'));
      expect(db.calls, contains('watch:competitions/c/progress/me'));
    },
  );

  test(
    'standing names use only public profile usernames with safe fallback',
    () async {
      final db = detailsDatabase()
        ..documents['publicProfiles/leader'] = {'username': 'اسم عام'}
        ..documents['users/leader'] = {'fullName': 'اسم خاص مختلف'}
        ..documents['publicProfiles/missing-name'] = {'username': '   '};
      final source = FirestoreCompetitionStandings(
        challenge('c'),
        firestore: db,
      );

      expect(await source.userName('leader'), 'اسم عام');
      expect(await source.userName('missing'), 'متنافس');
      expect(await source.userName('missing-name'), 'متنافس');
      expect(db.calls.where((call) => call == 'get:users/leader'), isEmpty);
      expect(db.calls, contains('get:publicProfiles/leader'));
    },
  );

  test(
    'personal rank refreshes periodically while the card is subscribed',
    () async {
      final db = detailsDatabase();
      var rank = 4;
      var rankCalls = 0;
      final source = FirestoreCompetitionStandings(
        challenge('c'),
        firestore: db,
        rankResolver: (_) async {
          rankCalls++;
          return rank;
        },
        rankRefreshInterval: const Duration(milliseconds: 20),
      );
      final receivedRanks = <int?>[];
      final subscription = source
          .watchUser('me')
          .listen((standing) => receivedRanks.add(standing?.rank));

      await Future<void>.delayed(const Duration(milliseconds: 70));
      rank = 2;
      await Future<void>.delayed(const Duration(milliseconds: 70));
      await subscription.cancel();

      expect(rankCalls, greaterThanOrEqualTo(3));
      expect(receivedRanks, contains(4));
      expect(receivedRanks, contains(2));
    },
  );

  testWidgets('anonymous standings keep their name without a profile', (tester) async {
    const id = 'deleted-0123456789abcdef0123456789abcdef';
    final db = standingsDatabase();
    db.documents['competitions/c/progress/$id'] =
        db.documents.remove('competitions/c/progress/leader')!;
    db.documents['competitions/c']!['creatorId'] = id;
    await tester.pumpWidget(detailsHarness(db));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('standing-$id')), findsOneWidget);
    expect(find.textContaining('حساب محذوف'), findsWidgets);
    expect(db.calls, isNot(contains('get:publicProfiles/$id')));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'approved pages replace stale ranks in the list and the pinned row',
    (tester) async {
      final db = standingsDatabase();
      await tester.pumpWidget(detailsHarness(db));
      await tester.pumpAndSettle();

      void expectRank(String rowKey, String rank) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey(rowKey)),
            matching: find.text(rank),
          ),
          findsOneWidget,
        );
      }

      expectRank('my-competition-standing', '#1');
      expectRank('standing-me', '#1');
      expectRank('standing-leader', '#2');
    },
  );

  test(
    'current hifz ranks weight quality while recitation ranks do not',
    () async {
      for (final type in ['hifz', 'recitation']) {
        final db = standingsDatabase(type: type);
        db.documents['competitions/c/progress/me']!['qualityScoreAccumulated'] =
            45;
        db.documents['competitions/c/progress/me']!['rankScore'] =
            type == 'hifz' ? 45 : 30;
        db.documents['competitions/c/progress/leader']!['rankScore'] =
            type == 'hifz' ? 99 : 20;
        final source = FirestoreCompetitionStandings(
          Competition.fromFirestore('c', db.documents['competitions/c']!),
          firestore: db,
        );
        final page = await source.watchLeaders().first;
        expect(page.hasCalculatedRanks, isTrue);
        expect(page.entries.first.userId, type == 'hifz' ? 'leader' : 'me');
      }
    },
  );

  test(
    'unconfirmed and expired boards do not calculate a current rank',
    () async {
      for (final scenario in [
        'cached',
        'pending',
        'previous cycle',
        'expired',
      ]) {
        final db = standingsDatabase()
          ..fromCache = scenario == 'cached'
          ..hasPendingWrites = scenario == 'pending';
        if (scenario == 'previous cycle') {
          for (final path in db.documents.keys.where(
            (path) => path.startsWith('competitions/c/progress/'),
          )) {
            db.documents[path]!['cycleId'] = 'old';
          }
        }
        if (scenario == 'expired') {
          db.documents['competitions/c']!['endDate'] = DateTime.now().subtract(
            const Duration(hours: 1),
          );
        }
        final source = FirestoreCompetitionStandings(
          Competition.fromFirestore('c', db.documents['competitions/c']!),
          firestore: db,
        );
        final page = await source.watchLeaders().first;
        expect(page.hasCalculatedRanks, isFalse);
        if (scenario == 'previous cycle') {
          expect(page.entries, isEmpty);
        } else {
          expect(
            page.entries.firstWhere((entry) => entry.userId == 'me').rank,
            isNull,
          );
        }
      }
    },
  );

  test(
    'committed final boards keep their calculated ranks after expiry',
    () async {
      final db = standingsDatabase()
        ..documents['competitions/c']!['status'] = 'completed'
        ..documents['competitions/c']!['endDate'] = DateTime.now().subtract(
          const Duration(hours: 1),
        );
      final source = FirestoreCompetitionStandings(
        Competition.fromFirestore('c', db.documents['competitions/c']!),
        firestore: db,
      );

      final page = await source.watchLeaders().first;

      expect(page.hasCalculatedRanks, isTrue);
      expect(page.entries.first.userId, 'me');
      expect(page.entries.first.rank, 1);
    },
  );

  for (final type in ['hifz', 'recitation']) {
    testWidgets(
      'full $type screen keeps my rank and actions visible on a small phone',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final db = detailsDatabase(type: type);
        await tester.pumpWidget(detailsHarness(db));
        await tester.pumpAndSettle();
        expect(find.text('منافسة c'), findsOneWidget);
        expect(find.text('#137'), findsOneWidget);
        expect(find.text('4 صفحة معتمدة'), findsOneWidget);
        for (final label in ['حفظ', 'تلاوة', 'تدبر', 'حديث']) {
          expect(find.text(label), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        // Expanding metadata must keep ranking usable instead of overflowing.
        await tester.tap(find.byType(ExpansionTile));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(db.calls.where((call) => call.startsWith('getQuery:')), isEmpty);
      },
    );
  }

  testWidgets(
    'clicking recitation request reads pendingRecitationPages from progressDoc into dialog',
    (tester) async {
      final db = detailsDatabase(type: 'hifz');
      db.documents['users/me'] = {'assistants': []};
      // Student has completed page 1, and pages [2, 3, 4, 5] remain pending
      db.documents['competitions/c/progress/me'] = {
        'rank': 1,
        'completedPages': [1],
        'pendingRecitationPages': [2, 3, 4, 5],
        'cycleId': 'c',
      };
      final stubSession = StubSessionProvider();
      await tester.pumpWidget(detailsHarness(db, sessionProvider: stubSession));
      await tester.pumpAndSettle();

      // Tap 'طلب تسميع' button
      final requestButton = find.text('طلب تسميع');
      expect(requestButton, findsOneWidget);
      await tester.tap(requestButton);
      await tester.pumpAndSettle();

      // Verify that showHifzRequestDialog opened with re-recitation pages
      expect(find.text('إعادة تسميع:'), findsOneWidget);
      expect(find.text('2، 3، 4، 5'), findsOneWidget);
      expect(stubSession.findActiveCalls, 1);
    },
  );

  testWidgets(
    'error in findActiveRecitationRequest displays SnackBar and prevents dialog creation',
    (tester) async {
      final db = detailsDatabase(type: 'hifz');
      db.documents['users/me'] = {'assistants': []};
      db.documents['competitions/c/progress/me'] = {
        'rank': 1,
        'completedPages': [1],
        'pendingRecitationPages': [2, 3, 4, 5],
        'cycleId': 'c',
      };
      final stubSession = StubSessionProvider()
        ..errorToThrow = Exception('Active request network check failed');
      await tester.pumpWidget(detailsHarness(db, sessionProvider: stubSession));
      await tester.pumpAndSettle();

      // Tap 'طلب تسميع' button
      final requestButton = find.text('طلب تسميع');
      expect(requestButton, findsOneWidget);
      await tester.tap(requestButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // AppNotice renders the message in its root overlay, not a Scaffold SnackBar.
      expect(
        find.textContaining('حدث خطأ أثناء فحص الطلبات النشطة'),
        findsOneWidget,
      );
      // Dialog must NOT be opened
      expect(find.text('إعادة تسميع:'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'clicking recitation request when pendingRecitationPages is [] ignores old session and opens clean dialog',
    (tester) async {
      final db = detailsDatabase(type: 'hifz');
      db.documents['users/me'] = {'assistants': []};
      // Student has completed page 1, and pending list is explicitly empty []
      db.documents['competitions/c/progress/me'] = {
        'rank': 1,
        'completedPages': [1],
        'pendingRecitationPages': <int>[],
        'cycleId': 'c',
      };
      // Old session exists in same cycle with unaccredited pages 2..5
      db.documents['competitions/c/sessions/old_session'] = {
        'studentId': 'me',
        'status': 'completed',
        'cycleId': 'c',
        'startPage': 1,
        'endPage': 5,
        'requiredPages': [1, 2, 3, 4, 5],
        'completedPages': [1],
        'endedAt': DateTime.now().toIso8601String(),
      };

      final stubSession = StubSessionProvider();
      await tester.pumpWidget(detailsHarness(db, sessionProvider: stubSession));
      await tester.pumpAndSettle();

      final requestButton = find.text('طلب تسميع');
      expect(requestButton, findsOneWidget);
      await tester.tap(requestButton);
      await tester.pumpAndSettle();

      // Must open dialog without re-recitation header because pending list is []
      expect(find.text('طلب تسميع'), findsWidgets);
      expect(find.text('إعادة تسميع:'), findsNothing);
    },
  );

  testWidgets(
    'clicking recitation request when legacy progress doc has session from previous cycle ignores old cycle session',
    (tester) async {
      final db = detailsDatabase(type: 'hifz');
      db.documents['users/me'] = {'assistants': []};
      // Competition is on cycle 'cycle-2'
      db.documents['competitions/c']!['cycleId'] = 'cycle-2';
      // Legacy progress doc has cycle-2 and lacks pendingRecitationPages field entirely
      db.documents['competitions/c/progress/me'] = {
        'rank': 1,
        'completedPages': <int>[],
        'cycleId': 'cycle-2',
      };
      // Old session is from previous cycle 'cycle-1'
      db.documents['competitions/c/sessions/old_cycle_session'] = {
        'studentId': 'me',
        'status': 'completed',
        'cycleId': 'cycle-1',
        'startPage': 1,
        'endPage': 5,
        'requiredPages': [1, 2, 3, 4, 5],
        'completedPages': [1],
        'endedAt': DateTime.now().toIso8601String(),
      };

      final stubSession = StubSessionProvider();
      await tester.pumpWidget(detailsHarness(db, sessionProvider: stubSession));
      await tester.pumpAndSettle();

      final requestButton = find.text('طلب تسميع');
      expect(requestButton, findsOneWidget);
      await tester.tap(requestButton);
      await tester.pumpAndSettle();

      // Must NOT pull pages from previous cycle session
      expect(find.text('طلب تسميع'), findsWidgets);
      expect(find.text('إعادة تسميع:'), findsNothing);
    },
  );

  testWidgets(
    'details header shows the time window and my own progress for a member',
    (tester) async {
      final db = detailsDatabase();
      await tester.pumpWidget(detailsHarness(db));
      await tester.pumpAndSettle();

      final timeBar = find.byKey(const ValueKey('competition-time-progress'));
      final pagesBar = find.byKey(const ValueKey('competition-pages-progress'));
      expect(timeBar, findsOneWidget);
      expect(pagesBar, findsOneWidget);
      // Order on screen: title, counts line, time bar, then my progress bar.
      final titleBottom = tester.getBottomLeft(find.text('من صفحة 1 إلى 5')).dy;
      final countsBottom = tester
          .getBottomLeft(find.textContaining('متنافس · نشط'))
          .dy;
      expect(countsBottom, greaterThan(titleBottom));
      expect(tester.getTopLeft(timeBar).dy, greaterThan(countsBottom));
      expect(
        tester.getTopLeft(pagesBar).dy,
        greaterThan(tester.getBottomLeft(timeBar).dy),
      );
      // The fixture runs from one day ago to seven days ahead: 1 of 8 days.
      expect(
        find.descendant(of: timeBar, matching: find.text('باقي 7 أيام')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: timeBar, matching: find.text('12%')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: pagesBar, matching: find.text('أنجزت 4 من 5 صفحة')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: pagesBar, matching: find.text('80.0%')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'details header hides my progress for non-members and during renewal',
    (tester) async {
      final outsider = detailsDatabase();
      outsider.documents['competitions/c']!['participants'] = <String>[];
      await tester.pumpWidget(detailsHarness(outsider));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.byKey(const ValueKey('competition-time-progress')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('competition-pages-progress')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());

      // Renewal shows an endless spinner, so pumpAndSettle would never return.
      final renewing = detailsDatabase(renewing: true);
      await tester.pumpWidget(detailsHarness(renewing));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.textContaining('يجري تجديد دورة المنافسة'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('competition-time-progress')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('competition-pages-progress')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('details header states the upcoming and the ended time windows', (
    tester,
  ) async {
    final now = DateTime.now();
    final timeBar = find.byKey(const ValueKey('competition-time-progress'));

    final upcoming = detailsDatabase();
    upcoming.documents['competitions/c']!['startDate'] = now.add(
      const Duration(days: 3),
    );
    upcoming.documents['competitions/c']!['endDate'] = now.add(
      const Duration(days: 10),
    );
    await tester.pumpWidget(detailsHarness(upcoming));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: timeBar, matching: find.text('تبدأ بعد 3 أيام')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: timeBar, matching: find.text('0%')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());

    final ended = detailsDatabase();
    ended.documents['competitions/c']!['startDate'] = now.subtract(
      const Duration(days: 8),
    );
    ended.documents['competitions/c']!['endDate'] = now.subtract(
      const Duration(days: 1),
    );
    await tester.pumpWidget(detailsHarness(ended));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: timeBar, matching: find.text('انتهت')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: timeBar, matching: find.text('100%')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  group('sessions tab (B2-12)', () {
    void addSession(
      CompetitionUiFirestore db,
      String id, {
      required String studentId,
      String status = 'pending',
    }) {
      db.documents['competitions/c/sessions/$id'] = {
        'studentId': studentId,
        'status': status,
        'verificationRoute': 'peers',
        'cycleId': 'c',
        'startPage': 1,
        'endPage': 1,
        'requiredPages': [1],
      };
    }

    Future<void> openSessionsTab(WidgetTester tester) async {
      await tester.tap(find.text('طلبات التسميع'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'listens once with a limit and fetches each student profile once',
      (tester) async {
        final db = detailsDatabase(type: 'hifz');
        db.documents['publicProfiles/student1'] = {'fullName': 'الطالب الأول'};
        db.documents['users/student1'] = {'assistants': <String>[]};
        addSession(db, 's1', studentId: 'student1');
        addSession(db, 's2', studentId: 'student1');
        addSession(db, 's3', studentId: 'student1', status: 'completed');

        await tester.pumpWidget(detailsHarness(db));
        await tester.pumpAndSettle();
        await openSessionsTab(tester);

        expect(find.text('طلب من: الطالب الأول'), findsNWidgets(2));

        // Leave the tab and come back: the same query is listened to again,
        // not rebuilt, and the profile is not fetched again.
        await tester.tap(find.text('الترتيب'));
        await tester.pumpAndSettle();
        await openSessionsTab(tester);
        expect(find.text('طلب من: الطالب الأول'), findsNWidgets(2));

        final sessionQueries = db.calls
            .where((c) => c == 'query:competitions/c/sessions')
            .length;
        expect(sessionQueries, 1);
        expect(db.calls, contains('whereIn:status:pending,active'));
        expect(
          db.calls,
          contains('limit:${CompetitionDetailsScreen.sessionsPageSize}'),
        );
        expect(
          db.calls.where((c) => c == 'get:publicProfiles/student1').length,
          1,
        );
        expect(db.calls.where((c) => c == 'get:users/student1').length, 1);
        expect(find.text('عرض المزيد من الطلبات'), findsNothing);
      },
    );

    testWidgets(
      'a failed sessions listener shows an error, not an empty list',
      (tester) async {
        final db = detailsDatabase(type: 'hifz');
        db.queryErrors['competitions/c/sessions'] = Exception(
          'permission-denied',
        );
        await tester.pumpWidget(detailsHarness(db));
        await tester.pumpAndSettle();
        await openSessionsTab(tester);

        expect(
          find.byKey(const ValueKey('competition-sessions-error')),
          findsOneWidget,
        );
        expect(
          find.text('لا توجد طلبات تسميع أو جلسات نشطة حالياً في هذه المنافسة'),
          findsNothing,
        );
      },
    );

    testWidgets('a full page offers more and raises the limit', (tester) async {
      final db = detailsDatabase(type: 'hifz');
      const pageSize = CompetitionDetailsScreen.sessionsPageSize;
      for (var i = 0; i < pageSize + 1; i++) {
        db.documents['publicProfiles/s$i'] = {'fullName': 'طالب $i'};
        addSession(db, 'r$i', studentId: 's$i');
      }
      await tester.pumpWidget(detailsHarness(db));
      await tester.pumpAndSettle();
      await openSessionsTab(tester);

      final more = find.text('عرض المزيد من الطلبات');
      await tester.scrollUntilVisible(
        more,
        300,
        scrollable: find
            .ancestor(
              of: find.textContaining('طلب من:').first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(more);
      await tester.pumpAndSettle();

      expect(db.calls, contains('limit:${pageSize * 2}'));
      expect(find.text('عرض المزيد من الطلبات'), findsNothing);
    });
  });

  group('session boards (B2-13)', () {
    CompetitionUiFirestore boardsDatabase() {
      final db = CompetitionUiFirestore();
      for (var page = 1; page <= 40; page++) {
        db.documents['boards/b$page'] = {
          'pageNumber': page,
          'boardId': page,
          'title': 'لوح $page',
        };
      }
      return db;
    }

    test('reads only the requested pages, in page order', () async {
      final db = boardsDatabase();
      final boards = await loadSessionBoards(
        db,
        startPage: 1,
        endPage: 20,
        requiredPages: [12, 3, 1, 3, 25],
      );
      expect(boards.map((b) => b.pageNumber), [1, 3, 12]);
      expect(db.calls, ['whereIn:pageNumber:1,3,12', 'getQuery:boards']);
    });

    test('splits more than 10 requested pages into whereIn chunks', () async {
      final db = boardsDatabase();
      final pages = List.generate(15, (i) => 30 - i);
      final boards = await loadSessionBoards(
        db,
        startPage: 1,
        endPage: 40,
        requiredPages: pages,
      );
      expect(boards.map((b) => b.pageNumber), List.generate(15, (i) => 16 + i));
      expect(db.calls.where((c) => c == 'getQuery:boards').length, 2);
      expect(
        db.calls,
        contains('whereIn:pageNumber:16,17,18,19,20,21,22,23,24,25'),
      );
      expect(db.calls, contains('whereIn:pageNumber:26,27,28,29,30'));
    });

    test('requested pages outside the session range read nothing', () async {
      final db = boardsDatabase();
      final boards = await loadSessionBoards(
        db,
        startPage: 5,
        endPage: 6,
        requiredPages: [1, 9],
      );
      expect(boards, isEmpty);
      expect(db.calls, isEmpty);
    });
  });
}
