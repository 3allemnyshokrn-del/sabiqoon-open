class SpacedRepetition {
  SpacedRepetition._();

  static DateTime calculateNextReview({
    required DateTime lastSession,
    required int errorCount,
    required double masteryPercent,
  }) {
    // More errors must never postpone the next review. This generic date is
    // retained for legacy dashboards; the memorization lifecycle uses its own
    // exact 1/2/4/7/14-day sequence.
    final int days;
    if (errorCount == 0 && masteryPercent > 80) {
      days = 14;
    } else if (masteryPercent > 80) {
      days = 7;
    } else if (masteryPercent >= 50) {
      days = 3;
    } else {
      days = 1;
    }
    return lastSession.add(Duration(days: days));
  }
}
