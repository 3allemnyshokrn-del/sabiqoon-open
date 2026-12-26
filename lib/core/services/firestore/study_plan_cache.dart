part of '../firestore_service.dart';

class _StudyPlanBoardCache {
  _StudyPlanBoardCache(this.version);

  /// The catalog version these boards were read under. Null means the version
  /// doc is missing, so the cache lives for the session as before B1-18.
  final BoardCatalogVersion? version;
  final byPart = <int, Map<String, StudyPlanBoard>>{};
  final pendingByPart = <int, Future<_StudyPlanBoardsByPart>>{};
}

/// Session assignments and grades come from the session itself. A public
/// helper may see those even when neither personal plan is readable.
Future<StudyPlan?> loadSessionStudyPlan(
  String type,
  Future<StudyPlan?> Function(String) load, {
  bool tryOtherType = false,
}) async {
  try {
    final plan = await load(type);
    if (plan != null || !tryOtherType) return plan;
    return await load(type == 'reading' ? 'memorization' : 'reading');
  } on FirebaseException catch (error) {
    if (error.code != 'permission-denied') rethrow;
    return null;
  }
}

@visibleForTesting
Future<void> checkPlanRefreshResult(
  Future<void> write,
  Future<Map<String, dynamic>?> Function() readRequest,
) async {
  try {
    await write;
  } on FirebaseException catch (error) {
    if (error.code != 'permission-denied') rethrow;
    // Cancellation can invalidate the refresh before the transaction starts.
    Map<String, dynamic>? latest;
    try {
      latest = await readRequest();
    } catch (_) {
      // Keep the original write error if cancellation cannot be confirmed.
    }
    _checkRequestCancellation(latest);
    rethrow;
  }
}
