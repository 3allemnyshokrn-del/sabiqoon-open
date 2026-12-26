import 'package:alsheikh_app/core/utils/reading_count_delta.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ReadingCountDelta.compute', () {
    final cases =
        <
          ({
            String name,
            bool isTilaawahMode,
            bool isVocalRead,
            List<int> categories,
          })
        >[
          (
            name: 'non-tilaawah visual',
            isTilaawahMode: false,
            isVocalRead: false,
            categories: [0, 1, 0, 0],
          ),
          (
            name: 'non-tilaawah vocal',
            isTilaawahMode: false,
            isVocalRead: true,
            categories: [1, 0, 0, 0],
          ),
          (
            name: 'tilaawah visual',
            isTilaawahMode: true,
            isVocalRead: false,
            categories: [0, 0, 1, 0],
          ),
          (
            name: 'tilaawah vocal',
            isTilaawahMode: true,
            isVocalRead: true,
            categories: [0, 0, 0, 1],
          ),
        ];

    for (final testCase in cases) {
      test('${testCase.name} increments one matching category', () {
        final delta = ReadingCountDelta.compute(
          isTilaawahMode: testCase.isTilaawahMode,
          isVocalRead: testCase.isVocalRead,
        );

        expect(delta.readCount, 1);
        expect([
          delta.vocalReadCount,
          delta.silentReadCount,
          delta.tilaawahReadCount,
          delta.tilaawahVoiceCount,
        ], testCase.categories);
        expect(delta.categoryCount, 1);
      });
    }
  });
}
