// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:alsheikh_app/core/services/relationship_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records the query shape and answers with fixed documents.
class _RecordingFirestore implements FirebaseFirestore {
  final List<String> calls = [];
  int gets = 0;
  List<Map<String, dynamic>> docs = [];

  final Completer<void> commitGate = Completer<void>();
  int commits = 0;

  @override
  WriteBatch batch() => _GatedBatch(this);

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    calls.add('collection:$path');
    return _RecordingQuery(this);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _RecordingQuery implements CollectionReference<Map<String, dynamic>> {
  _RecordingQuery(this.db);
  final _RecordingFirestore db;

  QuerySnapshot<Map<String, dynamic>> get _snapshot => _Snapshot(db.docs);

  @override
  dynamic noSuchMethod(Invocation i) {
    final name = i.memberName;
    if (name == #where) {
      final field = i.positionalArguments.first;
      final args = i.namedArguments.entries
          .where((e) => e.value != null)
          .map((e) => '${_symbol(e.key)}=${_value(e.value)}')
          .join(',');
      db.calls.add('where:$field:$args');
      return this;
    }
    if (name == #orderBy) {
      db.calls.add('orderBy:${i.positionalArguments.first}:'
          'desc=${i.namedArguments[#descending] ?? false}');
      return this;
    }
    if (name == #limit) {
      db.calls.add('limit:${i.positionalArguments.first}');
      return this;
    }
    if (name == #snapshots) {
      return Stream<QuerySnapshot<Map<String, dynamic>>>.value(_snapshot);
    }
    if (name == #doc) return _Ref();
    if (name == #get) {
      db.gets++;
      return Future<QuerySnapshot<Map<String, dynamic>>>.value(_Snapshot([]));
    }
    return super.noSuchMethod(i);
  }

  static String _symbol(Symbol s) =>
      s.toString().replaceAll('Symbol("', '').replaceAll('")', '');

  static String _value(Object? v) =>
      v is Timestamp ? 'ts(${v.toDate().toUtc().toIso8601String()})' : '$v';
}

class _GatedBatch implements WriteBatch {
  _GatedBatch(this.db);
  final _RecordingFirestore db;

  @override
  void update(DocumentReference document, Map<Object, Object?> data) {}

  @override
  Future<void> commit() async {
    db.commits++;
    await db.commitGate.future;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Snapshot implements QuerySnapshot<Map<String, dynamic>> {
  _Snapshot(this._data);
  final List<Map<String, dynamic>> _data;

  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => [
        for (var i = 0; i < _data.length; i++) _Doc('r$i', _data[i]),
      ];

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Doc implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _Doc(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;

  @override
  Map<String, dynamic> data() => _data;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Ref implements DocumentReference<Map<String, dynamic>> {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  final now = DateTime.utc(2026, 12, 11, 12);

  Map<String, dynamic> request(DateTime createdAt) => {
        'studentUid': 's',
        'studentName': 'S',
        'studentGender': 'ذكر',
        'assistantUid': '',
        'assistantName': '',
        'initiatorUid': 's',
        'type': 'public_search',
        'status': 'pending',
        'createdAt': Timestamp.fromDate(createdAt),
      };

  test('B1-08: public requests are cut off at 24 hours and limited to 50',
      () async {
    final db = _RecordingFirestore()
      ..docs = [
        request(now.subtract(const Duration(hours: 1))),
        request(now.subtract(const Duration(hours: 25))),
      ];
    final service = RelationshipService(firestore: db, now: () => now);

    final result = await service.getPublicRequestsStream('ذكر').first;

    final cutoff = now.subtract(const Duration(hours: 24)).toIso8601String();
    expect(db.calls, [
      'collection:studentRequests',
      'where:type:isEqualTo=public_search',
      'where:status:isEqualTo=pending',
      'where:studentGender:isEqualTo=ذكر',
      'where:createdAt:isGreaterThan=ts($cutoff)',
      'orderBy:createdAt:desc=true',
      'limit:50',
    ]);
    // A row that ages out while the stream is open is still dropped.
    expect(result, hasLength(1));
  });

  test('B1-11: the client cleanup runs at most once a day per user', () async {
    SharedPreferences.setMockInitialValues({});
    var clock = now;
    final db = _RecordingFirestore();
    final service = RelationshipService(firestore: db, now: () => clock);

    await service.cleanupOldRequests('u1');
    expect(db.gets, 2);

    clock = now.add(const Duration(hours: 23));
    await service.cleanupOldRequests('u1');
    expect(db.gets, 2, reason: 'second open within 24 hours makes no query');

    await service.cleanupOldRequests('u2');
    expect(db.gets, 4, reason: 'the throttle is per user');

    clock = now.add(const Duration(hours: 25));
    await service.cleanupOldRequests('u1');
    expect(db.gets, 6);
  });

  test('B1-07: concurrent links of one request share one commit', () async {
    final db = _RecordingFirestore();
    final a = RelationshipService(firestore: db);
    final b = RelationshipService(firestore: db);

    final first = a.linkAssistantToStudent(
        studentUid: 's', assistantUid: 'a', requestId: 'r1');
    final second = b.linkAssistantToStudent(
        studentUid: 's', assistantUid: 'a', requestId: 'r1');
    final other = b.linkAssistantToStudent(
        studentUid: 's', assistantUid: 'a2', requestId: 'r2');
    await Future<void>.delayed(Duration.zero);
    expect(db.commits, 2, reason: 'r1 once, r2 once');

    db.commitGate.complete();
    await Future.wait([first, second, other]);

    // After it settles, a later emission may link again.
    await a.linkAssistantToStudent(
        studentUid: 's', assistantUid: 'a', requestId: 'r1');
    expect(db.commits, 3);
  });
}
