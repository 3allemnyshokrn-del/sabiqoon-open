import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/competition_request_firestore.dart';

void main() {
  for (final type in ['recitation', 'hifz', 'tadabbur']) {
    test('$type uses the trusted create operation and reports only a count', () async {
      final db = CompetitionRequestFirestore();
      final payloads = <Map<String, dynamic>>[];
      final functionNames = <String>[];
      final counts = <int>[];
      final service = CompetitionService(
        firestore: db,
        createCallable: (name, payload) async {
          functionNames.add(name);
          payloads.add(payload);
          return {
            'success': true,
            'competitionId': 'competition-from-server',
            'excludedCount': 1,
          };
        },
      );
      const requestId = 'stable-request-id-example';
      for (var attempt = 0; attempt < 2; attempt++) {
        final id = await service.createCompetition(
          title: 'منافسة تجريبية',
          type: type,
          verificationType: type == 'recitation' ? 'none' : 'peer',
          startPage: 5,
          endPage: 6,
          startDate: DateTime.utc(2030, 1, 1),
          endDate: DateTime.utc(2030, 1, 7),
          creatorId: 'authenticated-creator',
          isAdmin: false,
          isAssistant: true,
          isGlobal: false,
          participantIds: ['linked-user'],
          requestId: requestId,
          onExcludedParticipants: counts.add,
        );
        expect(id, 'competition-from-server');
      }

      final callable = type == 'tadabbur'
          ? 'createTadabburCompetition'
          : 'createPrivateCompetition';
      expect(functionNames, [callable, callable]);
      expect(payloads.first, payloads.last);
      expect(payloads.first['participantIds'], ['linked-user']);
      expect(payloads.first['startPage'], 5);
      expect(payloads.first['endPage'], 6);
      expect(payloads.first['requestId'], requestId);
      expect(payloads.first.containsKey('creatorId'), isFalse);
      expect(payloads.first.containsKey('isAdmin'), isFalse);
      expect(counts, [1, 1]);
      expect(db.documents, isEmpty);
    });
  }
}
