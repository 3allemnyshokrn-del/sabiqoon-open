import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/utils/pattern_matcher.dart';

class PatternSummaryWidget extends StatelessWidget {
  final PatternReport report;

  const PatternSummaryWidget({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.cardAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ملخص الأنماط',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _buildSummaryItem(
                icon: Icons.error_outline,
                label: 'إجمالي الأخطاء',
                value: '${report.totalMistakes}',
                color: palette.warning,
              ),
              const SizedBox(width: 16),
              _buildSummaryItem(
                icon: Icons.repeat,
                label: 'أنماط متكررة',
                value: '${report.recurringCount}',
                color: palette.danger,
              ),
              const SizedBox(width: 16),
              _buildSummaryItem(
                icon: Icons.group_work,
                label: 'مجموعات',
                value: '${report.clusters.length}',
                color: palette.info,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (report.clusters.isNotEmpty) ...[
            const Text(
              'أكثر المناطق تكراراً',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            ...report.clusters.take(3).map(
                  (cluster) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: _getSeverityColor(context, cluster.maxSeverity),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(
                          'منطقة (${cluster.centerX.toStringAsFixed(2)}, ${cluster.centerY.toStringAsFixed(2)}) - تكرر ${cluster.frequency} مرات',
                          style: const TextStyle(fontSize: 13),
                        )),
                      ],
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryItem({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: color.withValues(alpha: 0.8),
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Color _getSeverityColor(BuildContext context, int severity) {
    final palette = AppPalette.of(context);
    switch (severity) {
      case 0:
        return palette.yellow;
      case 1:
        return palette.warning;
      case 2:
        return palette.brown;
      case 3:
        return palette.danger;
      default:
        return palette.mutedText;
    }
  }
}
