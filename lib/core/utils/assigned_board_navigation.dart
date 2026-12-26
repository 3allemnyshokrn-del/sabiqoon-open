import '../models/board.dart';

/// Returns the assigned-board index that represents [board], or -1 when it is
/// only being viewed for reference.
int assignedBoardIndex(Board board, List<Board>? assignedBoards) {
  if (assignedBoards == null || assignedBoards.isEmpty) return -1;

  final boardId = board.id;
  if (boardId != null) {
    final byDocumentId = assignedBoards.indexWhere(
      (candidate) => candidate.id == boardId,
    );
    if (byDocumentId >= 0) return byDocumentId;
  }

  final pageNumber = board.pageNumber;
  if (pageNumber != null) {
    final byPageNumber = assignedBoards.indexWhere(
      (candidate) => candidate.pageNumber == pageNumber,
    );
    if (byPageNumber >= 0) return byPageNumber;
  }

  return assignedBoards.indexWhere(
    (candidate) =>
        candidate.partId == board.partId && candidate.boardId == board.boardId,
  );
}

/// Session snapshots can arrive for unrelated fields while the assigned page
/// stays the same. Only a changed assignment index should drive page sync.
bool shouldSyncToSessionAssignmentIndex({
  required int? lastObservedIndex,
  required int currentIndex,
  int? failedIndex,
}) => lastObservedIndex != currentIndex || failedIndex == currentIndex;
