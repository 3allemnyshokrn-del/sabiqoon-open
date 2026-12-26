import '../models/mistake.dart';

enum BoardStatus { unread, perfect, yellow, blue, brown, red }

class BoardStatusResult {
  final BoardStatus status;
  final Map<String, int> severityCounts;

  const BoardStatusResult({required this.status, required this.severityCounts});

  String get statusString => status.name;

  /// Returns color hex suitable for Firestore storage
  String get colorHex {
    switch (status) {
      case BoardStatus.unread: return '#9E9E9E';   // Grey
      case BoardStatus.perfect: return '#4CAF50';  // Green
      case BoardStatus.yellow: return '#FFC107';   // Amber
      case BoardStatus.blue: return '#2196F3';     // Blue
      case BoardStatus.brown: return '#795548';    // Brown
      case BoardStatus.red: return '#F44336';      // Red
    }
  }
}

class BoardStatusCalculator {
  static BoardStatusResult computeStatus({
    required List<Mistake> mistakes,
    required int recitationCount, // Number of FORMAL recitation sessions (not self-reading)
  }) {
    // A board is "unread" only if it was never formally recited with a teacher/assistant.
    // Self-reading (تلاوة) increments readCount but NOT recitationCount.
    if (recitationCount == 0 && mistakes.isEmpty) {
      return const BoardStatusResult(
        status: BoardStatus.unread,
        severityCounts: {'yellow': 0, 'blue': 0, 'brown': 0, 'red': 0},
      );
    }

    final counts = {'yellow': 0, 'blue': 0, 'brown': 0, 'red': 0};
    int maxSeverity = -1;

    for (final m in mistakes) {
      if (m.severity > maxSeverity) {
        maxSeverity = m.severity;
      }
      switch (m.severity) {
        case 0: counts['yellow'] = (counts['yellow'] ?? 0) + 1; break;
        case 1: counts['blue'] = (counts['blue'] ?? 0) + 1; break;
        case 2: counts['brown'] = (counts['brown'] ?? 0) + 1; break;
        case 3: counts['red'] = (counts['red'] ?? 0) + 1; break;
      }
    }

    BoardStatus finalStatus;
    if (mistakes.isEmpty) {
      finalStatus = BoardStatus.perfect;
    } else {
      switch (maxSeverity) {
        case 3: finalStatus = BoardStatus.red; break;
        case 2: finalStatus = BoardStatus.brown; break;
        case 1: finalStatus = BoardStatus.blue; break;
        case 0: finalStatus = BoardStatus.yellow; break;
        default: finalStatus = BoardStatus.yellow; break;
      }
    }

    return BoardStatusResult(status: finalStatus, severityCounts: counts);
  }

  /// Parse status from stored string
  static BoardStatus fromString(String? s) {
    switch (s) {
      case 'perfect': return BoardStatus.perfect;
      case 'yellow': return BoardStatus.yellow;
      case 'blue': return BoardStatus.blue;
      case 'brown': return BoardStatus.brown;
      case 'red': return BoardStatus.red;
      default: return BoardStatus.unread;
    }
  }
}
