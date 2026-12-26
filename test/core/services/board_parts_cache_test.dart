// ignore_for_file: subtype_of_sealed_class

import 'dart:io';

import 'package:alsheikh_app/core/models/study_plan.dart';
import 'package:alsheikh_app/core/services/board_parts_cache.dart';
import 'package:alsheikh_app/core/services/board_question_security_service.dart';
import 'package:alsheikh_app/core/services/study_plan_progress_calculator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../../support/competition_ui_firestore.dart';

const _versionPath = 'metadata/boards_catalog';

void main() {
  late Directory directory;
  late Box<Map> box;
  late _CatalogFirestore db;
  late BoardPartsCache cache;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('board-parts-test-');
    Hive.init(directory.path);
    box = await Hive.openBox<Map>('boardParts');
    db = _CatalogFirestore();
    cache = BoardPartsCache(db, box: box);
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test(
    'a warm hit makes zero boards queries and keeps all board fields',
    () async {
      final createdAt = DateTime.utc(2026, 12, 11);
      db.documents[_versionPath] = {'epoch': 1};
      db.documents['boards/second'] = {
        'partId': 1,
        'boardId': 2,
        'createdAt': Timestamp.fromDate(createdAt),
        'extra': [
          {'date': Timestamp.fromDate(createdAt)},
        ],
        'tadabburTeaser': 'teaser',
      };
      db.documents['boards/first'] = {'partId': 1, 'boardId': 1};
      await cache.load({1, 2});
      db.boardQueries.clear();

      final result = await BoardPartsCache(db, box: box).load({1, 2});

      expect(result.trusted, isTrue);
      expect(db.boardQueries, isEmpty);
      expect(db.versionReads, 1);
      expect(result.boardsByPart[2], isEmpty);
      final boards = result.boardsByPart[1]!;
      expect(boards.map((board) => board.id), ['first', 'second']);
      expect(boards.last.tadabburTeaser, 'teaser');
      expect(boards.last.createdAt!.isAtSameMomentAs(createdAt), isTrue);
      final nestedDate = box.get(1)!['docs']['second']['extra'][0]['date'];
      expect(nestedDate, isA<DateTime>());
    },
  );

  test('a stamp mismatch queries only the changed part', () async {
    db.documents[_versionPath] = {
      'epoch': 3,
      'parts': {'2': 4},
    };
    await box.putAll({
      1: {'stamp': '3:0', 'docs': {}},
      2: {'stamp': '3:3', 'docs': {}},
    });
    db.documents['boards/second'] = {'partId': 2, 'boardId': 1};

    final result = await cache.load({1, 2});

    expect(db.boardQueries, [
      [2],
    ]);
    expect(result.boardsByPart[2]!.single.id, 'second');
    expect(box.get(2)!['stamp'], '3:4');
  });

  test('a failed version read queries without writing Hive', () async {
    db.documents['boards/first'] = {'partId': 1, 'boardId': 1};
    db.failVersionRead = true;
    db.fromCache = true;
    final offline = await cache.load({1});
    expect(offline.trusted, isFalse);
    expect(db.boardQueries, [
      [1],
    ]);
    expect(box.isEmpty, isTrue);
  });

  test('a missing version caches until the first edit creates it', () async {
    db.documents['boards/first'] = {'partId': 1, 'boardId': 1};
    db.documents['boards/second'] = {'partId': 2, 'boardId': 2};
    await cache.load({1, 2});
    db.boardQueries.clear();

    BoardPartsCache.invalidateVersion(db);
    expect((await cache.load({1, 2})).boardsByPart[1]!.single.id, 'first');
    expect(db.boardQueries, isEmpty);

    // What the first admin edit writes: epoch increment(0), its part + 1.
    db.documents[_versionPath] = {
      'epoch': 0,
      'parts': {'1': 1},
    };
    BoardPartsCache.invalidateVersion(db);
    await cache.load({1, 2});
    expect(db.boardQueries, [
      [1],
    ]);
  });

  test(
    'Firestore cache snapshots never populate a known Hive version',
    () async {
      db.documents[_versionPath] = {'epoch': 1};
      db.documents['boards/first'] = {'partId': 1, 'boardId': 1};
      db.fromCache = true;

      final result = await cache.load({1});

      expect(result.trusted, isFalse);
      expect(result.boardsByPart[1]!.single.id, 'first');
      expect(box.isEmpty, isTrue);
    },
  );

  test('catalog subscribers share one 30-part load in chunks of ten', () async {
    db.documents[_versionPath] = {'epoch': 1};
    final results = await Future.wait([
      cache.watchCatalog().first,
      BoardPartsCache(db, box: box).watchCatalog().first,
    ]);

    expect(results.first, same(results.last));
    expect(results.first.boardsByPart, hasLength(30));
    expect(db.boardQueries.map((chunk) => chunk.length), [10, 10, 10]);
    expect(db.versionReads, 1);
  });

  test(
    'plan progress sees a new board after the admin bumps its part',
    () async {
      db.documents[_versionPath] = {'epoch': 1};
      db.documents['boards/first'] = {'partId': 1, 'boardId': 1};
      final plan = StudyPlan(
        id: 'plan',
        studentUid: 'student',
        createdAt: DateTime.utc(2026, 12, 11),
        positions: [
          MemorizationPosition(id: 'position', partId: 1, startBoardId: 1),
        ],
        targetParts: [1],
      );
      int perfectBoards(PartBoardsResult result) => calculateStudyPlanProgress(
        plan: plan,
        boards: {
          for (final board in result.boardsByPart[1]!)
            board.id!: (partId: board.partId, boardId: board.boardId),
        },
        evaluations: const {
          'first': {'status': 'perfect'},
          'second': {'status': 'perfect'},
        },
        completedSessions: const [],
      ).positions.single.perfectBoardsCount;

      expect(perfectBoards(await cache.load({1})), 1);
      await BoardQuestionSecurityService(
        firestore: db,
      ).saveBoardData(boardDocId: 'second', data: {'partId': 1, 'boardId': 2});

      expect(perfectBoards(await cache.load({1})), 2);
      expect(db.versionReads, 2);
      expect(box.get(1)!['stamp'], '1:1');
    },
  );

  test(
    'moving a board increments both parts in the board and key batch',
    () async {
      db.documents['boards/first'] = {'partId': 1, 'boardId': 1};
      db.documents[_versionPath] = {
        'epoch': 2,
        'parts': {'1': 3, '2': 5, '3': 7},
      };
      await BoardQuestionSecurityService(firestore: db).saveBoardData(
        boardDocId: 'first',
        data: {'partId': 2, 'questions': []},
      );

      expect(db.commits.single, [
        'boards/first',
        'tadabburAnswerKeys/first',
        _versionPath,
      ]);
      expect(db.documents['boards/first']!['partId'], 2);
      expect(db.documents[_versionPath]!['epoch'], 2);
      expect(db.documents[_versionPath]!['parts'], {'1': 4, '2': 6, '3': 7});
    },
  );

  test(
    'deleting a board increments its part in the board and key batch',
    () async {
      db.documents['boards/second'] = {'partId': 2, 'boardId': 1};
      db.documents['tadabburAnswerKeys/second'] = {'schemaVersion': 1};
      db.documents[_versionPath] = {
        'epoch': 2,
        'parts': {'1': 4, '2': 5},
      };
      await BoardQuestionSecurityService(
        firestore: db,
      ).deleteBoardAndAnswerKeys('second');

      expect(db.commits.single, [
        'boards/second',
        'tadabburAnswerKeys/second',
        _versionPath,
      ]);
      expect(db.documents, isNot(contains('boards/second')));
      expect(db.documents, isNot(contains('tadabburAnswerKeys/second')));
      expect(db.documents[_versionPath]!['parts'], {'1': 4, '2': 6});
    },
  );
}

class _CatalogFirestore extends CompetitionUiFirestore {
  final boardQueries = <List<int>>[];
  final commits = <List<String>>[];
  int versionReads = 0;
  bool failVersionRead = false;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _CatalogCollection(this, path);

  @override
  WriteBatch batch() => _CatalogBatch(this);
}

class _CatalogCollection extends UiCollection {
  _CatalogCollection(this.catalog, String path) : super(catalog, path);

  final _CatalogFirestore catalog;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? id]) =>
      _CatalogDocument(catalog, '$path/${id ?? 'new'}');

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #where) {
      expect(path, 'boards');
      expect(invocation.positionalArguments.single, 'partId');
      final parts = List<int>.from(invocation.namedArguments[#whereIn] as List);
      return _BoardsQuery(catalog, parts);
    }
    return super.noSuchMethod(invocation);
  }
}

class _CatalogDocument extends UiDocument {
  _CatalogDocument(this.catalog, String path) : super(catalog, path);

  final _CatalogFirestore catalog;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    expect(options?.source, Source.server);
    if (path == _versionPath) {
      catalog.versionReads++;
      if (catalog.failVersionRead) throw StateError('Version unavailable');
    }
    return _ServerDocument(id, catalog.documents[path]);
  }
}

class _ServerDocument extends UiDocumentSnapshot {
  _ServerDocument(super.id, super.data);

  @override
  SnapshotMetadata get metadata => UiSnapshotMetadata(false, false);
}

class _BoardsQuery extends UiQuery {
  _BoardsQuery(this.catalog, this.parts) : super(catalog, 'boards');

  final _CatalogFirestore catalog;
  final List<int> parts;

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    catalog.boardQueries.add(parts);
    return UiQuerySnapshot(
      [
        for (final entry in catalog.documents.entries)
          if (entry.key.startsWith('boards/') &&
              parts.contains(entry.value['partId']))
            UiDocumentSnapshot(entry.key.split('/').last, entry.value),
      ],
      catalog.fromCache,
      false,
    );
  }
}

class _CatalogBatch extends Fake implements WriteBatch {
  _CatalogBatch(this.db);

  final _CatalogFirestore db;
  final _writes = <String, void Function()>{};

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    _writes[document.path] = () {
      final previous = db.documents[document.path] ?? {};
      db.documents[document.path] = _apply(
        options?.merge == true ? previous : {},
        data as Map<String, dynamic>,
      );
    };
  }

  @override
  void delete(DocumentReference document) {
    _writes[document.path] = () => db.documents.remove(document.path);
  }

  @override
  Future<void> commit() async {
    db.commits.add(_writes.keys.toList());
    for (final write in _writes.values) {
      write();
    }
  }

  static Map<String, dynamic> _apply(
    Map<String, dynamic> previous,
    Map<String, dynamic> patch,
  ) => {
    ...previous,
    for (final entry in patch.entries)
      entry.key: switch (entry.value) {
        Map<String, dynamic> map => _apply(
          Map<String, dynamic>.from(previous[entry.key] as Map? ?? {}),
          map,
        ),
        FieldValue value when value == FieldValue.increment(1) =>
          (previous[entry.key] as int? ?? 0) + 1,
        FieldValue value when value == FieldValue.increment(0) =>
          previous[entry.key] as int? ?? 0,
        FieldValue value when value == FieldValue.serverTimestamp() =>
          Timestamp.fromDate(DateTime.utc(2026, 12, 11)),
        _ => entry.value,
      },
  };
}
