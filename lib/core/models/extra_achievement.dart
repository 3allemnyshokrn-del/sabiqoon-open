/// Centralized policy for converting extra assignments into verified
/// achievements. Keeping the gate pure makes it safe to reuse from the
/// session-completion path and easy to test without Firestore.
class ExtraAchievementPolicy {
  const ExtraAchievementPolicy._();

  static bool isEligible({
    required bool isExtraAssignment,
    required bool hasRecitationEvidence,
    required bool hasSuccessfulEvaluation,
    required bool assistantApproved,
    required bool isRushed,
  }) {
    return isExtraAssignment &&
        hasRecitationEvidence &&
        hasSuccessfulEvaluation &&
        assistantApproved &&
        !isRushed;
  }

  static bool countsTowardPlanProgress({
    required bool isExtraAssignment,
    required bool isAlsoOfficialAssignment,
    bool isExtraNewAssignment = false,
  }) {
    return !isExtraAssignment ||
        isAlsoOfficialAssignment ||
        isExtraNewAssignment;
  }
}

/// A single idempotent, verified extra achievement.
class ExtraAchievementRecord {
  final String sessionId;
  final String planId;
  final String boardDocId;
  final int partId;
  final int boardId;
  final String kind;
  final String assistantUid;
  final DateTime? verifiedAt;

  const ExtraAchievementRecord({
    required this.sessionId,
    required this.planId,
    required this.boardDocId,
    required this.partId,
    required this.boardId,
    required this.kind,
    required this.assistantUid,
    this.verifiedAt,
  });

  String get documentId => '${sessionId}_$boardDocId';

  Map<String, dynamic> toMap() => {
        'sessionId': sessionId,
        'planId': planId,
        'boardDocId': boardDocId,
        'partId': partId,
        'boardId': boardId,
        'kind': kind,
        'assignmentSource': 'extra',
        'verified': true,
        'isPerfect': true,
        'isRushed': false,
        'assistantUid': assistantUid,
      };
}
