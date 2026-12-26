import 'dart:async';

import 'package:hive_ce/hive.dart';
import '../models/models.dart';
import 'hive_boxes.dart';
import '../../features/evaluation/widgets/evaluation_summary.dart';

class OfflineCacheService {
  static final OfflineCacheService _instance = OfflineCacheService._();
  factory OfflineCacheService() => _instance;
  OfflineCacheService._();

  Future<void> cacheBoards(List<Board> boards) async {
    var box = Hive.box<Map>(HiveBoxes.boards);
    await box.putAll({
      for (final board in boards)
        if (board.id != null) board.id!: _boardToMap(board),
    });
  }

  Future<List<Board>> getCachedBoards({int? partId}) async {
    var box = Hive.box<Map>(HiveBoxes.boards);
    var boards = <Board>[];

    for (var key in box.keys) {
      var data = box.get(key);
      if (data != null) {
        var board = Board(
          id: key.toString(),
          boardId: data['boardId'] ?? 0,
          partId: data['partId'] ?? 1,
          title: data['title'] ?? '',
          startSurah: data['startSurah'] ?? '',
          startVerse: data['startVerse'] ?? '',
          endSurah: data['endSurah'] ?? '',
          endVerse: data['endVerse'] ?? '',
          imageMadina: data['imageMadina'] ?? '',
          imageShamrali: data['imageShamrali'] ?? '',
          videoUrl: data['videoUrl'] ?? '',
          audioUrl: data['audioUrl'] ?? '',
          tadabburText: data['tadabburText'],
          tadabburVideoUrl: data['tadabburVideoUrl'] ?? '',
          tadabburTeaser: data['tadabburTeaser'] ?? '',
          hTop: (data['hTop'] ?? 0).toDouble(),
          hLeft: (data['hLeft'] ?? 0).toDouble(),
          hWidth: (data['hWidth'] ?? 100).toDouble(),
          hHeight: (data['hHeight'] ?? 100).toDouble(),
          hTopSham: data['hTopSham'] != null
              ? (data['hTopSham'] as num).toDouble()
              : null,
          hLeftSham: data['hLeftSham'] != null
              ? (data['hLeftSham'] as num).toDouble()
              : null,
          hWidthSham: data['hWidthSham'] != null
              ? (data['hWidthSham'] as num).toDouble()
              : null,
          hHeightSham: data['hHeightSham'] != null
              ? (data['hHeightSham'] as num).toDouble()
              : null,
        );
        if (partId == null || board.partId == partId) {
          boards.add(board);
        }
      }
    }

    boards.sort((a, b) => a.boardId.compareTo(b.boardId));
    return boards;
  }

  // Firestore document IDs cannot contain '/', unlike '_' in legacy keys.
  String _prefix(Box<Map> box, String viewerUid, String studentUid) {
    final legacy = box.name == HiveBoxes.mistakes
        ? ['${studentUid}_mistakes'].where(box.containsKey).toList()
        : box.keys
              .whereType<String>()
              .where((k) => k.startsWith('${studentUid}_'))
              .toList();
    // Hive updates its in-memory index immediately, even for sync readers.
    if (legacy.isNotEmpty) unawaited(box.deleteAll(legacy));
    return '/v2/${Uri.encodeComponent(viewerUid)}/$studentUid/';
  }

  Future<void> clearStudent(String viewerUid, String studentUid) async {
    if (viewerUid.isEmpty) return;
    final mistakes = Hive.box<Map>(HiveBoxes.mistakes);
    final evaluations = Hive.box<Map>(HiveBoxes.evaluations);
    final prefix = _prefix(evaluations, viewerUid, studentUid);
    await Future.wait([
      mistakes.delete(_prefix(mistakes, viewerUid, studentUid)),
      evaluations.deleteAll(
        evaluations.keys
            .whereType<String>()
            .where((k) => k.startsWith(prefix))
            .toList(),
      ),
    ]);
  }

  Future<void> cacheMistakes(
    String studentUid,
    List<Mistake> mistakes, {
    required String? viewerUid,
  }) async {
    if (viewerUid == null || viewerUid.isEmpty) return;
    final box = Hive.box<Map>(HiveBoxes.mistakes);
    await box.put(_prefix(box, viewerUid, studentUid), {
      'mistakes': mistakes
          .map(
            (m) => {
              ...m.toMap(),
              'id': m.id,
              'timestamp': m.timestamp.toIso8601String(),
            },
          )
          .toList(),
      'timestamp': DateTime.now().toIso8601String(),
    });
  }

  List<Mistake> getCachedMistakes(
    String studentUid, {
    required String? viewerUid,
  }) {
    if (viewerUid == null || viewerUid.isEmpty) return [];
    final box = Hive.box<Map>(HiveBoxes.mistakes);
    final data = box.get(_prefix(box, viewerUid, studentUid));
    final rows = data?['mistakes'] as List? ?? [];
    return rows.map((row) {
      final map = Map<String, dynamic>.from(row);
      map['timestamp'] = decodeEvaluationDate(map['timestamp']);
      return Mistake.fromFirestore(map['id'] ?? '', map);
    }).toList();
  }

  Future<void> cacheEvaluation(
    String studentUid,
    String boardDocId,
    Evaluation evaluation, {
    required String? viewerUid,
  }) async {
    if (viewerUid == null || viewerUid.isEmpty) return;
    final box = Hive.box<Map>(HiveBoxes.evaluations);
    final key = '${_prefix(box, viewerUid, studentUid)}$boardDocId';
    await box.put(key, {
      ...?box.get(key),
      'boardDocId': evaluation.boardDocId,
      'totalMistakes': evaluation.totalMistakes,
      'healedMistakes': evaluation.healedMistakes,
      'masteryPercent': evaluation.masteryPercent,
      'lastSessionAt': evaluation.lastSessionAt?.toIso8601String(),
      'nextReviewAt': evaluation.nextReviewAt?.toIso8601String(),
      'sessionCount': evaluation.sessionCount,
      'cachedAt': DateTime.now().toIso8601String(),
    });
  }

  Map<String, Evaluation> getCachedEvaluations(
    String studentUid, {
    required String? viewerUid,
  }) {
    if (viewerUid == null || viewerUid.isEmpty) return {};
    final box = Hive.box<Map>(HiveBoxes.evaluations);
    final prefix = _prefix(box, viewerUid, studentUid);
    final evaluations = <String, Evaluation>{};
    for (final key in box.keys.whereType<String>()) {
      if (key.startsWith(prefix)) {
        final data = box.get(key);
        if (data != null) {
          final boardDocId = key.substring(prefix.length);
          evaluations[boardDocId] = Evaluation(
            boardDocId: boardDocId,
            totalMistakes: data['totalMistakes'] ?? 0,
            healedMistakes: data['healedMistakes'] ?? 0,
            masteryPercent: (data['masteryPercent'] ?? 0.0).toDouble(),
            lastSessionAt: decodeEvaluationDate(data['lastSessionAt']),
            nextReviewAt: decodeEvaluationDate(data['nextReviewAt']),
            readCount: data['readCount'] ?? 0,
            tilaawahReadCount: data['tilaawahReadCount'] ?? 0,
            tilaawahVoiceCount: data['tilaawahVoiceCount'] ?? 0,
            sessionCount: data['sessionCount'] ?? 0,
          );
        }
      }
    }

    return evaluations;
  }

  Future<void> cacheEvaluations(
    String studentUid,
    List<EvaluationSummary> evaluations, {
    required String? viewerUid,
  }) async {
    if (viewerUid == null || viewerUid.isEmpty) return;
    final box = Hive.box<Map>(HiveBoxes.evaluations);
    final prefix = _prefix(box, viewerUid, studentUid);
    await box.putAll({
      for (final summary in evaluations)
        '$prefix${summary.boardDocId}': {
          ...summary.toMap(),
          'lastSessionAt': summary.lastSessionAt?.toIso8601String(),
          'nextReviewAt': summary.nextReviewAt?.toIso8601String(),
          'readCount': summary.readCount,
          'vocalReadCount': summary.vocalReadCount,
          'silentReadCount': summary.silentReadCount,
          'tilaawahReadCount': summary.tilaawahReadCount,
          'tilaawahVoiceCount': summary.tilaawahVoiceCount,
          'cachedAt': DateTime.now().toIso8601String(),
        },
    });
  }

  List<EvaluationSummary> getCachedEvaluationSummaries(
    String studentUid, {
    required String? viewerUid,
  }) {
    if (viewerUid == null || viewerUid.isEmpty) return [];
    final box = Hive.box<Map>(HiveBoxes.evaluations);
    final prefix = _prefix(box, viewerUid, studentUid);
    return [
      for (final key in box.keys.whereType<String>())
        if (key.startsWith(prefix))
          EvaluationSummary.fromFirestore(
            key.substring(prefix.length),
            Map<String, dynamic>.from(box.get(key)!),
          ),
    ];
  }

  Future<void> clearAll() async {
    for (var boxName in [
      HiveBoxes.boards,
      HiveBoxes.boardParts,
      HiveBoxes.mistakes,
      HiveBoxes.evaluations,
    ]) {
      var box = Hive.box<Map>(boxName);
      await box.clear();
    }
  }

  Map<String, dynamic> _boardToMap(Board board) {
    return {
      'boardId': board.boardId,
      'partId': board.partId,
      'title': board.title,
      'startSurah': board.startSurah,
      'startVerse': board.startVerse,
      'endSurah': board.endSurah,
      'endVerse': board.endVerse,
      'pageNumber': board.pageNumber,
      'imageMadina': board.imageMadina,
      'imageShamrali': board.imageShamrali,
      'videoUrl': board.videoUrl,
      'audioUrl': board.audioUrl,
      if (board.tadabburText != null) 'tadabburText': board.tadabburText,
      'tadabburVideoUrl': board.tadabburVideoUrl,
      'tadabburTeaser': board.tadabburTeaser,
      'hTop': board.hTop,
      'hLeft': board.hLeft,
      'hWidth': board.hWidth,
      'hHeight': board.hHeight,
      if (board.hTopSham != null) 'hTopSham': board.hTopSham,
      if (board.hLeftSham != null) 'hLeftSham': board.hLeftSham,
      if (board.hWidthSham != null) 'hWidthSham': board.hWidthSham,
      if (board.hHeightSham != null) 'hHeightSham': board.hHeightSham,
    };
  }
}
