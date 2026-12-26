import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/services/competition_completion_gateway.dart';
import 'package:alsheikh_app/core/services/competition_notification_gateway.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';
import '../support/competition_request_firestore.dart';

class _JourneyCompletionGateway implements CompetitionCompletionGateway {
  _JourneyCompletionGateway(this.firestore);

  final CompetitionRequestFirestore firestore;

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
    final session =
        firestore.documents['competitions/$competitionId/sessions/$sessionId'];
    session?['status'] = 'completed';

    final competition = firestore.documents['competitions/$competitionId'];
    final progress =
        firestore.documents['competitions/$competitionId/progress/$studentId'];
    if (competition == null || progress == null) return;

    final startPage = competition['startPage'] as int;
    final endPage = competition['endPage'] as int;
    final existingPages =
        (progress['completedPages'] as List? ?? const <int>[]).whereType<int>();
    final newlyCompletedPages = completedPages
        .where((page) => page >= startPage && page <= endPage)
        .toSet();
    final mergedPages =
        {...existingPages, ...newlyCompletedPages}.toList()..sort();
    final completedPagesInRange = mergedPages
        .where((page) => page >= startPage && page <= endPage)
        .length;
    final totalPages = endPage - startPage + 1;

    progress['completedPages'] = mergedPages;
    progress['progressPercent'] = totalPages > 0
        ? completedPagesInRange / totalPages * 100
        : 0.0;
  }
}

class _NoopNotificationGateway implements CompetitionNotificationGateway {
  @override
  Future<void> sendNotifications(
    List<Map<String, dynamic>> notifications,
  ) async {}
}

void main() {
  group('Competition End-to-End Test Journey', () {
    late CompetitionRequestFirestore db;
    late CompetitionService service;

    setUp(() {
      db = CompetitionRequestFirestore();
      service = CompetitionService(
        firestore: db,
        completionGateway: _JourneyCompletionGateway(db),
        notificationGateway: _NoopNotificationGateway(),
        createCallable: (functionName, data) async {
          expect(functionName, 'createPrivateCompetition');
          const competitionId = 'created-competition';
          const creatorId = 'creator-user';
          db.documents['competitions/$competitionId'] = {
            'creatorId': creatorId,
            'creatorRole': 'assistant',
            'title': data['title'],
            'type': data['type'],
            'verificationType': 'peer',
            'defaultVerificationRoute': data['defaultVerificationRoute'],
            'startPage': data['startPage'],
            'endPage': data['endPage'],
            'startDate': DateTime.fromMillisecondsSinceEpoch(data['startDateMillis'] as int),
            'endDate': DateTime.fromMillisecondsSinceEpoch(data['endDateMillis'] as int),
            'participants': [creatorId],
            'participantsCount': 1,
            'status': 'active',
            'cycleId': competitionId,
          };
          db.documents['competitions/$competitionId/progress/$creatorId'] = {
            'cycleId': competitionId,
            'completedPages': <int>[],
            'progressPercent': 0,
          };
          return {'success': true, 'competitionId': competitionId, 'excludedCount': 0};
        },
      );
    });

    test('Full Journey: Create, Join, Cancel, Assistant Accreditation, and Peer Accreditation', () async {
      const creatorId = 'creator-user';
      const studentId = 'student-user';
      const assistantId = 'linked-assistant-ext'; // NOT a competition participant
      const peerId = 'peer-competitor';

      // Seed student user with linked assistant
      db.documents['users/$studentId'] = {
        'fullName': 'الطالب التجريبي',
        'assistants': [assistantId],
      };
      db.documents['users/$assistantId'] = {
        'fullName': 'المساعد المرتبط',
        'role': 'assistant',
      };
      db.documents['users/$peerId'] = {
        'fullName': 'القرين المنافس',
        'role': 'student',
      };

      // ── Step 1: Create competition and Join ──────────────────────────────
      // Creator creates a 10-page competition (pages 1 to 10)
      final createdCompId = await service.createCompetition(
        title: 'تحدي الحفظ التجريبي',
        type: 'hifz',
        verificationType: 'peers',
        defaultVerificationRoute: 'peers',
        startPage: 1,
        endPage: 10,
        startDate: DateTime.now().subtract(const Duration(hours: 1)),
        endDate: DateTime.now().add(const Duration(days: 7)),
        creatorId: creatorId,
        isAdmin: false,
        isAssistant: true,
        participantIds: [creatorId],
        requestId: 'stable-e2e-request-id',
      );

      expect(createdCompId, isNotEmpty);

      // Verify competition doc exists in db
      final compData = db.documents['competitions/$createdCompId']!;
      expect(compData['startPage'], 1);
      expect(compData['endPage'], 10);
      expect(compData['cycleId'], isNotNull);
      final cycleId = compData['cycleId'] as String;

      // Student and Peer join the competition
      await service.joinCompetition(competitionId: createdCompId, studentId: studentId);
      await service.joinCompetition(competitionId: createdCompId, studentId: peerId);

      // Verify participants updated
      final updatedComp = db.documents['competitions/$createdCompId']!;
      expect(updatedComp['participants'], containsAll([creatorId, studentId, peerId]));
      expect(updatedComp['participants'], isNot(contains(assistantId))); // Assistant is NOT participant

      // Verify clean initial progress documents
      final studentProgressInitial = db.documents['competitions/$createdCompId/progress/$studentId']!;
      expect(studentProgressInitial['completedPages'], isEmpty);
      expect(studentProgressInitial['progressPercent'], 0.0);
      expect(studentProgressInitial['cycleId'], cycleId);

      // ── Step 2: Recitation Request Creation & Cancellation ─────────────
      // Student creates request for pages 1 to 5 targeting peer
      final sessionId1 = await service.requestSession(
        competitionId: createdCompId,
        studentId: studentId,
        startPage: 1,
        endPage: 5,
        requiredPages: [1, 2, 3, 4, 5],
        verificationRoute: 'peers',
        targetPeerUid: peerId,
      );

      final session1 = db.documents['competitions/$createdCompId/sessions/$sessionId1']!;
      expect(session1['status'], 'pending');
      expect(session1['targetPeerUid'], peerId);
      expect(session1['requiredPages'], [1, 2, 3, 4, 5]);

      // Student cancels the request
      await service.cancelSession(
        competitionId: createdCompId,
        sessionId: sessionId1,
        cancelledBy: studentId,
      );

      // Verify session is cancelled atomically with cancelledBy and endedAt
      final session1Cancelled = db.documents['competitions/$createdCompId/sessions/$sessionId1']!;
      expect(session1Cancelled['status'], 'cancelled');
      expect(session1Cancelled['cancelledBy'], studentId);
      expect(session1Cancelled['endedAt'], isNotNull);

      // Verify student progress is untouched by cancelled session
      final studentProgressAfterCancel = db.documents['competitions/$createdCompId/progress/$studentId']!;
      expect(studentProgressAfterCancel['completedPages'], isEmpty);

      // ── Step 3: Assistant (Non-participant) Request & Partial Accreditation ──
      // Student creates request targeting linked assistant (who is not in participants)
      final sessionId2 = await service.requestSession(
        competitionId: createdCompId,
        studentId: studentId,
        startPage: 1,
        endPage: 5,
        requiredPages: [1, 2, 3, 4, 5],
        verificationRoute: 'assistants',
        targetAssistantUid: assistantId,
      );

      // Assistant accepts session
      await service.acceptSession(
        competitionId: createdCompId,
        sessionId: sessionId2,
        verifierId: assistantId,
      );

      final session2Active = db.documents['competitions/$createdCompId/sessions/$sessionId2']!;
      expect(session2Active['status'], 'active');
      expect(session2Active['verifierId'], assistantId);
      expect(session2Active['isPeerSession'], isFalse);

      // Assistant completes session: accrediting ONLY page 1 out of 5
      // 5 requested: [1, 2, 3, 4, 5]. Accredited: [1] (score 85). Remaining [2, 3, 4, 5] failed.
      await service.completeSession(
        competitionId: createdCompId,
        sessionId: sessionId2,
        studentId: studentId,
        mistakes: {'1': []},
        qualityPassed: true,
        qualityScore: 85.0,
        completedPages: [1],
        pageScores: {'1': 85},
      );

      // Verify session outcome
      final session2Completed = db.documents['competitions/$createdCompId/sessions/$sessionId2']!;
      expect(session2Completed['status'], 'completed');

      // Verify student progress document
      final studentProgressAfterAssistant = db.documents['competitions/$createdCompId/progress/$studentId']!;
      expect(studentProgressAfterAssistant['completedPages'], [1]);
      expect(studentProgressAfterAssistant['progressPercent'], 10.0); // 1 of 10 pages = 10%

      // ── Step 5: Peer Competitor Request & Further Accreditation ───────
      // Student creates request for remaining pages [2, 3, 4, 5] targeting peer
      final sessionId3 = await service.requestSession(
        competitionId: createdCompId,
        studentId: studentId,
        startPage: 2,
        endPage: 5,
        requiredPages: [2, 3, 4, 5],
        verificationRoute: 'peers',
        targetPeerUid: peerId,
      );

      // Peer accepts session
      await service.acceptSession(
        competitionId: createdCompId,
        sessionId: sessionId3,
        verifierId: peerId,
      );

      final session3Active = db.documents['competitions/$createdCompId/sessions/$sessionId3']!;
      expect(session3Active['status'], 'active');
      expect(session3Active['verifierId'], peerId);
      expect(session3Active['isPeerSession'], isTrue);

      // Peer completes session: accrediting pages 2 and 3 (scores 90, 95)
      await service.completeSession(
        competitionId: createdCompId,
        sessionId: sessionId3,
        studentId: studentId,
        mistakes: {'2': [], '3': []},
        qualityPassed: true,
        qualityScore: 92.5,
        completedPages: [2, 3],
        pageScores: {'2': 90, '3': 95},
      );

      // Verify final student progress document
      final studentProgressFinal = db.documents['competitions/$createdCompId/progress/$studentId']!;
      // Total completed pages: [1, 2, 3]
      expect(studentProgressFinal['completedPages'], [1, 2, 3]);
      expect(studentProgressFinal['progressPercent'], 30.0); // 3 of 10 pages = 30%

      // Rank is derived by the standings flow; completion must not fan out
      // client writes to the other participants' progress documents.
    });
  });
}
