import '../models/board.dart';
import '../models/board_category.dart';

int? nextManualBoardIndex({
  required List<Board> mushafBoards,
  required Board currentBoard,
}) {
  final currentIndex = mushafBoards.indexWhere(
    (board) =>
        board.partId == currentBoard.partId &&
        board.boardId == currentBoard.boardId,
  );
  if (currentIndex < 0 || currentIndex >= mushafBoards.length - 1) return null;
  return currentIndex + 1;
}

List<Board> orderPlanBoardsByRoute({
  required Iterable<Board> boards,
  Iterable<Board> extraBoards = const [],
  required Iterable<int> orderedRouteParts,
}) {
  final partOrder = <int, int>{};
  for (final partId in orderedRouteParts) {
    partOrder.putIfAbsent(partId, () => partOrder.length);
  }

  final seen = <String>{};
  final result = <Board>[];
  for (final board in [...boards, ...extraBoards]) {
    if (seen.add(boardCompositeKey(board.partId, board.boardId))) {
      result.add(board);
    }
  }

  result.sort((first, second) {
    final firstOrder = partOrder[first.partId];
    final secondOrder = partOrder[second.partId];
    if (firstOrder != null && secondOrder != null) {
      final routeComparison = firstOrder.compareTo(secondOrder);
      if (routeComparison != 0) return routeComparison;
    } else if (firstOrder != null) {
      return -1;
    } else if (secondOrder != null) {
      return 1;
    }
    return compareBoardsByPartAndId(first, second);
  });

  return result;
}

List<Board> pendingPlanBoards({
  required Iterable<Board> orderedBoards,
  required Set<String> completedBoardKeys,
}) {
  return orderedBoards
      .where(
        (board) => !completedBoardKeys.contains(
          boardCompositeKey(board.partId, board.boardId),
        ),
      )
      .toList();
}

Board? startingPlanBoardForPlayback({
  required List<Board> orderedBoards,
  required Board currentBoard,
  required Iterable<int> orderedRouteParts,
}) {
  if (orderedBoards.any(
    (board) =>
        board.partId == currentBoard.partId &&
        board.boardId == currentBoard.boardId,
  )) {
    return currentBoard;
  }
  return nextPlanBoardAfter(
    orderedBoards: orderedBoards,
    currentBoard: currentBoard,
    orderedRouteParts: orderedRouteParts,
  );
}

Board? nextPlanBoardAfter({
  required List<Board> orderedBoards,
  required Board currentBoard,
  required Iterable<int> orderedRouteParts,
  Set<String> completedBoardKeys = const {},
}) {
  if (orderedBoards.isEmpty) return null;

  final partOrder = <int, int>{};
  for (final partId in orderedRouteParts) {
    partOrder.putIfAbsent(partId, () => partOrder.length);
  }

  int compareToCurrent(Board board) {
    final boardOrder = partOrder[board.partId];
    final currentOrder = partOrder[currentBoard.partId];
    if (boardOrder != null && currentOrder != null) {
      final routeComparison = boardOrder.compareTo(currentOrder);
      if (routeComparison != 0) return routeComparison;
    } else if (boardOrder != null) {
      return -1;
    } else if (currentOrder != null) {
      return 1;
    }
    return compareBoardsByPartAndId(board, currentBoard);
  }

  final currentIndex = orderedBoards.indexWhere(
    (board) =>
        board.partId == currentBoard.partId &&
        board.boardId == currentBoard.boardId,
  );
  var startIndex = currentIndex + 1;
  if (currentIndex < 0) {
    startIndex = orderedBoards.indexWhere(
      (board) => compareToCurrent(board) > 0,
    );
    if (startIndex < 0) return null;
  }

  for (var index = startIndex; index < orderedBoards.length; index++) {
    final board = orderedBoards[index];
    if (!completedBoardKeys.contains(
      boardCompositeKey(board.partId, board.boardId),
    )) {
      return board;
    }
  }
  return null;
}
