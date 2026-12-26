import 'package:flutter/material.dart';

extension ColorWithValues on Color {
  /// Minimal compatibility helper for the older `.withValues(alpha: x)` calls.
  /// If `alpha` is provided, returns color with the given opacity.
  /// Otherwise returns the original color.
  Color withValues({double? alpha}) {
    if (alpha != null) {
      return Color.fromRGBO(r.toInt(), g.toInt(), b.toInt(), alpha);
    }
    return this;
  }
}
