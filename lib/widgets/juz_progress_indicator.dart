import 'package:flutter/material.dart';
import '../core/theme/app_palette.dart';
import '../core/models/part_info.dart'; // Depending on where PartStatus is

class JuzProgressIndicator extends StatelessWidget {
  final int partNumber;
  final double progressPercent;
  final double inProgressPercent;
  final PartStatus status;

  const JuzProgressIndicator({
    super.key,
    required this.partNumber,
    required this.progressPercent,
    required this.inProgressPercent,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    if (status == PartStatus.notReady) {
      return CircleAvatar(
        backgroundColor: AppPalette.of(context).accent,
        child: Text('$partNumber', style: TextStyle(color: AppPalette.of(context).onAccent)),
      );
    }

    final isCompleted = progressPercent >= 1.0;

    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1.0),
            duration: const Duration(milliseconds: 1200),
            curve: Curves.easeOutCubic,
            builder: (context, animValue, child) {
              return CustomPaint(
                size: const Size(48, 48),
                painter: _JuzProgressPainter(
                  palette: AppPalette.of(context),
                  progressPercent: progressPercent * animValue,
                  inProgressPercent: inProgressPercent * animValue,
                  isCompleted: isCompleted,
                ),
              );
            },
          ),
          Center(
            child: DecoratedBox(
              decoration: BoxDecoration(color: AppPalette.of(context).accent, shape: BoxShape.circle),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Text(
                    '$partNumber',
                    style: TextStyle(
                      color: AppPalette.of(context).onAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
              ),
            ),
          ),
          if (isCompleted)
            Positioned(
              top: -2,
              right: -2,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: AppPalette.of(context).yellow,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.emoji_events, size: 10, color: AppPalette.of(context).onAccent),
              ),
            ),
        ],
      ),
    );
  }
}

class _JuzProgressPainter extends CustomPainter {
  final AppPalette palette;
  final double progressPercent;
  final double inProgressPercent;
  final bool isCompleted;

  _JuzProgressPainter({
    required this.palette,
    required this.progressPercent,
    required this.inProgressPercent,
    required this.isCompleted,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    final bgPaint = Paint()
      ..color = palette.accent
      ..style = PaintingStyle.fill;
    
    canvas.drawCircle(center, radius, bgPaint);

    final startAngle = -3.14159 / 2; // -90 degrees

    // In-progress slice (Silver)
    if (inProgressPercent > 0) {
      final sweepAngle = 2 * 3.14159 * (progressPercent + inProgressPercent);
      final silverPaint = Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFE0E0E0), Color(0xFF9E9E9E), Color(0xFFBDBDBD)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(Rect.fromCircle(center: center, radius: radius))
        ..style = PaintingStyle.fill;
        
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweepAngle,
        true, // fill center
        silverPaint,
      );
    }

    // Completed slice (Golden Metallic)
    if (progressPercent > 0) {
      final sweepAngle = 2 * 3.14159 * progressPercent;
      final goldPaint = Paint()
        ..shader = const SweepGradient(
          colors: [Color(0xFFFFDF00), Color(0xFFD4AF37), Color(0xFFB8860B), Color(0xFFFFDF00)],
          stops: [0.0, 0.4, 0.8, 1.0],
          transform: GradientRotation(-3.14159 / 2),
        ).createShader(Rect.fromCircle(center: center, radius: radius))
        ..style = PaintingStyle.fill;
      
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweepAngle,
        true, // fill center
        goldPaint,
      );
    }
    
    final borderPaint = Paint()
      ..color = palette.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(center, radius, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _JuzProgressPainter oldDelegate) {
    return oldDelegate.palette != palette ||
        oldDelegate.progressPercent != progressPercent ||
           oldDelegate.inProgressPercent != inProgressPercent ||
           oldDelegate.isCompleted != isCompleted;
  }
}
