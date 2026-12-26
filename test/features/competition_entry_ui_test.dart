import 'dart:async';
import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/features/competitions/competition_standings_source.dart';
import 'package:alsheikh_app/features/competitions/competitions_screen.dart';
import 'package:alsheikh_app/features/competitions/widgets/competition_intent_section.dart';
import 'package:alsheikh_app/features/competitions/widgets/competition_leaderboard.dart';
import 'package:alsheikh_app/features/competitions/widgets/competition_type_tabs.dart';
import 'package:alsheikh_app/features/mushaf/widgets/hamburger_menu.dart';
import 'package:alsheikh_app/features/mushaf/widgets/mode_selector_dialog.dart';
import 'package:alsheikh_app/providers/app_config_provider.dart';
import 'package:alsheikh_app/providers/auth_provider.dart' as app_auth;
import 'package:alsheikh_app/providers/competition_provider.dart';
import 'package:alsheikh_app/providers/user_routines_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class StandingsStub implements CompetitionStandingsSource {
  final leaders = StreamController<CompetitionStandingsPage>.broadcast();
  final firstPlace = StreamController<CompetitionStanding?>.broadcast();
  final me = StreamController<CompetitionStanding?>.broadcast();
  final List<String> watchedUsers = [];
  final List<bool> watchedUsersWithPeriodicRankRefresh = [];
  int watchedLeaderboards = 0;
  int watchedFirstPlaces = 0;
  final List<Object> cursors = [];
  CompetitionStandingsPage next = const CompetitionStandingsPage([]);
  Object? error;
  @override
  Stream<CompetitionStandingsPage> watchLeaders() {
    watchedLeaderboards++;
    return leaders.stream;
  }

  @override
  Stream<CompetitionStanding?> watchFirstPlace() {
    watchedFirstPlaces++;
    return firstPlace.stream;
  }

  @override
  Stream<CompetitionStanding?> watchUser(
    String uid, {
    bool refreshRankPeriodically = true,
  }) {
    watchedUsers.add(uid);
    watchedUsersWithPeriodicRankRefresh.add(refreshRankPeriodically);
    return me.stream;
  }

  @override
  Future<CompetitionStandingsPage> loadMore(Object cursor) async {
    cursors.add(cursor);
    if (error != null) throw error!;
    return next;
  }

  @override
  Future<String> userName(String uid) async => 'اسم $uid';
  Future<void> close() async {
    await leaders.close();
    await firstPlace.close();
    await me.close();
  }
}

Competition challenge(
  String id, {
  String type = 'hifz',
  bool joined = true,
  bool expired = false,
  String? cycle,
  int endPage = 5,
  int? eligiblePagesCount,
}) => Competition(
  id: id,
  title: 'تحدي $id',
  creatorId: 'creator',
  type: type,
  verificationType: 'peers',
  startPage: 1,
  endPage: endPage,
  startDate: DateTime.now().subtract(const Duration(days: 1)),
  endDate: DateTime.now().add(Duration(days: expired ? -1 : 7)),
  participants: joined ? ['me'] : [],
  participantsCount: 300,
  cycleId: cycle,
  tadabburEligiblePagesCount: eligiblePagesCount,
);

Widget harness(Widget child) => MaterialApp(
  theme: ThemeData.dark(),
  home: Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(body: child),
  ),
);

void phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test('Tadabbur standing percentage uses frozen manifest count', () {
    final competition = challenge(
      'tadabbur-percent',
      type: 'tadabbur',
      cycle: 'tadabbur-cycle',
      endPage: 604,
      eligiblePagesCount: 2,
    );
    final standing = CompetitionStanding.fromData(competition, 'member', {
      'cycleId': 'tadabbur-cycle',
      'completedPages': [3],
    });

    expect(standing?.completedPages, 1);
    expect(standing?.percent, 50);
  });

  testWidgets(
    'membership and details have separate actions; browse retains type',
    (tester) async {
      final source = StandingsStub();
      addTearDown(source.close);
      final opened = <String>[];
      final details = <String>[];
      final browsed = <String>[];
      await tester.pumpWidget(
        harness(
          SingleChildScrollView(
            child: CompetitionIntentSection(
              competitions: [
                challenge('حفظ أ'),
                challenge('حفظ ب'),
                challenge('تلاوة أ', type: 'recitation'),
                challenge(
                  'تدبر أ',
                  type: 'tadabbur',
                  endPage: 604,
                  eligiblePagesCount: 2,
                ),
                challenge('منته', expired: true),
                challenge('غير مشترك', joined: false),
              ],
              userId: 'me',
              sourceFor: (_) => source,
              onOpen: (c) => opened.add(c.id),
              onDetails: (c) => details.add(c.id),
              onBrowse: browsed.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      source.me.add(const CompetitionStanding(userId: 'me', rank: 137));
      await tester.pumpAndSettle();
      expect(find.textContaining('ترتيبك 137/300 متنافسون'), findsNWidgets(4));
      expect(find.text('منافسة حفظ أ'), findsOneWidget);
      expect(find.text('تحدي حفظ أ'), findsNothing);
      expect(find.text('تحدي منته'), findsNothing);
      expect(find.text('تحدي غير مشترك'), findsNothing);
      expect(find.text('منافسات الحفظ'), findsOneWidget);
      expect(find.text('منافسات التلاوة'), findsOneWidget);
      expect(find.text('منافسات التدبر'), findsOneWidget);
      expect(find.text('منافساتك النشطة'), findsOneWidget);
      for (final id in ['حفظ أ', 'حفظ ب', 'تلاوة أ', 'تدبر أ']) {
        final card = find.byKey(ValueKey('open-competition-$id'));
        final detailsButton = find.byKey(ValueKey('competition-details-$id'));
        await tester.ensureVisible(card);
        await tester.tap(card);
        await tester.ensureVisible(detailsButton);
        await tester.tap(detailsButton);
      }
      await tester.ensureVisible(find.byKey(const ValueKey('browse-hifz')));
      await tester.tap(find.byKey(const ValueKey('browse-hifz')));
      await tester.tap(find.byKey(const ValueKey('browse-recitation')));
      await tester.ensureVisible(find.byKey(const ValueKey('browse-tadabbur')));
      await tester.tap(find.byKey(const ValueKey('browse-tadabbur')));
      expect(opened, ['حفظ أ', 'حفظ ب', 'تلاوة أ', 'تدبر أ']);
      expect(details, ['حفظ أ', 'حفظ ب', 'تلاوة أ', 'تدبر أ']);
      expect(browsed, ['hifz', 'recitation', 'tadabbur']);
    },
  );

  testWidgets('intent loads standings for at most ten visible memberships', (
    tester,
  ) async {
    final source = StandingsStub();
    addTearDown(source.close);
    await tester.pumpWidget(
      harness(
        SingleChildScrollView(
          child: CompetitionIntentSection(
            competitions: List.generate(200, (i) => challenge('c$i')),
            userId: 'me',
            sourceFor: (_) => source,
            onOpen: (_) {},
            onDetails: (_) {},
            onBrowse: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(source.watchedUsers.length, 10);
    // B2-14: sheet cards load their rank on open and do not poll it.
    expect(source.watchedUsersWithPeriodicRankRefresh, everyElement(isFalse));
    expect(source.watchedLeaderboards, 0);
    expect(source.watchedFirstPlaces, 10);
    expect(find.byType(ListTile), findsNWidgets(13));

    await tester.ensureVisible(find.text('عرض المزيد من منافساتك'));
    await tester.tap(find.text('عرض المزيد من منافساتك'));
    await tester.pumpAndSettle();
    expect(source.watchedUsers.length, 20);
    expect(
      source.watchedUsersWithPeriodicRankRefresh,
      List<bool>.filled(20, false),
    );
    expect(source.watchedFirstPlaces, 20);
  });

  testWidgets('opted-in periodic rank refresh stays capped at ten cards', (
    tester,
  ) async {
    final source = StandingsStub();
    addTearDown(source.close);
    await tester.pumpWidget(
      harness(
        SingleChildScrollView(
          child: CompetitionIntentSection(
            competitions: List.generate(200, (i) => challenge('c$i')),
            userId: 'me',
            sourceFor: (_) => source,
            refreshRankPeriodically: true,
            onOpen: (_) {},
            onDetails: (_) {},
            onBrowse: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('عرض المزيد من منافساتك'));
    await tester.tap(find.text('عرض المزيد من منافساتك'));
    await tester.pumpAndSettle();
    expect(source.watchedUsersWithPeriodicRankRefresh, [
      ...List<bool>.filled(10, true),
      ...List<bool>.filled(10, false),
    ]);
  });

  testWidgets(
    'intent recreates a standing source after its card leaves and re-enters',
    (tester) async {
      final sourcesByCompetition = <String, List<StandingsStub>>{};
      addTearDown(() async {
        for (final source in sourcesByCompetition.values.expand(
          (items) => items,
        )) {
          await source.close();
        }
      });

      Widget section(List<Competition> competitions) => harness(
        SingleChildScrollView(
          child: CompetitionIntentSection(
            competitions: competitions,
            userId: 'me',
            sourceFor: (competition) {
              final source = StandingsStub();
              sourcesByCompetition
                  .putIfAbsent(competition.id, () => [])
                  .add(source);
              return source;
            },
            onOpen: (_) {},
            onDetails: (_) {},
            onBrowse: (_) {},
          ),
        ),
      );

      final competitions = List.generate(
        10,
        (index) => challenge('item-$index'),
      );
      await tester.pumpWidget(section(competitions));
      await tester.pumpAndSettle();
      expect(sourcesByCompetition['item-9'], hasLength(1));
      expect(sourcesByCompetition['item-9']!.single.me.hasListener, isTrue);

      await tester.pumpWidget(
        section(
          competitions
              .where((competition) => competition.id != 'item-9')
              .toList(),
        ),
      );
      await tester.pumpAndSettle();
      expect(sourcesByCompetition['item-9']!.single.me.hasListener, isFalse);

      await tester.pumpWidget(section(competitions));
      await tester.pumpAndSettle();
      expect(sourcesByCompetition['item-9'], hasLength(2));
      expect(sourcesByCompetition['item-9']!.last.me.hasListener, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('intent uses personal rank and a live first-place snapshot', (
    tester,
  ) async {
    final source = StandingsStub();
    addTearDown(source.close);
    await tester.pumpWidget(
      harness(
        SingleChildScrollView(
          child: CompetitionIntentSection(
            competitions: [challenge('live-rank')],
            userId: 'me',
            sourceFor: (_) => source,
            onOpen: (_) {},
            onDetails: (_) {},
            onBrowse: (_) {},
          ),
        ),
      ),
    );
    source.me.add(const CompetitionStanding(userId: 'me', rank: 2));
    source.firstPlace.add(const CompetitionStanding(userId: 'leader', rank: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('ترتيبك 2/300 متنافسون'), findsOneWidget);

    source.me.add(const CompetitionStanding(userId: 'me', rank: 1));
    source.firstPlace.add(const CompetitionStanding(userId: 'me', rank: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('ترتيبك 1/300 متنافسون'), findsOneWidget);
    expect(find.text('🥇 مركزك الأول'), findsOneWidget);
    expect(find.text('جارٍ تحميل فارق المركز الأول'), findsNothing);
  });

  testWidgets('completed personal competition is removed from intent cards', (
    tester,
  ) async {
    final source = StandingsStub();
    addTearDown(source.close);
    final completed = challenge('completed-two-pages', endPage: 2);
    final browsed = <String>[];
    await tester.pumpWidget(
      harness(
        SingleChildScrollView(
          child: CompetitionIntentSection(
            competitions: [completed],
            userId: 'me',
            sourceFor: (_) => source,
            onOpen: (_) {},
            onDetails: (_) {},
            onBrowse: browsed.add,
          ),
        ),
      ),
    );
    source.me.add(
      const CompetitionStanding(userId: 'me', rank: 1, completedPages: 2),
    );
    source.firstPlace.add(
      const CompetitionStanding(userId: 'me', rank: 1, completedPages: 2),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('open-competition-completed-two-pages')),
      findsNothing,
    );
    expect(find.text('أحسنت! أتممت منافساتك الحالية 👏'), findsOneWidget);
    expect(source.me.hasListener, isFalse);
    expect(source.firstPlace.hasListener, isFalse);
    expect(find.byKey(const ValueKey('browse-hifz')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('browse-hifz')));
    expect(browsed, ['hifz']);
  });

  testWidgets('Tadabbur card completes against manifest page count', (
    tester,
  ) async {
    final source = StandingsStub();
    addTearDown(source.close);
    final competition = challenge(
      'tadabbur-two-eligible-pages',
      type: 'tadabbur',
      endPage: 604,
      eligiblePagesCount: 2,
    );
    await tester.pumpWidget(
      harness(
        SingleChildScrollView(
          child: CompetitionIntentSection(
            competitions: [competition],
            userId: 'me',
            sourceFor: (_) => source,
            onOpen: (_) {},
            onDetails: (_) {},
            onBrowse: (_) {},
          ),
        ),
      ),
    );
    source.me.add(
      const CompetitionStanding(userId: 'me', rank: 1, completedPages: 2),
    );
    source.firstPlace.add(
      const CompetitionStanding(userId: 'me', rank: 1, completedPages: 2),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(
        const ValueKey('open-competition-tadabbur-two-eligible-pages'),
      ),
      findsNothing,
    );
    expect(find.text('أحسنت! أتممت منافساتك الحالية 👏'), findsOneWidget);
  });

  testWidgets('completion cache is isolated when the signed-in user changes', (
    tester,
  ) async {
    final firstUserSource = StandingsStub();
    final secondUserSource = StandingsStub();
    addTearDown(firstUserSource.close);
    addTearDown(secondUserSource.close);
    final sharedCompetitionBase = challenge('shared-competition', endPage: 2);
    final sharedCompetition = Competition(
      id: sharedCompetitionBase.id,
      title: sharedCompetitionBase.title,
      creatorId: sharedCompetitionBase.creatorId,
      type: sharedCompetitionBase.type,
      verificationType: sharedCompetitionBase.verificationType,
      startPage: sharedCompetitionBase.startPage,
      endPage: sharedCompetitionBase.endPage,
      startDate: sharedCompetitionBase.startDate,
      endDate: sharedCompetitionBase.endDate,
      participants: const ['user-a', 'user-b'],
      participantsCount: 2,
    );

    Widget section(String userId, StandingsStub source) => harness(
      SingleChildScrollView(
        child: CompetitionIntentSection(
          competitions: [sharedCompetition],
          userId: userId,
          sourceFor: (_) => source,
          onOpen: (_) {},
          onDetails: (_) {},
          onBrowse: (_) {},
        ),
      ),
    );

    await tester.pumpWidget(section('user-a', firstUserSource));
    firstUserSource.me.add(
      const CompetitionStanding(userId: 'user-a', rank: 1, completedPages: 2),
    );
    firstUserSource.firstPlace.add(
      const CompetitionStanding(userId: 'user-a', rank: 1, completedPages: 2),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('open-competition-shared-competition')),
      findsNothing,
    );

    await tester.pumpWidget(section('user-b', secondUserSource));
    secondUserSource.me.add(
      const CompetitionStanding(userId: 'user-b', rank: 2, completedPages: 1),
    );
    secondUserSource.firstPlace.add(
      const CompetitionStanding(userId: 'leader', rank: 1, completedPages: 2),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('open-competition-shared-competition')),
      findsOneWidget,
    );
    expect(find.textContaining('أنجزت 1/2 صفحة'), findsOneWidget);
    expect(firstUserSource.me.hasListener, isFalse);
  });

  testWidgets('completed participants are celebrated in competition details', (
    tester,
  ) async {
    final source = StandingsStub();
    addTearDown(source.close);
    await tester.pumpWidget(
      harness(
        CompetitionLeaderboard(
          source: source,
          currentUserId: 'me',
          currentUserName: 'مساعد أ',
          isJoined: true,
          totalPages: 2,
        ),
      ),
    );
    source.me.add(
      const CompetitionStanding(userId: 'me', rank: 1, completedPages: 2),
    );
    source.leaders.add(
      const CompetitionStandingsPage([
        CompetitionStanding(userId: 'me', rank: 1, completedPages: 2),
      ], hasCalculatedRanks: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('#1'), findsNWidgets(2));
    expect(find.text('👏 تم الإنجاز'), findsNWidgets(2));
  });

  testWidgets('all short type tabs remain visible at 320px in Arabic', (
    tester,
  ) async {
    phoneSize(tester);
    final selected = <String>[];
    await tester.pumpWidget(
      harness(
        CompetitionTypeTabs(selectedType: 'hifz', onSelected: selected.add),
      ),
    );
    for (final label in ['حفظ', 'تلاوة', 'تدبر', 'حديث']) {
      expect(find.text(label), findsOneWidget);
      await tester.tap(find.text(label));
    }
    expect(selected, CompetitionTypeTabs.types);
    expect(find.text('قريبًا'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('competition-type-tadabbur')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'own position is pinned beyond the first fifty and updates live',
    (tester) async {
      phoneSize(tester);
      final source = StandingsStub();
      addTearDown(source.close);
      await tester.pumpWidget(
        harness(
          CompetitionLeaderboard(
            source: source,
            currentUserId: 'me',
            currentUserName:
                'اسم مستخدم طويل جدًا جدًا لاختبار العرض على الهاتف',
            isJoined: true,
          ),
        ),
      );
      source.leaders.add(
        CompetitionStandingsPage(
          List.generate(
            50,
            (i) => CompetitionStanding(userId: 'u$i', rank: i + 1),
          ),
          cursor: 'page-1',
          hasMore: true,
        ),
      );
      source.me.add(
        const CompetitionStanding(
          userId: 'me',
          rank: 137,
          completedPages: 4,
          percent: 80,
          quality: 95,
        ),
      );
      await tester.pumpAndSettle();
      final pinned = find.byKey(const ValueKey('my-competition-standing'));
      expect(pinned, findsOneWidget);
      expect(
        find.descendant(of: pinned, matching: find.text('#137')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: pinned, matching: find.text('4 صفحة معتمدة')),
        findsOneWidget,
      );
      expect(source.cursors, isEmpty);
      source.me.add(
        const CompetitionStanding(
          userId: 'me',
          rank: 120,
          completedPages: 5,
          percent: 100,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('#120'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pagination preserves stored ranks and highlights me in the list',
    (tester) async {
      final source = StandingsStub();
      addTearDown(source.close);
      await tester.pumpWidget(
        harness(
          CompetitionLeaderboard(
            source: source,
            currentUserId: 'me',
            currentUserName: 'اسمي',
            isJoined: true,
          ),
        ),
      );
      source.leaders.add(
        const CompetitionStandingsPage(
          [CompetitionStanding(userId: 'u1', rank: 1)],
          cursor: 'first-cursor',
          hasMore: true,
        ),
      );
      source.me.add(const CompetitionStanding(userId: 'me', rank: 73));
      source.next = const CompetitionStandingsPage([
        CompetitionStanding(userId: 'me', rank: 73),
        CompetitionStanding(userId: 'u2', rank: 74),
      ]);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('more-competitors')));
      await tester.pumpAndSettle();
      expect(source.cursors, ['first-cursor']);
      final ownRow = tester.widget<CompetitionStandingTile>(
        find.byKey(const ValueKey('standing-me')),
      );
      expect(ownRow.isMe, isTrue);
      expect(find.text('#73'), findsNWidgets(2));
      expect(find.text('#74'), findsOneWidget);
      expect(find.text('#3'), findsNothing);
      source.leaders.add(
        const CompetitionStandingsPage([
          CompetitionStanding(userId: 'u3', rank: 1),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('standing-u2')), findsNothing);
      expect(
        find.text('#73'),
        findsOneWidget,
      ); // own document stays independent
    },
  );

  testWidgets('failed pagination is visible and retry uses the same cursor', (
    tester,
  ) async {
    final source = StandingsStub();
    addTearDown(source.close);
    await tester.pumpWidget(
      harness(
        CompetitionLeaderboard(
          source: source,
          currentUserId: '',
          currentUserName: '',
          isJoined: false,
        ),
      ),
    );
    source.leaders.add(
      const CompetitionStandingsPage([], cursor: 'c', hasMore: true),
    );
    source.error = StateError('network');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('more-competitors')));
    await tester.pumpAndSettle();
    expect(find.text('تعذر تحميل المزيد. حاول مجددًا.'), findsOneWidget);
    source.error = null;
    source.next = const CompetitionStandingsPage([
      CompetitionStanding(userId: 'u1', rank: 51),
    ]);
    await tester.tap(find.byKey(const ValueKey('more-competitors')));
    await tester.pumpAndSettle();
    expect(source.cursors, ['c', 'c']);
    expect(find.text('#51'), findsOneWidget);
  });

  test(
    'standing ignores old cycles and stale cached ranks; legacy progress remains readable',
    () {
      expect(
        CompetitionStanding.fromData(challenge('c', cycle: 'new'), 'me', {
          'cycleId': 'old',
          'rank': 1,
          'completedPages': [1, 2, 3, 4, 5],
        }),
        isNull,
      );
      expect(
        CompetitionStanding.fromData(challenge('c', cycle: 'new'), 'me', {
          'rank': 1,
        }),
        isNull,
      );
      final result = CompetitionStanding.fromData(challenge('c'), 'me', {
        'rank': 73,
        'completedPages': [1, 1, 2, 7],
        'progressPercent': 100,
      })!;
      expect(result.rank, isNull);
      expect(result.completedPages, 2);
      expect(result.percent, 40);
      expect(result.quality, isNull);
    },
  );

  testWidgets(
    'ModeSelectorDialog: tapping active recitation challenge pops with compReading and competition ID',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final hifzComp = challenge('حفظ-1', type: 'hifz');
      final recitationComp = challenge('تلاوة-1', type: 'recitation');
      final compProv = StubCompetitionProviderForDialog([
        hifzComp,
        recitationComp,
      ]);
      final authProv = StubAuthProviderForDialog();
      final routinesProv = UserRoutinesProvider();

      ModeSelectorResult? selectedResult;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<app_auth.AuthProvider>.value(
              value: authProv,
            ),
            ChangeNotifierProvider<CompetitionProvider>.value(value: compProv),
            ChangeNotifierProvider<UserRoutinesProvider>.value(
              value: routinesProv,
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () async {
                      selectedResult =
                          await showModalBottomSheet<ModeSelectorResult>(
                            context: ctx,
                            isScrollControlled: true,
                            builder: (_) => ModeSelectorDialog(
                              currentMode: AppMode.freeReading,
                              standingsSourceFor: (_) => StandingsStub(),
                            ),
                          );
                    },
                    child: const Text('افتح'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // Open bottom sheet
      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();

      // Verify cards exist
      expect(find.text('المنافسات'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('open-competition-حفظ-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('open-competition-تلاوة-1')),
        findsOneWidget,
      );

      // Tap active recitation challenge
      await tester.tap(find.byKey(const ValueKey('open-competition-تلاوة-1')));
      await tester.pumpAndSettle();

      // Verify sheet popped and returned compReading with competition id
      expect(selectedResult, isNotNull);
      expect(selectedResult!.mode, AppMode.compReading);
      expect(selectedResult!.selectedCompId, 'تلاوة-1');
      expect(selectedResult!.selectedCompTitle, 'منافسة تلاوة-1');
    },
  );

  testWidgets(
    'ModeSelectorDialog: tapping browse recitation navigates to CompetitionsScreen',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final compProv = StubCompetitionProviderForDialog([
        challenge('تلاوة-1', type: 'recitation'),
      ]);
      final authProv = StubAuthProviderForDialog();
      final routinesProv = UserRoutinesProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<app_auth.AuthProvider>.value(
              value: authProv,
            ),
            ChangeNotifierProvider<CompetitionProvider>.value(value: compProv),
            ChangeNotifierProvider<UserRoutinesProvider>.value(
              value: routinesProv,
            ),
            ChangeNotifierProvider<AppConfigProvider>(
              create: (_) => AppConfigProvider(),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () {
                      showModalBottomSheet<ModeSelectorResult>(
                        context: ctx,
                        isScrollControlled: true,
                        builder: (_) => ModeSelectorDialog(
                          currentMode: AppMode.freeReading,
                          standingsSourceFor: (_) => StandingsStub(),
                        ),
                      );
                    },
                    child: const Text('افتح'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('browse-recitation')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(CompetitionsScreen), findsOneWidget);
      expect(
        tester
            .widget<CompetitionsScreen>(find.byType(CompetitionsScreen))
            .initialType,
        'recitation',
      );
    },
  );

  testWidgets(
    'HamburgerMenu: tapping competitions button navigates to CompetitionsScreen',
    (tester) async {
      final authProv = StubAuthProviderForDialog();
      final compProv = StubCompetitionProviderForDialog([]);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<app_auth.AuthProvider>.value(
              value: authProv,
            ),
            ChangeNotifierProvider<CompetitionProvider>.value(value: compProv),
            ChangeNotifierProvider<AppConfigProvider>(
              create: (_) => AppConfigProvider(),
            ),
          ],
          child: const MaterialApp(
            themeMode: ThemeMode.dark,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(drawer: HamburgerMenu(), body: Text('الرئيسية')),
            ),
          ),
        ),
      );

      // Open drawer
      final scaffoldState = tester.state<ScaffoldState>(find.byType(Scaffold));
      scaffoldState.openDrawer();
      await tester.pumpAndSettle();

      // Find and tap 'المنافسات'
      final compMenuItem = find.text('المنافسات');
      expect(compMenuItem, findsOneWidget);
      await tester.tap(compMenuItem);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(CompetitionsScreen), findsOneWidget);
    },
  );

  testWidgets(
    'weekly Friday competition is hidden outside the local solar window',
    (tester) async {
      final competition = Competition(
        id: 'friday',
        title: 'منافسة الجمعة',
        creatorId: 'admin',
        creatorRole: 'admin',
        type: 'recitation',
        verificationType: 'none',
        startPage: 293,
        endPage: 304,
        startDate: DateTime.now().subtract(const Duration(days: 1)),
        endDate: DateTime.now().add(const Duration(days: 6)),
        participants: const ['me'],
        participantsCount: 1,
        isGlobal: true,
        autoExtend: true,
        recurrenceType: 'weekly_friday',
        recurrenceTimeZone: 'local_solar',
      );
      final source = StandingsStub();

      Widget section(bool fridayWindowOpen) => harness(
        CompetitionIntentSection(
          competitions: [competition],
          userId: 'me',
          weeklyFridayWindowOpen: fridayWindowOpen,
          onBrowse: (_) {},
          onOpen: (_) {},
          onDetails: (_) {},
          sourceFor: (_) => source,
        ),
      );

      await tester.pumpWidget(section(false));
      expect(find.text('منافسة الجمعة'), findsNothing);
      await tester.pumpWidget(section(true));
      await tester.pump();
      expect(find.text('منافسة الجمعة'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await source.close();
    },
  );
}

class StubCompetitionProviderForDialog extends ChangeNotifier
    implements CompetitionProvider {
  final List<Competition> _userCompetitions;
  StubCompetitionProviderForDialog(this._userCompetitions);
  @override
  List<Competition> get userCompetitions => _userCompetitions;
  @override
  List<Competition> get allCompetitions => _userCompetitions;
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

class StubAuthProviderForDialog extends ChangeNotifier
    implements app_auth.AuthProvider {
  @override
  bool get isLoggedIn => true;
  @override
  AppUser get user => AppUser(
    uid: 'me',
    email: 'me@test.invalid',
    fullName: 'أنا',
    username: 'me',
    gender: 'male',
    role: UserRole.student,
    createdAt: DateTime(2026),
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
