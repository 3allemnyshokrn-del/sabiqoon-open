import 'package:flutter/material.dart';
import '../../../core/models/mistake.dart';

class HeatmapOverlay extends StatelessWidget {
  final List<Mistake> mistakes;
  final String currentBoardId; // For backwards compatibility
  final int currentBoardNumber; // Filter by board number (1, 2, 3...)
  final int currentPageNumber; // Filter mistakes by current page

  const HeatmapOverlay({
    super.key,
    this.mistakes = const [],
    this.currentBoardId = '',
    this.currentBoardNumber = 1,
    this.currentPageNumber = 1,
  });

  // Match the evaluation summary and the interactive canvas after healing.
  Color _getMarkCountColor(int markCount) {
    if (markCount >= 4) return const Color(0xFFF44336); // Red - 4+ times
    if (markCount == 3) return const Color(0xFF795548); // Brown - 3 times
    if (markCount == 2) return const Color(0xFF2196F3); // Blue - 2 times
    return const Color(0xFFFFEB3B); // Yellow - 1 time (first mark)
  }

  // Original stronger opacities for clear visibility
  double _getMarkCountOpacity(int markCount) {
    if (markCount >= 4) return 0.40;
    if (markCount == 3) return 0.35;
    if (markCount == 2) return 0.30;
    return 0.25;
  }

  @override
  Widget build(BuildContext context) {
    // We no longer filter by boardNumber or pageNumber here because:
    // 1. The `mistakes` list is already fetched from Firestore specifically for this `boardDocId`.
    // 2. Legacy mistakes might have missing or default page/board numbers, causing them to be hidden.
    // 3. Since most boards are single pages (or the mistakes exclusively belong to the active board),
    //    it is safe and correct to render all mistakes associated with this board document.

    if (mistakes.isEmpty) return const SizedBox.shrink();

    return CustomPaint(
      size: Size.infinite,
      painter: _HeatmapPainter(
        mistakes: mistakes,
        getColor: _getMarkCountColor,
        getOpacity: _getMarkCountOpacity,
      ),
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  final List<Mistake> mistakes;
  final Color Function(int) getColor;
  final double Function(int) getOpacity;

  _HeatmapPainter({
    required this.mistakes,
    required this.getColor,
    required this.getOpacity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const brushRadius = 12.0;

    for (var mistake in mistakes) {
      final markCount = mistake.severity + 1;
      // Use BlendMode.multiply for true highlighter transparency
      final paint = Paint()
        ..color = getColor(markCount).withValues(alpha: getOpacity(markCount))
        ..blendMode = BlendMode.multiply
        ..style = PaintingStyle.fill;

      for (var pathData in mistake.paths) {
        if (pathData.isEmpty) continue;

        double minX = double.infinity;
        double maxX = double.negativeInfinity;
        double sumY = 0;

        for (var point in pathData) {
          final x = (point['x'] ?? 0.0) * size.width;
          final y = (point['y'] ?? 0.0) * size.height;
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          sumY += y;
        }

        final avgY = sumY / pathData.length;
        final rectHeight = brushRadius * 1.6; // Reduced height to avoid overlapping lines

        final rect = Rect.fromLTRB(minX, avgY - rectHeight / 2, maxX, avgY + rectHeight / 2);
        
        // Draw as a rounded rectangle
        canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapPainter oldDelegate) => true;
}
