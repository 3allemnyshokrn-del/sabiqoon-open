part of '../mushaf_practice_overlay.dart';

class _PracticeTextMetrics {
  final int lineCount;
  final double fontSize;
  final double lineHeight;
  final double lineSpacing;
  final double baselineOffset;
  final double topPadding;
  final double rightPadding;
  final double leftPadding;
  final double bottomPadding;
  final double contentWidth;
  final List<double> lineWidths;
  final TextScaler textScaler;

  const _PracticeTextMetrics({
    required this.lineCount,
    required this.fontSize,
    required this.lineHeight,
    required this.lineSpacing,
    required this.baselineOffset,
    required this.topPadding,
    required this.rightPadding,
    required this.leftPadding,
    required this.bottomPadding,
    required this.contentWidth,
    required this.lineWidths,
    required this.textScaler,
  });

  TextStyle get style => TextStyle(
    color: const Color(0xFFFFC107),
    fontSize: fontSize,
    height: lineHeight,
    fontFamily: 'Amiri',
    fontWeight: FontWeight.w600,
    shadows: const [Shadow(color: Colors.black87, blurRadius: 3)],
  );
}

class _PracticeRuledLinesPainter extends CustomPainter {
  final _PracticeTextMetrics metrics;

  const _PracticeRuledLinesPainter({required this.metrics});

  @override
  void paint(Canvas canvas, Size size) {
    final startX = metrics.leftPadding;
    final endX = size.width - metrics.rightPadding;
    final firstY = metrics.topPadding + metrics.baselineOffset;
    if (endX <= startX || metrics.lineSpacing <= 0) return;

    final paint = Paint()
      ..color = const Color(0xFFF4E7B8).withValues(alpha: 0.22)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;

    for (var index = 0; index < metrics.lineCount; index++) {
      final y = firstY + (index * metrics.lineSpacing);
      final width = index < metrics.lineWidths.length
          ? metrics.lineWidths[index]
          : endX - startX;
      if (width <= 0) continue;
      final lineStartX = (size.width - width) / 2;
      canvas.drawLine(
        Offset(lineStartX, y),
        Offset(lineStartX + width, y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PracticeRuledLinesPainter oldDelegate) =>
      oldDelegate.metrics.lineCount != metrics.lineCount ||
      oldDelegate.metrics.fontSize != metrics.fontSize ||
      oldDelegate.metrics.lineSpacing != metrics.lineSpacing ||
      oldDelegate.metrics.baselineOffset != metrics.baselineOffset ||
      oldDelegate.metrics.topPadding != metrics.topPadding ||
      oldDelegate.metrics.rightPadding != metrics.rightPadding ||
      oldDelegate.metrics.leftPadding != metrics.leftPadding ||
      oldDelegate.metrics.bottomPadding != metrics.bottomPadding ||
      oldDelegate.metrics.lineWidths != metrics.lineWidths;
}
