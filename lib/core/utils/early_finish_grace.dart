import 'dart:math' as math;

/// How many milliseconds early a page may be finished and still be accepted.
///
/// Every page gets the same margin: a reader who reaches the end with about
/// five seconds left on the countdown is accepted. A short page never uses it
/// to finish before [minimumReadMs] of reading.
double earlyFinishGraceMs({
  required double baseGraceMs,
  required double requiredMs,
  double minimumMs = 5000,
  double maximumMs = 15000,
  double minimumReadMs = 10000,
}) => math.min(
  math.min(math.max(baseGraceMs, minimumMs), maximumMs),
  math.max(0, requiredMs - minimumReadMs),
);
