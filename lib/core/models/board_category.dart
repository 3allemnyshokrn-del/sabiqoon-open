import 'board.dart';
import 'recitation_request.dart';

enum BoardCategory { newMemorization, review, nearReview, reinforcement }

class BoardCategoryAssignmentGroup {
  final int partId;
  final List<int> boardIds;
  final List<int> reviewBoardIds;
  final List<int> nearReviewBoardIds;
  final List<int> reinforcementBoardIds;

  const BoardCategoryAssignmentGroup({
    required this.partId,
    this.boardIds = const [],
    this.reviewBoardIds = const [],
    this.nearReviewBoardIds = const [],
    this.reinforcementBoardIds = const [],
  });
}

String boardCompositeKey(int partId, int boardId) => '$partId-$boardId';

Map<String, BoardCategory> buildCategoryMap(
  Iterable<BoardCategoryAssignmentGroup> groups,
) {
  final map = <String, BoardCategory>{};
  for (final g in groups) {
    for (final id in g.boardIds) {
      map[boardCompositeKey(g.partId, id)] = BoardCategory.newMemorization;
    }
    for (final id in g.reviewBoardIds) {
      map[boardCompositeKey(g.partId, id)] = BoardCategory.review;
    }
    for (final id in g.nearReviewBoardIds) {
      map[boardCompositeKey(g.partId, id)] = BoardCategory.nearReview;
    }
    for (final id in g.reinforcementBoardIds) {
      map[boardCompositeKey(g.partId, id)] = BoardCategory.reinforcement;
    }
  }
  return map;
}

Map<String, BoardCategory> buildCategoryMapFromSegments(
  List<RequestSegment> segments,
) {
  return buildCategoryMap(segments.map((s) => BoardCategoryAssignmentGroup(
    partId: s.partId,
    boardIds: s.boardIds,
    reviewBoardIds: s.reviewBoardIds,
    nearReviewBoardIds: s.nearReviewBoardIds,
    reinforcementBoardIds: s.reinforcementBoardIds,
  )));
}

int compareBoardsByPartAndId(Board a, Board b) {
  final pc = a.partId.compareTo(b.partId);
  return pc != 0 ? pc : a.boardId.compareTo(b.boardId);
}

void sortBoardsCanonical(List<Board> boards) {
  boards.sort(compareBoardsByPartAndId);
}

List<Board> buildDeduplicatedNavigableBoards({
  required List<Board> newBoards,
  required List<Board> reviewBoards,
  List<Board> nearReviewBoards = const [],
  required List<Board> reinforcementBoards,
}) {
  final seen = <String>{};
  final result = <Board>[];

  // الأعلى أولوية أولاً حتى لا تختفي دلالة التثبيت أو المراجعة القريبة
  // إذا ورد اللوح نفسه أيضاً في قائمة أخرى.
  for (final list in [reinforcementBoards, nearReviewBoards, reviewBoards, newBoards]) {
    for (final board in list) {
      final key = boardCompositeKey(board.partId, board.boardId);
      if (seen.add(key)) result.add(board);
    }
  }

  result.sort(compareBoardsByPartAndId);
  return result;
}
