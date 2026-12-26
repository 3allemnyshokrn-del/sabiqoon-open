import 'dart:io';

import 'package:alsheikh_app/core/models/models.dart';
import 'package:alsheikh_app/core/offline/offline.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:alsheikh_app/features/evaluation/widgets/evaluation_summary.dart';
import 'package:alsheikh_app/providers/evaluation_provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart' hide Evaluation;
import 'package:hive_ce/hive.dart';

import '../../support/competition_ui_firestore.dart';

// ignore: subtype_of_sealed_class
class _BoardSnapshot extends UiDocumentSnapshot {
  _BoardSnapshot(this.reference) : super(reference.id, {});
  @override
  final UiDocument reference;
}

void main() {
  final cache = OfflineCacheService();
  final date = DateTime.utc(2026, 9, 3, 12, 31, 22, 123);
  final mistake = Mistake(
    id: 'mark',
    sessionId: 'session',
    boardDocId: 'board',
    boardNumber: 4,
    pageNumber: 2,
    severity: 3,
    timestamp: date,
    healedFrom: 'previous',
    markCount: 5,
    paths: [
      [
        {'x': 0.3, 'y': 0.5},
      ],
      [
        {'x': 0.7, 'y': 0.1},
      ],
    ],
  );
  final summary = EvaluationSummary(
    boardDocId: 'board',
    boardTitle: 'Title',
    totalMistakes: 5,
    healedMistakes: 2,
    masteryPercent: 75.5,
    sessionCount: 4,
    lastSessionAt: date,
    nextReviewAt: date.add(const Duration(days: 1)),
    readCount: 11,
    vocalReadCount: 7,
    silentReadCount: 4,
    tilaawahReadCount: 3,
    tilaawahVoiceCount: 2,
  );
  late Directory dir;
  late Box<Map> mistakes;
  late Box<Map> evaluations;
  Future<void> open() async {
    mistakes = await Hive.openBox<Map>(HiveBoxes.mistakes);
    evaluations = await Hive.openBox<Map>(HiveBoxes.evaluations);
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('offline_cache_');
    Hive.init(dir.path);
    await open();
  });
  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<void> seed(String? viewer, [String student = 's']) async {
    await cache.cacheMistakes(student, [mistake], viewerUid: viewer);
    await cache.cacheEvaluations(student, [summary], viewerUid: viewer);
  }

  test('legacy records are removed and anonymous access skips Hive', () async {
    await seed(null);
    expect(mistakes.isEmpty && evaluations.isEmpty, isTrue);
    await mistakes.put('s_mistakes', {
      'mistakes': [mistake.toMap()],
    });
    await evaluations.put('s_board', summary.toMap());
    expect(cache.getCachedMistakes('s', viewerUid: 'a'), isEmpty);
    expect(cache.getCachedEvaluationSummaries('s', viewerUid: 'a'), isEmpty);
    expect(mistakes.containsKey('s_mistakes'), isFalse);
    expect(evaluations.containsKey('s_board'), isFalse);
  });

  test('both viewer and student partition the persisted data', () async {
    await seed('a_b');
    await Hive.close();
    Hive.init(dir.path);
    await open();
    for (final viewer in [null, '', 'a', 'other']) {
      expect(cache.getCachedMistakes('s', viewerUid: viewer), isEmpty);
      expect(
        cache.getCachedEvaluationSummaries('s', viewerUid: viewer),
        isEmpty,
      );
    }
    expect(cache.getCachedMistakes('b_s', viewerUid: 'a'), isEmpty);
    expect(cache.getCachedEvaluations('b_s', viewerUid: 'a'), isEmpty);
    final row = cache.getCachedMistakes('s', viewerUid: 'a_b').single;
    expect(row.id, mistake.id);
    expect(row.toMap(), mistake.toMap());
    expect(row.paths, mistake.paths);
    final stored = cache
        .getCachedEvaluationSummaries('s', viewerUid: 'a_b')
        .single;
    expect(stored.toMap(), summary.toMap());
    expect(stored.readCount, 11);
    await cache.cacheEvaluation(
      's',
      'board',
      Evaluation(
        boardDocId: 'board',
        totalMistakes: 9,
        healedMistakes: 3,
        masteryPercent: 62,
        sessionCount: 5,
      ),
      viewerUid: 'a_b',
    );
    final preview = cache
        .getCachedEvaluationSummaries('s', viewerUid: 'a_b')
        .single;
    expect(preview.totalMistakes, 9);
    expect(preview.boardTitle, 'Title');
    expect(
      [
        preview.readCount,
        preview.vocalReadCount,
        preview.silentReadCount,
        preview.tilaawahReadCount,
        preview.tilaawahVoiceCount,
      ],
      [11, 7, 4, 3, 2],
    );
  });

  test('summary dates accept Firestore, Hive, ISO and null', () async {
    await seed('a');
    for (final value in [
      date,
      date.toIso8601String(),
      Timestamp.fromDate(date),
      null,
    ]) {
      final data = {'lastSessionAt': value, 'nextReviewAt': value};
      final parsed = EvaluationSummary.fromFirestore('board', data);
      final expected = value == null ? null : date.millisecondsSinceEpoch;
      expect(parsed.lastSessionAt?.millisecondsSinceEpoch, expected);
      expect(parsed.nextReviewAt?.millisecondsSinceEpoch, expected);
      if (value is Timestamp)
        continue; // No Hive adapter for Firestore objects.
      await evaluations.put(evaluations.keys.single, data);
      final cached = cache
          .getCachedEvaluationSummaries('s', viewerUid: 'a')
          .single;
      expect(cached.lastSessionAt?.millisecondsSinceEpoch, expected);
      expect(
        cache
            .getCachedEvaluations('s', viewerUid: 'a')['board']!
            .nextReviewAt
            ?.millisecondsSinceEpoch,
        expected,
      );
    }
  });

  group('provider', () {
    late CompetitionUiFirestore db;
    late EvaluationProvider provider;
    late String viewer;
    late bool online;
    setUp(() async {
      viewer = 'a';
      online = false;
      db = CompetitionUiFirestore();
      provider = EvaluationProvider(
        firestoreService: FirestoreService(firestore: db),
        currentAccountUid: () => viewer,
        isOnline: () => online,
        connectivityChanges: const Stream.empty(),
        accountChanges: const Stream.empty(),
      );
      addTearDown(provider.dispose);
      provider.ensureSyncReplay();
      online = true;
    });

    test('a late evaluation snapshot cannot replace a newer student', () async {
      db.documents['students/s/evaluations/first'] = {};
      final pending = provider.loadAllEvaluations('s');
      final latest = provider.loadAllEvaluations(
        't',
        live: UiQuerySnapshot([UiDocumentSnapshot('second', {})], false, false),
      );
      expect((await pending).single.boardDocId, 'first');
      expect((await latest).single.boardDocId, 'second');
      expect(provider.allEvaluations.single.boardDocId, 'second');
      expect(
        cache
            .getCachedEvaluationSummaries('s', viewerUid: 'a')
            .single
            .boardDocId,
        'first',
      );
      expect(
        cache
            .getCachedEvaluationSummaries('t', viewerUid: 'a')
            .single
            .boardDocId,
        'second',
      );
      final changed = provider.loadAllEvaluations('u');
      viewer = 'b';
      expect(await changed, isEmpty);
    });

    test('overlapping loads return and persist only their own rows', () async {
      UiQuerySnapshot boards(String uid, int count) {
        final docs = <_BoardSnapshot>[];
        for (var i = 0; i < count; i++) {
          final path = 'students/$uid/evaluations/$uid$i';
          docs.add(_BoardSnapshot(UiDocument(db, path)));
          db.documents['$path/mistakes/$uid$i'] = mistake.toMap();
        }
        return UiQuerySnapshot(docs, false, false);
      }

      final first = provider.loadAllMistakes('s', evaluations: boards('s', 2));
      final second = provider.loadAllMistakes('t', evaluations: boards('t', 1));
      expect((await first).map((m) => m.id), unorderedEquals(['s0', 's1']));
      expect((await second).single.id, 't0');
      expect(provider.allMistakes.single.id, 't0');
      expect(
        cache.getCachedMistakes('s', viewerUid: 'a').map((m) => m.id),
        unorderedEquals(['s0', 's1']),
      );
      expect(cache.getCachedMistakes('t', viewerUid: 'a').single.id, 't0');
      final pending = provider.loadAllMistakes(
        'u',
        evaluations: boards('u', 1),
      );
      viewer = 'b';
      expect(await pending, isEmpty);
      expect(cache.getCachedMistakes('u', viewerUid: 'a'), isEmpty);
    });

    test(
      'transient stream error uses cache, denial purges only this pair',
      () async {
        await seed('a');
        await seed('b');
        await seed('a', 'other');
        online = false;
        await provider.loadAllMistakes('s');
        await provider.loadAllEvaluations('s');
        expect(provider.allMistakes, hasLength(1));
        expect(provider.allEvaluations, hasLength(1));
        online = true;
        Future<List<Mistake>> fail(String code) {
          db.queryErrors['students/s/evaluations/board/mistakes'] =
              FirebaseException(plugin: 'cloud_firestore', code: code);
          return provider
              .mistakesStream(studentUid: 's', boardDocId: 'board')
              .first;
        }

        expect((await fail('unavailable')).single.id, 'mark');
        expect(await fail('permission-denied'), isEmpty);
        expect(provider.allMistakes, isEmpty);
        expect(provider.allEvaluations, isEmpty);
        expect(cache.getCachedMistakes('s', viewerUid: 'a'), isEmpty);
        expect(cache.getCachedEvaluations('s', viewerUid: 'a'), isEmpty);
        expect(cache.getCachedMistakes('s', viewerUid: 'b'), hasLength(1));
        expect(
          cache.getCachedEvaluations('other', viewerUid: 'a'),
          hasLength(1),
        );
      },
    );
  });
}
