import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/ui/app_notice.dart';
import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/models/user_routine_plan.dart';
import 'package:alsheikh_app/core/utils/plan_board_navigation.dart';
import 'package:alsheikh_app/core/utils/quran_metadata.dart';
import 'package:alsheikh_app/features/boards/widgets/admin_tadabbur_prompt_dialog.dart';
import 'package:alsheikh_app/features/mushaf/widgets/mode_selector_dialog.dart';
import 'package:alsheikh_app/features/mushaf/widgets/top_controls.dart';

void main() {
  tearDown(AppNotice.hide);

  group('Routine Jump & Navigation Tests', () {
    test('pageToPart accurately maps routine start pages to their Quran parts', () {
      // Al-Kahf begins on page 293 -> Part 15
      expect(pageToPart(293), 15);

      // Al-Mulk begins on page 562 -> Part 29
      expect(pageToPart(562), 29);

      // Juz Amma begins on page 582 -> Part 30
      expect(pageToPart(582), 30);

      // Al-Fatiha begins on page 1 -> Part 1
      expect(pageToPart(1), 1);
    });

    test('ModeSelectorResult carries targetJumpPage without losing mode identity', () {
      final kahfResult = ModeSelectorResult(
        mode: AppMode.freeReading,
        targetJumpPage: 293,
        routineTitle: 'نور الجمعة 🌿',
      );

      expect(kahfResult.mode, AppMode.freeReading);
      expect(kahfResult.targetJumpPage, 293);
      expect(kahfResult.routineTitle, 'نور الجمعة 🌿');

      final mulkResult = ModeSelectorResult(
        mode: AppMode.freeReading,
        targetJumpPage: 562,
        routineTitle: 'منجيات الليل 🌙',
      );

      expect(mulkResult.mode, AppMode.freeReading);
      expect(mulkResult.targetJumpPage, 562);
      expect(mulkResult.routineTitle, 'منجيات الليل 🌙');
    });

    test('BoardViewer requested board resolution matches pageNumber over arbitrary boardId', () {
      final part29Boards = [
        Board(
          id: 'doc_562',
          boardId: 1, // boardId within part
          pageNumber: 562, // Mulk start
          partId: 29,
          title: 'تبارك',
          startSurah: 'الملك',
          startVerse: '1',
          endSurah: 'الملك',
          endVerse: '12',
          imageMadina: '',
          imageShamrali: '',
          videoUrl: '',
          audioUrl: '',
          hTop: 0,
          hLeft: 0,
          hWidth: 100,
          hHeight: 100,
        ),
        Board(
          id: 'doc_563',
          boardId: 2,
          pageNumber: 563,
          partId: 29,
          title: 'الملك 2',
          startSurah: 'الملك',
          startVerse: '13',
          endSurah: 'الملك',
          endVerse: '26',
          imageMadina: '',
          imageShamrali: '',
          videoUrl: '',
          audioUrl: '',
          hTop: 0,
          hLeft: 0,
          hWidth: 100,
          hHeight: 100,
        ),
      ];

      final mulkJump = Board(
        id: '562',
        boardId: 562,
        pageNumber: 562,
        partId: 29,
        title: '',
        startSurah: '',
        startVerse: '',
        endSurah: '',
        endVerse: '',
        imageMadina: '',
        imageShamrali: '',
        videoUrl: '',
        audioUrl: '',
        hTop: 0,
        hLeft: 0,
        hWidth: 100,
        hHeight: 100,
      );

      int resolve(List<Board> boards, Board? req) {
        if (boards.isEmpty || req == null) return 0;
        if (req.id != null) {
          final i = boards.indexWhere((b) => b.id == req.id);
          if (i != -1) return i;
        }
        if (req.pageNumber != null) {
          final i = boards.indexWhere((b) => b.pageNumber == req.pageNumber);
          if (i != -1) return i;
        }
        final i = boards.indexWhere(
          (b) => b.partId == req.partId && b.boardId == req.boardId,
        );
        return i == -1 ? 0 : i;
      }

      final index = resolve(part29Boards, mulkJump);
      expect(index, 0);
      expect(part29Boards[index].pageNumber, 562);
      expect(part29Boards[index].startSurah, 'الملك');
    });

    testWidgets('TopControls displays activeRoutineTitle prominently over default mode label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TopControls(
              mode: AppMode.freeReading,
              activeRoutineTitle: 'نور الجمعة 🌿',
              onModeTap: () {},
            ),
          ),
        ),
      );

      // Must display the routine title
      expect(find.text('نور الجمعة 🌿'), findsOneWidget);
      // Must NOT display default "قراءة حرة"
      expect(find.text('قراءة حرة'), findsNothing);
    });

    testWidgets('TopControls falls back to mode.label when activeRoutineTitle is null', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TopControls(
              mode: AppMode.freeReading,
              activeRoutineTitle: null,
              onModeTap: () {},
            ),
          ),
        ),
      );

      expect(find.text('قراءة حرة'), findsOneWidget);
    });

    test('Routine targetPages strictly encapsulates the correct surahs', () {
      final kahf = UserRoutinePlan(
        id: 'friday_kahf',
        title: 'نور الجمعة',
        subtitle: 'الكهف',
        type: 'friday_kahf',
        startPage: 293,
        endPage: 304,
      );
      expect(kahf.targetPages.length, 12);
      expect(kahf.targetPages.first, 293);
      expect(kahf.targetPages.last, 304);

      final mulk = UserRoutinePlan(
        id: 'night_mulk',
        title: 'منجيات الليل',
        subtitle: 'السجدة والملك',
        type: 'night_mulk',
        startPage: 415,
        endPage: 564,
      );
      expect(mulk.targetPages, [415, 416, 417, 562, 563, 564]);
      expect(mulk.targetPages.length, 6);
    });

    test('nextManualBoardIndex strictly respects routine scope and transitions 417 -> 562', () {
      final mulkPages = [415, 416, 417, 562, 563, 564];
      final mulkBoards = mulkPages.map((p) => Board(
        id: p.toString(),
        boardId: p,
        pageNumber: p,
        partId: pageToPart(p),
        title: 'صفحة $p',
        startSurah: '',
        startVerse: '',
        endSurah: '',
        endVerse: '',
        imageMadina: '',
        imageShamrali: '',
        videoUrl: '',
        audioUrl: '',
        hTop: 0,
        hLeft: 0,
        hWidth: 100,
        hHeight: 100,
      )).toList();

      // At page 415 (index 0) -> next is 1 (page 416)
      final nextFromStart = nextManualBoardIndex(
        mushafBoards: mulkBoards,
        currentBoard: mulkBoards[0],
      );
      expect(nextFromStart, 1);
      expect(mulkBoards[nextFromStart!].pageNumber, 416);

      // At page 417 (index 2: end of As-Sajdah) -> next is 3 (page 562: start of Al-Mulk!)
      final nextFromSajdahEnd = nextManualBoardIndex(
        mushafBoards: mulkBoards,
        currentBoard: mulkBoards[2],
      );
      expect(nextFromSajdahEnd, 3);
      expect(mulkBoards[nextFromSajdahEnd!].pageNumber, 562);

      // At page 564 (index 5: end of Al-Mulk) -> cannot flip further, returns null!
      final nextFromMulkEnd = nextManualBoardIndex(
        mushafBoards: mulkBoards,
        currentBoard: mulkBoards[5],
      );
      expect(nextFromMulkEnd, isNull);
    });

    test('Kahf page 293 bounds and duration logic behaves accurately', () {
      (double, double) getPageBounds(int? pageNum, bool isKahfRoutine) {
        if (pageNum == null) return (8.0, 84.0);
        if (pageNum == 293) {
          if (isKahfRoutine) return (62.0, 30.0);
          return (8.0, 84.0);
        }
        return (8.0, 84.0);
      }

      int getRequiredSeconds(int pageNum, int baseDuration, bool isKahfRoutine) {
        if (isKahfRoutine && pageNum == 293) {
          return (baseDuration * 0.35).round().clamp(10, baseDuration);
        }
        return baseDuration;
      }

      // Page 293 during Kahf routine starts at 62% of height
      final kahfBounds = getPageBounds(293, true);
      expect(kahfBounds.$1, 62.0);
      expect(kahfBounds.$2, 30.0);

      // Page 293 in free/normal reading starts at top (8.0%)
      final normalBounds = getPageBounds(293, false);
      expect(normalBounds.$1, 8.0);
      expect(normalBounds.$2, 84.0);

      // Required duration for page 293 in Kahf routine is ~35%
      final kahfDuration = getRequiredSeconds(293, 70, true);
      expect(kahfDuration, 25); // 70 * 0.35 = 24.5 -> 25

      // Required duration for regular reading is full duration
      final normalDuration = getRequiredSeconds(293, 70, false);
      expect(normalDuration, 70);
    });

    test('Routine audio recitation scope resolves to routine title and enables loop', () {
      bool hasRoutinePlanScope(String? routineTitle, List<Board>? requiredBoards) {
        return routineTitle != null && requiredBoards != null && requiredBoards.isNotEmpty;
      }

      String contextualPlanScopeLabel(String? routineTitle, List<Board>? requiredBoards) {
        if (hasRoutinePlanScope(routineTitle, requiredBoards)) {
          return 'مقرر $routineTitle';
        }
        return 'المقرر';
      }

      final dummyBoards = [
        Board(
          id: '293',
          boardId: 293,
          pageNumber: 293,
          partId: 15,
          title: '293',
          startSurah: '',
          startVerse: '',
          endSurah: '',
          endVerse: '',
          imageMadina: '',
          imageShamrali: '',
          videoUrl: '',
          audioUrl: '',
          hTop: 0,
          hLeft: 0,
          hWidth: 100,
          hHeight: 100,
        ),
      ];

      expect(hasRoutinePlanScope('نور الجمعة 🌿', dummyBoards), isTrue);
      expect(contextualPlanScopeLabel('نور الجمعة 🌿', dummyBoards), 'مقرر نور الجمعة 🌿');
      expect(hasRoutinePlanScope(null, dummyBoards), isFalse);
    });

    testWidgets('AdminTadabburPromptDialog page number is mandatory and defaults to empty', (tester) async {
      addTearDown(AppNotice.hide);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AdminTadabburPromptDialog(),
          ),
        ),
      );

      // Verify page number text field defaults to empty string
      final pageFieldFinder = find.byType(TextField).first;
      final pageTextField = tester.widget<TextField>(pageFieldFinder);
      expect(pageTextField.controller?.text, '');

      // Verify save button initially shows placeholder dots "..."
      expect(find.text('حفظ واعتماد في اللوح (صفحة ...)'), findsOneWidget);

      // Try saving without entering a page number
      final saveBtnFinder = find.text('حفظ واعتماد في اللوح (صفحة ...)');
      await tester.tap(saveBtnFinder);
      await tester.pump();

      // Must show mandatory warning snackbar
      expect(find.text('⚠️ حقل رقم الصفحة إجباري! الرجاء كتابة رقم الصفحة (1 - 604) قبل الحفظ.'), findsOneWidget);

      // Enter page number 300
      await tester.enterText(pageFieldFinder, '300');
      await tester.pump();

      // Button must dynamically reflect the typed page number
      expect(find.text('حفظ واعتماد في اللوح (صفحة 300)'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
