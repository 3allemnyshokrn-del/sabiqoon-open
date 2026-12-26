// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../mushaf_practice_overlay.dart';

class _PracticeStrokePoint {
  final Offset position;
  final double pressure;
  final PointerDeviceKind kind;

  const _PracticeStrokePoint({
    required this.position,
    this.pressure = 1.0,
    this.kind = PointerDeviceKind.mouse,
  });
}

/// Keeps pointer updates local to the ink canvas.
///
/// The parent overlay must not rebuild for every pointer move: it also owns
/// the Mushaf text, mask, ruled lines, and toolbar. The painter listens to
/// this controller directly and repaints only its RepaintBoundary.
class _PracticeStrokeController extends ChangeNotifier {
  final List<List<_PracticeStrokePoint>> strokes =
      <List<_PracticeStrokePoint>>[];
  final List<_PracticeStrokePoint> activeStroke = <_PracticeStrokePoint>[];
  final ValueNotifier<int> completedStrokesRevision = ValueNotifier<int>(0);

  void startStroke(_PracticeStrokePoint point) {
    activeStroke
      ..clear()
      ..add(point);
    notifyListeners();
  }

  void addPoint(_PracticeStrokePoint point) {
    if (activeStroke.isEmpty) return;
    final previous = activeStroke.last;
    final movedEnough =
        (point.position - previous.position).distanceSquared >= 0.00000025;
    final pressureChanged = (point.pressure - previous.pressure).abs() >= 0.04;
    if (!movedEnough && !pressureChanged) return;
    activeStroke.add(point);
    notifyListeners();
  }

  void finishStroke() {
    if (activeStroke.length > 1) {
      strokes.add(List<_PracticeStrokePoint>.unmodifiable(activeStroke));
      completedStrokesRevision.value++;
    }
    activeStroke.clear();
    notifyListeners();
  }

  void cancelStroke() {
    activeStroke.clear();
    notifyListeners();
  }

  void eraseAlong({
    required Offset from,
    required Offset to,
    required Size pageSize,
    required double radius,
  }) {
    if (strokes.isEmpty || pageSize.isEmpty) return;

    // The visible nib is a few logical pixels wide, so include its half-width
    // in the eraser hit area to avoid leaving a thin edge behind.
    final effectiveRadius = radius + 2.5;
    final radiusSquared = effectiveRadius * effectiveRadius;
    final eraserStart = Offset(
      from.dx * pageSize.width,
      from.dy * pageSize.height,
    );
    final eraserEnd = Offset(to.dx * pageSize.width, to.dy * pageSize.height);
    final updatedStrokes = <List<_PracticeStrokePoint>>[];
    var changed = false;

    for (final stroke in strokes) {
      if (stroke.length == 1) {
        final point = _pointInPixels(stroke.first, pageSize);
        if (_distanceSquaredToSegment(point, eraserStart, eraserEnd) <=
            radiusSquared) {
          changed = true;
        } else {
          updatedStrokes.add(stroke);
        }
        continue;
      }

      final fragments = <List<_PracticeStrokePoint>>[];
      var fragment = <_PracticeStrokePoint>[];
      var strokeChanged = false;
      void finishFragment() {
        if (fragment.length > 1) {
          fragments.add(List<_PracticeStrokePoint>.unmodifiable(fragment));
        }
        fragment = <_PracticeStrokePoint>[];
      }

      for (var index = 0; index < stroke.length - 1; index++) {
        final start = stroke[index];
        final end = stroke[index + 1];
        final startInPixels = _pointInPixels(start, pageSize);
        final endInPixels = _pointInPixels(end, pageSize);
        final erased =
            _distanceSquaredBetweenSegments(
              startInPixels,
              endInPixels,
              eraserStart,
              eraserEnd,
            ) <=
            radiusSquared;

        if (erased) {
          changed = true;
          strokeChanged = true;
          if (fragment.isEmpty &&
              _distanceSquaredToSegment(startInPixels, eraserStart, eraserEnd) >
                  radiusSquared) {
            fragment.add(start);
          }
          finishFragment();
          if (_distanceSquaredToSegment(endInPixels, eraserStart, eraserEnd) >
              radiusSquared) {
            fragment.add(end);
          }
          continue;
        }

        if (fragment.isEmpty) {
          fragment.add(start);
        } else if (fragment.last.position != start.position) {
          fragment.add(start);
        }
        fragment.add(end);
      }

      finishFragment();
      if (strokeChanged) {
        updatedStrokes.addAll(fragments);
      } else {
        updatedStrokes.add(stroke);
      }
    }

    if (!changed) return;
    strokes
      ..clear()
      ..addAll(updatedStrokes);
    completedStrokesRevision.value++;
  }

  Offset _pointInPixels(_PracticeStrokePoint point, Size size) =>
      Offset(point.position.dx * size.width, point.position.dy * size.height);

  void clear() {
    if (strokes.isEmpty && activeStroke.isEmpty) return;
    final hadCompletedStrokes = strokes.isNotEmpty;
    strokes.clear();
    activeStroke.clear();
    if (hadCompletedStrokes) completedStrokesRevision.value++;
    notifyListeners();
  }

  @override
  void dispose() {
    completedStrokesRevision.dispose();
    super.dispose();
  }
}

double _distanceSquaredToSegment(Offset point, Offset start, Offset end) {
  final segment = end - start;
  final lengthSquared = segment.distanceSquared;
  if (lengthSquared == 0) return (point - start).distanceSquared;

  final projection =
      (((point - start).dx * segment.dx + (point - start).dy * segment.dy) /
              lengthSquared)
          .clamp(0.0, 1.0);
  final nearest = start + segment * projection;
  return (point - nearest).distanceSquared;
}

double _distanceSquaredBetweenSegments(
  Offset firstStart,
  Offset firstEnd,
  Offset secondStart,
  Offset secondEnd,
) {
  if (_segmentsIntersect(firstStart, firstEnd, secondStart, secondEnd)) {
    return 0;
  }
  return math.min(
    math.min(
      _distanceSquaredToSegment(firstStart, secondStart, secondEnd),
      _distanceSquaredToSegment(firstEnd, secondStart, secondEnd),
    ),
    math.min(
      _distanceSquaredToSegment(secondStart, firstStart, firstEnd),
      _distanceSquaredToSegment(secondEnd, firstStart, firstEnd),
    ),
  );
}

bool _segmentsIntersect(Offset a, Offset b, Offset c, Offset d) {
  const epsilon = 0.000001;
  double orientation(Offset p, Offset q, Offset r) =>
      (q.dx - p.dx) * (r.dy - p.dy) - (q.dy - p.dy) * (r.dx - p.dx);
  bool onSegment(Offset p, Offset q, Offset r) =>
      q.dx >= math.min(p.dx, r.dx) - epsilon &&
      q.dx <= math.max(p.dx, r.dx) + epsilon &&
      q.dy >= math.min(p.dy, r.dy) - epsilon &&
      q.dy <= math.max(p.dy, r.dy) + epsilon;

  final o1 = orientation(a, b, c);
  final o2 = orientation(a, b, d);
  final o3 = orientation(c, d, a);
  final o4 = orientation(c, d, b);
  if ((o1 > epsilon && o2 < -epsilon || o1 < -epsilon && o2 > epsilon) &&
      (o3 > epsilon && o4 < -epsilon || o3 < -epsilon && o4 > epsilon)) {
    return true;
  }
  return o1.abs() <= epsilon && onSegment(a, c, b) ||
      o2.abs() <= epsilon && onSegment(a, d, b) ||
      o3.abs() <= epsilon && onSegment(c, a, d) ||
      o4.abs() <= epsilon && onSegment(c, b, d);
}

class _PracticeStrokePainter extends CustomPainter {
  final _PracticeStrokeController controller;
  final bool completedStrokesOnly;

  _PracticeStrokePainter({
    required this.controller,
    required this.completedStrokesOnly,
  }) : super(
         repaint: completedStrokesOnly
             ? controller.completedStrokesRevision
             : controller,
       );

  // A fixed diagonal nib produces a broad-and-thin Arabic calligraphic stroke
  // without adding a smoothing delay. Pressure still changes its visual weight
  // when the platform exposes stylus pressure.
  static const double _nibAngle = -math.pi / 4;
  static final Offset _nibAxis = Offset(
    math.cos(_nibAngle),
    math.sin(_nibAngle),
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final paint = Paint()
      ..color = const Color(0xFFFFC107).withValues(alpha: 0.85)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    void drawStroke(List<_PracticeStrokePoint> stroke) {
      if (stroke.isEmpty) return;

      if (stroke.length == 1) {
        final point = stroke.first;
        final center = Offset(
          point.position.dx * size.width,
          point.position.dy * size.height,
        );
        final radius = 1.35 * point.pressure;
        canvas.drawOval(
          Rect.fromCenter(center: center, width: radius * 2.2, height: radius),
          paint..style = PaintingStyle.fill,
        );
        paint.style = PaintingStyle.stroke;
        return;
      }

      // Smooth touch/stylus input with quadratic midpoints, then apply the
      // same fixed chisel nib as mouse input. Drawing short segments keeps the
      // broad/thin contrast visible around Arabic curves without a laggy
      // outline-fill pass.
      final isTouchInput = stroke.any(
        (point) => point.kind != PointerDeviceKind.mouse,
      );
      final points = <_PracticeStrokePoint>[stroke.first];
      if (isTouchInput && stroke.length > 2) {
        for (var index = 1; index < stroke.length; index++) {
          final previous = stroke[index - 1];
          final current = stroke[index];
          final midpoint = Offset(
            (previous.position.dx + current.position.dx) / 2,
            (previous.position.dy + current.position.dy) / 2,
          );
          points.add(
            _PracticeStrokePoint(
              position: midpoint,
              pressure: (previous.pressure + current.pressure) / 2,
              kind: current.kind,
            ),
          );
        }
        points.add(stroke.last);
      } else {
        points.addAll(stroke.skip(1));
      }

      for (var index = 1; index < points.length; index++) {
        final previous = points[index - 1];
        final current = points[index];
        final start = Offset(
          previous.position.dx * size.width,
          previous.position.dy * size.height,
        );
        final end = Offset(
          current.position.dx * size.width,
          current.position.dy * size.height,
        );
        final delta = end - start;
        final length = delta.distance;
        if (length <= 0.01) continue;

        // The broad nib is fixed in screen space. Its projected width changes
        // with the direction of the stroke, which creates the chisel effect.
        final direction = delta / length;
        final broadness =
            (direction.dx * _nibAxis.dy - direction.dy * _nibAxis.dx).abs();
        final pressure = (previous.pressure + current.pressure) / 2;
        paint.strokeWidth = (1.8 + (3.8 * broadness)) * pressure;
        canvas.drawLine(start, end, paint);
      }
    }

    if (completedStrokesOnly) {
      for (final stroke in controller.strokes) {
        drawStroke(stroke);
      }
    } else {
      drawStroke(controller.activeStroke);
    }
  }

  @override
  bool shouldRepaint(covariant _PracticeStrokePainter oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.completedStrokesOnly != completedStrokesOnly;
}
