import 'package:alsheikh_app/core/services/relationship_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RelationshipService', () {
    test('normalizes uid whitespace before linking', () {
      expect(RelationshipService.normalizeUid(' student-1 '), 'student-1');
    });

    test('rejects empty user ids', () {
      expect(
        () => RelationshipService.validateLink(
          studentUid: ' ',
          assistantUid: 'assistant-1',
        ),
        throwsArgumentError,
      );
    });

    test('rejects linking a user to themselves', () {
      expect(
        () => RelationshipService.validateLink(
          studentUid: 'user-1',
          assistantUid: ' user-1 ',
        ),
        throwsArgumentError,
      );
    });
  });
}
