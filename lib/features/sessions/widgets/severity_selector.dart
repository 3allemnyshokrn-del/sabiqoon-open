import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';

class SeveritySelector extends StatelessWidget {
  final int selectedSeverity;
  final ValueChanged<int> onSeverityChanged;

  const SeveritySelector({
    super.key,
    required this.selectedSeverity,
    required this.onSeverityChanged,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Wrap(
        runSpacing: 6,
        alignment: WrapAlignment.spaceEvenly,
        children: [
          _buildSeverityButton(context, 0, 'ملاحظة', palette.yellow),
          _buildSeverityButton(context, 1, 'تحذير', palette.info),
          _buildSeverityButton(context, 2, 'خطير', palette.brown),
          _buildSeverityButton(context, 3, 'حرج', palette.danger),
        ],
      ),
    );
  }

  Widget _buildSeverityButton(BuildContext context, int severity, String label, Color color) {
    final isSelected = selectedSeverity == severity;
    return GestureDetector(
      onTap: () => onSeverityChanged(severity),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? color : color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? color : Colors.transparent,
            width: 2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.circle,
              size: 14,
              color: isSelected ? AppPalette.of(context).onAccent : color,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? AppPalette.of(context).onAccent : color,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
