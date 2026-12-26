import 'package:alsheikh_app/core/models/appeal.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/competition_request_firestore.dart';
import '../../support/competition_ui_firestore.dart';

void main() {
  late CompetitionRequestFirestore db;
  late FirestoreService service;
  final appeal = Appeal(
    id: '',
    studentUid: 'student',
    studentName: 'Student',
    reason: '  review  ',
    status: 'approved',
    createdAt: DateTime(2000),
    resolvedBy: 'forged',
  );

  setUp(() {
    db = CompetitionRequestFirestore();
    service = FirestoreService(firestore: db);
  });

  test('submission commits a pending appeal and its lock together', () async {
    final result = await service.submitAppeal(appeal);
    final writes = db.commits.single;
    expect(writes, hasLength(2));
    expect(writes['appealLocks/student'], {'appealId': result.id});
    expect(writes['appeals/${result.id}'], {
      'studentUid': 'student',
      'studentName': 'Student',
      'reason': 'review',
      'status': 'pending',
      'createdAt': isA<FieldValue>(),
    });
  });

  test('existing legacy request wins without any writes', () async {
    db.documents['appeals/legacy'] = {
      'studentUid': 'student',
      'status': 'pending',
      'reason': 'original',
    };
    final pending = await service.submitAppeal(appeal);
    expect(pending.reason, 'original');
    expect(db.commits, isEmpty);
  });

  test(
    'rejection prevents a competing approval from lifting suspension',
    () async {
      db.documents['appeals/a'] = {
        'status': 'pending',
        'studentUid': 'student',
      };
      db.documents['users/student'] = {'isSuspended': true, 'warningCount': 3};
      final results = await Future.wait([
        service.resolveAppeal(appealId: 'a', approve: false, adminUid: 'first'),
        service.resolveAppeal(appealId: 'a', approve: true, adminUid: 'second'),
      ]);
      expect(results, [true, false]);
      expect(db.documents['appeals/a']!['status'], 'rejected');
      expect(db.documents['appeals/a']!['resolvedBy'], 'first');
      expect(db.documents['users/student']!['isSuspended'], isTrue);
    },
  );

  test('approval reinstates the student from the stored appeal', () async {
    db.documents['appeals/a'] = {'status': 'pending', 'studentUid': 'other'};
    db.documents['users/other'] = {'isSuspended': true, 'warningCount': 3};
    final result = await service.resolveAppeal(
      appealId: 'a',
      approve: true,
      adminUid: 'admin',
    );
    expect(result, isTrue);
    expect(db.documents['appeals/a']!['status'], 'approved');
    expect(db.documents['users/other'], {
      'isSuspended': false,
      'warningCount': 0,
    });
  });

  test(
    'inbox keeps the oldest 50 pending entries despite malformed data',
    () async {
      final inbox = CompetitionUiFirestore();
      for (var i = 51; i >= 0; i--) {
        inbox.documents['appeals/$i'] = {
          'status': i == 0 ? 'approved' : 'pending',
          'createdAt': Timestamp(i, 0),
          'reason': i == 1 ? 123 : 'valid',
          'resolvedBy': false,
        };
      }
      final page = await FirestoreService(
        firestore: inbox,
      ).pendingAppealsStream().first;
      expect(page, hasLength(50));
      expect(page.first.id, '1');
      expect(page.first.reason, isEmpty);
      expect(page.last.id, '50');
      expect(
        Appeal.fromFirestore('bad', {'createdAt': 'bad'}).resolvedAt,
        isNull,
      );
    },
  );
}
