import 'package:alsheikh_app/core/models/competition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Competition.acceptsRecitationSwipe', () {
    final now = DateTime(2026, 11, 23, 12);

    Competition fixture({
      String type = 'recitation',
      String status = 'active',
      bool renewing = false,
      List<String> participants = const ['student'],
      DateTime? startDate,
      DateTime? endDate,
    }) => Competition(
      id: 'c',
      title: 'منافسة',
      creatorId: 'creator',
      type: type,
      verificationType: 'none',
      startPage: 10,
      endPage: 20,
      startDate: startDate ?? now.subtract(const Duration(days: 1)),
      endDate: endDate ?? now.add(const Duration(days: 1)),
      status: status,
      participants: participants,
      isRenewing: renewing,
    );

    test('accepts only this member, active window, and page range', () {
      expect(
        fixture().acceptsRecitationSwipe(
          studentUid: 'student',
          page: 10,
          at: now,
        ),
        isTrue,
      );
      for (final item in [
        (competition: fixture(type: 'hifz'), page: 10, uid: 'student'),
        (competition: fixture(status: 'completed'), page: 10, uid: 'student'),
        (competition: fixture(renewing: true), page: 10, uid: 'student'),
        (
          competition: fixture(participants: const ['other']),
          page: 10,
          uid: 'student',
        ),
        (competition: fixture(), page: 9, uid: 'student'),
        (competition: fixture(), page: 21, uid: 'student'),
        (
          competition: fixture(startDate: now.add(const Duration(seconds: 1))),
          page: 10,
          uid: 'student',
        ),
        (
          competition: fixture(
            endDate: now.subtract(const Duration(seconds: 1)),
          ),
          page: 10,
          uid: 'student',
        ),
      ]) {
        expect(
          item.competition.acceptsRecitationSwipe(
            studentUid: item.uid,
            page: item.page,
            at: now,
          ),
          isFalse,
        );
      }
    });
  });

  group('Competition model — defaultVerificationRoute', () {
    test('defaultVerificationRoute is null for legacy competition', () {
      final comp = Competition(
        id: 'legacy-1',
        title: 'Legacy',
        creatorId: 'creator-1',
        type: 'hifz',
        verificationType: 'designated',
        designatedAssistantId: 'assistant-1',
        startPage: 1,
        endPage: 10,
        startDate: DateTime(2026),
        endDate: DateTime(2026, 12),
        participants: ['creator-1'],
      );

      expect(comp.defaultVerificationRoute, isNull);
    });

    test(
      'defaultVerificationRoute round-trips via toFirestore/fromFirestore',
      () {
        final original = Competition(
          id: 'new-route-1',
          title: 'New Route',
          creatorId: 'creator-1',
          type: 'hifz',
          verificationType: 'peer',
          defaultVerificationRoute: 'assistants',
          startPage: 1,
          endPage: 10,
          startDate: DateTime(2026),
          endDate: DateTime(2026, 12),
          participants: ['creator-1'],
        );

        final data = original.toFirestore();
        final restored = Competition.fromFirestore(original.id, data);

        expect(restored.defaultVerificationRoute, 'assistants');
        expect(restored.id, original.id);
        expect(restored.type, 'hifz');
        expect(restored.verificationType, 'peer');
      },
    );

    test('toFirestore omits defaultVerificationRoute when null', () {
      final comp = Competition(
        id: 'legacy-2',
        title: 'Legacy 2',
        creatorId: 'creator-1',
        type: 'hifz',
        verificationType: 'designated',
        startPage: 1,
        endPage: 10,
        startDate: DateTime(2026),
        endDate: DateTime(2026, 12),
      );

      final data = comp.toFirestore();

      expect(data.containsKey('defaultVerificationRoute'), isTrue);
      expect(data['defaultVerificationRoute'], isNull);
    });

    test(
      'creatorRole round-trips and legacy data falls back from isGlobal',
      () {
        final assistant = Competition(
          id: 'assistant-comp',
          title: 'Assistant',
          creatorId: 'assistant-1',
          creatorRole: 'assistant',
          type: 'recitation',
          verificationType: 'none',
          startPage: 1,
          endPage: 2,
          startDate: DateTime(2026),
          endDate: DateTime(2026, 1, 1, 23, 59, 59),
          isGlobal: false,
        );
        final restored = Competition.fromFirestore(
          assistant.id,
          assistant.toFirestore(),
        );
        expect(restored.creatorRole, 'assistant');

        final legacy = Competition.fromFirestore('legacy-admin', {
          'creatorId': 'admin-1',
          'isGlobal': true,
        });
        expect(legacy.creatorRole, 'admin');
      },
    );

    test('weekly Friday recurrence round-trips', () {
      final original = Competition(
        id: 'kahf-weekly',
        title: 'تحدي قراءة سورة الكهف',
        creatorId: 'admin-1',
        creatorRole: 'admin',
        type: 'recitation',
        verificationType: 'none',
        startPage: 293,
        endPage: 304,
        startDate: DateTime(2026, 9, 4),
        endDate: DateTime(2026, 9, 4, 23, 59, 59),
        isGlobal: true,
        autoExtend: true,
        durationDays: 1,
        recurrenceType: 'weekly_friday',
        recurrenceTimeZone: 'Asia/Riyadh',
        cycleId: 'kahf-weekly-cycle-2026-09-04',
      );

      final restored = Competition.fromFirestore(
        original.id,
        original.toFirestore(),
      );

      expect(restored.recurrenceType, 'weekly_friday');
      expect(restored.recurrenceTimeZone, 'Asia/Riyadh');
      expect(restored.cycleId, 'kahf-weekly-cycle-2026-09-04');
      expect(restored.autoExtend, isTrue);
      expect(restored.durationDays, 1);
    });

    test(
      'reads the server renewal marker without writing it from the client',
      () {
        final competition = Competition.fromFirestore('renewing', {
          'title': 'دورة أسبوعية',
          'creatorId': 'admin-1',
          'type': 'recitation',
          'verificationType': 'none',
          'startPage': 1,
          'endPage': 20,
          'startDate': DateTime(2026, 11, 1),
          'endDate': DateTime(2026, 11, 7),
          'renewalState': {'phase': 'progress'},
        });

        expect(competition.isRenewing, isTrue);
        expect(competition.toFirestore().containsKey('renewalState'), isFalse);
      },
    );

    test('reads Tadabbur eligible page count as a server-owned field', () {
      final competition = Competition.fromFirestore('tadabbur-comp', {
        'title': 'تدبر سورة البقرة',
        'creatorId': 'assistant-1',
        'type': 'tadabbur',
        'verificationType': 'peer',
        'startPage': 1,
        'endPage': 20,
        'startDate': DateTime(2026, 11, 23),
        'endDate': DateTime(2026, 11, 30),
        'isGlobal': false,
        'manifestCount': 7,
      });

      expect(competition.tadabburEligiblePagesCount, 7);
      expect(competition.toFirestore().containsKey('manifestCount'), isFalse);
    });
  });

  group('Competition.canBeManuallyReactivatedBy', () {
    Competition fixture({
      bool isGlobal = false,
      String creatorRole = 'assistant',
      String type = 'hifz',
      String? recurrenceType,
    }) => Competition(
      id: 'c',
      title: 'منافسة',
      creatorId: 'owner',
      creatorRole: creatorRole,
      type: type,
      verificationType: 'none',
      startPage: 1,
      endPage: 5,
      startDate: DateTime(2026, 11, 1),
      endDate: DateTime(2026, 11, 7),
      isGlobal: isGlobal,
      recurrenceType: recurrenceType,
    );

    test('allows only the original assistant owner or a current admin', () {
      final private = fixture();
      expect(
        private.canBeManuallyReactivatedBy(actorUid: 'owner', isAdmin: false),
        isTrue,
      );
      expect(
        private.canBeManuallyReactivatedBy(actorUid: 'student', isAdmin: false),
        isFalse,
      );
      expect(
        fixture(
          creatorRole: 'student',
        ).canBeManuallyReactivatedBy(actorUid: 'owner', isAdmin: false),
        isFalse,
      );
      expect(
        fixture(
          isGlobal: true,
        ).canBeManuallyReactivatedBy(actorUid: 'admin', isAdmin: true),
        isTrue,
      );
    });

    test(
      'hides automatic Friday and Tadabbur cycles from manual reactivation',
      () {
        expect(
          fixture(
            recurrenceType: 'weekly_friday',
          ).canBeManuallyReactivatedBy(actorUid: 'admin', isAdmin: true),
          isFalse,
        );
        expect(
          fixture(
            type: 'tadabbur',
          ).canBeManuallyReactivatedBy(actorUid: 'owner', isAdmin: false),
          isFalse,
        );
      },
    );
  });
}
