import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/utils/tadabbur_routine_cursor.dart';

void main() {
  group('nextTadabburRoutinePage', () {
    test('opens the earliest gap before using the saved cursor', () {
      final crowned = <int>{1, 3};
      int? page() => nextTadabburRoutinePage(
        eligiblePages: [4, 1, 3, 2],
        crownedPages: crowned,
        startPage: 1,
        endPage: 4,
        currentPage: 3,
      );

      expect(page(), 2);
      crowned.add(2);
      expect(page(), 4);
    });

    test('skips crowned pages from the saved cursor', () {
      expect(
        nextTadabburRoutinePage(
          eligiblePages: [3, 5, 7, 9],
          crownedPages: {3, 5},
          startPage: 1,
          endPage: 10,
          currentPage: 3,
        ),
        7,
      );
    });

    test(
      'wraps to the first unclaimed eligible page in the configured range',
      () {
        expect(
          nextTadabburRoutinePage(
            eligiblePages: [3, 5, 7, 9],
            crownedPages: {3, 7, 9},
            startPage: 3,
            endPage: 9,
            currentPage: 9,
          ),
          5,
        );
      },
    );

    test(
      'cycles from the cursor when all eligible pages have lifetime crowns',
      () {
        expect(
          nextTadabburRoutinePage(
            eligiblePages: [3, 5, 7],
            crownedPages: {3, 5, 7},
            startPage: 3,
            endPage: 7,
            currentPage: 6,
          ),
          7,
        );
      },
    );

    test('returns null when the configured range has no Tadabbur content', () {
      expect(
        nextTadabburRoutinePage(
          eligiblePages: [2, 8],
          crownedPages: const {},
          startPage: 3,
          endPage: 7,
          currentPage: 3,
        ),
        isNull,
      );
    });
  });
}
