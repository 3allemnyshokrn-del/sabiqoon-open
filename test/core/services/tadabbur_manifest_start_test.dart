// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

const _competitionId = 'competition';
const _studentId = 'student';
const _cycleId = 'cy';

class _User extends Fake implements User {
  @override
  String get uid => _studentId;
}

class _Auth extends Fake implements FirebaseAuth {
  @override
  User get currentUser => _User();
}

void main() {
  late _MemoryFirestore db;
  late CompetitionService service;
  late Map<String, dynamic> competition;
  late Map<String, dynamic> progress;

  setUp(() {
    db = _MemoryFirestore();
    service = CompetitionService(firestore: db, auth: _Auth());
    final now = DateTime.now();
    competition = {
      'type': 'tadabbur',
      'status': 'active',
      'manifestState': 'ready',
      'manifestHash': 'h',
      'cycleId': _cycleId,
      'creatorId': 'creator',
      'startPage': 1,
      'endPage': 100,
      'startDate': now.subtract(const Duration(days: 1)),
      'endDate': now.add(const Duration(days: 1)),
      'participants': [_studentId],
    };
    progress = {'cycleId': _cycleId, 'completedPages': <int>[]};
    db.seed('competitions/$_competitionId', competition);
    db.seed('competitions/$_competitionId/progress/$_studentId', progress);
    db.seed('competitions/$_competitionId/tadabburCycles/$_cycleId', {
      'status': 'ready',
      'manifestHash': 'h',
      'totalEligiblePages': 604,
    });
  });

  test('first page open starts on page 1', () async {
    _seedPages(db, const [1]);
    expect(await _resolvePage(service), 1);
  });

  test(
    'large completed prefix queries directly from the first open page',
    () async {
      competition['endPage'] = 604;
      progress['completedPages'] = List<int>.generate(600, (i) => i + 1);
      db.seed('competitions/$_competitionId', competition);
      _seedPages(db, List<int>.generate(604, (i) => i + 1));

      expect(await _resolvePage(service), 601);
      expect(db.queryCount, 1);
      expect(db.queryDocsRead, lessThanOrEqualTo(32));
      expect(db.docGets.where((path) => path.contains('/manifest/')), isEmpty);
      expect(db.docGets.where((path) => path == 'boards/b601'), hasLength(1));
    },
  );

  test('manifest gaps are skipped and later page is selected', () async {
    competition['endPage'] = 100;
    progress['completedPages'] = [
      ...List<int>.generate(10, (i) => i + 1),
      ...List<int>.generate(6, (i) => i + 90),
    ];
    db.seed('competitions/$_competitionId', competition);
    _seedPages(db, [
      ...List<int>.generate(10, (i) => i + 1),
      ...List<int>.generate(11, (i) => i + 90),
    ]);
    expect(await _resolvePage(service), 96);
  });

  test(
    'continues paging when first returned manifest batch is completed',
    () async {
      competition['endPage'] = 100;
      progress['completedPages'] = [
        ...List<int>.generate(10, (i) => i + 1),
        ...List<int>.generate(40, (i) => i + 50),
      ];
      db.seed('competitions/$_competitionId', competition);
      _seedPages(db, [
        ...List<int>.generate(10, (i) => i + 1),
        ...List<int>.generate(51, (i) => i + 50),
      ]);
      expect(await _resolvePage(service), 90);
      expect(db.queryCount, 2);
    },
  );

  test('all completed throws without querying the manifest', () async {
    competition['endPage'] = 4;
    progress['completedPages'] = [1, 2, 3, 4];
    db.seed('competitions/$_competitionId', competition);
    await expectLater(
      _resolvePage(service),
      throwsA(isA<NoTadabburPagesRemaining>()),
    );
    expect(db.queryCount, 0);
  });

  for (final serverFresh in [false, true]) {
    test(
      'selected manifest data is not re-read (serverFresh=$serverFresh)',
      () async {
        _seedPages(db, const [1]);
        expect(await _resolvePage(service, serverFresh: serverFresh), 1);
        expect(
          db.docGets.where((path) => path.contains('/manifest/')),
          isEmpty,
        );
      },
    );
  }

  test('cycle manifest hash mismatch throws StateError', () async {
    db.seed('competitions/$_competitionId/tadabburCycles/$_cycleId', {
      'status': 'ready',
      'manifestHash': 'different',
      'totalEligiblePages': 10,
    });
    await expectLater(_resolvePage(service), throwsStateError);
  });

  for (final serverFresh in [false, true]) {
    test('a manifest entry not filed under its page number is refused '
        '(serverFresh=$serverFresh)', () async {
      _seedPages(db, const [1]);
      const manifestPath =
          'competitions/$_competitionId/tadabburCycles/$_cycleId/manifest';
      db.seed(
        '$manifestPath/legacy-1',
        db.documents.remove('$manifestPath/1')!,
      );
      await expectLater(
        _resolvePage(service, serverFresh: serverFresh),
        throwsStateError,
      );
    });
  }

  for (final serverFresh in [false, true]) {
    test('a misfiled duplicate ahead of the canonical entry still launches '
        '(serverFresh=$serverFresh)', () async {
      _seedPages(db, const [1]);
      const manifestPath =
          'competitions/$_competitionId/tadabburCycles/$_cycleId/manifest';
      // Seeded first so the fake returns it ahead of manifest/1.
      final canonical = db.documents.remove('$manifestPath/1')!;
      db.seed('$manifestPath/0-legacy', Map<String, dynamic>.from(canonical));
      db.seed('$manifestPath/1', canonical);
      expect(await _resolvePage(service, serverFresh: serverFresh), 1);
      expect(db.docGets, contains('$manifestPath/1'));
    });
  }

  for (final serverFresh in [false, true]) {
    test('a fractional last-page entry is refused, not reported as done '
        '(serverFresh=$serverFresh)', () async {
      competition['endPage'] = 4;
      progress['completedPages'] = [1, 2, 3];
      _seedPages(db, const [1, 2, 3]);
      const manifestPath =
          'competitions/$_competitionId/tadabburCycles/$_cycleId/manifest';
      db.seed('$manifestPath/legacy-4', {
        'pageNumber': 4.5,
        'boardDocId': 'b4',
        'questions': const [],
      });
      await expectLater(
        _resolvePage(service, serverFresh: serverFresh),
        throwsStateError,
      );
    });
  }

  for (final serverFresh in [false, true]) {
    test('consecutive launches reuse the scan as pages are completed '
        '(serverFresh=$serverFresh)', () async {
      competition['endPage'] = 64;
      _seedPages(db, List<int>.generate(64, (i) => i + 1));
      final done = <int>[];
      progress['completedPages'] = done;
      for (var page = 1; page <= 64; page++) {
        expect(await _resolvePage(service, serverFresh: serverFresh), page);
        done.add(page);
      }
      // Two 32-doc batches in all, not a fresh batch per launch.
      expect(db.queryDocsRead, lessThanOrEqualTo(64));
      final manifestGets = db.docGets
          .where((path) => path.contains('/manifest/'))
          .length;
      // A fresh launch confirms a cached candidate with one server read,
      // as the former direct read did; cache-sourced launches read none.
      expect(manifestGets, serverFresh ? lessThanOrEqualTo(64) : 0);
    });
  }

  test(
    'fresh launches pinned to an ineligible first page resume the scan',
    () async {
      competition['endPage'] = 65;
      _seedPages(db, List<int>.generate(64, (i) => i + 2));
      final done = <int>[];
      progress['completedPages'] = done;
      for (var page = 2; page <= 65; page++) {
        expect(await _resolvePage(service, serverFresh: true), page);
        done.add(page);
      }
      await expectLater(
        _resolvePage(service, serverFresh: true),
        throwsA(isA<NoTadabburPagesRemaining>()),
      );
      // Two full batches plus the empty tail queries, not a rescan per batch.
      expect(db.queryDocsRead, lessThanOrEqualTo(64));
      // Reopening the finished competition reuses the exhausted scan.
      final queries = db.queryCount;
      await expectLater(
        _resolvePage(service, serverFresh: true),
        throwsA(isA<NoTadabburPagesRemaining>()),
      );
      expect(db.queryCount, queries);
    },
  );

  test(
    'progress synced far ahead starts a new scan at the open page',
    () async {
      competition['endPage'] = 604;
      _seedPages(db, List<int>.generate(604, (i) => i + 1));
      expect(await _resolvePage(service), 1);
      progress['completedPages'] = List<int>.generate(600, (i) => i + 1);
      final queriesBefore = db.queryCount;
      final docsBefore = db.queryDocsRead;
      expect(await _resolvePage(service), 601);
      expect(db.queryCount - queriesBefore, 1);
      expect(db.queryDocsRead - docsBefore, lessThanOrEqualTo(4));
    },
  );

  test(
    'a fresh launch never resumes a scan built from the local cache',
    () async {
      competition['endPage'] = 40;
      _seedPages(db, List<int>.generate(39, (i) => i + 2));
      const manifestPath =
          'competitions/$_competitionId/tadabburCycles/$_cycleId/manifest';
      // A partial local cache that only holds page 40.
      final hidden = {
        for (var page = 2; page <= 39; page++)
          page: db.documents.remove('$manifestPath/$page')!,
      };
      db.queriesFromCache = true;
      expect(await _resolvePage(service), 40);
      db.queriesFromCache = false;
      hidden.forEach((page, data) => db.seed('$manifestPath/$page', data));
      expect(await _resolvePage(service, serverFresh: true), 2);
      // The fresh scan replaced the cache-built one; later launches reuse it.
      final queries = db.queryCount;
      expect(await _resolvePage(service, serverFresh: true), 2);
      expect(db.queryCount, queries);
    },
  );

  test('an empty cache answer does not make the scan trusted', () async {
    competition['endPage'] = 40;
    _seedPages(db, List<int>.generate(40, (i) => i + 1));
    const manifestPath =
        'competitions/$_competitionId/tadabburCycles/$_cycleId/manifest';
    progress['completedPages'] = List<int>.generate(32, (i) => i + 1);
    final hidden = {
      for (var page = 33; page <= 40; page++)
        page: db.documents.remove('$manifestPath/$page')!,
    };
    db.queriesFromCache = true;
    await expectLater(
      _resolvePage(service),
      throwsA(isA<NoTadabburPagesRemaining>()),
    );
    db.queriesFromCache = false;
    hidden.forEach((page, data) => db.seed('$manifestPath/$page', data));
    expect(await _resolvePage(service, serverFresh: true), 33);
  });

  test('board page mismatch throws StateError', () async {
    _seedPages(db, const [1]);
    db.seed('boards/b1', {'pageNumber': 2, 'boardId': 2});
    await expectLater(_resolvePage(service), throwsStateError);
  });

  test(
    'a changed first open page resets the cursor and cannot skip a page',
    () async {
      _seedPages(db, List<int>.generate(20, (i) => i + 1));
      progress['completedPages'] = [1, 2, 3, 4, 5];
      expect(await _resolvePage(service), 6);
      progress['completedPages'] = [1, 2, 3, 4, 5, 6];
      expect(await _resolvePage(service), 7);
      progress['completedPages'] = [1, 2, 3, 4];
      expect(await _resolvePage(service), 5);
    },
  );

  test(
    'a reused cache with an ineligible first page does not skip pages',
    () async {
      // Page 1 has no manifest doc, so the first open page stays 1 and the
      // cached scan is reused across calls in the same session.
      _seedPages(db, List<int>.generate(99, (i) => i + 2));
      expect(await _resolvePage(service), 2);
      progress['completedPages'] = [2, 3];
      expect(await _resolvePage(service), 4);
      progress['completedPages'] = List<int>.generate(40, (i) => i + 2);
      expect(await _resolvePage(service), 42);
    },
  );

  test(
    'a fresh launch overlapping an older one is not marked exhausted by it',
    () async {
      // Page 1 is ineligible, pages 2-33 are done, page 34 is open and the
      // manifest ends at page 40, so the older launch's second batch is short.
      _seedPages(db, List<int>.generate(39, (i) => i + 2));
      progress['completedPages'] = List<int>.generate(32, (i) => i + 2);
      Future<void> waitForHeld(int count) async {
        while (db.heldQueries.length < count) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      db.holdQueries = true;
      final older = _resolvePage(service);
      await waitForHeld(1);
      db.heldQueries[0].complete();
      await waitForHeld(2);
      final fresh = _resolvePage(service, serverFresh: true);
      await waitForHeld(3);
      db.heldQueries[1].complete();
      expect(await older, 34);
      db.holdQueries = false;
      db.heldQueries[2].complete();
      expect(await fresh, 34);
    },
  );
  test(
    'a cache-sourced launch started during a fresh one cannot exhaust it',
    () async {
      _seedPages(db, List<int>.generate(39, (i) => i + 2));
      progress['completedPages'] = List<int>.generate(32, (i) => i + 2);
      Future<void> waitForHeld(int count) async {
        while (db.heldQueries.length < count) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      const manifestPath =
          'competitions/$_competitionId/tadabburCycles/$_cycleId/manifest';
      db.holdQueries = true;
      final fresh = _resolvePage(service, serverFresh: true);
      await waitForHeld(1);
      // Simulate a stale local cache that only holds page 2.
      final hidden = {
        for (var page = 3; page <= 40; page++)
          page: db.documents.remove('$manifestPath/$page')!,
      };
      final cached = _resolvePage(service);
      await waitForHeld(2);
      hidden.forEach((page, data) => db.seed('$manifestPath/$page', data));
      db.heldQueries[1].complete();
      await expectLater(cached, throwsA(isA<NoTadabburPagesRemaining>()));
      db.holdQueries = false;
      db.heldQueries[0].complete();
      expect(await fresh, 34);
    },
  );
}

Future<int> _resolvePage(
  CompetitionService service, {
  bool serverFresh = false,
}) async => (await service.resolveTadabburCompetitionStart(
  competitionId: _competitionId,
  studentId: _studentId,
  serverFresh: serverFresh,
)).pageNumber;

void _seedPages(_MemoryFirestore db, List<int> pages) {
  for (final page in pages) {
    db.seed(
      'competitions/$_competitionId/tadabburCycles/$_cycleId/manifest/$page',
      {
        'pageNumber': page,
        'boardDocId': 'b$page',
        'questions': [
          {
            'question': 'q$page',
            'options': ['a', 'b'],
            'isMandatory': true,
          },
        ],
      },
    );
    db.seed('boards/b$page', {'pageNumber': page, 'boardId': page});
  }
}

class _MemoryFirestore implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> documents = {};
  final List<String> docGets = [];
  int queryCount = 0;
  int queryDocsRead = 0;

  /// When true, query snapshots report that they came from the local cache.
  bool queriesFromCache = false;

  /// When true, each query result waits until its completer is released.
  bool holdQueries = false;
  final List<Completer<void>> heldQueries = [];

  void seed(String path, Map<String, dynamic> data) {
    // Stored by reference: tests mutate seeded maps between calls.
    documents[path] = data;
  }

  DocumentSnapshot<Map<String, dynamic>> snapshot(String path) =>
      _MemoryDocumentSnapshot(this, path, documents[path]);

  Future<T> _runTransaction<T>(TransactionHandler<T> handler) =>
      handler(_MemoryTransaction(this));

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #collection) {
      return _MemoryCollection(
        this,
        invocation.positionalArguments.single as String,
      );
    }
    if (invocation.memberName == #runTransaction) {
      return _runTransaction(
        invocation.positionalArguments.first as TransactionHandler,
      );
    }
    return super.noSuchMethod(invocation);
  }
}

class _MemoryTransaction implements Transaction {
  _MemoryTransaction(this.db);
  final _MemoryFirestore db;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #get) {
      final ref =
          invocation.positionalArguments.single
              as DocumentReference<Map<String, dynamic>>;
      db.docGets.add(ref.path);
      return Future<DocumentSnapshot<Map<String, dynamic>>>.value(
        db.snapshot(ref.path),
      );
    }
    return super.noSuchMethod(invocation);
  }
}

class _MemoryCollection implements CollectionReference<Map<String, dynamic>> {
  _MemoryCollection(this.db, this.path);
  final _MemoryFirestore db;
  @override
  final String path;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #doc) {
      final id = invocation.positionalArguments.single as String;
      return _MemoryDocument(db, '$path/$id');
    }
    if (invocation.memberName == #where) {
      final field = invocation.positionalArguments.single.toString();
      final lower = invocation.namedArguments[#isGreaterThanOrEqualTo] as num?;
      final upper = invocation.namedArguments[#isLessThanOrEqualTo] as num?;
      final below = invocation.namedArguments[#isLessThan] as num?;
      return _MemoryQuery(
        db,
        path,
        [_RangeFilter(field, lower, upper, below)],
        null,
        null,
      );
    }
    if (invocation.memberName == #orderBy) {
      return _MemoryQuery(db, path, const [], null, null);
    }
    return super.noSuchMethod(invocation);
  }
}

class _MemoryDocument implements DocumentReference<Map<String, dynamic>> {
  _MemoryDocument(this.db, this.path);
  final _MemoryFirestore db;
  @override
  final String path;
  @override
  String get id => path.split('/').last;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #collection) {
      return _MemoryCollection(
        db,
        '$path/${invocation.positionalArguments.single as String}',
      );
    }
    if (invocation.memberName == #get) {
      db.docGets.add(path);
      return Future<DocumentSnapshot<Map<String, dynamic>>>.value(
        db.snapshot(path),
      );
    }
    return super.noSuchMethod(invocation);
  }
}

class _MemoryQuery implements Query<Map<String, dynamic>> {
  _MemoryQuery(this.db, this.path, this.filters, this.pageLimit, this.cursorId);
  final _MemoryFirestore db;
  final String path;
  final List<_RangeFilter> filters;
  final int? pageLimit;
  final String? cursorId;

  _MemoryQuery copy({
    List<_RangeFilter>? filters,
    int? pageLimit,
    String? cursorId,
  }) => _MemoryQuery(
    db,
    path,
    filters ?? this.filters,
    pageLimit ?? this.pageLimit,
    cursorId ?? this.cursorId,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #where) {
      final field = invocation.positionalArguments.single.toString();
      final lower = invocation.namedArguments[#isGreaterThanOrEqualTo] as num?;
      final upper = invocation.namedArguments[#isLessThanOrEqualTo] as num?;
      final below = invocation.namedArguments[#isLessThan] as num?;
      return copy(
        filters: [...filters, _RangeFilter(field, lower, upper, below)],
      );
    }
    if (invocation.memberName == #orderBy) return this;
    if (invocation.memberName == #limit) {
      return copy(pageLimit: invocation.positionalArguments.single as int);
    }
    if (invocation.memberName == #startAfterDocument) {
      final snapshot =
          invocation.positionalArguments.single as DocumentSnapshot;
      return copy(cursorId: snapshot.id);
    }
    if (invocation.memberName == #get) {
      db.queryCount++;
      final prefix = '$path/';
      final docs =
          db.documents.entries
              .where(
                (entry) =>
                    entry.key.startsWith(prefix) &&
                    !entry.key.substring(prefix.length).contains('/'),
              )
              .where(
                (entry) =>
                    filters.every((filter) => filter.matches(entry.value)),
              )
              .toList()
            ..sort(
              (a, b) => (a.value['pageNumber'] as num).compareTo(
                b.value['pageNumber'] as num,
              ),
            );
      final start = cursorId == null
          ? 0
          : docs.indexWhere((entry) => entry.key == '$prefix$cursorId') + 1;
      final returned = docs
          .skip(start < 0 ? 0 : start)
          .take(pageLimit ?? docs.length)
          .toList();
      db.queryDocsRead += returned.length;
      final snapshots = returned
          .map(
            (entry) => _MemoryQueryDocumentSnapshot(db, entry.key, entry.value),
          )
          .toList();
      final result = _MemoryQuerySnapshot(
        snapshots,
        fromCache: db.queriesFromCache,
      );
      if (db.holdQueries) {
        final gate = Completer<void>();
        db.heldQueries.add(gate);
        return gate.future.then<QuerySnapshot<Map<String, dynamic>>>(
          (_) => result,
        );
      }
      return Future<QuerySnapshot<Map<String, dynamic>>>.value(result);
    }
    return super.noSuchMethod(invocation);
  }
}

class _RangeFilter {
  const _RangeFilter(this.field, this.lower, this.upper, this.below);
  final String field;
  final num? lower;
  final num? upper;
  final num? below;

  bool matches(Map<String, dynamic> data) {
    final value = data[field];
    if (value is! num) return false;
    return (lower == null || value >= lower!) &&
        (upper == null || value <= upper!) &&
        (below == null || value < below!);
  }
}

class _MemoryDocumentSnapshot
    implements DocumentSnapshot<Map<String, dynamic>> {
  _MemoryDocumentSnapshot(this.db, this.path, Map<String, dynamic>? value)
    : _value = value == null ? null : Map<String, dynamic>.from(value);
  final _MemoryFirestore db;
  final String path;
  final Map<String, dynamic>? _value;
  @override
  String get id => path.split('/').last;
  @override
  bool get exists => _value != null;
  @override
  Map<String, dynamic>? data() => _value;
  @override
  DocumentReference<Map<String, dynamic>> get reference =>
      _MemoryDocument(db, path);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemoryQueryDocumentSnapshot extends _MemoryDocumentSnapshot
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _MemoryQueryDocumentSnapshot(super.db, super.path, super.value);
  @override
  Map<String, dynamic> data() => super.data()!;
}

class _MemoryQuerySnapshot implements QuerySnapshot<Map<String, dynamic>> {
  _MemoryQuerySnapshot(this.docs, {bool fromCache = false})
    : metadata = _MemorySnapshotMetadata(fromCache);
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
  @override
  final SnapshotMetadata metadata;
  @override
  int get size => docs.length;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemorySnapshotMetadata implements SnapshotMetadata {
  _MemorySnapshotMetadata(this.isFromCache);
  @override
  final bool isFromCache;
  @override
  bool get hasPendingWrites => false;
}
