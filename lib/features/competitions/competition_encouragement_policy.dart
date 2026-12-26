/// Selects one concise encouragement message when verified competition
/// progress crosses a useful milestone.
///
/// This policy is UI-only: it does not persist milestones or mutate progress.
class CompetitionEncouragementEvent {
  final int? milestonePercent;
  final bool reachedDailyGoal;
  final int dayNumber;
  final int dailyTargetPages;
  final int completedPages;
  final int totalPages;
  final int actualPercent;

  const CompetitionEncouragementEvent({
    required this.milestonePercent,
    required this.reachedDailyGoal,
    required this.dayNumber,
    required this.dailyTargetPages,
    required this.completedPages,
    required this.totalPages,
    required this.actualPercent,
  });
}

/// Where a member stands against the pages due by today.
enum CompetitionPaceState { notStarted, late, due, done, ahead, finished, none }

/// The cumulative pace of a competition, in the same terms as a plan: pages due
/// before today are late, today's share is due, and anything more is ahead.
class CompetitionPace {
  final CompetitionPaceState state;

  /// Late, due, or extra pages, depending on [state].
  final int pages;

  const CompetitionPace(this.state, this.pages);
}

class CompetitionEncouragementPolicy {
  const CompetitionEncouragementPolicy._();

  /// Returns the shared 10% through 90% markers. A one-page competition has
  /// no intermediate marker; its only celebration is final completion.
  static List<int> milestonesFor(int totalPages) {
    if (totalPages <= 0) return const [];
    if (totalPages == 1) return const [];
    return List<int>.generate(9, (index) => (index + 1) * 10);
  }

  static CompetitionEncouragementEvent? selectEvent({
    required int previousCompletedPages,
    required int currentCompletedPages,
    required int totalPages,
    required int durationDays,
    required DateTime startDate,
    required DateTime today,
  }) {
    if (totalPages <= 0 || currentCompletedPages <= previousCompletedPages) {
      return null;
    }

    final current = currentCompletedPages.clamp(0, totalPages);
    final previous = previousCompletedPages.clamp(0, totalPages);
    if (current >= totalPages) {
      return null; // The shared final celebration owns 100%.
    }

    int? crossedPercent;
    for (final milestone in milestonesFor(totalPages)) {
      if (milestone < 100 &&
          previous * 100 < totalPages * milestone &&
          current * 100 >= totalPages * milestone) {
        crossedPercent = milestone;
      }
    }

    final dayNumber = _dayNumber(startDate, today, durationDays);
    final dailyTarget = _dailyTarget(
      totalPages: totalPages,
      durationDays: durationDays,
      dayNumber: dayNumber,
    );
    final reachedDailyGoal =
        dailyTarget != null && previous < dailyTarget && current >= dailyTarget;

    if (crossedPercent == null && !reachedDailyGoal) return null;
    return CompetitionEncouragementEvent(
      milestonePercent: crossedPercent,
      reachedDailyGoal: reachedDailyGoal,
      dayNumber: dayNumber,
      dailyTargetPages: dailyTarget ?? 0,
      completedPages: current,
      totalPages: totalPages,
      actualPercent: (current * 100 / totalPages).round(),
    );
  }

  static CompetitionPace? paceFor({
    required int completedPages,
    required int totalPages,
    required int durationDays,
    required DateTime startDate,
    required DateTime today,
  }) {
    if (totalPages <= 0) return null;
    final completed = completedPages.clamp(0, totalPages);
    if (completed >= totalPages) {
      return const CompetitionPace(CompetitionPaceState.finished, 0);
    }
    if (today.isBefore(startDate)) {
      return CompetitionPace(CompetitionPaceState.notStarted, totalPages);
    }
    final days = durationDays < 1 ? 1 : durationDays;
    final day = _dayNumber(startDate, today, days);
    // The same rounding as the daily goal celebration.
    final dueBefore = (totalPages * (day - 1) / days).round();
    final dueToday = (totalPages * day / days).round();
    if (completed < dueBefore) {
      return CompetitionPace(CompetitionPaceState.late, dueBefore - completed);
    }
    if (completed < dueToday) {
      return CompetitionPace(CompetitionPaceState.due, dueToday - completed);
    }
    if (completed > dueToday) {
      return CompetitionPace(CompetitionPaceState.ahead, completed - dueToday);
    }
    return CompetitionPace(
      dueToday > dueBefore
          ? CompetitionPaceState.done
          : CompetitionPaceState.none,
      0,
    );
  }

  static int _dayNumber(DateTime startDate, DateTime today, int durationDays) {
    if (durationDays <= 0) return 1;
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    final current = DateTime(today.year, today.month, today.day);
    return (current.difference(start).inDays + 1).clamp(1, durationDays);
  }

  static int? _dailyTarget({
    required int totalPages,
    required int durationDays,
    required int dayNumber,
  }) {
    if (durationDays <= 1 || totalPages / durationDays < 3) return null;
    // Round the cumulative pace to the nearest page so a 604-page / 30-day
    // competition starts with a friendly 20-page target, then distributes the
    // remaining pages across later days.
    final target = (totalPages * dayNumber / durationDays).round();
    if (target <= 0 || target >= totalPages) return null;
    return target;
  }
}
