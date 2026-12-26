import 'package:flutter/material.dart';

/// Pulsing navigation arrow for full-screen Mushaf reading mode.
///
/// Features an asymmetric breathing animation: remains mostly faint (translucent)
/// so that underlying Quranic text in corner margins is easily readable,
/// while gently pulsing to remind the reader of the interactive tap target.
class PulsingNavArrow extends StatefulWidget {
  /// Whether this arrow points to the Next page (left in RTL Mushaf layout)
  /// or Previous page (right in RTL Mushaf layout).
  final bool isLeft;
  final String label;
  final VoidCallback onTap;

  const PulsingNavArrow({
    super.key,
    required this.isLeft,
    required this.label,
    required this.onTap,
  });

  @override
  State<PulsingNavArrow> createState() => _PulsingNavArrowState();
}

class _PulsingNavArrowState extends State<PulsingNavArrow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacityAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat(reverse: true);

    // Asymmetric breathing animation:
    // Spends ~65% of the cycle at very low opacity (0.08 - 0.12) to ensure
    // any underlying Quran text is 100% readable, then gently lights up to ~0.72.
    _opacityAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.08, end: 0.12)
            .chain(CurveTween(curve: Curves.linear)),
        weight: 65,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.12, end: 0.72)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 35,
      ),
    ]).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _opacityAnim,
      builder: (context, child) {
        return Opacity(
          opacity: _opacityAnim.value,
          child: child,
        );
      },
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF0F171A).withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Colors.tealAccent.withValues(alpha: 0.4),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.isLeft) ...[
                  const Icon(
                    Icons.arrow_back_ios_rounded,
                    size: 13,
                    color: Colors.tealAccent,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    widget.label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Tajawal',
                    ),
                  ),
                ] else ...[
                  Text(
                    widget.label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Tajawal',
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 13,
                    color: Colors.tealAccent,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

