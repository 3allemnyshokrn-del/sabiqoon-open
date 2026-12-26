import 'package:flutter_test/flutter_test.dart';

int getPageCountForJuz(int juzId) {
  if (juzId < 1 || juzId > 30) return 0;
  if (juzId == 1) return 21;
  if (juzId == 30) return 23;
  return 20;
}

int? getNextBoardByPerfectBoardsCount({
  required List<int> partIds,
  required Map<int, int> perfectBoardsByPart,
}) {
  final sortedParts = List<int>.from(partIds)..sort();

  for (final partId in sortedParts) {
    final totalInJuz = getPageCountForJuz(partId);
    final completed = perfectBoardsByPart[partId] ?? 0;
    if (completed < totalInJuz) {
      return completed + 1;
    }
  }

  if (sortedParts.isNotEmpty) {
    final lastPart = sortedParts.last;
    return getPageCountForJuz(lastPart);
  }
  return null;
}

void main() {
  group('getNextBoardForPlan using perfectBoardsCount', () {
    test('returns 20 when perfectBoardsCount = 19 in part 1 (21 total)', () {
      final next = getNextBoardByPerfectBoardsCount(
        partIds: [1],
        perfectBoardsByPart: {1: 19},
      );
      expect(next, equals(20));
    });

    test('returns 1 when perfectBoardsCount = 0 in part 1', () {
      final next = getNextBoardByPerfectBoardsCount(
        partIds: [1],
        perfectBoardsByPart: {1: 0},
      );
      expect(next, equals(1));
    });

    test('returns 1 when no positions have progress', () {
      final next = getNextBoardByPerfectBoardsCount(
        partIds: [1],
        perfectBoardsByPart: {},
      );
      expect(next, equals(1));
    });

    test('moves to part 2 when part 1 is complete', () {
      final next = getNextBoardByPerfectBoardsCount(
        partIds: [1, 2],
        perfectBoardsByPart: {1: 21},
      );
      expect(next, equals(1));
    });

    test('returns 5 when perfectBoardsCount = 4 in part 2 (20 total)', () {
      final next = getNextBoardByPerfectBoardsCount(
        partIds: [2],
        perfectBoardsByPart: {2: 4},
      );
      expect(next, equals(5));
    });

    test('returns null when partIds is empty', () {
      final next = getNextBoardByPerfectBoardsCount(
        partIds: [],
        perfectBoardsByPart: {},
      );
      expect(next, isNull);
    });
  });
}
