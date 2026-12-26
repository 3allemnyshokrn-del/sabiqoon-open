import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import 'board_parts_cache.dart';

/// Keeps board question content public while storing answer indexes in an
/// admin-only collection. All board/question writes use one Firestore batch so
/// the public content and its private keys cannot get out of sync.
class BoardQuestionSecurityService {
  BoardQuestionSecurityService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _injectedFunctions = functions;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions? _injectedFunctions;
  late final _functions =
      _injectedFunctions ??
      FirebaseFunctions.instanceFor(region: 'us-central1');

  void _bumpCatalog(
    WriteBatch batch,
    Set<int> parts, {
    bool bumpEpoch = false,
  }) {
    batch.set(BoardPartsCache.versionRef(_firestore), {
      'epoch': FieldValue.increment(bumpEpoch ? 1 : 0),
      if (parts.isNotEmpty)
        'parts': {for (final part in parts) '$part': FieldValue.increment(1)},
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static const _questionCategories = <String>[
    'questions',
    'tadabburQuestions',
    'preQuestions',
  ];

  static ({Map<String, dynamic> publicBoard, Map<String, dynamic> answerKeys})
  splitQuestionSecrets(Map<String, dynamic> boardData) {
    final publicBoard = Map<String, dynamic>.from(boardData);
    final answerKeys = <String, dynamic>{'schemaVersion': 1};

    for (final category in _questionCategories) {
      if (!boardData.containsKey(category)) continue;
      final rawQuestions = boardData[category];
      if (rawQuestions == null) {
        publicBoard[category] = <Map<String, dynamic>>[];
        answerKeys[category] = <int?>[];
        continue;
      }
      if (rawQuestions is! List) {
        throw FormatException('$category يجب أن تكون قائمة أسئلة');
      }

      final publicQuestions = <Map<String, dynamic>>[];
      final privateIndexes = <int>[];
      for (var index = 0; index < rawQuestions.length; index++) {
        final rawQuestion = rawQuestions[index];
        if (rawQuestion is! Map) {
          throw FormatException('السؤال رقم ${index + 1} غير صالح');
        }
        final question = Map<String, dynamic>.from(rawQuestion);
        final rawCorrectIndex = question.remove('correctIndex');
        final options = question['options'];
        final prompt = question['question'];
        final correctIndex = rawCorrectIndex is int
            ? rawCorrectIndex
            : rawCorrectIndex is num &&
                  rawCorrectIndex == rawCorrectIndex.toInt()
            ? rawCorrectIndex.toInt()
            : null;
        final hasUsableOptions =
            options is List &&
            options.length >= 2 &&
            options.every(
              (option) => option is String && option.trim().isNotEmpty,
            );
        if (prompt is! String || prompt.trim().isEmpty) {
          throw FormatException('نص السؤال رقم ${index + 1} غير صالح');
        }
        if (!hasUsableOptions) {
          throw FormatException('خيارات السؤال رقم ${index + 1} غير مكتملة');
        }
        if (correctIndex == null ||
            correctIndex < 0 ||
            correctIndex >= options.length) {
          throw FormatException(
            'حدّد إجابة صحيحة صالحة للسؤال رقم ${index + 1}',
          );
        }
        privateIndexes.add(correctIndex);
        publicQuestions.add(question);
      }
      publicBoard[category] = publicQuestions;
      answerKeys[category] = privateIndexes;
    }

    return (publicBoard: publicBoard, answerKeys: answerKeys);
  }

  /// Creates or updates board content and its private answer keys atomically.
  Future<String> saveBoardData({
    String? boardDocId,
    required Map<String, dynamic> data,
    bool merge = true,
  }) async {
    final boardCollection = _firestore.collection('boards');
    final id = boardDocId?.trim() ?? '';
    final boardRef = id.isEmpty
        ? boardCollection.doc()
        : boardCollection.doc(id);
    final split = splitQuestionSecrets(data);
    final oldPart = id.isEmpty ? null : await _boardPart(boardRef);
    final newPart = merge && !data.containsKey('partId')
        ? oldPart
        : data['partId'] as int?;
    final batch = _firestore.batch();
    batch.set(boardRef, {
      ...split.publicBoard,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: merge));
    if (_questionCategories.any(data.containsKey)) {
      final keysRef = _firestore
          .collection('tadabburAnswerKeys')
          .doc(boardRef.id);
      batch.set(keysRef, {
        ...split.answerKeys,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    final parts = {?oldPart, ?newPart};
    if (parts.isNotEmpty) _bumpCatalog(batch, parts);
    await batch.commit();
    BoardPartsCache.invalidateVersion(_firestore);
    return boardRef.id;
  }

  Future<int?> _boardPart(DocumentReference<Map<String, dynamic>> ref) async {
    final doc = await ref.get(const GetOptions(source: Source.server));
    return doc.data()?['partId'] as int?;
  }

  Future<bool> checkAnswer({
    required String boardDocId,
    required String category,
    required int questionIndex,
    required int selectedIndex,
  }) async {
    if (!_questionCategories.contains(category)) {
      throw ArgumentError.value(category, 'category');
    }
    final response = await _functions
        .httpsCallable('checkBoardQuestionAnswer')
        .call({
          'boardDocId': boardDocId,
          'category': category,
          'questionIndex': questionIndex,
          'selectedIndex': selectedIndex,
        });
    final data = response.data;
    if (data is! Map || data['success'] != true || data['isCorrect'] is! bool) {
      throw StateError('تعذر التحقق من إجابة السؤال');
    }
    return data['isCorrect'] as bool;
  }

  Future<void> saveTadabburContent({
    required int pageNumber,
    String? text,
    String? teaser,
    List<Map<String, dynamic>>? postQuestions,
    List<Map<String, dynamic>>? preQuestions,
  }) async {
    final response = await _functions
        .httpsCallable('saveTadabburContent')
        .call({
          'pageNumber': pageNumber,
          'tadabburText': ?text,
          'tadabburTeaser': ?teaser,
          'tadabburQuestions': ?postQuestions,
          'preQuestions': ?preQuestions,
        });
    final data = response.data;
    if (data is! Map || data['success'] != true) {
      throw StateError('تعذر تأكيد حفظ محتوى التدبر');
    }
    try {
      final boardRef = _firestore
          .collection('boards')
          .doc(data['boardDocId'] as String);
      final part = await _boardPart(boardRef);
      final batch = _firestore.batch();
      _bumpCatalog(batch, {?part}, bumpEpoch: part == null);
      await batch.commit();
    } catch (error) {
      // The content is saved; a failed bump leaves cached boards stale until
      // the next bumped edit of that part.
      debugPrint('Board catalog version bump failed: $error');
    } finally {
      BoardPartsCache.invalidateVersion(_firestore);
    }
  }

  Future<Map<String, dynamic>> migrateLegacyAnswerKeys({
    int pageSize = 20,
    String? cursor,
  }) async {
    final response = await _functions
        .httpsCallable('migrateBoardAnswerKeys')
        .call({
          'pageSize': pageSize,
          if (cursor != null && cursor.trim().isNotEmpty)
            'cursor': cursor.trim(),
        });
    final data = response.data;
    if (data is! Map || data['success'] != true) {
      throw StateError('تعذر ترحيل مفاتيح الأسئلة');
    }
    try {
      final batch = _firestore.batch();
      _bumpCatalog(batch, {}, bumpEpoch: true);
      await batch.commit();
    } catch (error) {
      // The content is saved; a failed bump leaves cached boards stale until
      // the next bumped edit of that part.
      debugPrint('Board catalog version bump failed: $error');
    } finally {
      BoardPartsCache.invalidateVersion(_firestore);
    }
    return Map<String, dynamic>.from(data);
  }

  Future<void> deleteBoardAndAnswerKeys(String boardDocId) async {
    final boardId = boardDocId.trim();
    if (boardId.isEmpty) throw ArgumentError.value(boardDocId, 'boardDocId');
    final boardRef = _firestore.collection('boards').doc(boardId);
    final part = await _boardPart(boardRef);
    final batch = _firestore.batch();
    batch.delete(boardRef);
    batch.delete(_firestore.collection('tadabburAnswerKeys').doc(boardId));
    if (part != null) _bumpCatalog(batch, {part});
    await batch.commit();
    BoardPartsCache.invalidateVersion(_firestore);
  }
}
