part of '../competition_service.dart';

class NoRecitationPagesRemaining implements Exception {
  final String message;
  const NoRecitationPagesRemaining([
    this.message = 'لا توجد صفحات متبقية في هذه المنافسة',
  ]);

  @override
  String toString() => message;
}

class NoTadabburPagesRemaining implements Exception {
  final String message;
  const NoTadabburPagesRemaining([
    this.message = 'أنجزت كل الصفحات المؤهلة في هذه المنافسة',
  ]);

  @override
  String toString() => message;
}

class _CompetitionProgressCycleMismatch implements Exception {
  const _CompetitionProgressCycleMismatch(this.cycleId);
  final String cycleId;
}

bool isCompetitionProgressReviewRequired(Object error) {
  return error is FirebaseFunctionsException &&
      error.code == 'failed-precondition' &&
      error.details is Map &&
      (error.details as Map)['reason'] == 'ambiguous_progress_cycle';
}

class CompetitionRankingNeedsReview implements Exception {
  const CompetitionRankingNeedsReview();

  @override
  String toString() => 'تحتاج بعض سجلات التقدم إلى مراجعة قبل اعتماد النتائج.';
}
