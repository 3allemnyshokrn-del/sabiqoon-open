import 'package:flutter/material.dart';

class PulsingWrapper extends StatefulWidget {
  final Widget child;
  final bool isPulsing;
  final double scaleEnd;
  final double opacityBegin;
  final Duration duration;

  const PulsingWrapper({
    super.key,
    required this.child,
    required this.isPulsing,
    this.scaleEnd = 1.01,
    this.opacityBegin = 0.85,
    this.duration = const Duration(milliseconds: 1500),
  });

  @override
  State<PulsingWrapper> createState() => _PulsingWrapperState();
}

class _PulsingWrapperState extends State<PulsingWrapper> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _setupAnimations();

    if (widget.isPulsing) {
      _controller.repeat(reverse: true);
    }
  }

  void _setupAnimations() {
    _scaleAnimation = Tween<double>(begin: 1.0, end: widget.scaleEnd).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    _fadeAnimation = Tween<double>(begin: widget.opacityBegin, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void didUpdateWidget(covariant PulsingWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    
    if (widget.duration != oldWidget.duration || 
        widget.scaleEnd != oldWidget.scaleEnd || 
        widget.opacityBegin != oldWidget.opacityBegin) {
      _controller.duration = widget.duration;
      _setupAnimations();
    }

    if (widget.isPulsing != oldWidget.isPulsing) {
      if (widget.isPulsing) {
        _controller.repeat(reverse: true);
      } else {
        _controller.animateTo(0.0, duration: const Duration(milliseconds: 300));
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isPulsing) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.scale(
          scale: _scaleAnimation.value,
          child: Opacity(
            opacity: _fadeAnimation.value,
            child: widget.child,
          ),
        );
      },
    );
  }
}
