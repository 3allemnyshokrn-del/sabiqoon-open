import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';

/// Shared by the browser and a specific competition, so browsing stays visible.
class CompetitionTypeTabs extends StatelessWidget
    implements PreferredSizeWidget {
  static const types = ['hifz', 'recitation', 'tadabbur', 'hadith'];
  static const labels = ['حفظ', 'تلاوة', 'تدبر', 'حديث'];

  final String selectedType;
  final ValueChanged<String> onSelected;

  const CompetitionTypeTabs({
    super.key,
    required this.selectedType,
    required this.onSelected,
  });

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context) => SizedBox(
    height: preferredSize.height,
    child: Row(
      children: List.generate(types.length, (index) {
        final selected = selectedType == types[index];
        return Expanded(
          child: Semantics(
            selected: selected,
            child: InkWell(
              key: ValueKey('competition-type-${types[index]}'),
              onTap: () => onSelected(types[index]),
              child: Container(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: selected ? AppPalette.of(context).accent : Colors.transparent,
                      width: 3,
                    ),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      labels[index],
                      style: TextStyle(
                        color: selected ? AppPalette.of(context).accent : AppPalette.of(context).mutedText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (index > 2)
                      Text(
                        'قريبًا',
                        style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 10),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    ),
  );
}
