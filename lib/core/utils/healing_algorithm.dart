import 'dart:math' as math;

import '../models/mistake.dart';

class HealingResult {
  final List<Mistake> updatedPrevious;
  final List<Mistake> newMistakes;
  final List<String> deletedIds;

  HealingResult({
    required this.updatedPrevious,
    required this.newMistakes,
    required this.deletedIds,
  });
}

/// One write of a board finalization: a full document for [data], or a
/// delete when [data] is null. Every write is absolute, so applying the same
/// operation twice leaves the same document.
class BoardMistakeOp {
  final String id;
  final Mistake? mistake;
  final bool markHealedInSession;

  const BoardMistakeOp.set(this.id, Mistake this.mistake,
      {this.markHealedInSession = false});
  const BoardMistakeOp.delete(this.id)
      : mistake = null,
        markHealedInSession = false;

  bool get isDelete => mistake == null;
}

/// The healing result of one session on one board, expressed as idempotent
/// operations plus the mistakes that stay active after it.
class BoardHealingPlan {
  final List<BoardMistakeOp> ops;
  final List<Mistake> activeMistakes;
  final int healedCount;
  final int newCount;

  const BoardHealingPlan({
    required this.ops,
    required this.activeMistakes,
    required this.healedCount,
    required this.newCount,
  });
}

class HealingAlgorithm {
  HealingAlgorithm._();

  static const double tolerance = 0.05;

  static bool sameLocation(
    List<List<Map<String, double>>> paths1,
    List<List<Map<String, double>>> paths2,
  ) {
    if (paths1.isEmpty || paths2.isEmpty) return false;

    // Check overlap between paths
    for (var path1 in paths1) {
      for (var path2 in paths2) {
        if (_pathsOverlap(path1, path2)) return true;
      }
    }
    return false;
  }

  static bool _pathsOverlap(List<Map<String, double>> a, List<Map<String, double>> b) {
    if (a.isEmpty || b.isEmpty) return false;

    // Get bounding boxes
    final boundsA = _getBounds(a);
    final boundsB = _getBounds(b);

    // Check overlap
    final intersectLeft = math.max(
      boundsA['left'] ?? 0.0,
      boundsB['left'] ?? 0.0,
    );
    final intersectRight = math.min(
      boundsA['right'] ?? 0.0,
      boundsB['right'] ?? 0.0,
    );
    final intersectTop = math.max(boundsA['top'] ?? 0.0, boundsB['top'] ?? 0.0);
    final intersectBottom = math.min(
      boundsA['bottom'] ?? 0.0,
      boundsB['bottom'] ?? 0.0,
    );

    final overlapX = (intersectRight - intersectLeft).clamp(
      0.0,
      double.infinity,
    );
    final overlapY = (intersectBottom - intersectTop).clamp(
      0.0,
      double.infinity,
    );

    final overlapArea = overlapX * overlapY;
    final areaA =
        ((boundsA['right'] ?? 0.0) - (boundsA['left'] ?? 0.0)) *
        ((boundsA['bottom'] ?? 0.0) - (boundsA['top'] ?? 0.0));
    final areaB =
        ((boundsB['right'] ?? 0.0) - (boundsB['left'] ?? 0.0)) *
        ((boundsB['bottom'] ?? 0.0) - (boundsB['top'] ?? 0.0));

    if (areaA > 0 && overlapArea / areaA > 0.3) return true;
    if (areaB > 0 && overlapArea / areaB > 0.3) return true;

    // Fallback: Check center distance for thin lines or points
    double xSumA = 0, ySumA = 0;
    for (var p in a) {
      xSumA += p['x'] ?? 0.0;
      ySumA += p['y'] ?? 0.0;
    }
    double cxA = a.isNotEmpty ? xSumA / a.length : 0;
    double cyA = a.isNotEmpty ? ySumA / a.length : 0;

    double xSumB = 0, ySumB = 0;
    for (var p in b) {
      xSumB += p['x'] ?? 0.0;
      ySumB += p['y'] ?? 0.0;
    }
    double cxB = b.isNotEmpty ? xSumB / b.length : 0;
    double cyB = b.isNotEmpty ? ySumB / b.length : 0;

    double dx = (cxA - cxB).abs();
    double dy = (cyA - cyB).abs();

    return dx < 0.05 && dy < 0.05;
  }

  static Map<String, double> _getBounds(List<Map<String, double>> path) {
    if (path.isEmpty) return {'left': 0, 'right': 0, 'top': 0, 'bottom': 0};

    double minX = double.infinity, maxX = double.negativeInfinity;
    double minY = double.infinity, maxY = double.negativeInfinity;

    for (var p in path) {
      final x = p['x'] ?? 0.0;
      final y = p['y'] ?? 0.0;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }

    // Add fake thickness to horizontal lines to allow area overlap calculations
    if (maxY - minY < 0.04) {
      minY -= 0.02;
      maxY += 0.02;
    }

    return {'left': minX, 'right': maxX, 'top': minY, 'bottom': maxY};
  }

  // A first tap can precede the board snapshot, especially on a new device.
  // Resolve it against the student's history again on approval/offline replay.
  static List<Mistake> reconcileDrafts(
    List<Mistake> drafts,
    Iterable<Mistake> history,
  ) {
    final remaining = {for (final m in history) m.id: m};
    final reserved = drafts.map((m) => m.id).toSet();
    return drafts.map((draft) {
      final previous = remaining.remove(draft.id) ??
          remaining.values.where((m) =>
              !reserved.contains(m.id) && sameLocation(m.paths, draft.paths),
          ).firstOrNull;
      if (previous == null) return draft;
      remaining.remove(previous.id);
      if (previous.id == draft.id && draft.severity > previous.severity) {
        return draft;
      }
      return Mistake(
        id: previous.id,
        sessionId: draft.sessionId,
        boardDocId: draft.boardDocId,
        boardNumber: draft.boardNumber,
        pageNumber: draft.pageNumber,
        severity: math.max(draft.severity, math.min(3, previous.severity + 1)),
        paths: draft.paths,
        timestamp: draft.timestamp,
        markCount: math.max(draft.markCount, previous.markCount + 1),
      );
    }).toList();
  }

  /// Plans the healing of one board for [sessionId] from the authoritative
  /// board documents.
  ///
  /// [existing] are the stored mistakes; [healedInSessionOf] gives, per id,
  /// the session that last healed that document. A document whose id is one
  /// of [newMistakes], that this session created, or that this session
  /// already healed is never healed again, so planning after a partial
  /// write gives the same final documents (idempotent per session).
  /// A document recorded or last changed after [finishedAt] (by a later
  /// session) is never healed by this older one either; [recordedAtOf]
  /// gives the stored time per id (null when the document has none, which
  /// is then healed as before).
  /// An empty [sessionId] keeps the legacy behaviour with no guard.
  static BoardHealingPlan planSessionHealing({
    required List<Mistake> existing,
    required Map<String, String?> healedInSessionOf,
    required List<Mistake> newMistakes,
    required String sessionId,
    required String boardDocId,
    DateTime? finishedAt,
    Map<String, DateTime?> recordedAtOf = const {},
  }) {
    final newIds = newMistakes.map((m) => m.id).toSet();
    final guard = sessionId.isNotEmpty;
    final toHeal = <Mistake>[];
    final carried = <Mistake>[];
    for (final m in existing) {
      if (newIds.contains(m.id)) continue;
      if (guard && m.sessionId == sessionId) continue;
      if (guard &&
          (healedInSessionOf[m.id] == sessionId ||
              (finishedAt != null &&
                  (recordedAtOf[m.id]?.isAfter(finishedAt) ?? false)))) {
        carried.add(m);
        continue;
      }
      toHeal.add(m);
    }

    final healed = applyHealing(
      previousMistakes: toHeal,
      currentMistakes: newMistakes,
    );

    // A healed document is stamped with the time of the recitation that
    // healed it, so a later replay of an older session can tell it apart.
    final updatedPrevious = finishedAt == null
        ? healed.updatedPrevious
        : healed.updatedPrevious
              .map(
                (m) => Mistake(
                  id: m.id,
                  sessionId: m.sessionId,
                  boardDocId: m.boardDocId,
                  boardNumber: m.boardNumber,
                  pageNumber: m.pageNumber,
                  severity: m.severity,
                  paths: m.paths,
                  timestamp: finishedAt,
                  healedFrom: m.healedFrom,
                  markCount: m.markCount,
                ),
              )
              .toList();

    final ops = <BoardMistakeOp>[
      for (final m in updatedPrevious)
        BoardMistakeOp.set(m.id, m, markHealedInSession: guard),
      for (final id in healed.deletedIds) BoardMistakeOp.delete(id),
      for (final m in newMistakes)
        BoardMistakeOp.set(
          m.id,
          Mistake(
            id: m.id,
            sessionId: sessionId,
            boardDocId: boardDocId,
            boardNumber: m.boardNumber,
            pageNumber: m.pageNumber,
            severity: m.severity,
            paths: m.paths,
            timestamp: m.timestamp,
            markCount: m.markCount,
          ),
        ),
    ];

    return BoardHealingPlan(
      ops: ops,
      activeMistakes: [
        ...carried,
        ...updatedPrevious,
        ...healed.newMistakes,
      ],
      healedCount: healed.deletedIds.length,
      newCount: newMistakes.length,
    );
  }

  /// Splits [ops] into commits of at most [maxOps] writes (Firestore allows
  /// 500 per batch; a smaller bound also keeps the payload size safe).
  static List<List<BoardMistakeOp>> chunkOps(
    List<BoardMistakeOp> ops, {
    int maxOps = 200,
  }) {
    final chunks = <List<BoardMistakeOp>>[];
    for (var i = 0; i < ops.length; i += maxOps) {
      chunks.add(ops.sublist(i, math.min(i + maxOps, ops.length)));
    }
    return chunks;
  }

  static HealingResult applyHealing({
    required List<Mistake> previousMistakes,
    required List<Mistake> currentMistakes,
  }) {
    final List<Mistake> updatedPrevious = [];
    final List<String> deletedIds = [];

    // All previous mistakes heal by 1 degree
    for (var prev in previousMistakes) {
      final newSeverity = prev.severity - 1;
      if (newSeverity >= 0) {
        updatedPrevious.add(Mistake(
          id: prev.id,
          sessionId: prev.sessionId,
          boardDocId: prev.boardDocId,
          boardNumber: prev.boardNumber,
          pageNumber: prev.pageNumber,
          severity: newSeverity,
          paths: prev.paths,
          timestamp: DateTime.now(),
          healedFrom: prev.id,
          markCount: (prev.markCount - 1).clamp(1, 9999).toInt(),
        ));
      } else {
        deletedIds.add(prev.id);
      }
    }

    // All current (new) mistakes are saved as they are
    final List<Mistake> newMistakes = List.from(currentMistakes);

    return HealingResult(
      updatedPrevious: updatedPrevious,
      newMistakes: newMistakes,
      deletedIds: deletedIds,
    );
  }
}