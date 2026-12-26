import 'package:flutter/material.dart';
import '../core/theme/app_palette.dart';
import '../core/models/part_info.dart';

class MasteryRow extends StatelessWidget {
  const MasteryRow({super.key, required this.part, required this.onTap});
  final PartInfo part;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final ready = part.status != PartStatus.notReady;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: ready ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'الجزء ${part.partId}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (part.status == PartStatus.completed) ...[
                    Icon(Icons.check_circle, color: p.accent, size: 18),
                    const SizedBox(width: 6),
                  ],
                  if (ready)
                    Text(
                      '${(part.progressPercent * 100).round()}٪',
                      style: TextStyle(color: p.accent),
                    ),
                ],
              ),
              Text(
                !ready
                    ? part.statusLabel
                    : part.completedBoards + part.inProgressBoards == 0
                    ? 'لم يبدأ بعد'
                    : 'أُنجز ${part.completedBoards} من ${part.boardCount} صفحة',
                style: TextStyle(color: p.mutedText, fontSize: 12),
              ),
              const SizedBox(height: 7),
              MasteryBar(part.progressPercent, pending: part.inProgressPercent),
            ],
          ),
        ),
      ),
    );
  }
}

class MasteryBar extends StatelessWidget {
  const MasteryBar(this.done, {super.key, this.pending = 0});
  final double done, pending;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Stack(
        children: [
          LinearProgressIndicator(
            value: (done + pending).clamp(0, 1),
            minHeight: 4,
            color: p.warning,
            backgroundColor: p.track,
          ),
          LinearProgressIndicator(
            value: done,
            minHeight: 4,
            color: p.accent,
            backgroundColor: Colors.transparent,
          ),
        ],
      ),
    );
  }
}
