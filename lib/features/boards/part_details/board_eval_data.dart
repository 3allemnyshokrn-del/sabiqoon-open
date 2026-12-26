part of '../part_details_screen.dart';

/// Holds all evaluation data for a single board
class _BoardEvalData {
  final int totalMistakes;
  final int readCount;
  final int recitationCount; // Formal recitation sessions only
  final int vocalReadCount;
  final int silentReadCount;
  final int tilaawahReadCount;
  final int tilaawahVoiceCount;
  final BoardStatus status;
  final Map<String, int> severityCounts;
  final DateTime? lastReadAt;
  final double masteryPercent;
  final bool hasTadaburCrown;

  const _BoardEvalData({
    this.totalMistakes = 0,
    this.readCount = 0,
    this.recitationCount = 0,
    this.vocalReadCount = 0,
    this.silentReadCount = 0,
    this.tilaawahReadCount = 0,
    this.tilaawahVoiceCount = 0,
    this.status = BoardStatus.unread,
    this.severityCounts = const {'yellow': 0, 'blue': 0, 'brown': 0, 'red': 0},
    this.lastReadAt,
    this.masteryPercent = 100.0,
    this.hasTadaburCrown = false,
  });
}

/// Small colored chips showing mistake breakdown
class _SeverityChipsRow extends StatelessWidget {
  final Map<String, int> counts;
  final int totalMistakes;
  const _SeverityChipsRow({required this.counts, required this.totalMistakes});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final items = <Widget>[];
    void addChip(String key, Color color) {
      final count = counts[key] ?? 0;
      if (count > 0) {
        items.add(
          Container(
            margin: const EdgeInsets.only(left: 3),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withValues(alpha: 0.5), width: 1),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 10,
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        );
      }
    }

    addChip('red', p.danger);
    addChip('brown', p.brown);
    addChip('blue', p.info);
    addChip('yellow', p.yellow);

    if (items.isEmpty && totalMistakes > 0) {
      // Fallback for old data where severityCounts wasn't saved
      items.add(
        Container(
          margin: const EdgeInsets.only(left: 3),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: p.track,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border, width: 1),
          ),
          child: Text(
            '$totalMistakes أخطاء سابقة',
            style: TextStyle(
              fontSize: 10,
              color: p.mutedText,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
    }

    if (items.isEmpty) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: items);
  }
}
