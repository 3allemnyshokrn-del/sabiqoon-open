import 'dart:collection';

import 'board.dart';

class RecitationCompetitionLaunchContext {
  final String competitionId;
  final String studentId;
  final UnmodifiableListView<Board> orderedBoards;
  final int currentBoardIndex;

  RecitationCompetitionLaunchContext({
    required this.competitionId,
    required this.studentId,
    required List<Board> orderedBoards,
    required this.currentBoardIndex,
  }) : orderedBoards = UnmodifiableListView(List<Board>.of(orderedBoards)) {
    if (competitionId.trim().isEmpty || studentId.trim().isEmpty) {
      throw ArgumentError('competitionId and studentId must not be empty');
    }
    if (this.orderedBoards.isEmpty) {
      throw ArgumentError('orderedBoards must not be empty');
    }
    if (currentBoardIndex < 0 ||
        currentBoardIndex >= this.orderedBoards.length) {
      throw ArgumentError('currentBoardIndex is out of range');
    }
    for (var i = 0; i < this.orderedBoards.length; i++) {
      final page = this.orderedBoards[i].pageNumber;
      if (page == null) {
        throw ArgumentError('orderedBoards must have page numbers');
      }
      if (i > 0) {
        final previous = this.orderedBoards[i - 1];
        final previousPage = previous.pageNumber!;
        if (page < previousPage ||
            (page == previousPage &&
                this.orderedBoards[i].boardId < previous.boardId)) {
          throw ArgumentError('orderedBoards must be sorted');
        }
      }
    }
  }

  Board get startBoard => orderedBoards[currentBoardIndex];
}
