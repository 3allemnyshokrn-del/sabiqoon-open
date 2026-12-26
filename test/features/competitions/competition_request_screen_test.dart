// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/features/competitions/competition_request_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _compId = 'privateComp';
const _sessionId = 'req1';
const _sessionPath = 'competitions/$_compId/sessions/$_sessionId';
const _assistant = 'assistantA';
const _student = 'studentB';

/// Document reads only. A path in [denied] fails like a rules refusal.
class _Db implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> docs = {};
  final Set<String> denied = {};

  /// Reads of these paths wait until the completer finishes.
  final Map<String, Completer<void>> held = {};
  final List<String> reads = [];
  final Map<String, Source?> sources = {};
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(this, path);
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected database action: ${i.memberName}');
}

class _Collection implements CollectionReference<Map<String, dynamic>> {
  final _Db db;
  @override
  final String path;
  _Collection(this.db, this.path);
  @override
  DocumentReference<Map<String, dynamic>> doc([String? id]) =>
      _Doc(db, '$path/$id');
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected query: ${i.memberName} on $path');
}

class _Doc implements DocumentReference<Map<String, dynamic>> {
  final _Db db;
  @override
  final String path;
  _Doc(this.db, this.path);
  @override
  String get id => path.split('/').last;
  @override
  CollectionReference<Map<String, dynamic>> collection(String p) =>
      _Collection(db, '$path/$p');
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #get) {
      final options = i.positionalArguments.isEmpty
          ? null
          : i.positionalArguments.first as GetOptions?;
      db.sources[path] = options?.source;
      db.reads.add(path);
      final hold = db.held[path];
      if (hold != null) {
        return hold.future.then<DocumentSnapshot<Map<String, dynamic>>>(
          (_) => db.denied.contains(path)
              ? throw FirebaseException(
                  plugin: 'cloud_firestore',
                  code: 'permission-denied',
                )
              : _Snapshot(id, db.docs[path]),
        );
      }
      if (db.denied.contains(path)) {
        return Future<DocumentSnapshot<Map<String, dynamic>>>.error(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        );
      }
      return Future<DocumentSnapshot<Map<String, dynamic>>>.value(
        _Snapshot(id, db.docs[path]),
      );
    }
    return super.noSuchMethod(i);
  }
}

class _Snapshot implements DocumentSnapshot<Map<String, dynamic>> {
  @override
  final String id;
  final Map<String, dynamic>? _data;
  _Snapshot(this.id, this._data);
  @override
  bool get exists => _data != null;
  @override
  Map<String, dynamic>? data() => _data;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Map<String, dynamic> _request({
  String status = 'pending',
  String verifierId = '',
}) => {
  'studentId': _student,
  'verifierId': verifierId,
  'status': status,
  'startPage': 3,
  'endPage': 5,
  'requiredPages': [3, 4, 5],
  'verificationRoute': 'assistants',
};

_Db _privateCompetitionDb({Map<String, dynamic>? session}) {
  final db = _Db();
  db.docs[_sessionPath] = session ?? _request();
  db.docs['publicProfiles/$_student'] = {'fullName': 'خالد الطالب'};
  // The private competition stays hidden from this assistant.
  db.denied.add('competitions/$_compId');
  return db;
}

final _board = Board.fromFirestore('b3', {
  'pageNumber': 3,
  'partId': 1,
  'boardId': 3,
});

class _Harness {
  final _Db db;
  final List<Map<String, String>> accepts = [];
  CompetitionRequestSessionArgs? opened;
  Object? acceptError;
  void Function()? onAccept;
  Completer<void>? acceptGate;
  List<Board> boards = [_board];
  Object? boardsError;
  _Harness(this.db);

  Widget app() => MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => screen())),
            child: const Text('الإشعارات'),
          ),
        ),
      ),
    ),
  );

  Widget screen() => CompetitionRequestScreen(
    competitionId: _compId,
    sessionId: _sessionId,
    firestore: db,
    currentUid: _assistant,
    loadBoards: ({required startPage, required endPage, requiredPages}) async {
      final error = boardsError;
      if (error != null) throw error;
      return boards;
    },
    acceptRequest:
        ({
          required competitionId,
          required sessionId,
          required verifierId,
        }) async {
          accepts.add({
            'competitionId': competitionId,
            'sessionId': sessionId,
            'verifierId': verifierId,
          });
          onAccept?.call();
          await acceptGate?.future;
          final error = acceptError;
          if (error != null) throw error;
        },
    sessionScreenBuilder: (args) {
      opened = args;
      return Scaffold(appBar: AppBar(), body: const Text('شاشة التسميع'));
    },
  );
}

Future<void> _open(WidgetTester tester, _Harness h) async {
  await tester.pumpWidget(h.app());
  await tester.tap(find.text('الإشعارات'));
  await tester.pumpAndSettle();
}

void main() {
  group('parseCompetitionRequestReference', () {
    test('reads the competition and session ids', () {
      final ref = parseCompetitionRequestReference('compReq:abc123_sess9');
      expect(ref?.competitionId, 'abc123');
      expect(ref?.sessionId, 'sess9');
    });

    test('rejects malformed references', () {
      for (final value in [
        null,
        '',
        'compReq:',
        'compReq:abc',
        'compReq:abc_',
        'compReq:_sess',
        'compSession:abc_sess',
        'abc_sess',
      ]) {
        expect(parseCompetitionRequestReference(value), isNull, reason: value);
      }
    });
  });

  group('competitionRequestView', () {
    test('pending request from someone else can be accepted', () {
      expect(
        competitionRequestView(_request(), _assistant),
        CompetitionRequestView.canAccept,
      );
    });
    test('pending request of the current user is their own', () {
      expect(
        competitionRequestView(_request(), _student),
        CompetitionRequestView.ownRequest,
      );
    });
    test('active request: mine or taken by another verifier', () {
      final active = _request(status: 'active', verifierId: _assistant);
      expect(
        competitionRequestView(active, _assistant),
        CompetitionRequestView.acceptedByMe,
      );
      expect(
        competitionRequestView(active, 'assistantC'),
        CompetitionRequestView.takenByOther,
      );
    });
    test('missing, cancelled or completed request is unavailable', () {
      expect(
        competitionRequestView(null, _assistant),
        CompetitionRequestView.unavailable,
      );
      for (final status in ['cancelled', 'completed', 'weird']) {
        expect(
          competitionRequestView(_request(status: status), _assistant),
          CompetitionRequestView.unavailable,
        );
      }
    });
  });

  group('CompetitionRequestScreen', () {
    testWidgets(
      'private competition: shows the request from the session doc alone',
      (tester) async {
        final h = _Harness(_privateCompetitionDb());
        await _open(tester, h);

        expect(find.text('طلب تسميع منافسة'), findsOneWidget);
        expect(find.text('خالد الطالب'), findsOneWidget);
        expect(find.text('من الصفحة 3 إلى الصفحة 5'), findsOneWidget);
        expect(find.text('بانتظار القبول'), findsOneWidget);
        expect(find.text('قبول'), findsOneWidget);
        expect(find.text('عرض المنافسة'), findsNothing);
        expect(find.text('المنافسة غير موجودة أو تم حذفها'), findsNothing);
        // One get of the request; no list query of the sessions.
        expect(h.db.reads.where((p) => p == _sessionPath).length, 1);
      },
    );

    testWidgets('request and competition are read from the server only', (
      tester,
    ) async {
      final h = _Harness(_privateCompetitionDb());
      await _open(tester, h);
      expect(h.db.sources[_sessionPath], Source.server);
      expect(h.db.sources['competitions/$_compId'], Source.server);
    });

    testWidgets('back button returns to the previous screen', (tester) async {
      final h = _Harness(_privateCompetitionDb());
      await _open(tester, h);
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('الإشعارات'), findsOneWidget);
      expect(find.byType(CompetitionRequestScreen), findsNothing);
    });

    testWidgets('a refused read shows "no longer available" with a way back', (
      tester,
    ) async {
      final db = _privateCompetitionDb()..denied.add(_sessionPath);
      final h = _Harness(db);
      await _open(tester, h);

      expect(find.text('هذا الطلب لم يعد متاحًا'), findsOneWidget);
      expect(find.text('قبول'), findsNothing);
      await tester.tap(find.text('رجوع'));
      await tester.pumpAndSettle();
      expect(find.text('الإشعارات'), findsOneWidget);
    });

    testWidgets('a deleted request shows "no longer available"', (
      tester,
    ) async {
      final db = _privateCompetitionDb()..docs.remove(_sessionPath);
      await _open(tester, _Harness(db));
      expect(find.text('هذا الطلب لم يعد متاحًا'), findsOneWidget);
    });

    testWidgets('a cancelled request shows "no longer available"', (
      tester,
    ) async {
      final db = _privateCompetitionDb(session: _request(status: 'cancelled'));
      await _open(tester, _Harness(db));
      expect(find.text('هذا الطلب لم يعد متاحًا'), findsOneWidget);
      expect(find.text('قبول'), findsNothing);
    });

    testWidgets('a request taken by another assistant says so', (tester) async {
      final db = _privateCompetitionDb(
        session: _request(status: 'active', verifierId: 'assistantC'),
      );
      await _open(tester, _Harness(db));
      expect(find.text('قبِل شخص آخر هذا الطلب'), findsOneWidget);
      expect(find.text('قبول'), findsNothing);
    });

    testWidgets(
      'accept uses the service path once and opens the session screen',
      (tester) async {
        final h = _Harness(_privateCompetitionDb());
        await _open(tester, h);

        await tester.tap(find.byKey(const Key('competitionRequestAccept')));
        await tester.tap(
          find.byKey(const Key('competitionRequestAccept')),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();

        expect(h.accepts, [
          {
            'competitionId': _compId,
            'sessionId': _sessionId,
            'verifierId': _assistant,
          },
        ]);
        expect(find.text('شاشة التسميع'), findsOneWidget);
        expect(h.opened?.studentId, _student);
        expect(h.opened?.sessionId, _sessionId);
        expect(h.opened?.boards, [_board]);
        // Hidden competition: the type is unknown, so hifz mode.
        expect(h.opened?.tilawahMode, isFalse);
        // The session screen replaced the request screen: back goes home.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('الإشعارات'), findsOneWidget);
      },
    );

    testWidgets('accept refused because someone took it meanwhile', (
      tester,
    ) async {
      final h = _Harness(_privateCompetitionDb());
      h.acceptError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
      h.onAccept = () {
        h.db.docs[_sessionPath] = _request(
          status: 'active',
          verifierId: 'assistantC',
        );
        // Taken: this assistant can no longer read it.
        h.db.denied.add(_sessionPath);
      };
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pumpAndSettle();

      expect(h.accepts, hasLength(1));
      expect(h.opened, isNull);
      expect(find.text('هذا الطلب لم يعد متاحًا'), findsOneWidget);
      expect(find.text('رجوع'), findsOneWidget);
    });

    testWidgets('a slow competition read does not hold the request back', (
      tester,
    ) async {
      final db = _privateCompetitionDb();
      final hold = Completer<void>();
      db.held['competitions/$_compId'] = hold;
      final h = _Harness(db);
      await tester.pumpWidget(h.app());
      await tester.tap(find.text('الإشعارات'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('خالد الطالب'), findsOneWidget);
      expect(find.text('قبول'), findsOneWidget);
      hold.complete();
      await tester.pumpAndSettle();
      expect(find.text('عرض المنافسة'), findsNothing);
    });

    testWidgets('a slow competition read: accept written, mode still right', (
      tester,
    ) async {
      final db = _privateCompetitionDb();
      db.denied.remove('competitions/$_compId');
      db.docs['competitions/$_compId'] = {
        'title': 'منافسة',
        'type': 'recitation',
      };
      final hold = Completer<void>();
      db.held['competitions/$_compId'] = hold;
      final h = _Harness(db);
      await tester.pumpWidget(h.app());
      await tester.tap(find.text('الإشعارات'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pump();
      // The accept is written without waiting for the competition read.
      expect(h.accepts, hasLength(1));
      await tester.pump(const Duration(seconds: 5));
      expect(h.opened, isNull);
      hold.complete();
      await tester.pumpAndSettle();
      expect(find.text('شاشة التسميع'), findsOneWidget);
      expect(h.opened?.tilawahMode, isTrue);
    });

    testWidgets('a stalled competition read never strands a saved accept', (
      tester,
    ) async {
      final db = _privateCompetitionDb();
      final hold = Completer<void>();
      db.held['competitions/$_compId'] = hold;
      final h = _Harness(db);
      await tester.pumpWidget(h.app());
      await tester.tap(find.text('الإشعارات'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pump();
      expect(h.accepts, hasLength(1));
      // Back stays blocked while waiting for the type after the saved accept.
      await tester.pump(const Duration(seconds: 10));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CompetitionRequestScreen), findsOneWidget);
      await tester.pump(competitionRequestTypeWait);
      await tester.pumpAndSettle();
      expect(find.text('شاشة التسميع'), findsOneWidget);
      expect(h.opened?.tilawahMode, isFalse);
      hold.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('«عرض المنافسة» is disabled while the accept is saving', (
      tester,
    ) async {
      final db = _privateCompetitionDb();
      db.denied.remove('competitions/$_compId');
      db.docs['competitions/$_compId'] = {'title': 'منافسة', 'type': 'hifz'};
      final h = _Harness(db)..acceptGate = Completer();
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pump();
      final open = tester.widget<TextButton>(
        find.byKey(const Key('competitionRequestOpenCompetition')),
      );
      expect(open.onPressed, isNull);
      h.acceptGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('شاشة التسميع'), findsOneWidget);
    });

    testWidgets('back still works while the pages are loading', (tester) async {
      final db = _privateCompetitionDb();
      final gate = Completer<void>();
      var accepted = 0;
      final screen = CompetitionRequestScreen(
        competitionId: _compId,
        sessionId: _sessionId,
        firestore: db,
        currentUid: _assistant,
        loadBoards:
            ({required startPage, required endPage, requiredPages}) async {
              await gate.future;
              return [_board];
            },
        acceptRequest:
            ({
              required competitionId,
              required sessionId,
              required verifierId,
            }) async {
              accepted++;
            },
        sessionScreenBuilder: (_) => const Scaffold(body: Text('شاشة التسميع')),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => screen)),
                child: const Text('الإشعارات'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('الإشعارات'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pump();
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      // Pages arrive during the exit animation, while still mounted.
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CompetitionRequestScreen), findsNothing);
      expect(find.text('الإشعارات'), findsOneWidget);
      // Left before anything was written: no accept, no session screen.
      expect(accepted, 0);
      expect(find.text('شاشة التسميع'), findsNothing);
    });

    testWidgets('back is blocked while the accept is saving', (tester) async {
      final h = _Harness(_privateCompetitionDb())..acceptGate = Completer();
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pump();
      expect(h.accepts, hasLength(1));

      await tester.tap(find.byType(BackButton), warnIfMissed: false);
      await tester.pump();
      final popped = await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(popped, isTrue); // handled by PopScope, not left
      expect(find.byType(CompetitionRequestScreen), findsOneWidget);

      h.acceptGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('شاشة التسميع'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('الإشعارات'), findsOneWidget);
    });

    testWidgets('accept saved but a later step failed: open the session', (
      tester,
    ) async {
      final h = _Harness(_privateCompetitionDb());
      h.acceptError = StateError('student notification failed');
      h.onAccept = () {
        h.db.docs[_sessionPath] = _request(
          status: 'active',
          verifierId: _assistant,
        );
      };
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pumpAndSettle();
      expect(h.accepts, hasLength(1));
      expect(find.text('شاشة التسميع'), findsOneWidget);
      expect(find.text('هذا الطلب لم يعد متاحًا'), findsNothing);
    });

    testWidgets('saved accept, later step fails after leaving: still opens', (
      tester,
    ) async {
      final h = _Harness(_privateCompetitionDb())..acceptGate = Completer();
      h.acceptError = StateError('profile lookup failed');
      h.onAccept = () {
        h.db.docs[_sessionPath] = _request(
          status: 'active',
          verifierId: _assistant,
        );
      };
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pump();
      await tester.pump(competitionRequestBackBlockLimit);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(CompetitionRequestScreen), findsNothing);
      h.acceptGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('شاشة التسميع'), findsOneWidget);
    });

    testWidgets('accept refused on a still-pending request: stop offering it', (
      tester,
    ) async {
      final h = _Harness(_privateCompetitionDb());
      h.acceptError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pumpAndSettle();
      expect(h.accepts, hasLength(1));
      expect(
        find.byKey(const Key('competitionRequestRefused')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('competitionRequestAccept')), findsNothing);
      expect(find.byType(BackButton), findsOneWidget);
    });

    testWidgets('accept: other failure keeps «قبول» for a retry', (
      tester,
    ) async {
      final h = _Harness(_privateCompetitionDb());
      h.acceptError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('competitionRequestAccept')), findsOneWidget);
    });

    testWidgets('a stuck accept stops blocking back after the limit', (
      tester,
    ) async {
      final h = _Harness(_privateCompetitionDb())..acceptGate = Completer();
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CompetitionRequestScreen), findsOneWidget);

      await tester.pump(competitionRequestBackBlockLimit);
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      // The accept lands during the exit animation.
      h.acceptGate!.complete();
      await tester.pumpAndSettle();
      // The accept was saved after leaving: the session still opens, and
      // back from it returns to the notifications.
      expect(find.text('شاشة التسميع'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('الإشعارات'), findsOneWidget);
    });

    testWidgets('no pages found: no accept is written', (tester) async {
      final h = _Harness(_privateCompetitionDb())..boards = [];
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pumpAndSettle();
      expect(h.accepts, isEmpty);
      expect(find.text('قبول'), findsOneWidget);
    });

    testWidgets('visible competition: title shown and recitation mode kept', (
      tester,
    ) async {
      final db = _privateCompetitionDb();
      db.denied.remove('competitions/$_compId');
      db.docs['competitions/$_compId'] = {
        'title': 'منافسة الحي',
        'type': 'recitation',
      };
      final h = _Harness(db);
      await _open(tester, h);
      expect(find.text('منافسة الحي'), findsOneWidget);
      expect(find.text('عرض المنافسة'), findsOneWidget);

      await tester.tap(find.byKey(const Key('competitionRequestAccept')));
      await tester.pumpAndSettle();
      expect(h.opened?.tilawahMode, isTrue);
    });

    testWidgets('own pending request: no accept button', (tester) async {
      final db = _privateCompetitionDb();
      await tester.pumpWidget(
        MaterialApp(
          home: CompetitionRequestScreen(
            competitionId: _compId,
            sessionId: _sessionId,
            firestore: db,
            currentUid: _student,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('هذا طلبك، وهو بانتظار قبول مساعد'), findsOneWidget);
      expect(find.text('قبول'), findsNothing);
    });

    testWidgets('accepted by me: continue to the session', (tester) async {
      final db = _privateCompetitionDb(
        session: _request(status: 'active', verifierId: _assistant),
      );
      final h = _Harness(db);
      await _open(tester, h);
      expect(find.text('قبلتَ هذا الطلب'), findsOneWidget);
      await tester.tap(find.byKey(const Key('competitionRequestContinue')));
      await tester.pumpAndSettle();
      expect(h.accepts, isEmpty);
      expect(find.text('شاشة التسميع'), findsOneWidget);
    });

    testWidgets('continue: repeated taps open the session once', (
      tester,
    ) async {
      final db = _privateCompetitionDb(
        session: _request(status: 'active', verifierId: _assistant),
      );
      final h = _Harness(db);
      final gate = Completer<void>();
      var loads = 0;
      var opens = 0;
      final screen = CompetitionRequestScreen(
        competitionId: _compId,
        sessionId: _sessionId,
        firestore: db,
        currentUid: _assistant,
        loadBoards:
            ({required startPage, required endPage, requiredPages}) async {
              loads++;
              await gate.future;
              return [_board];
            },
        sessionScreenBuilder: (args) {
          opens++;
          return Scaffold(appBar: AppBar(), body: const Text('شاشة التسميع'));
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => screen)),
                child: const Text('الإشعارات'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('الإشعارات'));
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('competitionRequestContinue'));
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      gate.complete();
      await tester.pump();
      await tester.tap(button, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(loads, 1);
      expect(opens, 1);
      expect(find.text('شاشة التسميع'), findsOneWidget);
      expect(h.accepts, isEmpty);
    });

    testWidgets(
      'continue then back during the page load: stay on notifications',
      (tester) async {
        final db = _privateCompetitionDb(
          session: _request(status: 'active', verifierId: _assistant),
        );
        final gate = Completer<void>();
        var opens = 0;
        final screen = CompetitionRequestScreen(
          competitionId: _compId,
          sessionId: _sessionId,
          firestore: db,
          currentUid: _assistant,
          loadBoards:
              ({required startPage, required endPage, requiredPages}) async {
                await gate.future;
                return [_board];
              },
          sessionScreenBuilder: (_) {
            opens++;
            return const Scaffold(body: Text('شاشة التسميع'));
          },
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute(builder: (_) => screen)),
                  child: const Text('الإشعارات'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('الإشعارات'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('competitionRequestContinue')));
        await tester.pump();
        await tester.tap(find.byType(BackButton));
        await tester.pump();
        gate.complete();
        await tester.pumpAndSettle();
        expect(opens, 0);
        expect(find.text('الإشعارات'), findsOneWidget);
      },
    );

    testWidgets('continue: a page load failure says so and keeps back', (
      tester,
    ) async {
      final db = _privateCompetitionDb(
        session: _request(status: 'active', verifierId: _assistant),
      );
      final h = _Harness(db)..boardsError = StateError('offline');
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('competitionRequestContinue')));
      await tester.pumpAndSettle();
      expect(h.opened, isNull);
      expect(find.text('قبلتَ هذا الطلب'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('الإشعارات'), findsOneWidget);
    });
  });
}
