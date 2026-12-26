import 'package:alsheikh_app/core/models/competition.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 7, 24, 12);
  final future = now.add(const Duration(days: 1));
  final expired = now.subtract(const Duration(seconds: 1));

  group('isRecitationCompetitionLaunchable', () {
    test('active and legacy null or absent statuses use a valid end date', () {
      expect(
        isRecitationCompetitionLaunchable(
          rawStatus: 'active',
          hasStoredStatus: true,
          endDate: future,
          now: now,
        ),
        isTrue,
      );
      expect(
        isRecitationCompetitionLaunchable(
          rawStatus: null,
          hasStoredStatus: true,
          endDate: future,
          now: now,
        ),
        isTrue,
      );
      expect(
        isRecitationCompetitionLaunchable(
          rawStatus: null,
          hasStoredStatus: false,
          endDate: future,
          now: now,
        ),
        isTrue,
      );
    });

    test('completed, malformed, expired, and missing dates are rejected', () {
      for (final status in <Object?>['completed', 'unknown', 1]) {
        expect(
          isRecitationCompetitionLaunchable(
            rawStatus: status,
            hasStoredStatus: true,
            endDate: future,
            now: now,
          ),
          isFalse,
        );
      }
      expect(
        isRecitationCompetitionLaunchable(
          rawStatus: 'active',
          hasStoredStatus: true,
          endDate: expired,
          now: now,
        ),
        isFalse,
      );
      expect(
        isRecitationCompetitionLaunchable(
          rawStatus: null,
          hasStoredStatus: false,
          endDate: null,
          now: now,
        ),
        isFalse,
      );
    });
  });

  test('Competition.toFirestore persists status', () {
    final competition = Competition(
      id: 'competition-1',
      title: 'Test',
      creatorId: 'creator-1',
      type: 'recitation',
      verificationType: 'peer',
      startPage: 1,
      endPage: 30,
      startDate: now,
      endDate: future,
      status: 'completed',
    );

    expect(competition.toFirestore()['status'], 'completed');
  });
}
