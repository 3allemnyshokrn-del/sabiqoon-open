import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/core/services/competition_completion_gateway.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:test/test.dart';

import '../support/competition_request_firestore.dart';

class _RecordingCompletionGateway implements CompetitionCompletionGateway {
  final List<Map<String, dynamic>> calls = [];
  bool reject = false;

  @override
  Future<void> submitCompletion({
    required String competitionId,
    required String sessionId,
    required String studentId,
    required List<int> completedPages,
    required Map<String, dynamic> mistakes,
    required Map<String, double> pageScores,
    required List<int> recitedPages,
    required int recitedCount,
    Map<int, int> severityCounts = const {},
  }) async {
    calls.add({
      'competitionId': competitionId,
      'sessionId': sessionId,
      'studentId': studentId,
      'completedPages': completedPages,
      'mistakes': mistakes,
      'pageScores': pageScores,
      'recitedPages': recitedPages,
      'recitedCount': recitedCount,
      'severityCounts': severityCounts,
    });
    if (reject) {
      throw const CompetitionCompletionRejected('rejected by server');
    }
  }
}

dynamic _copyValue(dynamic value) {
  if (value is Map) {
    return <String, dynamic>{for (final entry in value.entries) entry.key.toString(): _copyValue(entry.value)};
  }
  if (value is List) {
    return value.map(_copyValue).toList();
  }
  return value;
}

Map<String, dynamic> _copyDocument(Map<String, dynamic> document) =>
    _copyValue(document) as Map<String, dynamic>;

void main() {
  late CompetitionRequestFirestore db;
  late CompetitionService service;

  setUp(() {
    db = CompetitionRequestFirestore();
    service = CompetitionService(firestore: db);

    db.documents.addAll({
      'competitions/comp1': {
        'title': 'Hifz Challenge',
        'type': 'hifz',
        'startPage': 1,
        'endPage': 20,
        'cycleId': 'cycle-1',
        'participants': ['student1', 'peer1'],
      },
      'competitions/comp1/sessions/session1': {
        'studentId': 'student1',
        'verifierId': 'assistant1',
        'status': 'active',
        'startPage': 1,
        'endPage': 5,
        'cycleId': 'cycle-1',
      },
      'competitions/comp1/progress/student1': {
        'studentId': 'student1',
        'completedPages': <int>[],
        'progressPercent': 0.0,
        'cycleId': 'cycle-1',
        'qualitySessionCount': 0,
        'qualityScoreAccumulated': 100.0,
      },
    });
  });

  test('joining does not fan out rank writes to other participants', () async {
    db.documents['competitions/comp1/progress/peer1'] = {
      'studentId': 'peer1',
      'completedPages': <int>[],
      'progressPercent': 0.0,
      'cycleId': 'cycle-1',
      'rank': 1,
    };
    // Any attempt to rewrite another participant's rank would now fail.
    db.forbiddenWritePaths.add('competitions/comp1/progress/peer1');

    await service.joinCompetition(
      competitionId: 'comp1',
      studentId: 'student9',
    );

    final comp = db.documents['competitions/comp1']!;
    expect((comp['participants'] as List).contains('student9'), true);
    expect(comp['participantsCount'], 3);

    final ownProgress = db.documents['competitions/comp1/progress/student9']!;
    expect(ownProgress['studentId'], 'student9');
    expect(ownProgress['rank'], 3);
    expect(ownProgress['cycleId'], 'cycle-1');
    expect(ownProgress['completedCount'], 0);
    expect(ownProgress['rankScore'], 0);

    final peerProgress = db.documents['competitions/comp1/progress/peer1']!;
    expect(peerProgress['rank'], 1);
    // No post-commit rank batch was attempted.
    expect(db.commits, isEmpty);
  });

  test('global creation seeds the creator in the same cycle', () async {
    final now = DateTime.now();
    final id = await service.createCompetition(
      title: 'Global Hifz',
      type: 'hifz',
      verificationType: 'peer',
      startPage: 1,
      endPage: 5,
      startDate: now,
      endDate: now.add(const Duration(days: 1)),
      creatorId: 'admin',
      isAdmin: true,
      isAssistant: false,
    );
    final parent = db.documents['competitions/$id']!;
    final progress = db.documents['competitions/$id/progress/admin']!;
    expect(parent['participants'], ['admin']);
    expect(progress['studentId'], 'admin');
    expect(progress['cycleId'], parent['cycleId']);
    expect(progress['rankTieAt'], isA<FieldValue>());
    expect(progress['completedPages'], isEmpty);
    expect(progress['completedCount'], 0);
  });

  test('joining still surfaces a genuine membership write rejection', () async {
    db.forbiddenWritePaths.add('competitions/comp1');

    await expectLater(
      service.joinCompetition(competitionId: 'comp1', studentId: 'student9'),
      throwsA(
        predicate(
          (e) => e is FirebaseException && e.code == 'permission-denied',
        ),
      ),
    );

    final comp = db.documents['competitions/comp1']!;
    expect((comp['participants'] as List).contains('student9'), false);
    expect(
      db.documents.containsKey('competitions/comp1/progress/student9'),
      false,
    );
  });

  test('hifz join fills seat 400 and refuses the next before writing', () async {
    final comp = db.documents['competitions/comp1']!;
    comp['participants'] = List.generate(399, (i) => 'member-$i');
    comp['participantsCount'] = 399;

    await service.joinCompetition(competitionId: 'comp1', studentId: 'last');
    await service.joinCompetition(competitionId: 'comp1', studentId: 'last');
    await expectLater(
      service.joinCompetition(competitionId: 'comp1', studentId: 'extra'),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('400 مشارك'))),
    );
    expect(db.documents['competitions/comp1']!['participantsCount'], 400);
    expect(db.documents['competitions/comp1/progress/last'], isNotNull);
    expect(db.documents['competitions/comp1/progress/extra'], isNull);
  });

  test('completeSession calls the server gateway exactly once with the full payload', () async {
    final gateway = _RecordingCompletionGateway();
    final gatewayService = CompetitionService(
      firestore: db,
      completionGateway: gateway,
    );
    final mistakes = {
      'list': [
        {'severity': 2, 'pageNumber': 1},
      ],
    };
    final pageScores = {'1': 95.0, '2': 90.0};
    final severityCounts = {2: 1};

    await gatewayService.completeSession(
      competitionId: 'comp1',
      sessionId: 'session1',
      studentId: 'student1',
      completedPages: [1, 2],
      mistakes: mistakes,
      pageScores: pageScores,
      recitedPages: [1, 2],
      recitedCount: 2,
      severityCounts: severityCounts,
    );

    expect(gateway.calls, hasLength(1));
    final call = gateway.calls.single;
    expect(call['competitionId'], 'comp1');
    expect(call['sessionId'], 'session1');
    expect(call['studentId'], 'student1');
    expect(call['completedPages'], [1, 2]);
    expect(call['mistakes'], mistakes);
    expect(call['pageScores'], pageScores);
    expect(call['recitedPages'], [1, 2]);
    expect(call['recitedCount'], 2);
    expect(call['severityCounts'], severityCounts);
  });

  test('gateway errors reach the caller and no direct write follows', () async {
    final gateway = _RecordingCompletionGateway()..reject = true;
    final gatewayService = CompetitionService(
      firestore: db,
      completionGateway: gateway,
    );
    final sessionPath = 'competitions/comp1/sessions/session1';
    final progressPath = 'competitions/comp1/progress/student1';
    final sessionBefore = _copyDocument(db.documents[sessionPath]!);
    final progressBefore = _copyDocument(db.documents[progressPath]!);
    const expectedError = CompetitionCompletionRejected('rejected by server');

    await expectLater(
      gatewayService.completeSession(
        competitionId: 'comp1',
        sessionId: 'session1',
        studentId: 'student1',
        completedPages: [1],
        mistakes: {'list': []},
        pageScores: {'1': 95.0},
        recitedPages: [1],
      ),
      throwsA(same(expectedError)),
    );

    expect(gateway.calls, hasLength(1));
    expect(db.documents[sessionPath], equals(sessionBefore));
    expect(db.documents[progressPath], equals(progressBefore));
  });

  test('completeSession never writes session or progress directly', () async {
    final gateway = _RecordingCompletionGateway();
    final gatewayService = CompetitionService(
      firestore: db,
      completionGateway: gateway,
    );
    final sessionPath = 'competitions/comp1/sessions/session1';
    final progressPath = 'competitions/comp1/progress/student1';
    final sessionBefore = _copyDocument(db.documents[sessionPath]!);
    final progressBefore = _copyDocument(db.documents[progressPath]!);

    await gatewayService.completeSession(
      competitionId: 'comp1',
      sessionId: 'session1',
      studentId: 'student1',
      completedPages: [1],
      mistakes: {'list': []},
      pageScores: {'1': 95.0},
      recitedPages: [1],
    );

    expect(gateway.calls, hasLength(1));
    expect(db.documents[sessionPath], equals(sessionBefore));
    expect(db.documents[progressPath], equals(progressBefore));
  });

  test('completeSession never creates a progress document from the client', () async {
    final gateway = _RecordingCompletionGateway();
    final gatewayService = CompetitionService(
      firestore: db,
      completionGateway: gateway,
    );
    const progressPath = 'competitions/comp1/progress/student1';
    db.documents.remove(progressPath);

    await gatewayService.completeSession(
      competitionId: 'comp1',
      sessionId: 'session1',
      studentId: 'student1',
      completedPages: [1],
      mistakes: {'list': []},
      pageScores: {'1': 95.0},
      recitedPages: [1],
    );

    expect(gateway.calls, hasLength(1));
    expect(db.documents.containsKey(progressPath), isFalse);
  });

  test('server completion rejection is never treated as success', () async {
    final gateway = _RecordingCompletionGateway()..reject = true;
    final gatewayService = CompetitionService(
      firestore: db,
      completionGateway: gateway,
    );

    await expectLater(
      gatewayService.completeSession(
        competitionId: 'comp1',
        sessionId: 'session1',
        studentId: 'student1',
        completedPages: [1],
        mistakes: {'list': []},
        pageScores: {'1': 95.0},
        recitedPages: [1],
      ),
      throwsA(isA<CompetitionCompletionRejected>()),
    );
    expect(gateway.calls, hasLength(1));
  });

  test('Next recitation request correctly identifies missingPages and pageToStart', () {
    // Case 1: Pages 1, 2, 4, 5 completed (Page 3 missing in middle)
    final completed1 = [1, 2, 4, 5];
    final missing1 = <int>[];
    int pageToStart1 = 1;
    final max1 = completed1.reduce((a, b) => a > b ? a : b);
    for (int p = 1; p < max1; p++) {
      if (!completed1.contains(p)) missing1.add(p);
    }
    if (max1 >= 1 && max1 < 20) {
      pageToStart1 = max1 + 1;
    }
    expect(missing1, [3]);
    expect(pageToStart1, 6);

    // Case 2: Pages 1, 2, 3, 4 completed (Page 5 missing at end of chunk)
    final completed2 = [1, 2, 3, 4];
    final missing2 = <int>[];
    int pageToStart2 = 1;
    final max2 = completed2.reduce((a, b) => a > b ? a : b);
    for (int p = 1; p < max2; p++) {
      if (!completed2.contains(p)) missing2.add(p);
    }
    if (max2 >= 1 && max2 < 20) {
      pageToStart2 = max2 + 1;
    }
    expect(missing2, isEmpty);
    expect(pageToStart2, 5);

    // Case 3: 0 pages completed
    final completed3 = <int>[];
    final missing3 = <int>[];
    int pageToStart3 = 1;
    if (completed3.isNotEmpty) {
      final max3 = completed3.reduce((a, b) => a > b ? a : b);
      for (int p = 1; p < max3; p++) {
        if (!completed3.contains(p)) missing3.add(p);
      }
      pageToStart3 = max3 + 1;
    }
    expect(missing3, isEmpty);
    expect(pageToStart3, 1);
  });

  test('fake transaction rejects read after write with READ_AFTER_WRITE', () async {
    expect(
      () => db.runTransaction((tx) async {
        final ref = db.collection('competitions').doc('comp1');
        tx.update(ref, {'title': 'New Title'});
        // Reading after writing must throw
        await tx.get(ref);
      }),
      throwsA(predicate((e) => e.toString().contains('READ_AFTER_WRITE'))),
    );
  });

  test('fake transaction does not leak staged writes when aborted', () async {
    final originalTitle = db.documents['competitions/comp1']!['title'];
    try {
      await db.runTransaction((tx) async {
        final ref = db.collection('competitions').doc('comp1');
        await tx.get(ref);
        tx.update(ref, {'title': 'Mutated Title'});
        throw Exception('Simulated abort');
      });
    } catch (_) {}

    expect(db.documents['competitions/comp1']!['title'], originalTitle);
  });

  test('resolveRecitationRequestTarget treats empty pendingRecitationPages as explicit empty and ignores old sessions', () async {
    final comp = Competition(
      id: 'comp1',
      title: 'Hifz Challenge',
      type: 'hifz',
      startPage: 1,
      endPage: 20,
      startDate: DateTime(2026),
      endDate: DateTime(2026, 12, 31),
      participants: ['student1'],
      creatorId: 'creator',
      verificationType: 'peer',
      cycleId: 'cycle-1',
    );

    // Progress document has explicitly empty pendingRecitationPages list
    db.documents['competitions/comp1/progress/student1'] = {
      'studentId': 'student1',
      'completedPages': [1],
      'pendingRecitationPages': <int>[],
      'cycleId': 'cycle-1',
    };

    // Old completed session exists with required pages 1..5, where 2..5 were not accredited
    db.documents['competitions/comp1/sessions/old_session'] = {
      'studentId': 'student1',
      'status': 'completed',
      'cycleId': 'cycle-1',
      'startPage': 1,
      'endPage': 5,
      'requiredPages': [1, 2, 3, 4, 5],
      'completedPages': [1],
      'endedAt': DateTime.now().toIso8601String(),
    };

    final target = await CompetitionService.resolveRecitationRequestTarget(
      comp: comp,
      studentId: 'student1',
      firestore: db,
    );

    // Must NOT fall back to old session because pendingRecitationPages exists as []
    expect(target.missingPages, isEmpty);
    // Next page after maxCompleted (1) is 2
    expect(target.pageToStart, 2);
  });

  test('resolveRecitationRequestTarget ignores completed sessions from a previous cycle for legacy progress documents', () async {
    final comp = Competition(
      id: 'comp1',
      title: 'Hifz Challenge Cycle 2',
      type: 'hifz',
      startPage: 1,
      endPage: 20,
      startDate: DateTime(2026),
      endDate: DateTime(2026, 12, 31),
      participants: ['student1'],
      creatorId: 'creator',
      verificationType: 'peer',
      cycleId: 'cycle-2',
    );

    // Legacy progress doc for active cycle-2 (lacks pendingRecitationPages field entirely)
    db.documents['competitions/comp1/progress/student1'] = {
      'studentId': 'student1',
      'completedPages': <int>[],
      'cycleId': 'cycle-2',
    };

    // Old completed session from previous cycle-1
    db.documents['competitions/comp1/sessions/old_cycle_session'] = {
      'studentId': 'student1',
      'status': 'completed',
      'cycleId': 'cycle-1',
      'startPage': 1,
      'endPage': 5,
      'requiredPages': [1, 2, 3, 4, 5],
      'completedPages': [1],
      'endedAt': DateTime.now().toIso8601String(),
    };

    final target = await CompetitionService.resolveRecitationRequestTarget(
      comp: comp,
      studentId: 'student1',
      firestore: db,
    );

    // Must NOT pull pages from previous cycle-1 session
    expect(target.missingPages, isEmpty);
    // Starts at competition startPage (1)
    expect(target.pageToStart, 1);
  });
}
