import 'dart:convert';
import 'dart:io';

import 'package:alsheikh_app/core/models/recitation_request.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 12);
  Map<String, dynamic> appointment(int minutes) => {
    'status': 'scheduled_accepted',
    'scheduledAt': Timestamp.fromDate(now.add(Duration(minutes: minutes))),
  };

  test('appointment opens exactly five minutes before its time', () {
    expect(() => assertAppointmentOpen(appointment(6), now),
        throwsA(isA<EarlyAppointmentException>()));
    assertAppointmentOpen(appointment(5), now);
    assertAppointmentOpen(appointment(-1), now);
    assertAppointmentOpen({'status': 'open'}, now);
    assertAppointmentOpen(null, now);
  });

  test('confirmed appointment requires a timestamp', () {
    for (final request in <Map<String, dynamic>>[
      {'status': 'scheduled_accepted'},
      {'status': 'scheduled_accepted', 'scheduledAt': now},
    ]) {
      expect(earlyAppointmentTime(request, now), isNull);
      expect(() => assertAppointmentOpen(request, now),
          throwsA(isA<Exception>().having((e) => e.toString(), 'message',
              'Exception: تعذر التحقق من موعد التسميع. ألغِ الطلب وأنشئ طلبًا جديدًا.')));
    }
  });

  test('only an open request without pending acceptance is replaceable', () {
    expect(isReplaceableOpenRequest(null), isFalse);
    expect(isReplaceableOpenRequest({'status': 'cancelled'}), isFalse);
    expect(isReplaceableOpenRequest({'status': 'open', 'pendingAcceptance': {}}), isFalse);
    expect(isReplaceableOpenRequest({'status': 'open'}), isTrue);
    expect(isReplaceableOpenRequest({'status': 'open', 'pendingAcceptance': null}), isTrue);
  });

  test('merge preserves newest rows and appends older pending IDs once', () {
    RecitationRequest row(String id) => RecitationRequest(
      id: id,
      studentUid: 'student',
      studentName: 'student',
      assistantUids: const [],
      createdAt: now,
    );
    final newest = List.generate(10, (i) => row('r$i'));
    final older = row('older');
    final merged = FirestoreService.mergeStudentRequests(
      newest, [row('r2'), older, row('older')],
    );
    expect(merged, [...newest, older]);
    expect(merged[2], same(newest[2]));
    expect(newest, hasLength(10));
  });

  test('student pending acceptance query has its ascending index', () {
    final config = jsonDecode(File('firestore.indexes.json').readAsStringSync()) as Map;
    expect(config['indexes'], contains(equals({
      'collectionGroup': 'recitationRequests',
      'queryScope': 'COLLECTION',
      'fields': [
        for (final path in ['studentUid', 'status', 'pendingAcceptance.expiresAt'])
          {'fieldPath': path, 'order': 'ASCENDING'},
      ],
    })));
  });
}
