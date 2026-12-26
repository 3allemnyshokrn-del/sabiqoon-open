// ignore_for_file: subtype_of_sealed_class
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/services/competition_notification_gateway.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:alsheikh_app/features/competitions/competition_request_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Data = Map<String, dynamic>;

class _Db extends Fake
    implements FirebaseFirestore, CompetitionNotificationGateway {
  final docs = <String, _Data>{
    'competitions/c': {
      'type': 'recitation',
      'participants': ['student', 'peer'],
      'defaultVerificationRoute': 'peers',
    },
    'users/student': {
      'assistants': ['assistant'],
    },
  };
  final attempts = <_Batch>[];
  final failures = <String>[];
  final notices = <_Data>[];
  int ids = 0;
  @override
  CollectionReference<_Data> collection(String path) => _Collection(this, path);
  @override
  WriteBatch batch() => _Batch(this);
  @override
  Future<void> sendNotifications(List<_Data> notifications) async {
    notices.addAll(notifications);
  }

  Future<String> request({String? route = 'peers'}) =>
      CompetitionService(
        firestore: this,
        notificationGateway: this,
      ).requestSession(
        competitionId: 'c',
        studentId: 'student',
        startPage: 1,
        endPage: 1,
        verificationRoute: route,
      );
}

class _Collection extends Fake implements CollectionReference<_Data> {
  final _Db db;
  @override
  final String path;
  _Collection(this.db, this.path);
  @override
  DocumentReference<_Data> doc([String? id]) =>
      _Doc(db, '$path/${id ?? ++db.ids}');
}

class _Doc extends Fake implements DocumentReference<_Data> {
  final _Db db;
  @override
  final String path;
  _Doc(this.db, this.path);
  @override
  String get id => path.split('/').last;
  @override
  CollectionReference<_Data> collection(String child) =>
      db.collection('$path/$child');
  @override
  Future<DocumentSnapshot<_Data>> get([GetOptions? options]) async {
    if (path == 'competitions/c' && !db.docs.containsKey(path)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
    }
    return _Snapshot(db.docs[path]);
  }
}

class _Snapshot extends Fake implements DocumentSnapshot<_Data> {
  final _Data? value;
  _Snapshot(this.value);
  @override
  bool get exists => value != null;
  @override
  _Data? data() => value;
}

class _Batch extends Fake implements WriteBatch {
  final _Db db;
  _Batch(this.db);
  late final String path;
  late final _Data payload;
  @override
  void set<T>(DocumentReference<T> ref, T data, [SetOptions? options]) {
    path = ref.path;
    payload = Map.of(data as _Data);
  }

  @override
  Future<void> commit() async {
    db.attempts.add(this);
    if (db.failures.isNotEmpty) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: db.failures.removeAt(0),
      );
    }
    db.docs[path] = payload;
  }
}

void main() {
  for (final route in ['assistants', 'peers', null]) {
    test('copies parent type on ${route ?? "legacy"} request', () async {
      final db = _Db();
      final parent = db.docs['competitions/c']!;
      if (route == null) parent.remove('defaultVerificationRoute');
      if (route == 'peers') parent['type'] = 'hifz';
      await db.request(route: route);
      final payload = db.attempts.single.payload;
      expect(payload['competitionType'], parent['type']);
      expect(payload['requestedAt'], isA<FieldValue>());
      expect(payload['verificationRoute'], route);
    });
  }
  test(
    'old rules retry once with fresh batch, same id and one notification',
    () async {
      final db = _Db()..failures.add('permission-denied');
      final id = await db.request();
      expect(db.attempts, hasLength(2));
      final first = db.attempts.first;
      final retry = db.attempts.last;
      expect(retry, isNot(same(first)));
      expect(first.path, 'competitions/c/sessions/$id');
      expect(retry.path, first.path);
      expect(first.payload, {
        ...retry.payload,
        'competitionType': 'recitation',
      });
      expect(retry.payload, isNot(contains('competitionType')));
      expect(db.notices.single['referenceId'], 'compReq:c_$id');
    },
  );
  for (final code in ['permission-denied', 'unavailable']) {
    test('propagates $code without duplicate notifications', () async {
      final db = _Db()..failures.addAll([code, code]);
      await expectLater(db.request(), throwsA(isA<FirebaseException>()));
      expect(db.attempts, hasLength(code == 'permission-denied' ? 2 : 1));
      expect(db.notices, isEmpty);
    });
  }
  for (final active in [false, true]) {
    testWidgets('hidden recitation parent, ${active ? "reopen" : "accept"}', (
      tester,
    ) async {
      final db = _Db();
      db.docs.remove('competitions/c');
      db.docs['competitions/c/sessions/s'] = {
        'studentId': 'student',
        'verifierId': active ? 'assistant' : '',
        'status': active ? 'active' : 'pending',
        'competitionType': 'recitation',
        'verificationRoute': 'assistants',
        'startPage': 1,
        'endPage': 1,
      };
      var accepts = 0;
      bool? mode;
      await tester.pumpWidget(
        MaterialApp(
          home: CompetitionRequestScreen(
            competitionId: 'c',
            sessionId: 's',
            firestore: db,
            currentUid: 'assistant',
            loadBoards:
                ({required startPage, required endPage, requiredPages}) async =>
                    [
                      Board.fromFirestore('b', {
                        'pageNumber': 1,
                        'partId': 1,
                        'boardId': 1,
                      }),
                    ],
            acceptRequest:
                ({
                  required competitionId,
                  required sessionId,
                  required verifierId,
                }) async {
                  accepts++;
                },
            sessionScreenBuilder: (args) {
              mode = args.tilawahMode;
              return const Scaffold();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(active ? 'متابعة الجلسة' : 'قبول'));
      await tester.pumpAndSettle();
      expect(accepts, active ? 0 : 1);
      expect(mode, isTrue);
    });
  }
}
