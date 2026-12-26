import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'dart:math' as math;

class SessionSummaryData {
  final int totalMistakes;
  final int totalCritical;
  final Map<int, int> severityCounts;
  final int boardCount;
  final int sessionSeconds;
  final double percentage;
  final String gradeText;
  final String gradeMessage;
  final Color gradeColor;
  final String gradeIcon;

  SessionSummaryData({
    required this.totalMistakes,
    required this.totalCritical,
    required this.severityCounts,
    required this.boardCount,
    required this.sessionSeconds,
    required this.percentage,
    required this.gradeText,
    required this.gradeMessage,
    required this.gradeColor,
    required this.gradeIcon,
  });
}

class ColorBadge extends StatelessWidget {
  final Color color;
  final int count;
  final String label;

  const ColorBadge({super.key, required this.color, required this.count, required this.label});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: 0.10),
            border: Border.all(color: color, width: 2),
          ),
          child: Center(
            child: Text(
              count.toString(),
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 10, color: AppPalette.of(context).mutedText, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class SessionSummaryUtils {
  static const Map<int, int> _severityWeights = {0: 3, 1: 4, 2: 6, 3: 9};

  static double computePercentage(int boardCount, Map<int, int> counts) {
    final totalWeight = counts.entries.fold<int>(0, (acc, e) => acc + (e.value * (_severityWeights[e.key] ?? 0)));
    final damping = boardCount > 0 ? math.sqrt(boardCount.toDouble()) : 1.0;
    final deduction = totalWeight / damping;
    return (100.0 - deduction).clamp(0.0, 100.0);
  }

  static SessionSummaryData computeSessionSummary({
    required Map<int, int> severityCounts,
    required int boardCount,
    required int sessionSeconds,
  }) {
    final total = severityCounts.values.fold(0, (a, b) => a + b);
    final critical = severityCounts[3] ?? 0;
    final pct = computePercentage(boardCount, severityCounts);

    String gradeText, gradeMessage, gradeIcon;
    Color gradeColor;

    if (pct >= 95) {
      gradeText = 'ممتاز';     gradeMessage = 'تلاوة متقنة، بارك الله فيك!';
      gradeColor = Colors.green; gradeIcon = '🌟';
    } else if (pct >= 85) {
      gradeText = 'جيد جداً';   gradeMessage = 'أداء جيد، مع بعض الملاحظات!';
      gradeColor = Colors.teal;  gradeIcon = '👍';
    } else if (pct >= 70) {
      gradeText = 'جيد';       gradeMessage = 'تحتاج إلى مراجعة بعض المواضع';
      gradeColor = Colors.orange; gradeIcon = '⚠️';
    } else if (pct >= 50) {
      gradeText = 'تحتاج مراجعة'; gradeMessage = 'يبدو أنك تحتاج للمراجعة أكثر قليلاً';
      gradeColor = Colors.red.shade300; gradeIcon = '📚';
    } else {
      gradeText = 'إعادة حفظ';  gradeMessage = 'لا تيأس، قم بالمراجعة و أعد المحاولة';
      gradeColor = Colors.red;    gradeIcon = '🔄';
    }

    return SessionSummaryData(
      totalMistakes: total,
      totalCritical: critical,
      severityCounts: severityCounts,
      boardCount: boardCount,
      sessionSeconds: sessionSeconds,
      percentage: pct,
      gradeText: gradeText,
      gradeMessage: gradeMessage,
      gradeColor: gradeColor,
      gradeIcon: gradeIcon,
    );
  }

  static Widget buildSessionSummaryCard(SessionSummaryData data) =>
      Builder(builder: (context) => _summaryCard(context, data));

  static Widget _summaryCard(BuildContext context, SessionSummaryData data) {
    final palette = AppPalette.of(context);
    // Keep the summary model's original grade colours for existing consumers.
    final grade = switch (data.gradeColor) {
      Colors.green => palette.success,
      Colors.teal => palette.accent,
      Colors.orange => palette.warning,
      _ => palette.danger,
    };
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // --- Header ---
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            decoration: BoxDecoration(
              color: grade.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: grade.withValues(alpha: 0.3)),
            ),
            child: Column(
              children: [
                Text(data.gradeIcon, style: const TextStyle(fontSize: 48)),
                const SizedBox(height: 8),
                Text(data.gradeText, style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: grade)),
                const SizedBox(height: 4),
                Text(data.gradeMessage, style: TextStyle(fontSize: 13, color: grade)),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // --- نسبة الإتقان ---
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Text('نسبة الإتقان', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: palette.mutedText))),
              const SizedBox(width: 8),
              Text('${data.percentage.toStringAsFixed(1)}%', style: TextStyle(fontWeight: FontWeight.bold, color: grade)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: data.percentage / 100.0,
              minHeight: 12,
              backgroundColor: palette.track,
              valueColor: AlwaysStoppedAnimation<Color>(grade),
            ),
          ),
          const SizedBox(height: 24),

          // --- تفاصيل الأخطاء ---
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: palette.cardAlt,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.track),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.format_list_numbered, color: palette.mutedText, size: 20),
                    const SizedBox(width: 8),
                    Flexible(child: Text('إجمالي الأخطاء: ${data.totalMistakes}', style: TextStyle(fontWeight: FontWeight.bold, color: palette.text, fontSize: 16))),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                    runSpacing: 8,
                  alignment: WrapAlignment.spaceEvenly,
                  children: [
                    ColorBadge(color: palette.danger, count: data.severityCounts[3] ?? 0, label: 'خطأ جلي'),
                    ColorBadge(color: palette.warning, count: data.severityCounts[2] ?? 0, label: 'خطأ خفي'),
                    ColorBadge(color: palette.yellow, count: data.severityCounts[1] ?? 0, label: 'تنبيه'),
                    ColorBadge(color: palette.info, count: data.severityCounts[0] ?? 0, label: 'ملاحظة'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
