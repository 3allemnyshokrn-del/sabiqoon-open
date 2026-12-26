import 'package:flutter/widgets.dart';

/// Unified 3D page-flip animation controller.
/// Wraps [AnimationController] + [CurvedAnimation] so all flip logic
/// (forward, reset, dispose) lives in one place.
class FlipAnimation {
  late final AnimationController controller;
  late final Animation<double> animation;

  FlipAnimation({
    required TickerProvider vsync,
    Duration duration = const Duration(milliseconds: 700),
    Curve curve = Curves.easeInOut,
  }) {
    controller = AnimationController(vsync: vsync, duration: duration);
    animation = CurvedAnimation(parent: controller, curve: curve);
  }

  Future<void> forward() => controller.forward(from: 0.0);
  void reset() => controller.reset();
  bool get isAnimating => controller.isAnimating;
  void dispose() => controller.dispose();
}
