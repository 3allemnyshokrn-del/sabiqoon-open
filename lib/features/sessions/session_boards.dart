import 'package:cloud_firestore/cloud_firestore.dart';
import '../../core/models/models.dart';
import '../../core/services/firestore_service.dart';

const sessionBoardsError = 'تعذر تحميل الصفحات المطلوبة لجلسة التسميع.';

typedef SessionBoards = ({
  List<Board> boards,
  Map<String, BoardCategory> categories,
});

Future<SessionBoards> loadRequestedSessionBoards(
  List<RequestSegment> segments, {
  FirestoreService? service,
}) async {
  final parts = segments.map((s) => s.partId).toSet();
  if (parts.isEmpty || parts.any((id) => id < 1 || id > 30)) {
    throw StateError(sessionBoardsError);
  }
  final loaded = await (service ?? FirestoreService()).loadBoardsForParts(
    parts,
  );
  final index = {
    for (final board in loaded.boardsByPart.values.expand((part) => part))
      boardCompositeKey(board.partId, board.boardId): board,
  };
  final categories = buildCategoryMapFromSegments(segments);
  final ordered = <String, Board>{};
  for (final segment in segments) {
    for (final id in segment.allRequestedBoardIds) {
      final key = boardCompositeKey(segment.partId, id);
      final board = index[key];
      if (board == null) throw StateError(sessionBoardsError);
      ordered[key] = board;
      // Reading extras follow the same category as regular reading pages.
      categories.putIfAbsent(
        key,
        () => segment.extraReviewBoardIds.contains(id)
            ? BoardCategory.review
            : BoardCategory.newMemorization,
      );
    }
  }
  if (ordered.isEmpty) throw StateError(sessionBoardsError);
  return (boards: ordered.values.toList(), categories: categories);
}

int? savedSessionSeconds(Map<String, dynamic>? data) {
  final start = data?['startedAt'];
  final end = data?['endedAt'];
  if (start is! Timestamp || end is! Timestamp || end.compareTo(start) < 0) {
    return null;
  }
  return end.toDate().difference(start.toDate()).inSeconds;
}
