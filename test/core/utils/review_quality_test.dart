import 'package:alsheikh_app/core/utils/mastery_calculator.dart';
import 'package:alsheikh_app/core/utils/spaced_repetition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mastery is bounded and decreases while active mistakes remain', () {
    expect(
      MasteryCalculator.calculate(totalMistakes: 0, healedMistakes: 5),
      100,
    );
    expect(
      MasteryCalculator.calculate(totalMistakes: 1, healedMistakes: 3),
      75,
    );
    expect(MasteryCalculator.calculate(totalMistakes: 2, healedMistakes: 0), 0);
  });

  test('more errors never schedule a weaker page later', () {
    final now = DateTime(2026, 9, 1);
    final strong = SpacedRepetition.calculateNextReview(
      lastSession: now,
      errorCount: 0,
      masteryPercent: 100,
    );
    final weak = SpacedRepetition.calculateNextReview(
      lastSession: now,
      errorCount: 5,
      masteryPercent: 20,
    );

    expect(weak.isBefore(strong), isTrue);
    expect(weak, DateTime(2026, 9, 2));
  });
}
