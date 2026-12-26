import '../../../providers/theme_provider.dart';
import '../../../core/theme/app_palette.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';
import '../../../providers/reading_preferences_provider.dart';

class AppSettingsDialog extends StatelessWidget {
  const AppSettingsDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (_) => const AppThemed(child: AppSettingsDialog()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Dialog(
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: p.accent.withValues(alpha: 0.3)),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 650),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context),
            Divider(color: p.border, height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildAppearance(context),
                    const SizedBox(height: 16),
                    _buildTrackingSection(context),
                  ],
                ),
              ),
            ),
            Divider(color: p.border, height: 1),
            _buildFooter(context),
          ],
        ),
      ),
    );
  }

  Widget _buildAppearance(BuildContext context) {
    final provider = context.watch<ThemeProvider?>();
    if (provider == null) return const SizedBox.shrink();
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('المظهر', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Material(
          color: p.cardAlt,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final mode in [ThemeMode.light, ThemeMode.dark, ThemeMode.system])
                  Expanded(
                    child: Semantics(
                      selected: provider.mode == mode,
                      button: true,
                      child: Ink(
                        color: provider.mode == mode ? p.accent : p.cardAlt,
                        child: InkWell(
                          onTap: () => provider.setMode(mode),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Center(
                              child: Text(
                                switch (mode) {
                                  ThemeMode.light => 'فاتح',
                                  ThemeMode.dark => 'داكن',
                                  ThemeMode.system => 'حسب الجهاز',
                                },
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, color: provider.mode == mode ? p.onAccent : p.text),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: p.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.settings, color: p.accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'إعدادات التطبيق',
                  style: TextStyle(
                    color: p.text,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Tajawal',
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'تخصيص تجربة القراءة والتتبع حسب رغبتك',
                  style: TextStyle(
                    color: p.mutedText,
                    fontSize: 12,
                    fontFamily: 'Tajawal',
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.close, color: p.mutedText),
            tooltip: 'إغلاق',
          ),
        ],
      ),
    );
  }

  Widget _buildTrackingSection(BuildContext context) {
    final p = AppPalette.of(context);
    final prefs = context.watch<ReadingPreferencesProvider>();

    final content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.touch_app, color: p.yellow, size: 20),
              const SizedBox(width: 8),
              Text(
                'إعدادات التتبع والقراءة',
                style: TextStyle(
                  color: p.text,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Tajawal',
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'المصحف',
                  style: TextStyle(color: p.accent, fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 1. مفتاح إظهار / إخفاء يد السحب
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'إظهار يد السحب التتبعية',
              style: TextStyle(
                color: p.text,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                fontFamily: 'Tajawal',
              ),
            ),
            subtitle: Text(
              prefs.showDragHandle
                  ? 'المقبض ظاهر على يمين الصفحة'
                  : 'مخفية: التتبع يبدأ تلقائياً بمجرد لمس الشاشة في النصف الأيمن',
              style: TextStyle(
                color: prefs.showDragHandle ? p.mutedText : p.accent,
                fontSize: 12,
                fontFamily: 'Tajawal',
              ),
            ),
            value: prefs.showDragHandle,
            onChanged: (val) => prefs.setShowDragHandle(val),
          ),

          Divider(color: p.track, height: 24),

          // 2. شريط شفافية المقبض ومؤشر السحب
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'شفافية مقبض ومؤشر السحب',
                style: TextStyle(
                  color: p.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'Tajawal',
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: p.track,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${(prefs.handleOpacity * 100).toInt()}%',
                  style: TextStyle(
                    color: p.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: p.accent,
              inactiveTrackColor: p.border,
              thumbColor: p.accent,
              overlayColor: p.accent.withValues(alpha: 0.2),
              trackHeight: 4,
            ),
            child: Slider(
              value: prefs.handleOpacity,
              min: 0.2,
              max: 1.0,
              divisions: 8,
              onChanged: (val) => prefs.setHandleOpacity(val),
            ),
          ),

          Divider(color: p.track, height: 24),

          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'سمك خط مؤشر السحب',
                style: TextStyle(
                  color: p.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'Tajawal',
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: p.track,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${(prefs.trackingLineThickness * 100).round()}%',
                  style: TextStyle(
                    color: p.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: p.accent,
              inactiveTrackColor: p.border,
              thumbColor: p.accent,
              overlayColor: p.accent.withValues(alpha: 0.2),
              trackHeight: 4,
            ),
            child: Slider(
              value: prefs.trackingLineThickness,
              min: 0.0,
              max: 1.0,
              divisions: 20,
              onChanged: prefs.setTrackingLineThickness,
            ),
          ),

          Divider(color: p.track, height: 24),

          // 3. اختيار لون مؤشر التتبع
          Text(
            'لون مؤشر التتبع المفضل:',
            style: TextStyle(
              color: p.text,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              fontFamily: 'Tajawal',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _buildColorOption(
                context: context,
                id: 'emerald',
                title: 'زمردي 🟢',
                color: const Color(0xFF00E676),
                isSelected: prefs.trackingColor == 'emerald',
                onTap: () => prefs.setTrackingColor('emerald'),
              ),
              const SizedBox(width: 8),
              _buildColorOption(
                context: context,
                id: 'golden',
                title: 'ذهبي 🟡',
                color: const Color(0xFFFFD54F),
                isSelected: prefs.trackingColor == 'golden',
                onTap: () => prefs.setTrackingColor('golden'),
              ),
              const SizedBox(width: 8),
              _buildColorOption(
                context: context,
                id: 'cyan',
                title: 'سماوي 🔵',
                color: const Color(0xFF26C6DA),
                isSelected: prefs.trackingColor == 'cyan',
                onTap: () => prefs.setTrackingColor('cyan'),
              ),
            ],
          ),

          Divider(color: p.track, height: 24),

          Text(
            'التاريخ الهجري',
            style: TextStyle(color: p.text, fontSize: 14, fontFamily: 'Tajawal'),
          ),
          Text(
            switch (prefs.hijriBannerMode) {
              HijriBannerMode.cycle => 'يظهر لمدة ٥ ثوانٍ كل ٢٠ ثانية',
              HijriBannerMode.fixed => 'يظل ظاهرًا أعلى الشاشة',
              HijriBannerMode.hidden => 'مخفي من كل الشاشات',
            },
            style: TextStyle(
              color: p.mutedText,
              fontSize: 12,
              fontFamily: 'Tajawal',
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final mode in HijriBannerMode.values)
                ChoiceChip(
                  label: Text(switch (mode) {
                    HijriBannerMode.cycle => 'إظهار',
                    HijriBannerMode.fixed => 'ظهور ثابت',
                    HijriBannerMode.hidden => 'إخفاء',
                  }),
                  selected: prefs.hijriBannerMode == mode,
                  onSelected: (_) => prefs.setHijriBannerMode(mode),
                ),
            ],
          ),

          Divider(color: p.track, height: 24),

          Text(
            'أدوات شاشة المصحف',
            style: TextStyle(color: p.text, fontSize: 14, fontFamily: 'Tajawal'),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final all in [true, false])
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: p.accent),
                  onPressed: () => prefs.setTools(all: all),
                  child: Text(all ? 'إظهار الكل' : 'الأساسي فقط'),
                ),
            ],
          ),
          for (final tool in MushafTool.values)
            SwitchListTile(
              key: ValueKey(tool),
              contentPadding: EdgeInsets.zero,
              title: Text(
                tool.label,
                style: TextStyle(color: p.text, fontSize: 14, fontFamily: 'Tajawal'),
              ),
              value: prefs.showsTool(tool, MediaQuery.sizeOf(context).width),
              onChanged: (value) => prefs.setTool(tool, value),
            ),
          Divider(color: p.track, height: 24),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'توسيع المصحف وإخفاء الهوامش الجانبية',
              style: TextStyle(
                color: p.text,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                fontFamily: 'Tajawal',
              ),
            ),
            subtitle: Text(
              prefs.expandFullScreenMushaf
                  ? 'تكبير الصفحة عند توفر مساحة كافية'
                  : 'معطل: إظهار كامل الإطار الزخرفي بدون قص',
              style: TextStyle(
                color: prefs.expandFullScreenMushaf ? p.accent : p.mutedText,
                fontSize: 12,
                fontFamily: 'Tajawal',
              ),
            ),
            value: prefs.expandFullScreenMushaf,
            onChanged: (val) => prefs.setExpandFullScreenMushaf(val),
          ),
        ],
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.cardAlt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      child: Material(type: MaterialType.transparency, child: content),
    );
  }

  Widget _buildColorOption({
    required BuildContext context,
    required String id,
    required String title,
    required Color color,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final p = AppPalette.of(context);
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? color.withValues(alpha: 0.2)
                : p.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? color : p.border,
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            children: [
              Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  boxShadow: isSelected
                      ? [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 6)]
                      : null,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                style: TextStyle(
                  color: isSelected ? p.text : p.mutedText,
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  fontFamily: 'Tajawal',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text(
              'تم الحفظ',
              style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Tajawal'),
            ),
          ),
        ],
      ),
    );
  }
}
