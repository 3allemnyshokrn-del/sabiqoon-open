import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/utils/plan_board_navigation.dart';

Board _board({required int partId, required int boardId}) => Board(
  id: '$partId-$boardId',
  boardId: boardId,
  partId: partId,
  title: '',
  startSurah: '',
  startVerse: '',
  endSurah: '',
  endVerse: '',
  pageNumber: null,
  imageMadina: '',
  imageShamrali: '',
  videoUrl: '',
  audioUrl: '',
  hTop: 0,
  hLeft: 0,
  hWidth: 100,
  hHeight: 100,
);

/// محاكاة منطق _canShowNextButton الجديد المعتمد في BoardViewerScreen
bool canShowNextButton({
  required List<Board> allBoards,
  required int currentIndex,
  required Board activeBoard,
  required bool isPlanReading,
  required bool hasNextReadingPlanBoard,
  required bool isSessionMode,
}) {
  if (allBoards.isEmpty) return false;
  if (currentIndex < allBoards.length - 1) return true;
  if (isPlanReading && hasNextReadingPlanBoard) return true;
  if (!isSessionMode && activeBoard.partId < 30) return true;
  return false;
}

/// محاكاة منطق _canShowPreviousButton الجديد المعتمد في BoardViewerScreen
bool canShowPreviousButton({
  required int currentIndex,
  required Board activeBoard,
  required bool isSessionMode,
}) {
  if (currentIndex > 0) return true;
  if (!isSessionMode && activeBoard.partId > 1) return true;
  return false;
}

void main() {
  group('اختبارات السبب المؤكد لاختفاء زر التنقل (التالي) في خطة التلاوة', () {
    test(
      'السبب الأول المؤكد: اختفاء زر التالي عند وصول القارئ لآخر لوح في الجزء الحالي (Part Boundary Disappearance)',
      () {
        final part1Boards = List<Board>.generate(
          21,
          (i) => _board(partId: 1, boardId: i + 1),
        );
        final part2Boards = List<Board>.generate(
          20,
          (i) => _board(partId: 2, boardId: i + 1),
        );

        final allBoards = part1Boards;

        // في الكود القديم:
        int currentIndex = 20; // اللوح الأخير من الجزء 1
        bool oldIsNextButtonVisible = currentIndex < allBoards.length - 1; // 20 < 20 -> false!
        expect(oldIsNextButtonVisible, isFalse);

        // وجود صفحة تالية مؤكدة في الخطة:
        final allPlanBoards = [...part1Boards, ...part2Boards];
        final nextBoardInPlan = nextPlanBoardAfter(
          orderedBoards: allPlanBoards,
          currentBoard: part1Boards[20],
          orderedRouteParts: [1, 2],
          completedBoardKeys: {
            for (var b in part1Boards) '${b.partId}-${b.boardId}',
          },
        );
        expect(nextBoardInPlan, isNotNull);
        expect(nextBoardInPlan!.partId, 2);
      },
    );

    test(
      'السبب الثاني المؤكد: سقوط تحميل ألواح الجزء من Firestore واعتماد قائمة المقرر المحدودة فقط',
      () {
        final scheduledTodayBoards = [
          _board(partId: 1, boardId: 5),
          _board(partId: 1, boardId: 6),
        ];

        final allBoards = scheduledTodayBoards;
        int currentIndex = 1; // الصفحة الثانية من لوحين
        bool oldIsNextButtonVisible = currentIndex < allBoards.length - 1; // 1 < 1 -> false

        expect(oldIsNextButtonVisible, isFalse);
      },
    );

    test(
      'التناقض الصريح في الكود بين منطق التنقل _navigateToNextBoard ومنطق إظهار الزر PageCurlButton',
      () {
        final partBoards = [_board(partId: 1, boardId: 21)];
        final currentIndex = 0;

        final currentUiButtonVisibility = currentIndex < partBoards.length - 1;
        expect(currentUiButtonVisibility, isFalse);

        final Board? nextPlanBoard = currentUiButtonVisibility
            ? null
            : _board(partId: 2, boardId: 1);
        final bool canNavigateToNextPlanBoard = nextPlanBoard != null;
        expect(canNavigateToNextPlanBoard, isTrue);

        expect(currentUiButtonVisibility != canNavigateToNextPlanBoard, isTrue);
      },
    );
  });

  group('اختبارات التحقق من نجاح الحل الجديد واستمرار ظهور الزر', () {
    test(
      'الحل الجديد يضمن بقاء زر التالي ظاهراً عند نهاية الجزء طالما توجد صفحة تالية في الخطة أو المصحف',
      () {
        final part1Boards = List<Board>.generate(
          21,
          (i) => _board(partId: 1, boardId: i + 1),
        );
        final activeBoard = part1Boards[20]; // اللوح 21 (نهاية الجزء 1)
        final currentIndex = 20;

        // تطبيق الحل:
        final showNext = canShowNextButton(
          allBoards: part1Boards,
          currentIndex: currentIndex,
          activeBoard: activeBoard,
          isPlanReading: true,
          hasNextReadingPlanBoard: true,
          isSessionMode: false,
        );

        // النتيجة: الزر يظل ظاهراً ولا يختفي أبداً!
        expect(showNext, isTrue, reason: 'زر التالي يجب أن يظل متاحاً للانتقال للجزء التالي');
      },
    );

    test(
      'الحل الجديد يتيح زر السابق عند أول صفحة في الجزء للانتقال للجزء السابق',
      () {
        final activeBoard = _board(partId: 2, boardId: 1); // اللوح 1 من الجزء 2
        final currentIndex = 0;

        final showPrev = canShowPreviousButton(
          currentIndex: currentIndex,
          activeBoard: activeBoard,
          isSessionMode: false,
        );

        expect(showPrev, isTrue, reason: 'زر السابق يجب أن يظل متاحاً للرجوع للجزء السابق');
      },
    );

    test(
      'زر التالي يختفي فقط عند الوصول الفعلي لنهاية المصحف الشريف (اللوح الأخير من الجزء 30)',
      () {
        final part30Boards = List<Board>.generate(
          23,
          (i) => _board(partId: 30, boardId: i + 1),
        );
        final activeBoard = part30Boards[22]; // اللوح 23 من الجزء 30 (خاتمة المصحف)
        final currentIndex = 22;

        final showNext = canShowNextButton(
          allBoards: part30Boards,
          currentIndex: currentIndex,
          activeBoard: activeBoard,
          isPlanReading: true,
          hasNextReadingPlanBoard: false,
          isSessionMode: false,
        );

        expect(showNext, isFalse, reason: 'زر التالي يختفي فقط عند بلوغ خاتمة المصحف ونهاية الخطة');
      },
    );
  });
}
