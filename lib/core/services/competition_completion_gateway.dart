import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

/// Thrown when the server completion endpoint replies without success.
///
/// The callable itself rejects with [FirebaseFunctionsException]; this type is
/// used only when a response arrives but cannot be interpreted as a commit.
class CompetitionCompletionRejected implements Exception {
  final String message;
  const CompetitionCompletionRejected(this.message);

  @override
  String toString() => message;
}

/// Server-side completion fallback used only when the direct atomic write is
/// rejected by security rules.
abstract class CompetitionCompletionGateway {
  Future<void> submitCompletion({
    required String competitionId,
    required String sessionId,
    required String studentId,
    required List<int> completedPages,
    required Map<String, dynamic> mistakes,
    required Map<String, double> pageScores,
    required List<int> recitedPages,
    required int recitedCount,
    Map<int, int> severityCounts = const {},
  });
}

/// Default implementation backed by the Firebase callable SDK.
///
/// [FirebaseFunctions.instance] is resolved lazily on the first fallback so
/// normal direct completion never depends on the Functions SDK being ready.
class FirebaseCompetitionCompletionGateway
    implements CompetitionCompletionGateway {
  FirebaseCompetitionCompletionGateway({FirebaseFunctions? functions})
    : _functions = functions;

  final FirebaseFunctions? _functions;

  FirebaseFunctions get _resolvedFunctions =>
      _functions ?? FirebaseFunctions.instance;

  @override
  Future<void> submitCompletion({
    required String competitionId,
    required String sessionId,
    required String studentId,
    required List<int> completedPages,
    required Map<String, dynamic> mistakes,
    required Map<String, double> pageScores,
    required List<int> recitedPages,
    required int recitedCount,
    Map<int, int> severityCounts = const {},
  }) async {
    final callable = _resolvedFunctions.httpsCallable(
      'completeCompetitionSession',
    );

    final result = await callable.call(<String, dynamic>{
      'competitionId': competitionId,
      'sessionId': sessionId,
      'studentId': studentId,
      'completedPages': List<int>.from(completedPages),
      'mistakes': _jsonSafe(mistakes),
      'pageScores': Map<String, double>.from(pageScores),
      'recitedPages': List<int>.from(recitedPages),
      'recitedCount': recitedPages.length,
      if (severityCounts.isNotEmpty)
        'severityCounts': severityCounts.map(
          (key, value) => MapEntry<String, int>('$key', value),
        ),
    });

    final data = result.data;
    if (data is Map && data['success'] == true) return;

    debugPrint('COMPLETION_FALLBACK_REJECTED: $data');
    throw const CompetitionCompletionRejected(
      'تم رفض اعتماد الجلسة من الخادم.',
    );
  }
}

/// Converts values that the callable codec cannot transport (DateTime and
/// Firestore Timestamp) into ISO-8601 strings, recursively.
dynamic _jsonSafe(dynamic value) {
  if (value is DateTime) return value.toUtc().toIso8601String();
  if (value is Timestamp) return value.toDate().toUtc().toIso8601String();
  if (value is Map) {
    return value.map<String, dynamic>(
      (key, item) => MapEntry<String, dynamic>('$key', _jsonSafe(item)),
    );
  }
  if (value is Iterable) return value.map<dynamic>(_jsonSafe).toList();
  return value;
}
