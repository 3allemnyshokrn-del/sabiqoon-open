import 'package:flutter/material.dart';

class PageCurlButton extends StatelessWidget {
  final VoidCallback onTap;
  final bool
  isLeft; // true for bottom-left (Next Page), false for bottom-right (Previous Page)
  final String? label;
  final double size;

  const PageCurlButton({
    super.key,
    required this.onTap,
    this.isLeft = true,
    this.label,
    this.size = 50,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _PageCurlPainter(isLeft: isLeft),
          child: label == null
              ? null
              : Align(
                  alignment: Alignment(isLeft ? -0.28 : 0.28, 0.72),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: size * 0.08),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label!,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          color: Colors.blueGrey.shade900,
                          fontSize: (size * 0.22).clamp(9.0, 13.0),
                          fontWeight: FontWeight.w800,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _PageCurlPainter extends CustomPainter {
  final bool isLeft;

  _PageCurlPainter({required this.isLeft});

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    // Draw a subtle shadow behind the fold
    final shadowPath = Path();
    if (isLeft) {
      shadowPath.moveTo(0, h);
      shadowPath.lineTo(w, h);
      shadowPath.lineTo(0, 0);
    } else {
      shadowPath.moveTo(w, h);
      shadowPath.lineTo(0, h);
      shadowPath.lineTo(w, 0);
    }
    shadowPath.close();

    canvas.drawShadow(shadowPath, Colors.black, 4.0, false);

    // Create the folded paper effect using a linear gradient
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: isLeft ? Alignment.bottomLeft : Alignment.bottomRight,
        end: isLeft ? Alignment.topRight : Alignment.topLeft,
        colors: [Colors.white, Colors.grey.shade400],
        stops: const [0.2, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    // Draw the actual triangle for the fold
    final path = Path();
    if (isLeft) {
      path.moveTo(0, h); // Bottom-Left
      path.lineTo(w, h); // Bottom-Right
      path.lineTo(0, 0); // Top-Left
    } else {
      path.moveTo(w, h); // Bottom-Right
      path.lineTo(0, h); // Bottom-Left
      path.lineTo(w, 0); // Top-Right
    }
    path.close();

    canvas.drawPath(path, paint);

    // Optional: Draw a subtle border line to make it crisp
    final borderPaint = Paint()
      ..color = Colors.grey.shade500
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5;

    final borderPath = Path();
    if (isLeft) {
      borderPath.moveTo(0, 0);
      borderPath.lineTo(w, h);
    } else {
      borderPath.moveTo(w, 0);
      borderPath.lineTo(0, h);
    }
    canvas.drawPath(borderPath, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _PageCurlPainter oldDelegate) =>
      oldDelegate.isLeft != isLeft;
}
