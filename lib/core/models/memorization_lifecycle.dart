import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/plan_calendar.dart';

/// The explicit memorization lifecycle stored on an evaluation document.
///
/// Legacy evaluations deliberately do not enter near review: only documents
/// carrying [nearReviewActive] are considered by the scheduler.
class MemorizationLifecycle {
  static const int schemaVersion = 2;
  static const List<int> nearReviewIntervalsInDays = [1, 2, 4, 7, 14];

  final bool nearReviewActive;
  final bool newMemorizationPending;
  final int nearReviewStage;
  final DateTime? nextNearReviewAt;
  final DateTime? firstMemorizedAt;
  final DateTime? lastSuccessfulRecitationAt;
  final bool oldReviewEligible;

  const MemorizationLifecycle({
    this.nearReviewActive = false,
    this.newMemorizationPending = false,
    this.nearReviewStage = 0,
    this.nextNearReviewAt,
    this.firstMemorizedAt,
    this.lastSuccessfulRecitationAt,
    this.oldReviewEligible = false,
  });

  factory MemorizationLifecycle.fromMap(
    Map<String, dynamic> data, {
    String? calendarTimeZoneId,
  }) {
    // An explicit boolean is the migration boundary. Never infer near review
    // from the generic nextReviewAt field used by the legacy SRS algorithm.
    final active = data['nearReviewActive'] == true;
    final rawStage = (data['nearReviewStage'] as num?)?.toInt() ?? 0;
    final stage = active && rawStage >= 1 && rawStage <= 5 ? rawStage : 0;
    return MemorizationLifecycle(
      nearReviewActive: active && stage > 0,
      newMemorizationPending: data['newMemorizationPending'] == true,
      nearReviewStage: stage,
      nextNearReviewAt: _parsePlanDate(
        data['nextNearReviewDateKey'],
        data['nextNearReviewAt'],
        calendarTimeZoneId,
      ),
      firstMemorizedAt: _parseDate(data['firstMemorizedAt']),
      lastSuccessfulRecitationAt: _parseDate(
        data['lastSuccessfulRecitationAt'],
      ),
      oldReviewEligible: data['oldReviewEligible'] == true,
    );
  }

  bool isNearReviewDue(DateTime through, {String? calendarTimeZoneId}) {
    final due = nextNearReviewAt;
    if (!nearReviewActive || due == null) return false;
    final dueDay = PlanCalendar.dateOnly(due);
    final throughDay = PlanCalendar.dayForInstant(through, calendarTimeZoneId);
    return !dueDay.isAfter(throughDay);
  }

  /// Applies one completed formal recitation.
  ///
  /// [wasNewObligation] starts the lifecycle only after a perfect result.
  /// [wasNearReviewObligation] advances an already-active near-review stage.
  /// A non-perfect near review keeps the same stage and retries after one day.
  MemorizationLifecycle applyResult({
    required DateTime completedAt,
    required bool isPerfect,
    required bool wasNewObligation,
    required bool wasNearReviewObligation,
    String? calendarTimeZoneId,
  }) {
    final completedDay = PlanCalendar.dayForInstant(
      completedAt,
      calendarTimeZoneId,
    );
    DateTime deadlineAfter(int days) =>
        PlanCalendar.dateOnly(completedDay.add(Duration(days: days)));

    final resolvesNew = wasNewObligation || newMemorizationPending;
    if (resolvesNew && !isPerfect) {
      return MemorizationLifecycle(
        nearReviewActive: false,
        nearReviewStage: 0,
        newMemorizationPending: true,
        nextNearReviewAt: deadlineAfter(1),
        firstMemorizedAt: firstMemorizedAt,
        lastSuccessfulRecitationAt: lastSuccessfulRecitationAt,
        oldReviewEligible: false,
      );
    }

    if (resolvesNew && isPerfect && !nearReviewActive) {
      return MemorizationLifecycle(
        nearReviewActive: true,
        newMemorizationPending: false,
        nearReviewStage: 1,
        nextNearReviewAt: deadlineAfter(nearReviewIntervalsInDays.first),
        firstMemorizedAt: firstMemorizedAt ?? completedAt,
        lastSuccessfulRecitationAt: completedAt,
        oldReviewEligible: false,
      );
    }

    if (wasNearReviewObligation && nearReviewActive) {
      if (!isPerfect) {
        return MemorizationLifecycle(
          nearReviewActive: true,
          newMemorizationPending: false,
          nearReviewStage: nearReviewStage,
          nextNearReviewAt: deadlineAfter(1),
          firstMemorizedAt: firstMemorizedAt,
          lastSuccessfulRecitationAt: lastSuccessfulRecitationAt,
          oldReviewEligible: false,
        );
      }

      if (nearReviewStage >= nearReviewIntervalsInDays.length) {
        return MemorizationLifecycle(
          nearReviewActive: false,
          newMemorizationPending: false,
          nearReviewStage: 0,
          firstMemorizedAt: firstMemorizedAt,
          lastSuccessfulRecitationAt: completedAt,
          oldReviewEligible: true,
        );
      }

      final nextStage = nearReviewStage + 1;
      return MemorizationLifecycle(
        nearReviewActive: true,
        newMemorizationPending: false,
        nearReviewStage: nextStage,
        nextNearReviewAt: deadlineAfter(
          nearReviewIntervalsInDays[nextStage - 1],
        ),
        firstMemorizedAt: firstMemorizedAt,
        lastSuccessfulRecitationAt: completedAt,
        oldReviewEligible: false,
      );
    }

    return this;
  }

  Map<String, dynamic> toMap() => {
    'memorizationLifecycleVersion': schemaVersion,
    'nearReviewActive': nearReviewActive,
    'newMemorizationPending': newMemorizationPending,
    'nearReviewStage': nearReviewStage,
    if (nextNearReviewAt != null) ...{
      'nextNearReviewDateKey': PlanCalendar.dateKey(nextNearReviewAt!),
      'nextNearReviewAt': Timestamp.fromDate(
        PlanCalendar.legacyTimestamp(nextNearReviewAt!),
      ),
    },
    if (firstMemorizedAt != null)
      'firstMemorizedAt': Timestamp.fromDate(firstMemorizedAt!),
    if (lastSuccessfulRecitationAt != null)
      'lastSuccessfulRecitationAt': Timestamp.fromDate(
        lastSuccessfulRecitationAt!,
      ),
    'oldReviewEligible': oldReviewEligible,
  };

  static DateTime? _parseDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static DateTime? _parsePlanDate(
    dynamic dateKey,
    dynamic legacyValue,
    String? calendarTimeZoneId,
  ) {
    final parsedKey = dateKey is String
        ? PlanCalendar.parseDateKey(dateKey)
        : null;
    if (parsedKey != null) return parsedKey;
    final parsed = _parseDate(legacyValue);
    return parsed == null
        ? null
        : PlanCalendar.dayForInstant(parsed, calendarTimeZoneId);
  }
}
