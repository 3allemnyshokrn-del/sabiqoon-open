import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/core/models/recitation_competition_launch_context.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:alsheikh_app/providers/competition_provider.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCompetitionService implements CompetitionService {
  // ── Per-call controllable streams for B9-B ──────────────
  final List<StreamController<List<Competition>>> _allControllers = [];
  final List<StreamController<List<Competition>>> _userControllers = [];
  int allStreamCallCount = 0;
  int userStreamCallCount = 0;
  String? lastUserStreamUserId;

  StreamController<List<Competition>> get lastAllController =>
      _allControllers.last;
  StreamController<List<Competition>> get lastUserController =>
      _userControllers.last;

  @override
  Stream<List<Competition>> getCompetitionsStream(
    String userId, {
    required List<String> assistantIds,
    required bool isAdmin,
  }) {
    allStreamCallCount++;
    final controller = StreamController<List<Competition>>.broadcast();
    _allControllers.add(controller);
    return controller.stream;
  }

  @override
  Stream<List<Competition>> getUserCompetitionsStream(String userId) {
    userStreamCallCount++;
    lastUserStreamUserId = userId;
    final controller = StreamController<List<Competition>>.broadcast();
    _userControllers.add(controller);
    return controller.stream;
  }

  void dispose() {
    for (final c in _allControllers) {
      c.close();
    }
    for (final c in _userControllers) {
      c.close();
    }
    _allControllers.clear();
    _userControllers.clear();
  }

  int recitationCalls = 0;
  int hifzCalls = 0;
  String? competitionId;
  String? studentId;
  RecitationCompetitionLaunchContext? result;
  Object? error;
  bool? lastRecitationServerFresh;
  bool? lastHifzServerFresh;

  @override
  Future<RecitationCompetitionLaunchContext> resolveRecitationCompetitionStart({
    required String competitionId,
    required String studentId,
    bool serverFresh = false,
  }) async {
    recitationCalls++;
    this.competitionId = competitionId;
    this.studentId = studentId;
    lastRecitationServerFresh = serverFresh;
    if (error case final currentError?) throw currentError;
    return result!;
  }

  @override
  Future<RecitationCompetitionLaunchContext> resolveHifzCompetitionStart({
    required String competitionId,
    required String studentId,
    bool serverFresh = false,
  }) async {
    hifzCalls++;
    this.competitionId = competitionId;
    this.studentId = studentId;
    lastHifzServerFresh = serverFresh;
    if (error case final currentError?) throw currentError;
    return result!;
  }

  int updateSelfReadingCalls = 0;
  String? updateSelfReadingCompId;
  String? updateSelfReadingStudentId;
  int? updateSelfReadingPage;
  DateTime? updateSelfReadingAcceptedAt;
  String? updateSelfReadingExpectedCycleId;
  ({bool didBecomeComplete, double newPercent})? updateSelfReadingResult;

  @override
  Future<({bool didBecomeComplete, double newPercent})>
  updateSelfReadingProgress({
    required String competitionId,
    required String studentId,
    required int page,
    required bool isVocalRead,
    DateTime? acceptedAt,
    String? expectedCycleId,
  }) async {
    updateSelfReadingCalls++;
    updateSelfReadingCompId = competitionId;
    updateSelfReadingStudentId = studentId;
    updateSelfReadingPage = page;
    updateSelfReadingAcceptedAt = acceptedAt;
    updateSelfReadingExpectedCycleId = expectedCycleId;
    return updateSelfReadingResult ??
        (didBecomeComplete: false, newPercent: 0.0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  int markStudentJoinedCalls = 0;
  String? markStudentJoinedCompId;
  String? markStudentJoinedSessId;
  String? markStudentJoinedUid;

  @override
  Future<void> markStudentJoined({
    required String competitionId,
    required String sessionId,
    required String currentUid,
  }) async {
    markStudentJoinedCalls++;
    markStudentJoinedCompId = competitionId;
    markStudentJoinedSessId = sessionId;
    markStudentJoinedUid = currentUid;
    if (currentUid == 'reject') {
      throw StateError('rejected');
    }
  }

  // ── Assert that the client no longer mutates recurring cycles ──
  int autoExtendCompetitionCalls = 0;
  String? lastAutoExtendCompetitionId;
  Future<void> Function(String competitionId)? autoExtendHandler;

  Future<void> autoExtendCompetition(String competitionId) async {
    autoExtendCompetitionCalls++;
    lastAutoExtendCompetitionId = competitionId;
    final handler = autoExtendHandler;
    if (handler != null) return handler(competitionId);
  }

  // ── C2 test hooks ────────────────────────────────────────
  int requestSessionCalls = 0;
  String? requestSessionRoute;
  String? requestSessionTargetAssistantUid;
  String? requestSessionTargetPeerUid;

  @override
  Future<String> requestSession({
    required String competitionId,
    required String studentId,
    required int startPage,
    required int endPage,
    List<int>? requiredPages,
    String? verificationRoute,
    String? targetAssistantUid,
    String? targetPeerUid,
  }) async {
    requestSessionCalls++;
    requestSessionRoute = verificationRoute;
    requestSessionTargetAssistantUid = targetAssistantUid;
    requestSessionTargetPeerUid = targetPeerUid;
    if (verificationRoute == 'reject') throw ArgumentError('rejected');
    return 'sess_abc';
  }

  int cancelSessionCalls = 0;
  String? cancelSessionCompId;
  String? cancelSessionSessId;
  String? cancelSessionCancelledBy;

  @override
  Future<void> cancelSession({
    required String competitionId,
    required String sessionId,
    required String cancelledBy,
  }) async {
    cancelSessionCalls++;
    cancelSessionCompId = competitionId;
    cancelSessionSessId = sessionId;
    cancelSessionCancelledBy = cancelledBy;
  }

  int acceptSessionCalls = 0;

  @override
  Future<void> acceptSession({
    required String competitionId,
    required String sessionId,
    required String verifierId,
  }) async {
    acceptSessionCalls++;
    acceptSessionCompId = competitionId;
    acceptSessionSessId = sessionId;
    acceptSessionVerifierId = verifierId;
  }

  String? acceptSessionCompId;
  String? acceptSessionSessId;
  String? acceptSessionVerifierId;
}

Board _board() => Board(
  id: 'board-2',
  boardId: 2,
  partId: 1,
  title: 'Page 2',
  startSurah: '',
  startVerse: '',
  endSurah: '',
  endVerse: '',
  pageNumber: 2,
  imageMadina: '',
  imageShamrali: '',
  videoUrl: '',
  audioUrl: '',
  hTop: 0,
  hLeft: 0,
  hWidth: 100,
  hHeight: 100,
);

void main() {
  test('delegates IDs once and returns the exact service context', () async {
    final fake = _FakeCompetitionService();
    final expected = RecitationCompetitionLaunchContext(
      competitionId: 'competition-1',
      studentId: 'student-1',
      orderedBoards: [_board()],
      currentBoardIndex: 0,
    );
    fake.result = expected;
    final provider = CompetitionProvider(service: fake);

    final actual = await provider.resolveRecitationCompetitionStart(
      competitionId: 'competition-1',
      studentId: 'student-1',
      serverFresh: true,
    );

    expect(actual, same(expected));
    expect(fake.recitationCalls, 1);
    expect(fake.hifzCalls, 0);
    expect(fake.competitionId, 'competition-1');
    expect(fake.studentId, 'student-1');
    expect(fake.lastRecitationServerFresh, isTrue);
    expect(provider.isLoading, isFalse);
    expect(provider.allCompetitions, isEmpty);
    expect(provider.userCompetitions, isEmpty);
  });

  test('propagates resolver errors without changing provider state', () async {
    final fake = _FakeCompetitionService()..error = StateError('inactive');
    final provider = CompetitionProvider(service: fake);

    await expectLater(
      provider.resolveRecitationCompetitionStart(
        competitionId: 'competition-1',
        studentId: 'student-1',
      ),
      throwsStateError,
    );

    expect(fake.recitationCalls, 1);
    expect(fake.hifzCalls, 0);
    expect(provider.isLoading, isFalse);
    expect(provider.allCompetitions, isEmpty);
    expect(provider.userCompetitions, isEmpty);
  });

  test(
    'resolveHifzCompetitionStart delegates to service and returns context',
    () async {
      final fake = _FakeCompetitionService();
      final expected = RecitationCompetitionLaunchContext(
        competitionId: 'hifz-comp-1',
        studentId: 'student-2',
        orderedBoards: [_board()],
        currentBoardIndex: 0,
      );
      fake.result = expected;
      final provider = CompetitionProvider(service: fake);

      final actual = await provider.resolveHifzCompetitionStart(
        competitionId: 'hifz-comp-1',
        studentId: 'student-2',
        serverFresh: true,
      );

      expect(actual, same(expected));
      expect(fake.hifzCalls, 1);
      expect(fake.recitationCalls, 0);
      expect(fake.competitionId, 'hifz-comp-1');
      expect(fake.studentId, 'student-2');
      expect(fake.lastHifzServerFresh, isTrue);
    },
  );

  test('resolveHifzCompetitionStart propagates errors', () async {
    final fake = _FakeCompetitionService()..error = StateError('not found');
    final provider = CompetitionProvider(service: fake);

    await expectLater(
      provider.resolveHifzCompetitionStart(
        competitionId: 'hifz-comp-1',
        studentId: 'student-2',
      ),
      throwsStateError,
    );

    expect(fake.hifzCalls, 1);
    expect(fake.recitationCalls, 0);
  });

  test(
    'NoRecitationPagesRemaining propagates through recitation resolver',
    () async {
      final fake = _FakeCompetitionService()
        ..error = const NoRecitationPagesRemaining();
      final provider = CompetitionProvider(service: fake);

      await expectLater(
        provider.resolveRecitationCompetitionStart(
          competitionId: 'competition-1',
          studentId: 'student-1',
        ),
        throwsA(isA<NoRecitationPagesRemaining>()),
      );

      expect(fake.recitationCalls, 1);
      expect(fake.hifzCalls, 0);
    },
  );

  test('NoRecitationPagesRemaining propagates through hifz resolver', () async {
    final fake = _FakeCompetitionService()
      ..error = const NoRecitationPagesRemaining();
    final provider = CompetitionProvider(service: fake);

    await expectLater(
      provider.resolveHifzCompetitionStart(
        competitionId: 'hifz-comp-1',
        studentId: 'student-2',
      ),
      throwsA(isA<NoRecitationPagesRemaining>()),
    );

    expect(fake.hifzCalls, 1);
    expect(fake.recitationCalls, 0);
  });

  test('markStudentJoined delegates IDs and currentUid to service', () async {
    final fake = _FakeCompetitionService();
    final provider = CompetitionProvider(service: fake);

    await provider.markStudentJoined(
      competitionId: 'comp-1',
      sessionId: 'sess-1',
      currentUid: 'student-1',
    );

    expect(fake.markStudentJoinedCalls, 1);
    expect(fake.markStudentJoinedCompId, 'comp-1');
    expect(fake.markStudentJoinedSessId, 'sess-1');
    expect(fake.markStudentJoinedUid, 'student-1');
    expect(provider.isLoading, isFalse);
  });

  test('markStudentJoined propagates service errors', () async {
    final fake = _FakeCompetitionService();
    final provider = CompetitionProvider(service: fake);

    await expectLater(
      provider.markStudentJoined(
        competitionId: 'comp-1',
        sessionId: 'sess-1',
        currentUid: 'reject',
      ),
      throwsStateError,
    );
  });

  test(
    'markStudentJoined is idempotent: second call with same params succeeds',
    () async {
      final fake = _FakeCompetitionService();
      final provider = CompetitionProvider(service: fake);

      await provider.markStudentJoined(
        competitionId: 'comp-1',
        sessionId: 'sess-1',
        currentUid: 'student-1',
      );
      await provider.markStudentJoined(
        competitionId: 'comp-1',
        sessionId: 'sess-1',
        currentUid: 'student-1',
      );

      // The fake counts calls; the real service uses a transaction that
      // returns early on the second call (idempotent by design).
      expect(fake.markStudentJoinedCalls, 2);
      expect(fake.markStudentJoinedUid, 'student-1');
    },
  );

  // ── C2: requestSession with verificationRoute ────────────

  test('requestSession passes targetPeerUid to service', () async {
    final fake = _FakeCompetitionService();
    final provider = CompetitionProvider(service: fake);

    await provider.requestSession(
      competitionId: 'comp-1',
      studentId: 'student-1',
      startPage: 1,
      endPage: 5,
      verificationRoute: 'peers',
      targetPeerUid: 'peer-99',
    );

    expect(fake.requestSessionCalls, 1);
    expect(fake.requestSessionRoute, 'peers');
    expect(fake.requestSessionTargetPeerUid, 'peer-99');
  });

  test('requestSession passes targetAssistantUid to service', () async {
    final fake = _FakeCompetitionService();
    final provider = CompetitionProvider(service: fake);

    await provider.requestSession(
      competitionId: 'comp-1',
      studentId: 'student-1',
      startPage: 1,
      endPage: 5,
      verificationRoute: 'assistants',
      targetAssistantUid: 'assistant-42',
    );

    expect(fake.requestSessionCalls, 1);
    expect(fake.requestSessionRoute, 'assistants');
    expect(fake.requestSessionTargetAssistantUid, 'assistant-42');
  });

  test('requestSession passes verificationRoute to service', () async {
    final fake = _FakeCompetitionService();
    final provider = CompetitionProvider(service: fake);

    await provider.requestSession(
      competitionId: 'comp-1',
      studentId: 'student-1',
      startPage: 1,
      endPage: 5,
      verificationRoute: 'assistants',
    );

    expect(fake.requestSessionCalls, 1);
    expect(fake.requestSessionRoute, 'assistants');
  });

  test('requestSession accepts null verificationRoute for legacy', () async {
    final fake = _FakeCompetitionService();
    final provider = CompetitionProvider(service: fake);

    await provider.requestSession(
      competitionId: 'comp-1',
      studentId: 'student-1',
      startPage: 1,
      endPage: 5,
    );

    expect(fake.requestSessionCalls, 1);
    expect(fake.requestSessionRoute, isNull);
  });

  test('requestSession propagates invalid route rejection', () async {
    final fake = _FakeCompetitionService();
    final provider = CompetitionProvider(service: fake);

    await expectLater(
      provider.requestSession(
        competitionId: 'comp-1',
        studentId: 'student-1',
        startPage: 1,
        endPage: 5,
        verificationRoute: 'reject',
      ),
      throwsArgumentError,
    );
  });

  // ── C2: acceptSession (no isPeerSession parameter) ───────

  test(
    'acceptSession delegates IDs and verifierId without isPeerSession',
    () async {
      final fake = _FakeCompetitionService();
      final provider = CompetitionProvider(service: fake);

      await provider.acceptSession(
        competitionId: 'comp-1',
        sessionId: 'sess-1',
        verifierId: 'verifier-1',
      );

      expect(fake.acceptSessionCalls, 1);
      expect(fake.acceptSessionCompId, 'comp-1');
      expect(fake.acceptSessionSessId, 'sess-1');
      expect(fake.acceptSessionVerifierId, 'verifier-1');
    },
  );

  // ── C2: atomic cancelSession with cancelledBy ────────────

  test('cancelSession delegates cancelledBy to service', () async {
    final fake = _FakeCompetitionService();
    final provider = CompetitionProvider(service: fake);

    await provider.cancelSession(
      competitionId: 'comp-1',
      sessionId: 'sess-1',
      cancelledBy: 'student-1',
    );

    expect(fake.cancelSessionCalls, 1);
    expect(fake.cancelSessionCompId, 'comp-1');
    expect(fake.cancelSessionSessId, 'sess-1');
    expect(fake.cancelSessionCancelledBy, 'student-1');
  });

  // ── B8-B-R: updateSelfReadingProgress delegation ───────────

  test(
    'updateSelfReadingProgress delegates and returns named record',
    () async {
      final fake = _FakeCompetitionService()
        ..updateSelfReadingResult = (
          didBecomeComplete: true,
          newPercent: 100.0,
        );
      final provider = CompetitionProvider(service: fake);

      final result = await provider.updateSelfReadingProgress(
        competitionId: 'comp-1',
        studentId: 'student-1',
        page: 5,
        isVocalRead: true,
        acceptedAt: DateTime(2026, 11, 23, 12),
        expectedCycleId: 'cycle-a',
      );

      expect(result.didBecomeComplete, isTrue);
      expect(result.newPercent, 100.0);
      expect(fake.updateSelfReadingCalls, 1);
      expect(fake.updateSelfReadingCompId, 'comp-1');
      expect(fake.updateSelfReadingStudentId, 'student-1');
      expect(fake.updateSelfReadingPage, 5);
      expect(fake.updateSelfReadingAcceptedAt, DateTime(2026, 11, 23, 12));
      expect(fake.updateSelfReadingExpectedCycleId, 'cycle-a');
    },
  );

  test('updateSelfReadingProgress propagates false result', () async {
    final fake = _FakeCompetitionService()
      ..updateSelfReadingResult = (didBecomeComplete: false, newPercent: 40.0);
    final provider = CompetitionProvider(service: fake);

    final result = await provider.updateSelfReadingProgress(
      competitionId: 'comp-1',
      studentId: 'student-1',
      page: 3,
      isVocalRead: false,
    );

    expect(result.didBecomeComplete, isFalse);
    expect(result.newPercent, 40.0);
    expect(fake.updateSelfReadingCalls, 1);
  });

  // ── B9-B (corrected): Subscription-stability / generation guards ──

  Competition comp(String id) => Competition(
    id: id,
    title: 'Test',
    creatorId: 'u1',
    type: 'hifz',
    verificationType: 'peer',
    startPage: 1,
    endPage: 10,
    startDate: DateTime(2024),
    endDate: DateTime(2025),
  );

  group('B9-B subscription stability (corrected)', () {
    late _FakeCompetitionService fake;
    late CompetitionProvider provider;

    setUp(() {
      fake = _FakeCompetitionService();
      provider = CompetitionProvider(service: fake);
    });

    tearDown(() {
      fake.dispose();
      provider.dispose();
    });

    test('only the browser opens and closes the catalog', () async {
      provider.init('user1');
      expect(fake.userStreamCallCount, 1);
      expect(fake.allStreamCallCount, 0);

      provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
      final catalog = fake.lastAllController;
      expect(catalog.hasListener, isTrue);
      provider.detachCatalog();
      catalog.add([comp('stale')]);
      await Future.microtask(() {});
      expect(catalog.hasListener, isFalse);
      expect(provider.allCompetitions, isEmpty);
      expect(fake.lastUserController.hasListener, isTrue);

      provider.init('user1');
      expect(fake.allStreamCallCount, 1);
      expect(fake.userStreamCallCount, 1);
    });

    test('same user does not create new subscriptions', () {
      provider.init('user1');
      provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
      expect(fake.allStreamCallCount, 1);
      expect(fake.userStreamCallCount, 1);
      expect(provider.isLoading, isTrue);

      provider.init('user1');
      expect(fake.allStreamCallCount, 1);
      expect(fake.userStreamCallCount, 1);
    });

    test('different user clears state and requests user2 stream', () async {
      provider.init('user1');
      provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
      expect(provider.isLoading, isTrue);

      fake.lastAllController.add([comp('c1')]);
      fake.lastUserController.add([comp('c2')]);
      await Future.microtask(() {});
      expect(provider.allCompetitions.length, 1);
      expect(provider.allCompetitions.first.id, 'c1');
      expect(provider.userCompetitions.length, 1);
      expect(provider.userCompetitions.first.id, 'c2');
      expect(provider.isLoading, isFalse);

      provider.init('user2');
      provider.attachCatalog('user2', assistantIds: const [], isAdmin: false);
      expect(fake.allStreamCallCount, 2);
      expect(fake.userStreamCallCount, 2);
      expect(fake.lastUserStreamUserId, 'user2');
      expect(provider.isLoading, isTrue);
      expect(provider.allCompetitions, isEmpty);
      expect(provider.userCompetitions, isEmpty);

      fake.lastAllController.add([comp('c3')]);
      fake.lastUserController.add([comp('c4')]);
      await Future.microtask(() {});
      expect(provider.allCompetitions.length, 1);
      expect(provider.allCompetitions.first.id, 'c3');
      expect(provider.userCompetitions.length, 1);
      expect(provider.userCompetitions.first.id, 'c4');
      expect(provider.isLoading, isFalse);
    });

    test('current-generation events update respective lists', () async {
      provider.init('user1');
      provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
      expect(provider.isLoading, isTrue);

      fake.lastAllController.add([comp('c1')]);
      await Future.microtask(() {});
      expect(provider.allCompetitions.length, 1);
      expect(provider.allCompetitions.first.id, 'c1');
      expect(provider.isLoading, isFalse);

      fake.lastUserController.add([comp('c2')]);
      await Future.microtask(() {});
      expect(provider.userCompetitions.length, 1);
      expect(provider.userCompetitions.first.id, 'c2');
    });

    test('current-generation stream error ends initial loading', () async {
      provider.init('user1');
      provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
      expect(provider.isLoading, isTrue);

      fake.lastAllController.addError('test error');
      await Future.microtask(() {});
      expect(provider.isLoading, isFalse);
    });

    test('reset clears data and allows same-user reattachment', () async {
      provider.init('user1');
      provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
      final oldCatalog = fake.lastAllController;
      final oldMemberships = fake.lastUserController;
      oldCatalog.add([comp('catalog')]);
      oldMemberships.add([comp('member')]);
      await Future.microtask(() {});
      expect(provider.hasUserCompetitionsSnapshot, isTrue);
      oldCatalog.add([comp('stale')]);
      oldMemberships.add([comp('stale')]);

      await provider.reset();
      expect(provider.allCompetitions, isEmpty);
      expect(provider.userCompetitions, isEmpty);
      expect(provider.hasUserCompetitionsSnapshot, isFalse);
      expect(provider.isLoading, isFalse);
      expect(oldCatalog.hasListener, isFalse);
      expect(oldMemberships.hasListener, isFalse);

      provider.init('user1');
      expect(fake.allStreamCallCount, 2);
      expect(fake.userStreamCallCount, 2);
      fake.lastUserController.add([comp('new')]);
      await Future.microtask(() {});
      expect(provider.userCompetitions.single.id, 'new');
    });

    test('same-user init reattaches after either stream errors', () async {
      provider.init('user1');
      provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
      fake.lastAllController.addError(StateError('catalog error'));
      await Future.microtask(() {});
      provider.init('user1');
      expect(fake.allStreamCallCount, 2);

      fake.lastUserController.addError(StateError('membership error'));
      await Future.microtask(() {});
      provider.init('user1');
      expect(fake.userStreamCallCount, 2);
    });

    test(
      'stale events queued before user switch cannot affect new user state',
      () async {
        provider.init('user1');
        provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
        expect(provider.isLoading, isTrue);

        // Save references to user1's controllers (distinct per-call instances)
        final oldAllCtrl = fake.lastAllController;
        final oldUserCtrl = fake.lastUserController;

        // Queue data and error asynchronously on user1's controllers
        oldAllCtrl.add([comp('stale')]);
        oldUserCtrl.add([comp('stale-too')]);
        oldAllCtrl.addError('stale error');

        // Switch to user2 before any queued event is delivered
        provider.init('user2');
        provider.attachCatalog('user2', assistantIds: const [], isAdmin: false);
        expect(provider.isLoading, isTrue);
        expect(provider.allCompetitions, isEmpty);
        expect(provider.userCompetitions, isEmpty);

        // Flush microtasks — stale events target user1's cancelled subscriptions
        await Future.microtask(() {});

        // Provider state remains clean for user2
        expect(provider.isLoading, isTrue);
        expect(provider.allCompetitions, isEmpty);
        expect(provider.userCompetitions, isEmpty);

        // user2's own stream data IS processed correctly
        fake.lastAllController.add([comp('current')]);
        await Future.microtask(() {});
        expect(provider.allCompetitions.length, 1);
        expect(provider.allCompetitions.first.id, 'current');
        expect(provider.isLoading, isFalse);
      },
    );
  });

  // ── Server-managed recurring cycle presentation ──

  group('Server-managed recurring cycle presentation', () {
    late _FakeCompetitionService fake;
    late CompetitionProvider provider;

    setUp(() {
      fake = _FakeCompetitionService();
      provider = CompetitionProvider(service: fake);
    });

    tearDown(() {
      fake.dispose();
      provider.dispose();
    });

    test(
      'keeps an expired cycle visible until the server publishes renewal',
      () async {
        final expiredAuto = Competition(
          id: 'auto-1',
          title: 'Auto',
          creatorId: 'user1',
          type: 'hifz',
          verificationType: 'peer',
          startPage: 1,
          endPage: 10,
          startDate: DateTime.now().subtract(const Duration(days: 30)),
          endDate: DateTime.now().subtract(const Duration(days: 1)),
          autoExtend: true,
        );

        final extension = Completer<void>();
        fake.autoExtendHandler = (_) => extension.future;
        provider.init('user1');
        provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
        fake.lastUserController.add([expiredAuto]);
        fake.lastAllController.add([expiredAuto]);
        await Future.microtask(() {});
        expect(fake.autoExtendCompetitionCalls, 0);
        expect(provider.allCompetitions.single.id, 'auto-1');
        expect(provider.userCompetitions.single.id, 'auto-1');

        // A duplicate stale snapshot cannot start a second write or republish the
        // expired card while the first extension is still in flight.
        fake.lastAllController.add([expiredAuto]);
        fake.lastUserController.add([expiredAuto]);
        await Future.microtask(() {});
        expect(fake.autoExtendCompetitionCalls, 0);
        expect(provider.allCompetitions.single.id, 'auto-1');
        expect(provider.userCompetitions.single.id, 'auto-1');

        final renewed = Competition(
          id: expiredAuto.id,
          title: expiredAuto.title,
          creatorId: expiredAuto.creatorId,
          type: expiredAuto.type,
          verificationType: expiredAuto.verificationType,
          startPage: expiredAuto.startPage,
          endPage: expiredAuto.endPage,
          startDate: expiredAuto.startDate,
          endDate: DateTime.now().add(const Duration(days: 7)),
          autoExtend: true,
        );
        fake.lastAllController.add([renewed]);
        fake.lastUserController.add([renewed]);
        await Future.microtask(() {});
        expect(provider.allCompetitions.single.id, 'auto-1');
        expect(provider.userCompetitions.single.id, 'auto-1');
      },
    );

    test(
      'does not start client renewal when an expired cycle is received',
      () async {
        final expiredAuto = Competition(
          id: 'auto-fail',
          title: 'Auto',
          creatorId: 'user1',
          type: 'hifz',
          verificationType: 'peer',
          startPage: 1,
          endPage: 10,
          startDate: DateTime.now().subtract(const Duration(days: 30)),
          endDate: DateTime.now().subtract(const Duration(days: 1)),
          autoExtend: true,
        );

        var shouldFail = true;
        fake.autoExtendHandler = (_) async {
          if (shouldFail) throw StateError('temporary failure');
        };
        provider.init('user1');
        provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
        fake.lastAllController.add([expiredAuto]);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(fake.autoExtendCompetitionCalls, 0);
        expect(provider.allCompetitions.single.id, 'auto-fail');

        shouldFail = false;
        fake.lastAllController.add([expiredAuto]);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(fake.autoExtendCompetitionCalls, 0);

        // A successful write is released by the next confirmed renewed
        // snapshot, not by the stale expired snapshot that triggered the retry.
        final renewed = Competition(
          id: expiredAuto.id,
          title: expiredAuto.title,
          creatorId: expiredAuto.creatorId,
          type: expiredAuto.type,
          verificationType: expiredAuto.verificationType,
          startPage: expiredAuto.startPage,
          endPage: expiredAuto.endPage,
          startDate: expiredAuto.startDate,
          endDate: DateTime.now().add(const Duration(days: 7)),
          autoExtend: true,
        );
        fake.lastAllController.add([renewed]);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(provider.allCompetitions.single.id, 'auto-fail');
      },
    );

    test('a user change clears data from the previous subscription', () async {
      final extension = Completer<void>();
      fake.autoExtendHandler = (_) => extension.future;
      final expiredAuto = Competition(
        id: 'auto-generation',
        title: 'Auto',
        creatorId: 'user1',
        type: 'hifz',
        verificationType: 'peer',
        startPage: 1,
        endPage: 10,
        startDate: DateTime.now().subtract(const Duration(days: 30)),
        endDate: DateTime.now().subtract(const Duration(days: 1)),
        autoExtend: true,
      );

      provider.init('user1');
      provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
      fake.lastAllController.add([expiredAuto]);
      await Future.microtask(() {});
      provider.init('user2');
      extension.complete();
      await Future<void>.delayed(Duration.zero);
      expect(provider.allCompetitions, isEmpty);
    });

    test('preserves the stream order across repeated deliveries', () async {
      final first = comp('first');
      final second = comp('second');
      provider.init('user1');
      provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
      fake.lastAllController.add([second, first]);
      await Future.microtask(() {});
      expect(provider.allCompetitions.map((item) => item.id).toList(), [
        'second',
        'first',
      ]);

      fake.lastAllController.add([second, first]);
      await Future.microtask(() {});
      expect(provider.allCompetitions.map((item) => item.id).toList(), [
        'second',
        'first',
      ]);
    });

    test(
      'repeated expired snapshots do not cause client-side writes',
      () async {
        final expiredAuto = Competition(
          id: 'auto-denied',
          title: 'Auto',
          creatorId: 'user1',
          type: 'hifz',
          verificationType: 'peer',
          startPage: 1,
          endPage: 10,
          startDate: DateTime.now().subtract(const Duration(days: 30)),
          endDate: DateTime.now().subtract(const Duration(days: 1)),
          autoExtend: true,
        );
        fake.autoExtendHandler = (_) async {
          throw FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          );
        };

        provider.init('user1');
        provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
        fake.lastAllController.add([expiredAuto]);
        await Future<void>.delayed(Duration.zero);
        expect(fake.autoExtendCompetitionCalls, 0);
        expect(provider.allCompetitions.single.id, 'auto-denied');

        fake.lastAllController.add([expiredAuto]);
        fake.lastUserController.add([expiredAuto]);
        await Future<void>.delayed(Duration.zero);
        expect(fake.autoExtendCompetitionCalls, 0);
        expect(provider.allCompetitions.single.id, 'auto-denied');
      },
    );

    test('users see the same server-owned expired cycle state', () async {
      final expiredAuto = Competition(
        id: 'auto-read-only',
        title: 'Auto',
        creatorId: 'another-user',
        type: 'hifz',
        verificationType: 'peer',
        startPage: 1,
        endPage: 10,
        startDate: DateTime.now().subtract(const Duration(days: 30)),
        endDate: DateTime.now().subtract(const Duration(days: 1)),
        autoExtend: true,
      );
      provider.init('user1');
      provider.attachCatalog('user1', assistantIds: const [], isAdmin: false);
      fake.lastAllController.add([expiredAuto]);
      fake.lastUserController.add([expiredAuto]);
      await Future<void>.delayed(Duration.zero);

      expect(fake.autoExtendCompetitionCalls, 0);
      expect(provider.allCompetitions.single.id, 'auto-read-only');
      expect(provider.userCompetitions.single.id, 'auto-read-only');
    });
  });
}
