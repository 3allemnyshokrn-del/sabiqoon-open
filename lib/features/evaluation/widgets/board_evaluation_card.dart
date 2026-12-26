import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/utils/mastery_calculator.dart';
import 'evaluation_summary.dart';

class BoardEvaluationCard extends StatelessWidget {
  final EvaluationSummary evaluation;
  final VoidCallback onTap;

  const BoardEvaluationCard({
    super.key,
    required this.evaluation,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    Color masteryColor = MasteryCalculator.getColor(evaluation.masteryPercent);
    String masteryLabel = MasteryCalculator.getLabel(evaluation.masteryPercent);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      evaluation.boardTitle,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: masteryColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      masteryLabel,
                      style: TextStyle(
                        color: palette.text,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: evaluation.masteryPercent / 100,
                backgroundColor: palette.track,
                valueColor: AlwaysStoppedAnimation<Color>(masteryColor),
                minHeight: 8,
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'الأخطاء: ${evaluation.totalMistakes}',
                    style: TextStyle(fontSize: 12, color: palette.mutedText),
                  ),
                  Text(
                    'تم علاجها: ${evaluation.healedMistakes}',
                    style: TextStyle(fontSize: 12, color: palette.mutedText),
                  ),
                  if (evaluation.nextReviewAt != null)
                    Text(
                      'المراجعة: ${_formatDate(evaluation.nextReviewAt!)}',
                      style: TextStyle(fontSize: 12, color: palette.mutedText),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.month}/${date.day}';
  }
}
