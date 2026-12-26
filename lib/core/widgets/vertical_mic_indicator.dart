import 'dart:async';
import 'package:flutter/material.dart';

class VerticalMicIndicatorWidget extends StatefulWidget {
  final ValueNotifier<double> soundLevel;
  final double height;
  final double width;
  final bool isListening;

  const VerticalMicIndicatorWidget({
    super.key,
    required this.soundLevel,
    this.height = 150,
    this.width = 10,
    this.isListening = true,
  });

  @override
  State<VerticalMicIndicatorWidget> createState() => _VerticalMicIndicatorWidgetState();
}

class _VerticalMicIndicatorWidgetState extends State<VerticalMicIndicatorWidget> {
  Timer? _timer;
  double _currentNormalized = 0.0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted) return;
      if (widget.isListening) {
        setState(() {
          _currentNormalized = (widget.soundLevel.value / 10.0).clamp(0.0, 1.0);
        });
      } else {
        // Flatten out gradually
        setState(() {
          _currentNormalized *= 0.5;
        });
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        height: widget.height,
        width: widget.width,
        decoration: BoxDecoration(
          color: const Color(0xFF162227).withValues(alpha: 0.85), // Solid background to hide margin pattern
          borderRadius: BorderRadius.circular(widget.width / 2),
          border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.4), width: 0.5),
        ),
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.antiAlias,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          height: widget.height * _currentNormalized,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.width / 2),
            // Green for background noise, Yellow for active voice
            gradient: const LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                Colors.greenAccent,
                Colors.yellowAccent,
              ],
              stops: [0.3, 0.8],
            ),
            boxShadow: [
              if (_currentNormalized > 0.05)
                BoxShadow(
                  color: Colors.yellowAccent.withValues(alpha: 0.4),
                  blurRadius: 4,
                  spreadRadius: 1,
                )
            ],
          ),
        ),
      ),
    );
  }
}
