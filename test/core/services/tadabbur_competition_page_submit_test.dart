import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/competition_request_firestore.dart';

void main() {
  test('submits one page with every choice in a single callable', () async {
    final names = <String>[];
    final payloads = <Map<String, dynamic>>[];
    final service = CompetitionService(
      firestore: CompetitionRequestFirestore(),
      createCallable: (name, payload) async {
        names.add(name);
        payloads.add(payload);
        return {
          'success': true,
          'status': 'completed',
          'completedCount': 3,
          'totalEligiblePages': 10,
        };
      },
    );

    final result = await service.submitTadabburCompetitionPage(
      competitionId: 'competition-a',
      cycleId: 'cycle-a',
      pageNumber: 12,
      attemptId: 'a' * 32,
      answers: const {'0': 2, '1': 0, '2': 1},
    );

    expect(names, ['submitTadabburCompetitionPage']);
    expect(payloads.single, {
      'competitionId': 'competition-a',
      'cycleId': 'cycle-a',
      'pageNumber': 12,
      'attemptId': 'a' * 32,
      'answers': {'0': 2, '1': 0, '2': 1},
    });
    expect(result['status'], 'completed');
    expect(result.containsKey('isCorrect'), isFalse);
  });

  test('rejects a non-map page result', () async {
    final service = CompetitionService(
      firestore: CompetitionRequestFirestore(),
      createCallable: (_, _) async => 'unexpected',
    );
    expect(
      service.submitTadabburCompetitionPage(
        competitionId: 'competition-a',
        cycleId: 'cycle-a',
        pageNumber: 12,
        attemptId: 'a' * 32,
        answers: const {'0': 1},
      ),
      throwsStateError,
    );
  });
}
