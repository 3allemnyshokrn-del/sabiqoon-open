part of '../evaluation_provider.dart';

/// The save of a board waits behind older unsynced work of the same board.
/// The new work is stored and will replay after the older work.
class BoardFinalizationBlocked implements Exception {
  const BoardFinalizationBlocked(this.olderItemId);
  final String olderItemId;
  @override
  String toString() =>
      'BoardFinalizationBlocked: older unsynced work $olderItemId comes first';
}

/// The session was not ended because its evaluations are still queued.
class SessionAwaitingSync implements Exception {
  const SessionAwaitingSync();

  @override
  String toString() =>
      'لم تُرفع نتائج التقييم بعد. حُفظت على الجهاز وستُنهى الجلسة تلقائيًا بعد رفعها.';
}

class SessionCompletion {
  const SessionCompletion({
    required this.totalMistakes,
    required this.criticalMistakes,
    required this.completedBoardDocIds,
    required this.isRushed,
    required this.isPerfect,
  });

  final int totalMistakes;
  final int criticalMistakes;
  final List<String> completedBoardDocIds;
  final bool isRushed;
  final bool isPerfect;
}

/// A pending swipe is durable locally, but server reads can still be stale.
enum SwipeWriteResult { pending, committed }
