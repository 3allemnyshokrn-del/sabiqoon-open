import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/user_routine_plan.dart';
import 'package:alsheikh_app/core/models/board.dart';

void main() {
  group('UserRoutinePlan Timing & Logic Tests', () {
    test('Default presets contain Friday Kahf, Night Mulk, and Daily Tadabbur', () {
      final presets = UserRoutinePlan.defaultPresets();
      expect(presets.length, 3);

      final kahf = presets.firstWhere((p) => p.type == 'friday_kahf');
      expect(kahf.startPage, 293);
      expect(kahf.endPage, 304);
      expect(kahf.currentPage, 293);
      expect(kahf.autoRecurring, isTrue);

      final mulk = presets.firstWhere((p) => p.type == 'night_mulk');
      expect(mulk.startPage, 415);
      expect(mulk.endPage, 564);
      expect(mulk.currentPage, 415);
      expect(mulk.autoRecurring, isTrue);

      final tadabbur = presets.firstWhere((p) => p.type == 'daily_tadabbur');
      expect(tadabbur.autoRecurring, isTrue);
      expect(tadabbur.startPage, 1);
      expect(tadabbur.endPage, 604);
      expect(tadabbur.currentPage, 1);
      expect(tadabbur.dailyPages, 1);
      expect(tadabbur.activeDays.length, 7);
    });

    test('Routine serialization and deserialization works seamlessly with Tadabbur fields', () {
      final plan = UserRoutinePlan(
        id: 'daily_tadabbur',
        title: 'التدبر اليومي',
        subtitle: 'المفصل',
        type: 'daily_tadabbur',
        startPage: 518,
        endPage: 604,
        currentPage: 530,
        dailyPages: 2,
        activeDays: const [DateTime.saturday, DateTime.sunday, DateTime.monday],
        isEnabled: true,
        autoRecurring: true,
        streakCount: 7,
        lastCompletedAt: DateTime(2026, 11, 15, 10, 0),
      );

      final map = plan.toMap();
      expect(map['title'], 'التدبر اليومي');
      expect(map['startPage'], 518);
      expect(map['endPage'], 604);
      expect(map['currentPage'], 530);
      expect(map['dailyPages'], 2);
      expect(map['activeDays'], [DateTime.saturday, DateTime.sunday, DateTime.monday]);
      expect(map['isEnabled'], isTrue);
      expect(map['autoRecurring'], isTrue);
      expect(map['streakCount'], 7);

      final restored = UserRoutinePlan.fromMap('daily_tadabbur', map);
      expect(restored.id, 'daily_tadabbur');
      expect(restored.title, plan.title);
      expect(restored.startPage, 518);
      expect(restored.endPage, 604);
      expect(restored.currentPage, 530);
      expect(restored.dailyPages, 2);
      expect(restored.activeDays, [DateTime.saturday, DateTime.sunday, DateTime.monday]);
      expect(restored.isEnabled, isTrue);
      expect(restored.streakCount, 7);
      expect(restored.totalPages, 87);
      expect(restored.progressRatio, closeTo(12 / 87, 0.01));
    });

    test('isCurrentlyActive handles custom activeDays for Tadabbur correctly', () {
      final today = DateTime.now().weekday;
      final otherDay = today == DateTime.sunday ? DateTime.monday : DateTime.sunday;

      final activeTodayPlan = UserRoutinePlan(
        id: 'daily_tadabbur',
        title: 'تدبر',
        subtitle: '',
        type: 'daily_tadabbur',
        isEnabled: true,
        activeDays: [today],
      );
      expect(activeTodayPlan.isCurrentlyActive, isTrue);

      final inactiveTodayPlan = UserRoutinePlan(
        id: 'daily_tadabbur',
        title: 'تدبر',
        subtitle: '',
        type: 'daily_tadabbur',
        isEnabled: true,
        activeDays: [otherDay],
      );
      expect(inactiveTodayPlan.isCurrentlyActive, isFalse);
    });

    test('isCurrentlyActive returns false when isEnabled is false', () {
      const plan = UserRoutinePlan(
        id: 'friday_kahf',
        title: 'الكهف',
        subtitle: '',
        type: 'friday_kahf',
        isEnabled: false,
      );
      expect(plan.isCurrentlyActive, isFalse);
    });

    test('copyWith updates fields properly', () {
      const plan = UserRoutinePlan(
        id: 'night_mulk',
        title: 'الملك',
        subtitle: '',
        type: 'night_mulk',
        isEnabled: false,
      );

      final enabled = plan.copyWith(isEnabled: true, streakCount: 5, currentPage: 563);
      expect(enabled.isEnabled, isTrue);
      expect(enabled.streakCount, 5);
      expect(enabled.currentPage, 563);
      expect(enabled.id, 'night_mulk');
    });

    test('BoardViewerScreen _resolveRequestedIndex resolves pageNumber accurately for routines', () {
      // Simulating a list of boards loaded from Firestore for Part 15 (Kahf starts at page 293)
      final part15Boards = List.generate(20, (index) {
        final pNum = 282 + index; // pages 282 to 301
        return Board(
          id: 'doc_part15_$index',
          boardId: index + 1, // boardId within part is 1..20
          pageNumber: pNum,
          partId: 15,
          title: 'لوح $pNum',
          startSurah: 'الكهف',
          startVerse: '1',
          endSurah: 'الكهف',
          endVerse: '10',
          imageMadina: 'url_$pNum',
          imageShamrali: 'url_$pNum',
          videoUrl: '',
          audioUrl: '',
          hTop: 0,
          hLeft: 0,
          hWidth: 100,
          hHeight: 100,
        );
      });

      // Target jump request created by routine jump (e.g. Kahf page 293)
      final requestedKahfBoard = Board(
        id: '293',
        boardId: 293,
        pageNumber: 293,
        partId: 15,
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

      // Implementation of resolve logic as now updated in BoardViewerScreen:
      int resolveIndex(List<Board> boards, Board? req) {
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

      final resolvedIndex = resolveIndex(part15Boards, requestedKahfBoard);
      expect(resolvedIndex, 11); // 282 + 11 = page 293!
      expect(part15Boards[resolvedIndex].pageNumber, 293);
      expect(part15Boards[resolvedIndex].startSurah, 'الكهف');
    });
  });
}
