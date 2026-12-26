import 'package:flutter/material.dart';

class PageFlipWidget extends StatelessWidget {
  final Widget child;
  final Animation<double> animation;
  final Alignment alignment;
  final double Function(double value) getAngle;
  final bool clip;
  final double? hideChildAboveValue;

  const PageFlipWidget({
    super.key,
    required this.child,
    required this.animation,
    this.alignment = Alignment.centerRight,
    this.getAngle = _defaultAngle,
    this.clip = false,
    this.hideChildAboveValue,
  });

  static double _defaultAngle(double value) => -value * 1.57;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final animValue = animation.value;
        final angle = getAngle(animValue);

        bool shouldHide = false;
        if (hideChildAboveValue != null && animValue >= hideChildAboveValue!) {
          shouldHide = true;
        }

        Widget content = shouldHide ? const SizedBox.shrink() : child;
        content = Transform(
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.001)
            ..rotateY(angle),
          alignment: alignment,
          child: content,
        );

        if (clip) {
          content = ClipRect(child: content);
        }

        return content;
      },
    );
  }
}
