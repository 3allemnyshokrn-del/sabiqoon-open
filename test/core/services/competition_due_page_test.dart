import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/competition_request_firestore.dart';

const _competition = 'competition';
const _student = 'student';

class _User extends Fake implements User {
  @override
  String get uid => _student;
}

class _Auth extends Fake implements FirebaseAuth {
  @override
  User get currentUser => _User();
}

void main() {
  late CompetitionRequestFirestore db;
  late CompetitionService service;
  late Map<String, dynamic> competition;
  late Map<String, dynamic> progress;

  setUp(() {
    db = CompetitionRequestFirestore();
    service = CompetitionService(firestore: db, auth: _Auth());
    competition = {
      'creatorId': 'creator',
      'cycleId': 'current-cycle',
      'cycleNumber': 2,
      'status': 'active',
      'startPage': 1,
      'endPage': 4,
      'startDate': DateTime.now().subtract(const Duration(days: 1)),
      'endDate': DateTime.now().add(const Duration(days: 1)),
      'participants': [_student],
    };
    progress = {
      'cycleId': 'current-cycle',
      'completedPages': [1, 3],
      'pendingRecitationPages': [2],
    };
    db.documents['competitions/$_competition'] = competition;
    db.documents['competitions/$_competition/progress/$_student'] = progress;
    for (var page = 1; page <= 4; page++) {
      db.documents['boards/b$page'] = {
        'pageNumber': page,
        'boardId': page,
        'partId': 1,
      };
    }
  });

  for (final type in ['recitation', 'hifz']) {
    test(
      '$type opens the earliest unapproved page in the active cycle',
      () async {
        competition['type'] = type;
        final resolve = type == 'recitation'
            ? service.resolveRecitationCompetitionStart
            : service.resolveHifzCompetitionStart;
        Future<int?> page() async => (await resolve(
          competitionId: _competition,
          studentId: _student,
          serverFresh: true,
        )).startBoard.pageNumber;

        expect(await page(), 2);
        progress['completedPages'] = [1, 2, 3];
        expect(await page(), 4);
        progress['completedPages'] = [1, 2, 3, 4];
        await expectLater(page(), throwsA(isA<NoRecitationPagesRemaining>()));

        progress['cycleId'] = 'previous-cycle';
        expect(await page(), 1);
        progress.remove('cycleId');
        expect(await page(), 1);

        competition.remove('cycleId');
        competition['cycleNumber'] = 1;
        progress['completedPages'] = [1, 3];
        expect(
          await page(),
          2,
          reason: 'an original legacy cycle keeps progress',
        );
      },
    );
  }

  test(
    'Tadabbur opens the earliest unapproved manifest page in its cycle',
    () async {
      competition.addAll({
        'type': 'tadabbur',
        'manifestState': 'ready',
        'manifestHash': 'manifest-hash',
      });
      final path = 'competitions/$_competition/tadabburCycles/current-cycle';
      db.documents[path] = {
        'status': 'ready',
        'manifestHash': 'manifest-hash',
        'totalEligiblePages': 4,
      };
      for (var page = 1; page <= 4; page++) {
        db.documents['$path/manifest/$page'] = {
          'pageNumber': page,
          'boardDocId': 'b$page',
          'tadabburText': 'نص التدبر',
          'questions': [
            {
              'question': 'سؤال',
              'options': ['أ', 'ب'],
              'isMandatory': true,
            },
          ],
        };
      }
      Future<int> page() async =>
          (await service.resolveTadabburCompetitionStart(
            competitionId: _competition,
            studentId: _student,
            serverFresh: true,
          )).pageNumber;

      expect(await page(), 2);
      progress['completedPages'] = [1, 2, 3];
      expect(await page(), 4);
      progress['completedPages'] = [1, 2, 3, 4];
      await expectLater(page(), throwsA(isA<NoTadabburPagesRemaining>()));
      progress['cycleId'] = 'previous-cycle';
      await expectLater(page(), throwsStateError);
    },
  );
}
