import 'package:cloud_firestore/cloud_firestore.dart';

DateTime? decodeEvaluationDate(Object? value) => switch (value) {
  DateTime date => date,
  Timestamp stamp => stamp.toDate(),
  String iso => DateTime.tryParse(iso),
  _ => null,
};

class EvaluationSummary {
  final String boardDocId;
  final String boardTitle;
  final int totalMistakes;
  final int healedMistakes;
  final double masteryPercent;
  final DateTime? lastSessionAt;
  final DateTime? nextReviewAt;
  final int sessionCount;
  final int readCount;
  final int vocalReadCount;
  final int silentReadCount;
  final int tilaawahReadCount;
  final int tilaawahVoiceCount;

  EvaluationSummary({
    required this.boardDocId,
    required this.boardTitle,
    required this.totalMistakes,
    required this.healedMistakes,
    required this.masteryPercent,
    this.lastSessionAt,
    this.nextReviewAt,
    required this.sessionCount,
    this.readCount = 0,
    this.vocalReadCount = 0,
    this.silentReadCount = 0,
    this.tilaawahReadCount = 0,
    this.tilaawahVoiceCount = 0,
  });

  factory EvaluationSummary.fromFirestore(
    String docId,
    Map<String, dynamic> data, {
    String? boardTitle,
  }) {
    return EvaluationSummary(
      boardDocId: data['boardDocId'] ?? docId,
      boardTitle: boardTitle ?? data['boardTitle'] ?? 'صفحة غير معروفة',
      totalMistakes: data['totalMistakes'] ?? 0,
      healedMistakes: data['healedMistakes'] ?? 0,
      masteryPercent: (data['masteryPercent'] ?? 0.0).toDouble(),
      lastSessionAt: decodeEvaluationDate(data['lastSessionAt']),
      nextReviewAt: decodeEvaluationDate(data['nextReviewAt']),
      sessionCount: data['sessionCount'] ?? 0,
      readCount: data['readCount'] ?? 0,
      vocalReadCount: data['vocalReadCount'] ?? 0,
      silentReadCount: data['silentReadCount'] ?? 0,
      tilaawahReadCount: (data['tilaawahReadCount'] as num?)?.toInt() ?? 0,
      tilaawahVoiceCount: (data['tilaawahVoiceCount'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'boardDocId': boardDocId,
      'boardTitle': boardTitle,
      'totalMistakes': totalMistakes,
      'healedMistakes': healedMistakes,
      'masteryPercent': masteryPercent,
      if (lastSessionAt != null) 'lastSessionAt': lastSessionAt,
      if (nextReviewAt != null) 'nextReviewAt': nextReviewAt,
      'sessionCount': sessionCount,
    };
  }
}
