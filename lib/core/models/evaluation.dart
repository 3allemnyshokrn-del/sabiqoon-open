import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/mistake.dart';

class Evaluation {
  final String boardDocId;
  final int totalMistakes;
  final int healedMistakes;
  final double masteryPercent;
  final DateTime? lastSessionAt;
  final DateTime? nextReviewAt;
  final int sessionCount;
  final int readCount;
  final List<Mistake> mistakes;
  final String? statusRaw;
  final bool hasTadaburCrown;
  final String? crownSource; // e.g. 'audio', 'text', 'both'
  final int tadaburReadCount;
  final int timeSpentOnExplanation;
  final int tilaawahReadCount;
  final int tilaawahVoiceCount;

  Evaluation({
    required this.boardDocId,
    required this.totalMistakes,
    required this.healedMistakes,
    required this.masteryPercent,
    this.lastSessionAt,
    this.nextReviewAt,
    required this.sessionCount,
    this.readCount = 0,
    this.mistakes = const [],
    this.statusRaw,
    this.hasTadaburCrown = false,
    this.crownSource,
    this.tadaburReadCount = 0,
    this.timeSpentOnExplanation = 0,
    this.tilaawahReadCount = 0,
    this.tilaawahVoiceCount = 0,
  });

  factory Evaluation.fromFirestore(
    String docId,
    Map<String, dynamic> data,
    List<Mistake> mistakes,
  ) {
    return Evaluation(
      boardDocId: data['boardDocId'] ?? docId,
      totalMistakes: data['totalMistakes'] ?? 0,
      healedMistakes: data['healedMistakes'] ?? 0,
      masteryPercent: (data['masteryPercent'] ?? 0.0).toDouble(),
      lastSessionAt: _parseNullableTimestamp(data['lastSessionAt']),
      nextReviewAt: _parseNullableTimestamp(data['nextReviewAt']),
      sessionCount: data['sessionCount'] ?? 0,
      readCount: data['readCount'] ?? 0,
      mistakes: mistakes,
      statusRaw: data['status'] as String?,
      hasTadaburCrown: data['hasTadaburCrown'] ?? false,
      crownSource: data['crownSource'] as String?,
      tadaburReadCount: data['tadaburReadCount'] ?? 0,
      timeSpentOnExplanation: data['timeSpentOnExplanation'] ?? 0,
      tilaawahReadCount: (data['tilaawahReadCount'] as num?)?.toInt() ?? 0,
      tilaawahVoiceCount: (data['tilaawahVoiceCount'] as num?)?.toInt() ?? 0,
    );
  }

  static DateTime? _parseNullableTimestamp(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    return null;
  }

  Map<String, dynamic> toMap() {
    return {
      'boardDocId': boardDocId,
      'totalMistakes': totalMistakes,
      'healedMistakes': healedMistakes,
      'masteryPercent': masteryPercent,
      if (lastSessionAt != null) 'lastSessionAt': lastSessionAt,
      if (nextReviewAt != null) 'nextReviewAt': nextReviewAt,
      'sessionCount': sessionCount,
      'readCount': readCount,
      if (statusRaw != null) 'status': statusRaw,
      'hasTadaburCrown': hasTadaburCrown,
      if (crownSource != null) 'crownSource': crownSource,
      'tadaburReadCount': tadaburReadCount,
      'timeSpentOnExplanation': timeSpentOnExplanation,
      'tilaawahReadCount': tilaawahReadCount,
      'tilaawahVoiceCount': tilaawahVoiceCount,
    };
  }
}
