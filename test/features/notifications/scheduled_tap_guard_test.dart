import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';

void main() {
  test('a denied plan refresh rechecks for cancellation', () async {
    final denied = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
    );
    for (final status in ['cancelled', 'open', null]) {
      await expectLater(
        checkPlanRefreshResult(Future<void>.error(denied), () async {
          if (status == null) throw StateError('read failed');
          return {'status': status};
        }),
        throwsA(
          status == 'cancelled'
              ? isA<RecitationRequestCancelledException>()
              : same(denied),
        ),
      );
    }
  });

  final now = DateTime(2026, 12, 12, 10, 0);

  Map<String, dynamic> request({
    String status = 'scheduled_accepted',
    Object? scheduledAt,
  }) => {
    'status': status,
    'scheduledAt': ?scheduledAt,
  };

  test('future confirmed appointment beyond 5 minutes returns its time', () {
    final at = now.add(const Duration(minutes: 6));
    expect(
      earlyAppointmentTime(request(scheduledAt: Timestamp.fromDate(at)), now),
      at,
    );
  });

  test('confirmed appointment exactly 5 minutes away returns null', () {
    final at = now.add(const Duration(minutes: 5));
    expect(
      earlyAppointmentTime(request(scheduledAt: Timestamp.fromDate(at)), now),
      isNull,
    );
  });

  test('confirmed appointment within 5 minutes returns null', () {
    final at = now.add(const Duration(minutes: 4));
    expect(
      earlyAppointmentTime(request(scheduledAt: Timestamp.fromDate(at)), now),
      isNull,
    );
  });

  test('past confirmed appointment returns null', () {
    final at = now.subtract(const Duration(minutes: 30));
    expect(
      earlyAppointmentTime(request(scheduledAt: Timestamp.fromDate(at)), now),
      isNull,
    );
  });

  test('open request returns null even with a future time', () {
    final at = now.add(const Duration(hours: 1));
    expect(
      earlyAppointmentTime(
        request(status: 'open', scheduledAt: Timestamp.fromDate(at)),
        now,
      ),
      isNull,
    );
  });

  test('missing scheduledAt returns null', () {
    expect(earlyAppointmentTime(request(), now), isNull);
  });

  test('null request returns null', () {
    expect(earlyAppointmentTime(null, now), isNull);
  });
}
