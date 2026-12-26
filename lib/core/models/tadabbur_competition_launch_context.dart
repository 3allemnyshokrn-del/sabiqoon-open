import 'board.dart';

/// The next incomplete, frozen manifest page a member can work on.
///
/// The question/content snapshot comes from the competition cycle manifest;
/// the board contributes only the Mushaf page presentation and metadata.
class TadabburCompetitionLaunchContext {
  final String competitionId;
  final String cycleId;
  final int pageNumber;
  final Board board;
  final String? explanationAudioUrl;
  final int completedCount;
  final int totalEligiblePages;
  final DateTime startDate;
  final int durationDays;

  const TadabburCompetitionLaunchContext({
    required this.competitionId,
    required this.cycleId,
    required this.pageNumber,
    required this.board,
    required this.explanationAudioUrl,
    required this.completedCount,
    required this.totalEligiblePages,
    required this.startDate,
    required this.durationDays,
  });
}
