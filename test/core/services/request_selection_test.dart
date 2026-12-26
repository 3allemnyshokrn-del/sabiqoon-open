import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/recitation_request.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';

RecitationRequest req(
  String id, {
  String status = 'open',
  Map<String, dynamic>? pendingAcceptance,
  DateTime? scheduledAt,
}) {
  return RecitationRequest(
    id: id,
    studentUid: 'student',
    studentName: 'طالب',
    assistantUids: const ['a1'],
    createdAt: DateTime(2026, 12, 12, 8),
    status: status,
    scheduledAt: scheduledAt,
    pendingAcceptance: pendingAcceptance,
  );
}

Map<String, dynamic> pendingWithExpiry(dynamic expiresAt) =>
    <String, dynamic>{'assistantUid': 'a1', 'expiresAt': expiresAt};

void main() {
  final now = DateTime(2026, 12, 12, 12, 0);

  group('selectStudentRecitationRequest', () {
    test('valid pending beats an earlier expired pending and a plain open one',
        () {
      final expired = req(
        'expired',
        pendingAcceptance: pendingWithExpiry(
          Timestamp.fromDate(now.subtract(const Duration(minutes: 1))),
        ),
      );
      final valid = req(
        'valid',
        pendingAcceptance: pendingWithExpiry(
          Timestamp.fromDate(now.add(const Duration(minutes: 5))),
        ),
      );
      final open = req('open');
      final selected = FirestoreService.selectStudentRecitationRequest(
        [expired, valid, open],
        now,
      );
      expect(selected?.id, 'valid');
    });

    test('expired-only falls back to the first open request', () {
      final expired = req(
        'expired',
        status: 'claimed',
        pendingAcceptance: pendingWithExpiry(
          now.subtract(const Duration(minutes: 1)),
        ),
      );
      final first = req('first');
      final second = req('second');
      final selected = FirestoreService.selectStudentRecitationRequest(
        [expired, first, second],
        now,
      );
      expect(selected?.id, 'first');
    });

    test('empty list returns null', () {
      expect(
        FirestoreService.selectStudentRecitationRequest(const [], now),
        isNull,
      );
    });

    test('parseAcceptanceExpiry handles Timestamp, DateTime and ISO String',
        () {
      expect(FirestoreService.parseAcceptanceExpiry(Timestamp.fromDate(now)), now);
      expect(FirestoreService.parseAcceptanceExpiry(now), now);
      expect(
        FirestoreService.parseAcceptanceExpiry(now.toIso8601String()),
        now,
      );
      expect(FirestoreService.parseAcceptanceExpiry('not-a-date'), isNull);
      expect(FirestoreService.parseAcceptanceExpiry(42), isNull);
    });
  });

  group('selectNextScheduledSession', () {
    test('a missed 50-minute appointment does not hide one in 5 minutes', () {
      final late = req(
        'late',
        scheduledAt: now.subtract(const Duration(minutes: 50)),
      );
      final soon = req(
        'soon',
        scheduledAt: now.add(const Duration(minutes: 5)),
      );
      expect(
        FirestoreService.selectNextScheduledSession([late, soon], now)?.id,
        'soon',
      );
    });

    test('one 6 minutes ahead returns null', () {
      final far = req(
        'far',
        scheduledAt: now.add(const Duration(minutes: 6)),
      );
      expect(FirestoreService.selectNextScheduledSession([far], now), isNull);
    });

    test('one 61 minutes ago returns null', () {
      final old = req(
        'old',
        scheduledAt: now.subtract(const Duration(minutes: 61)),
      );
      expect(FirestoreService.selectNextScheduledSession([old], now), isNull);
    });

    test('empty list returns null', () {
      expect(
        FirestoreService.selectNextScheduledSession(const [], now),
        isNull,
      );
    });

    test('ties resolve to the earlier appointment', () {
      final later = req(
        'later',
        scheduledAt: now.add(const Duration(minutes: 5)),
      );
      final earlier = req(
        'earlier',
        scheduledAt: now.subtract(const Duration(minutes: 5)),
      );
      expect(
        FirestoreService.selectNextScheduledSession([later, earlier], now)?.id,
        'earlier',
      );
    });
  });
}
