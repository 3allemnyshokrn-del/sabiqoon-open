import 'package:alsheikh_app/core/utils/early_finish_grace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  double grace(int seconds, {double base = 2500}) =>
      earlyFinishGraceMs(baseGraceMs: base, requiredMs: seconds * 1000.0);

  test('an ordinary page keeps a five second margin', () {
    expect(grace(45), 5000);
    expect(grace(90), 5000);
  });

  test('a larger configured margin is kept', () {
    expect(grace(45, base: 6000), 6000);
  });

  test('a configured margin never exceeds fifteen seconds', () {
    expect(grace(60, base: 20000), 15000);
  });

  test('Al-Fatihah is never accepted before ten seconds at any pace', () {
    // 29 words: 19 seconds tarteel, 14 tadweer, 10 hadr.
    for (final required in [19, 14, 10]) {
      expect(
        required * 1000 - grace(required),
        greaterThanOrEqualTo(10000),
        reason: '$required seconds',
      );
    }
  });

  test('a page shorter than ten seconds needs its full time', () {
    expect(grace(8), 0);
  });
}
