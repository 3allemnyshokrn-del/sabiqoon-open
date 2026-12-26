import '../../../core/models/study_plan.dart';
import '../../../core/utils/plan_calendar.dart';

/// How a segment of the plan line should look.
enum PlanStatusTone { normal, good, warning, done }

class PlanStatusSegment {
  final String text;
  final PlanStatusTone tone;

  const PlanStatusSegment(this.text, [this.tone = PlanStatusTone.normal]);
}

/// The short line shown under an active plan in the mode sheet.
///
/// Everything comes from the plan already on the device: progress counts,
/// the weekly schedule and the start date. No server reads.
List<PlanStatusSegment> buildStudyPlanStatus(StudyPlan plan, {DateTime? now}) {
  final total = plan.getTotalPagesCount();
  final done = plan.getCompletedPagesCount();
  final verb = plan.planType == 'reading' ? 'قرأت' : 'أتقنت';

  if (total > 0 && done >= total) {
    return [
      PlanStatusSegment(
        'اكتملت الخطة 🎉 $done/$total صفحة',
        PlanStatusTone.done,
      ),
    ];
  }

  final segments = <PlanStatusSegment>[
    PlanStatusSegment('$verb $done/$total صفحة'),
  ];

  final today = PlanCalendar.today(
    plan.calendarTimeZoneId,
    instant: now ?? DateTime.now(),
  );
  final target = plan.getProjectedTargetDate();
  final daysLeft = target == null
      ? null
      : PlanCalendar.dateOnly(target).difference(today).inDays;

  if (daysLeft != null && daysLeft < 0) {
    segments
      ..add(const PlanStatusSegment('انتهت المدة', PlanStatusTone.warning))
      ..add(PlanStatusSegment('بقي ${_pagesNominative(total - done)}'));
    return segments;
  }

  final start = plan.startDate == null
      ? null
      : PlanCalendar.dateOnly(plan.startDate!);
  if (start != null && today.isBefore(start)) {
    final daysToStart = start.difference(today).inDays;
    segments.add(
      PlanStatusSegment(
        daysToStart == 1
            ? 'تبدأ غدًا'
            : 'تبدأ بعد ${_daysAfterBa(daysToStart)}',
      ),
    );
    return segments;
  }

  // Today's quota is not late until the day is over.
  final dueBeforeToday = plan.getScheduledNewPagesBefore(today);
  final dueThroughToday = plan.getScheduledNewPagesThrough(today);
  if (done < dueBeforeToday) {
    segments.add(
      PlanStatusSegment(
        'متأخر ${_pagesAccusative(dueBeforeToday - done)}',
        PlanStatusTone.warning,
      ),
    );
  } else if (done > dueThroughToday) {
    segments.add(
      PlanStatusSegment(
        'متقدم ${_pagesAccusative(done - dueThroughToday)}',
        PlanStatusTone.good,
      ),
    );
  } else {
    segments.add(const PlanStatusSegment('في الموعد ✓', PlanStatusTone.good));
  }

  if (daysLeft != null) {
    segments.add(
      PlanStatusSegment(
        daysLeft == 0
            ? 'آخر يوم في الخطة'
            : 'يتبقى ${_daysRemaining(daysLeft)}',
      ),
    );
  }
  return segments;
}

/// "صفحة واحدة"، "صفحتين"، "3 صفحات"، "11 صفحة" (after متأخر/متقدم).
String _pagesAccusative(int n) => switch (n) {
  1 => 'صفحة واحدة',
  2 => 'صفحتين',
  >= 3 && <= 10 => '$n صفحات',
  _ => '$n صفحة',
};

/// "صفحة واحدة"، "صفحتان"، "3 صفحات"، "11 صفحة" (after بقي).
String _pagesNominative(int n) => switch (n) {
  1 => 'صفحة واحدة',
  2 => 'صفحتان',
  >= 3 && <= 10 => '$n صفحات',
  _ => '$n صفحة',
};

/// "يومين"، "3 أيام"، "11 يومًا" (after بعد; one day reads تبدأ غدًا).
String _daysAfterBa(int n) => switch (n) {
  2 => 'يومين',
  >= 3 && <= 10 => '$n أيام',
  _ => '$n يومًا',
};

/// "يوم واحد"، "يومان"، "3 أيام"، "11 يومًا" (after يتبقى).
String _daysRemaining(int n) => switch (n) {
  1 => 'يوم واحد',
  2 => 'يومان',
  >= 3 && <= 10 => '$n أيام',
  _ => '$n يومًا',
};
