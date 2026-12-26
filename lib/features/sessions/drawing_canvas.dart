import 'package:flutter/material.dart';

class DrawingCanvas extends StatefulWidget {
  final Function(List<List<Map<String, double>>>) onDrawingComplete;
  final List<List<Map<String, double>>> previousDrawings;
  final Color drawingColor;
  final double brushSize;
  final double blurIntensity;

  const DrawingCanvas({
    super.key,
    required this.onDrawingComplete,
    this.previousDrawings = const [],
    this.drawingColor = Colors.red,
    this.brushSize = 6.0,
    this.blurIntensity = 10.0,
  });

  @override
  State<DrawingCanvas> createState() => _DrawingCanvasState();
}

class _DrawingCanvasState extends State<DrawingCanvas> {
  List<Map<String, double>> _currentPath = [];

  @override
  void initState() {
    super.initState();
  }

  /// Converts the freehand path into a clean, horizontal bounding box (2 points).
  /// This normalizes hand tremor and saves massive amounts of database space.
  List<Map<String, double>> _smoothPath(List<Map<String, double>> path) {
    if (path.isEmpty) return path;

    double minX = double.infinity;
    double maxX = double.negativeInfinity;
    double sumY = 0;

    for (var point in path) {
      if ((point['x'] ?? 0.0) < minX) minX = point['x'] ?? 0.0;
      if ((point['x'] ?? 0.0) > maxX) maxX = point['x'] ?? 0.0;
      sumY += point['y'] ?? 0.0;
    }

    double avgY = sumY / path.length;

    // Return exactly two points that define the horizontal bounds and average vertical center
    return [
      {'x': minX, 'y': avgY},
      {'x': maxX, 'y': avgY},
    ];
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onPanStart: (details) {
        final RenderBox renderBox = context.findRenderObject() as RenderBox;
        final position = renderBox.globalToLocal(details.globalPosition);
        setState(() {
          _currentPath = [
            {
              'x': position.dx / renderBox.size.width,
              'y': position.dy / renderBox.size.height,
            }
          ];
        });
      },
      onPanUpdate: (details) {
        final RenderBox renderBox = context.findRenderObject() as RenderBox;
        final position = renderBox.globalToLocal(details.globalPosition);
        setState(() {
          _currentPath.add({
            'x': position.dx / renderBox.size.width,
            'y': position.dy / renderBox.size.height,
          });
        });
      },
      onPanEnd: (details) {
        if (_currentPath.length > 1) {
          // Apply bounding box transformation before saving
          final smoothed = _smoothPath(List<Map<String, double>>.from(_currentPath));
          setState(() {
            _currentPath = [];
          });
          widget.onDrawingComplete([smoothed]);
        } else {
          setState(() {
            _currentPath = [];
          });
        }
      },
      child: CustomPaint(
        size: Size.infinite,
        painter: _DrawingPainter(
          currentPath: _currentPath,
          color: widget.drawingColor,
          previousDrawings: widget.previousDrawings,
          brushSize: widget.brushSize,
          blurIntensity: widget.blurIntensity,
        ),
      ),
    );
  }

  void clear() {
    setState(() {
      _currentPath = [];
    });
  }
}

class _DrawingPainter extends CustomPainter {
  final List<Map<String, double>> currentPath;
  final Color color;
  final List<List<Map<String, double>>> previousDrawings;
  final double brushSize;
  final double blurIntensity;

  _DrawingPainter({
    required this.currentPath,
    required this.color,
    this.previousDrawings = const [],
    this.brushSize = 6.0,
    this.blurIntensity = 10.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // We use BlendMode.multiply to create a true highlighter effect
    // where the black text underneath is never obscured.
    final paint = Paint()
      ..color = color.withValues(alpha: 0.35)
      ..blendMode = BlendMode.multiply
      ..style = PaintingStyle.fill;

    final previousPaint = Paint()
      ..color = color.withValues(alpha: 0.20)
      ..blendMode = BlendMode.multiply
      ..style = PaintingStyle.fill;

    void drawPathData(List<Map<String, double>> pathData, Paint p) {
      if (pathData.isEmpty) return;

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
      final rectHeight = brushSize * 3.5; // Enough height to cover a line of text

      final rect = Rect.fromLTRB(minX, avgY - rectHeight / 2, maxX, avgY + rectHeight / 2);
      
      // Draw as a rounded rectangle for a cleaner look
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)), p);
    }

    for (var pathData in previousDrawings) {
      drawPathData(pathData, previousPaint);
    }

    if (currentPath.isNotEmpty) {
      drawPathData(currentPath, paint);
    }
  }

  @override
  bool shouldRepaint(_DrawingPainter oldDelegate) => true;
}
