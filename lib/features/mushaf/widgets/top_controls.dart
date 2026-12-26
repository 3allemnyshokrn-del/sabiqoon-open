import 'package:flutter/material.dart';
import '../../../core/enums/app_mode.dart';

class TopControls extends StatelessWidget {
  final AppMode mode;
  final String? activeRoutineTitle;
  final VoidCallback onModeTap;
  final VoidCallback? onQuickJumpTap;
  final TextEditingController? pageJumpController;
  final VoidCallback? onPageJump;
  final bool showAddExtraPage;
  final bool isCurrentPageExtra;
  final VoidCallback? onAddExtraPage;

  const TopControls({
    super.key,
    required this.mode,
    this.activeRoutineTitle,
    required this.onModeTap,
    this.onQuickJumpTap,
    this.pageJumpController,
    this.onPageJump,
    this.showAddExtraPage = false,
    this.isCurrentPageExtra = false,
    this.onAddExtraPage,
  });

  String get _activeIcon {
    if (activeRoutineTitle != null) {
      if (activeRoutineTitle!.contains('تدبر')) return '🤍';
      if (activeRoutineTitle!.contains('الكهف') ||
          activeRoutineTitle!.contains('نور الجمعة')) {
        return '🌿';
      }
      if (activeRoutineTitle!.contains('منجيات') ||
          activeRoutineTitle!.contains('السجدة') ||
          activeRoutineTitle!.contains('الملك')) {
        return '🌙';
      }
    }
    return mode.icon;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // زر "ماذا تنوي" (اختيار وضع القراءة / الحفظ)
          GestureDetector(
            onTap: onModeTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Colors.teal.shade300.withValues(alpha: 0.5),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_activeIcon, style: const TextStyle(fontSize: 14)),
                  const SizedBox(width: 6),
                  // The parent scales this row to fit; a long routine title must
                  // shorten instead of shrinking every other control.
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Text(
                      activeRoutineTitle ?? mode.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.teal.shade200,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.arrow_drop_down,
                    color: Colors.teal.shade200,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),

          // زر "انتقال" الصغير في نفس المستوى
          if (onQuickJumpTap != null)
            GestureDetector(
              onTap: onQuickJumpTap,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.teal.shade300.withValues(alpha: 0.5),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.near_me_outlined,
                      semanticLabel: 'انتقال',
                      color: Colors.teal.shade200,
                      size: 15,
                    ),
                    // Icon only beside the add button on a phone: the row is
                    // scaled to fit, and three labels would make it too small.
                    if (!showAddExtraPage ||
                        MediaQuery.sizeOf(context).width >= 600) ...[
                      const SizedBox(width: 4),
                      Text(
                        'انتقال',
                        style: TextStyle(
                          color: Colors.teal.shade200,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else if (mode == AppMode.freeReading && pageJumpController != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Colors.teal.shade300.withValues(alpha: 0.5),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '📄 انتقل الى الصفحة رقم',
                    style: TextStyle(
                      color: Colors.teal.shade200,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 42,
                    child: TextField(
                      controller: pageJumpController,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => onPageJump?.call(),
                      onTapOutside: (_) {
                        if (pageJumpController?.text.trim().isNotEmpty ??
                            false) {
                          onPageJump?.call();
                        }
                      },
                      textAlign: TextAlign.center,
                      decoration: InputDecoration(
                        hintText: '...',
                        hintStyle: const TextStyle(
                          color: Colors.white38,
                          fontSize: 11,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.1),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        isDense: true,
                      ),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      maxLength: 3,
                      buildCounter:
                          (
                            _, {
                            required int currentLength,
                            required bool isFocused,
                            required int? maxLength,
                          }) => null,
                    ),
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: onPageJump,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.arrow_forward_ios,
                        color: Colors.teal.shade200,
                        size: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          if (showAddExtraPage && mode == AppMode.planMemorization)
            ActionChip(
              label: Text(
                isCurrentPageExtra ? 'أُضيفت للتسميع' : 'أضف للتسميع',
                style: TextStyle(
                  color: isCurrentPageExtra
                      ? Colors.green.shade900
                      : Colors.deepPurple.shade900,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: isCurrentPageExtra ? null : onAddExtraPage,
              backgroundColor: Colors.deepPurple.shade50,
              disabledColor: Colors.green.shade50,
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}
