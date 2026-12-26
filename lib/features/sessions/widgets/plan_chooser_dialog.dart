import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';
import 'local_schedule_location_dialog.dart';
import '../../../core/models/user_routine_plan.dart';
import '../../../providers/study_plan_provider.dart';
import '../../../providers/user_routines_provider.dart';
import '../study_plan_setup_screen.dart';

class PlanChooserDialog extends StatelessWidget {
  const PlanChooserDialog({super.key});

  static void show(BuildContext context) {
    showDialog(context: context, builder: (ctx) => const AppThemed(child: PlanChooserDialog()));
  }

  @override
  Widget build(BuildContext context) {
    final studyPlanProvider = context.watch<StudyPlanProvider>();
    final routinesProvider = context.watch<UserRoutinesProvider>();

    final hasHifz = studyPlanProvider.currentPlan != null;
    final hasTilawa = studyPlanProvider.readingPlan != null;

    final kahfRoutine = routinesProvider.getRoutine('friday_kahf');
    final mulkRoutine = routinesProvider.getRoutine('night_mulk');

    Future<void> toggleTimedRoutine(String id, bool enabled) async {
      if (enabled && !routinesProvider.hasSolarLocation) {
        final configured = await LocalScheduleLocationDialog.ensureConfigured(
          context,
        );
        if (!context.mounted || !configured) return;
      }
      await routinesProvider.toggleRoutine(id, enabled);
    }

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        width: 600,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context),
            Divider(color: AppPalette.of(context).border, height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSectionTitle(context,
                      title: 'الأوراد والخطط الدورية الذكية',
                      subtitle:
                          'تتكرر آلياً وتفتح لك وقت موعدها في قائمة "ماذا تنوي"',
                      icon: Icons.autorenew,
                      iconColor: AppPalette.of(context).accent,
                    ),
                    const SizedBox(height: 10),

                    // 1. سورة الكهف كل جمعة
                    _buildRoutineCard(
                      context: context,
                      title: '🌿 نور الجمعة (سورة الكهف)',
                      desc:
                          'تفتح من بعد غروب الخميس بنصف ساعة إلى غروب الجمعة حسب موقعك ووقت جهازك.',
                      badgeText:
                          routinesProvider.isRoutineCurrentlyActive(
                            kahfRoutine ??
                                UserRoutinePlan.defaultPresets().first,
                          )
                          ? 'موعدها اليوم 🌿'
                          : routinesProvider.hasSolarLocation
                          ? 'كل أسبوع'
                          : 'يلزم تحديد الموقع',
                      badgeColor:
                          routinesProvider.isRoutineCurrentlyActive(
                            kahfRoutine ??
                                UserRoutinePlan.defaultPresets().first,
                          )
                          ? AppPalette.of(context).success
                          : AppPalette.of(context).accent,
                      isEnabled: kahfRoutine?.isEnabled ?? false,
                      onToggle: (val) {
                        toggleTimedRoutine('friday_kahf', val);
                      },
                      onSetLocation: () {
                        LocalScheduleLocationDialog.showPicker(context);
                      },
                    ),

                    const SizedBox(height: 10),

                    // 2. منجيات الليل (السجدة والملك)
                    _buildRoutineCard(
                      context: context,
                      title: '🌙 منجيات الليل (السجدة والملك)',
                      desc:
                          'يفتح من غروب الشمس إلى فجر اليوم التالي حسب موقعك ووقت جهازك.',
                      badgeText:
                          routinesProvider.isRoutineCurrentlyActive(
                            mulkRoutine ?? UserRoutinePlan.defaultPresets()[1],
                          )
                          ? 'وقتها الآن 🌙'
                          : routinesProvider.hasSolarLocation
                          ? 'كل ليلة'
                          : 'يلزم تحديد الموقع',
                      badgeColor:
                          routinesProvider.isRoutineCurrentlyActive(
                            mulkRoutine ?? UserRoutinePlan.defaultPresets()[1],
                          )
                          ? AppPalette.of(context).violet
                          : AppPalette.of(context).mutedText,
                      isEnabled: mulkRoutine?.isEnabled ?? false,
                      onToggle: (val) {
                        toggleTimedRoutine('night_mulk', val);
                      },
                      onSetLocation: () {
                        LocalScheduleLocationDialog.showPicker(context);
                      },
                    ),

                    const SizedBox(height: 24),
                    Divider(color: AppPalette.of(context).border),
                    const SizedBox(height: 12),

                    _buildSectionTitle(context,
                      title: 'الخطط العامة القائمة (المصحف كاملاً أو أجزاء)',
                      subtitle: 'تعديل أو إعداد خطط الحفظ والتلاوة الرئيسية',
                      icon: Icons.tune,
                      iconColor: AppPalette.of(context).yellow,
                    ),
                    const SizedBox(height: 10),

                    // 4. تعديل / إعداد خطة الحفظ
                    _buildGeneralPlanCard(
                      context: context,
                      icon: Icons.book,
                      iconColor: AppPalette.of(context).accent,
                      title: hasHifz
                          ? 'تعديل خطة الحفظ'
                          : 'إعداد خطة حفظ جديدة',
                      statusDesc: hasHifz
                          ? 'لديك خطة حفظ نشطة ومجدولة للمقرر'
                          : 'لم تقم بإعداد خطة حفظ بعد',
                      buttonLabel: hasHifz ? 'تعديل الخطة' : 'إعداد الآن',
                      onPressed: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const StudyPlanSetupScreen(
                              planType: 'memorization',
                            ),
                          ),
                        );
                      },
                    ),

                    const SizedBox(height: 10),

                    // 5. تعديل / إعداد خطة التلاوة
                    _buildGeneralPlanCard(
                      context: context,
                      icon: Icons.menu_book,
                      iconColor: AppPalette.of(context).warning,
                      title: hasTilawa
                          ? 'تعديل خطة التلاوة'
                          : 'إعداد خطة تلاوة جديدة',
                      statusDesc: hasTilawa
                          ? 'لديك خطة تلاوة نشطة ومجدولة لورد القراءة'
                          : 'لم تقم بإعداد خطة تلاوة بعد',
                      buttonLabel: hasTilawa ? 'تعديل الخطة' : 'إعداد الآن',
                      onPressed: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                const StudyPlanSetupScreen(planType: 'reading'),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            Divider(color: AppPalette.of(context).border, height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppPalette.of(context).accent,
                      foregroundColor: AppPalette.of(context).onAccent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 10,
                      ),
                    ),
                    child: const Text(
                      'تم',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.playlist_add_check,
              color: palette.accent,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'الخطط والأوراد القرآنية',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: palette.text,
                    fontFamily: 'Cairo',
                  ),
                ),
                Text(
                  'اختر الأوراد التي ترغب بتفعيلها لتتكرر آلياً في مواعيدها',
                  style: TextStyle(fontSize: 11, color: palette.mutedText),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: palette.mutedText),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: iconColor, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppPalette.of(context).text,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRoutineCard({
    required BuildContext context,
    required String title,
    required String desc,
    required String badgeText,
    required Color badgeColor,
    required bool isEnabled,
    required ValueChanged<bool> onToggle,
    VoidCallback? onSetLocation,
  }) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.cardAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isEnabled
              ? palette.accent.withValues(alpha: 0.4)
              : palette.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    color: palette.onAccent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: isEnabled,
                activeThumbColor: palette.onAccent,
                onChanged: onToggle,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            desc,
            style: TextStyle(
              color: palette.mutedText,
              fontSize: 11,
              height: 1.4,
            ),
          ),
          if (isEnabled) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (onSetLocation != null)
                  TextButton.icon(
                    onPressed: onSetLocation,
                    icon: const Icon(Icons.location_on_outlined, size: 14),
                    label: Text(
                      context
                              .watch<UserRoutinesProvider>()
                              .solarLocation
                              ?.label ??
                          'تحديد الموقع',
                      style: const TextStyle(fontSize: 10),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: palette.accent,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  )
                else
                  Expanded(child: Row(
                    children: [
                      Icon(Icons.autorenew, color: palette.accent, size: 14),
                      const SizedBox(width: 6),
                      Flexible(child: Text(
                        'تكرار التفعيل آلياً: مفعّل 🔄',
                        style: TextStyle(
                          color: palette.accent,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      )),
                    ],
                  )),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGeneralPlanCard({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String statusDesc,
    required String buttonLabel,
    required VoidCallback onPressed,
  }) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.cardAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  statusDesc,
                  style: TextStyle(color: palette.mutedText, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: palette.accent),
              foregroundColor: palette.accent,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Text(
              buttonLabel,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
