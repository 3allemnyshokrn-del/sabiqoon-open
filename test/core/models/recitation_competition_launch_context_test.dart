import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/models/recitation_competition_launch_context.dart';
import 'package:flutter_test/flutter_test.dart';

Board board(int page) => Board(
  id: 'board-$page',
  boardId: page,
  partId: 1,
  title: 'Page $page',
  startSurah: '',
  startVerse: '',
  endSurah: '',
  endVerse: '',
  pageNumber: page,
  imageMadina: '',
  imageShamrali: '',
  videoUrl: '',
  audioUrl: '',
  hTop: 0,
  hLeft: 0,
  hWidth: 100,
  hHeight: 100,
);

void main() {
  test('context derives start board and protects the ordered list', () {
    final input = [board(1), board(2)];
    final context = RecitationCompetitionLaunchContext(
      competitionId: 'competition-1',
      studentId: 'student-1',
      orderedBoards: input,
      currentBoardIndex: 1,
    );
    input.clear();

    expect(context.startBoard.pageNumber, 2);
    expect(context.orderedBoards.length, 2);
    expect(() => context.orderedBoards.add(board(3)), throwsUnsupportedError);
  });

  test('context rejects empty IDs, invalid indexes, and unsorted boards', () {
    expect(
      () => RecitationCompetitionLaunchContext(
        competitionId: '',
        studentId: 'student-1',
        orderedBoards: [board(1)],
        currentBoardIndex: 0,
      ),
      throwsArgumentError,
    );
    expect(
      () => RecitationCompetitionLaunchContext(
        competitionId: 'competition-1',
        studentId: 'student-1',
        orderedBoards: [board(1)],
        currentBoardIndex: 2,
      ),
      throwsArgumentError,
    );
    expect(
      () => RecitationCompetitionLaunchContext(
        competitionId: 'competition-1',
        studentId: 'student-1',
        orderedBoards: [board(2), board(1)],
        currentBoardIndex: 0,
      ),
      throwsArgumentError,
    );
  });
}
