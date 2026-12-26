import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';

class MasteryProgressRing extends StatelessWidget {
  final double masteryPercent;

  const MasteryProgressRing({super.key, required this.masteryPercent});

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    Color ringColor = _getColor(context, masteryPercent);

    return SizedBox(
      width: 100,
      height: 100,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 100,
            height: 100,
            child: CircularProgressIndicator(
              value: masteryPercent / 100,
              strokeWidth: 10,
              backgroundColor: palette.track,
              valueColor: AlwaysStoppedAnimation<Color>(ringColor),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${masteryPercent.toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: palette.text,
                ),
              ),
              Text(
                'إتقان',
                style: TextStyle(fontSize: 10, color: palette.mutedText),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Color _getColor(BuildContext context, double percent) {
    final palette = AppPalette.of(context);
    if (percent >= 80) return palette.success;
    if (percent >= 50) return palette.yellow;
    return palette.danger;
  }
}
