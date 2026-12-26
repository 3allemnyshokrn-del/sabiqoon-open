part of '../board_viewer_screen.dart';

class _SessionSummaryData {
  final int totalMistakes;
  final int totalCritical;
  final Map<int, int> severityCounts;
  final int boardCount;
  final int? sessionSeconds;
  final double percentage;
  final String gradeText;
  final String gradeMessage;
  final Color gradeColor;
  final String gradeIcon;
  final int? requiredCount;
  final int? recitedCount;
  final int? accreditedCount;
  final List<int>? repeatPages;

  _SessionSummaryData({
    required this.totalMistakes,
    required this.totalCritical,
    required this.severityCounts,
    required this.boardCount,
    required this.sessionSeconds,
    required this.percentage,
    required this.gradeText,
    required this.gradeMessage,
    required this.gradeColor,
    required this.gradeIcon,
    this.requiredCount,
    this.recitedCount,
    this.accreditedCount,
    this.repeatPages,
  });
}

class _AcceptedReadSnapshot {
  final Board board;
  final int page;
  final String boardDocId;
  final String studentUid;
  final String? signedInUid;
  final String? competitionId;
  final String? competitionStudentId;
  final String? competitionCycleId;
  final AppMode? mode;
  final bool isTilaawahMode;
  final DateTime acceptedAt;
  final List<Competition> memberships;

  const _AcceptedReadSnapshot({
    required this.board,
    required this.page,
    required this.boardDocId,
    required this.studentUid,
    required this.signedInUid,
    required this.competitionId,
    required this.competitionStudentId,
    required this.competitionCycleId,
    required this.mode,
    required this.isTilaawahMode,
    required this.acceptedAt,
    required this.memberships,
  });
}

class _PlanProgressBadgeData {
  final String label;
  final int? remainingCount;
  final Color textColor;
  final Color backgroundColor;
  final Color borderColor;

  const _PlanProgressBadgeData({
    required this.label,
    this.remainingCount,
    required this.textColor,
    required this.backgroundColor,
    required this.borderColor,
  });
}

enum _FullscreenAudioMode { none, recitation, explanation }

enum _ContinuousPlaybackScope { currentPage, contextualPlan, toPage }

class _ContinuousPlaybackSettings {
  final _ContinuousPlaybackScope scope;
  final int repeatCount; // 0 means repeat until the user stops playback.
  final int? endPageNumber;

  const _ContinuousPlaybackSettings({
    required this.scope,
    required this.repeatCount,
    this.endPageNumber,
  });
}
