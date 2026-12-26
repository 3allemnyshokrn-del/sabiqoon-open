import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/utils/extra_board_selection.dart';

void main() {
  test('preserves existing extra boards before appending the next suggestions', () {
    final result = resizeExtraBoardSelection(
      current: {6},
      desired: 2,
      candidates: [6, 7, 8],
      blocked: {1, 2},
    );

    expect(result, {6, 7});
  });

  test('shrinking removes the last extra boards without replacing earlier ones', () {
    final result = resizeExtraBoardSelection(
      current: {6, 7, 8},
      desired: 2,
      candidates: [6, 7, 8, 9],
      blocked: const {},
    );

    expect(result, {6, 7});
  });

  test('does not add candidates blocked by official or opposite-category boards', () {
    final result = resizeExtraBoardSelection(
      current: const {},
      desired: 2,
      candidates: [4, 5, 6],
      blocked: {4, 6},
    );

    expect(result, {5});
  });

  test('removes extra IDs from the official segment source before persistence', () {
    expect(
      officialBoardIdsExcludingExtra(
        selected: {1, 2, 3},
        extra: {2},
      ),
      {1, 3},
    );
  });
}
