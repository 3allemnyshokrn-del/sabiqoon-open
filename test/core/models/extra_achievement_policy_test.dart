import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/extra_achievement.dart';

void main() {
  test('opening a board without recitation evidence is not eligible', () {
    expect(
      ExtraAchievementPolicy.isEligible(
        isExtraAssignment: true,
        hasRecitationEvidence: false,
        hasSuccessfulEvaluation: true,
        assistantApproved: true,
        isRushed: false,
      ),
      isFalse,
    );
  });

  test('extra achievement requires a clean approved non-rushed evaluation', () {
    final common = <String, bool>{
      'isExtraAssignment': true,
      'hasRecitationEvidence': true,
      'hasSuccessfulEvaluation': true,
      'assistantApproved': true,
      'isRushed': false,
    };

    expect(
      ExtraAchievementPolicy.isEligible(
        isExtraAssignment: common['isExtraAssignment']!,
        hasRecitationEvidence: common['hasRecitationEvidence']!,
        hasSuccessfulEvaluation: false,
        assistantApproved: common['assistantApproved']!,
        isRushed: common['isRushed']!,
      ),
      isFalse,
    );
    expect(
      ExtraAchievementPolicy.isEligible(
        isExtraAssignment: common['isExtraAssignment']!,
        hasRecitationEvidence: common['hasRecitationEvidence']!,
        hasSuccessfulEvaluation: common['hasSuccessfulEvaluation']!,
        assistantApproved: false,
        isRushed: common['isRushed']!,
      ),
      isFalse,
    );
    expect(
      ExtraAchievementPolicy.isEligible(
        isExtraAssignment: common['isExtraAssignment']!,
        hasRecitationEvidence: common['hasRecitationEvidence']!,
        hasSuccessfulEvaluation: common['hasSuccessfulEvaluation']!,
        assistantApproved: common['assistantApproved']!,
        isRushed: true,
      ),
      isFalse,
    );
  });

  test('all explicit conditions produce one eligible extra achievement', () {
    expect(
      ExtraAchievementPolicy.isEligible(
        isExtraAssignment: true,
        hasRecitationEvidence: true,
        hasSuccessfulEvaluation: true,
        assistantApproved: true,
        isRushed: false,
      ),
      isTrue,
    );
  });

  test('achievement records use a deterministic id and explicit source', () {
    final record = ExtraAchievementRecord(
      sessionId: 'session-1',
      planId: 'plan-1',
      boardDocId: 'board-doc-1',
      partId: 2,
      boardId: 7,
      kind: 'new',
      assistantUid: 'assistant-1',
    );

    expect(record.documentId, 'session-1_board-doc-1');
    expect(record.toMap(), {
      'sessionId': 'session-1',
      'planId': 'plan-1',
      'boardDocId': 'board-doc-1',
      'partId': 2,
      'boardId': 7,
      'kind': 'new',
      'assignmentSource': 'extra',
      'verified': true,
      'isPerfect': true,
      'isRushed': false,
      'assistantUid': 'assistant-1',
    });
  });

  test('extra memorization advances pages while extra review does not', () {
    expect(
      ExtraAchievementPolicy.countsTowardPlanProgress(
        isExtraAssignment: true,
        isAlsoOfficialAssignment: false,
      ),
      isFalse,
    );
    expect(
      ExtraAchievementPolicy.countsTowardPlanProgress(
        isExtraAssignment: true,
        isAlsoOfficialAssignment: false,
        isExtraNewAssignment: true,
      ),
      isTrue,
    );
    expect(
      ExtraAchievementPolicy.countsTowardPlanProgress(
        isExtraAssignment: false,
        isAlsoOfficialAssignment: false,
      ),
      isTrue,
    );
  });
}

