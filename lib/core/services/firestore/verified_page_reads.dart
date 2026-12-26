part of '../firestore_service.dart';

/// Migration of the older verified page reads.
extension _VerifiedPageReads on FirestoreService {
  DocumentReference<Map<String, dynamic>> _readingStatsRef(String studentUid) {
    return _db
        .collection('students')
        .doc(studentUid)
        .collection('readingStats')
        .doc('total');
  }

  Future<void> _migrateVerifiedSwipePageReads(String studentUid) async {
    final statsRef = _readingStatsRef(studentUid);
    final currentStats = await statsRef.get();
    final currentVersion =
        (currentStats.data()?['migrationVersion'] as num?)?.toInt() ?? 0;
    if (currentStats.exists &&
        currentVersion >= FirestoreService._readingStatsMigrationVersion) {
      return;
    }

    final evaluations = await _db
        .collection('students')
        .doc(studentUid)
        .collection('evaluations')
        .get(const GetOptions(source: Source.server));
    var legacyTotal = 0;
    for (final evaluation in evaluations.docs) {
      legacyTotal += (evaluation.data()['readCount'] as num?)?.toInt() ?? 0;
    }

    await _db.runTransaction<void>((transaction) async {
      final latestStats = await transaction.get(statsRef);
      final latestData = latestStats.data();
      final latestVersion =
          (latestData?['migrationVersion'] as num?)?.toInt() ?? 0;
      if (latestStats.exists &&
          latestVersion >= FirestoreService._readingStatsMigrationVersion) {
        return;
      }

      final existingTotal =
          (latestData?[FirestoreService._verifiedSwipePageReadsField] as num?)
              ?.toInt() ??
          0;
      transaction.set(statsRef, {
        FirestoreService._verifiedSwipePageReadsField:
            existingTotal + legacyTotal,
        'migrationVersion': FirestoreService._readingStatsMigrationVersion,
        'migratedAt': FieldValue.serverTimestamp(),
        'lastUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }

  Future<int> _getLegacyVerifiedSwipePageReads(String studentUid) async {
    try {
      final evaluations = await _db
          .collection('students')
          .doc(studentUid)
          .collection('evaluations')
          .get();
      return evaluations.docs.fold<int>(
        0,
        (total, evaluation) =>
            total + ((evaluation.data()['readCount'] as num?)?.toInt() ?? 0),
      );
    } catch (error) {
      debugPrint(
        'FirestoreService: evaluation fallback for verified swipe stats '
        'failed: $error',
      );
      return 0;
    }
  }
}
