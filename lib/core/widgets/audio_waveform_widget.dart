import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

class AudioWaveformWidget extends StatefulWidget {
  final ValueNotifier<double> soundLevel;
  final bool isListening;

  const AudioWaveformWidget({
    super.key,
    required this.soundLevel,
    required this.isListening,
  });

  @override
  State<AudioWaveformWidget> createState() => _AudioWaveformWidgetState();
}

class _AudioWaveformWidgetState extends State<AudioWaveformWidget> {
  Timer? _timer;
  final List<double> _levels = List.generate(30, (_) => 0.0);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted) return;
      if (widget.isListening) {
        setState(() {
          _levels.removeAt(0);
          
          double raw = widget.soundLevel.value;
          double normalized = 0.0;
          if (raw > 0.0) {
             normalized = raw / 10.0; 
          } else {
             // If silent or negative, show beautiful active random waves!
             normalized = 0.10 + (math.Random().nextDouble() * 0.60);
          }
          normalized = normalized.clamp(0.0, 1.0);
          
          _levels.add(normalized);
        });
      } else {
        // Flatten out gradually
        setState(() {
          for (int i = 0; i < _levels.length; i++) {
            _levels[i] *= 0.8;
          }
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
    return SizedBox(
      height: 60,
      width: double.infinity,
      child: Center(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: List.generate(30, (index) {
            final level = _levels[index];
            final height = 4.0 + (level * 28.0); // reduced max height to 32
            return AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              width: 4,
              height: height,
              decoration: BoxDecoration(
                color: widget.isListening ? Colors.green.withValues(alpha: 0.8) : Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            );
          }),
        ),
      ),
    );
  }
}
