import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';
import '../../../core/models/user_routine_plan.dart';
import '../../../providers/user_routines_provider.dart';
import '../../../core/ui/app_notice.dart';

/// Helper to convert Arabic-Indic (٠-٩) and Persian (۰-۹) digits to ASCII standard digits (0-9)
String normalizeArabicDigits(String input) {
  const arabicDigits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  const persianDigits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  String result = input;
  for (int i = 0; i < 10; i++) {
    result = result.replaceAll(arabicDigits[i], i.toString());
    result = result.replaceAll(persianDigits[i], i.toString());
  }
  return result;
}

class TadabburRoutineSetupDialog extends StatefulWidget {
  final UserRoutinePlan routine;

  const TadabburRoutineSetupDialog({
    super.key,
    required this.routine,
  });

  static Future<void> show(BuildContext context, UserRoutinePlan routine) {
    return showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AppThemed(child: TadabburRoutineSetupDialog(routine: routine)),
    );
  }

  @override
  State<TadabburRoutineSetupDialog> createState() =>
      _TadabburRoutineSetupDialogState();
}

class _TadabburRoutineSetupDialogState
    extends State<TadabburRoutineSetupDialog> {
  late int _startPage;
  late int _endPage;
  late int _dailyPages;
  late int _currentPage;
  late List<int> _activeDays;
  late bool _autoRecurring;

  final TextEditingController _startPageController = TextEditingController();
  final TextEditingController _endPageController = TextEditingController();
  final TextEditingController _currentPageController = TextEditingController();
  final TextEditingController _dailyPagesController = TextEditingController();

  static const Map<int, String> _dayLabels = {
    DateTime.saturday: 'السبت',
    DateTime.sunday: 'الأحد',
    DateTime.monday: 'الإثنين',
    DateTime.tuesday: 'الثلاثاء',
    DateTime.wednesday: 'الأربعاء',
    DateTime.thursday: 'الخميس',
    DateTime.friday: 'الجمعة',
  };

  @override
  void initState() {
    super.initState();
    _startPage = widget.routine.startPage;
    _endPage = widget.routine.endPage;
    _dailyPages = widget.routine.dailyPages;
    _currentPage = widget.routine.currentPage;
    _activeDays = List<int>.from(widget.routine.activeDays);
    _autoRecurring = widget.routine.autoRecurring;

    _startPageController.text = _startPage.toString();
    _endPageController.text = _endPage.toString();
    _currentPageController.text = _currentPage.toString();
    _dailyPagesController.text = _dailyPages.toString();
  }

  @override
  void dispose() {
    _startPageController.dispose();
    _endPageController.dispose();
    _currentPageController.dispose();
    _dailyPagesController.dispose();
    super.dispose();
  }

  void _applyPresetRange(int start, int end) {
    setState(() {
      _startPage = start;
      _endPage = end;
      _currentPage = start;
      _startPageController.text = start.toString();
      _endPageController.text = end.toString();
      _currentPageController.text = start.toString();
    });
  }

  void _toggleDay(int day) {
    setState(() {
      if (_activeDays.contains(day)) {
        if (_activeDays.length > 1) {
          _activeDays.remove(day);
        }
      } else {
        _activeDays.add(day);
      }
    });
  }

  Future<void> _saveAndClose() async {
    final normStart = normalizeArabicDigits(_startPageController.text);
    final normEnd = normalizeArabicDigits(_endPageController.text);
    final normCurrent = normalizeArabicDigits(_currentPageController.text);
    final normDaily = normalizeArabicDigits(_dailyPagesController.text);

    final start = int.tryParse(normStart) ?? _startPage;
    final end = int.tryParse(normEnd) ?? _endPage;
    final current = int.tryParse(normCurrent) ?? _currentPage;
    final daily = int.tryParse(normDaily) ?? _dailyPages;

    final validStart = start.clamp(1, 604);
    final validEnd = end.clamp(validStart, 604);
    // A new start page, or a page left outside the range, starts the range over.
    // A current page the user typed with the new start is kept.
    final restarts =
        validStart != widget.routine.startPage &&
        current == widget.routine.currentPage;
    final validCurrent =
        restarts || current < validStart || current > validEnd
        ? validStart
        : current;
    final validDaily = daily.clamp(1, 604);

    final updated = widget.routine.copyWith(
      startPage: validStart,
      endPage: validEnd,
      dailyPages: validDaily,
      currentPage: validCurrent,
      activeDays: _activeDays,
      autoRecurring: _autoRecurring,
      isEnabled: true, // enable when saving setup
    );

    await context.read<UserRoutinesProvider>().saveRoutine(updated);

    if (mounted) {
      Navigator.of(context).pop();
      AppNotice.show(context,
        const SnackBar(
          content: Text('✨ تم حفظ وتفعيل إعدادات ورد التدبر بنجاح'),
        ),
      );
    }
  }

  Future<void> _stopPlan() async {
    await context.read<UserRoutinesProvider>().toggleRoutine(
      widget.routine.id,
      false,
    );
    if (mounted) {
      Navigator.of(context).pop();
      AppNotice.show(
        context,
        const SnackBar(content: Text('تم إيقاف خطة التدبر')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: palette.accent.withValues(alpha: 0.3)),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: palette.accent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.tune,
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
                          'تخصيص ورد التدبر اليومي',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: palette.text,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'حدد حدود الورد والمقدار اليومي وأيام التفعيل',
                          style: TextStyle(fontSize: 12, color: palette.mutedText),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, color: palette.mutedText),
                  ),
                ],
              ),
              Divider(color: palette.border, height: 24),

              Expanded(
                child: ListView(
                  children: [
                    // Quick Presets
                    Text(
                      'نطاق التدبر:',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ActionChip(
                          backgroundColor: _startPage == 1 && _endPage == 604
                              ? palette.track
                              : palette.cardAlt,
                          label: Text(
                            'المصحف كاملاً (1 - 604)',
                            style: TextStyle(fontSize: 12, color: palette.text),
                          ),
                          onPressed: () => _applyPresetRange(1, 604),
                        ),
                        ActionChip(
                          backgroundColor: _startPage == 518 && _endPage == 604
                              ? palette.track
                              : palette.cardAlt,
                          label: Text(
                            'المفصّل (ق إلى الناس 518 - 604)',
                            style: TextStyle(fontSize: 12, color: palette.text),
                          ),
                          onPressed: () => _applyPresetRange(518, 604),
                        ),
                        ActionChip(
                          backgroundColor: _startPage == 582 && _endPage == 604
                              ? palette.track
                              : palette.cardAlt,
                          label: Text(
                            'جزء عمّ (582 - 604)',
                            style: TextStyle(fontSize: 12, color: palette.text),
                          ),
                          onPressed: () => _applyPresetRange(582, 604),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Manual start / end inputs
                    Row(
                      children: [
                        Expanded(
                          child: _buildNumberField(
                            label: 'من صفحة',
                            controller: _startPageController,
                            onChanged: (val) {
                              final p = int.tryParse(val);
                              if (p != null) setState(() => _startPage = p);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildNumberField(
                            label: 'إلى صفحة',
                            controller: _endPageController,
                            onChanged: (val) {
                              final p = int.tryParse(val);
                              if (p != null) setState(() => _endPage = p);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Current page tracker
                    _buildNumberField(
                      label: 'الصفحة الحالية لليوم (بداية تدبرك الآن)',
                      controller: _currentPageController,
                      helperText: 'تتقدم هذه الصفحة تلقائياً مع تدبرك لصفحات الورد',
                      onChanged: (val) {
                        final p = int.tryParse(val);
                        if (p != null) setState(() => _currentPage = p);
                      },
                    ),
                    const SizedBox(height: 20),

                    // Daily quota (Responsive with numeric input and quick chips)
                    Text(
                      'المقدار اليومي (بالصفحات):',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        // Direct number input box
                        SizedBox(
                          width: 85,
                          child: TextField(
                            controller: _dailyPagesController,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.text,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                            onChanged: (val) {
                              final norm = normalizeArabicDigits(val);
                              if (norm != val) {
                                _dailyPagesController.value = TextEditingValue(
                                  text: norm,
                                  selection: TextSelection.collapsed(offset: norm.length),
                                );
                              }
                              final p = int.tryParse(norm);
                              if (p != null && p > 0) {
                                setState(() => _dailyPages = p);
                              }
                            },
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: palette.cardAlt,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide.none,
                              ),
                              hintText: '1',
                              hintStyle: TextStyle(color: palette.mutedText),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        // Quick number chips [1, 2, 4, 10]
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final quota in [1, 2, 4, 10])
                                ActionChip(
                                  label: Text(
                                    '$quota',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: palette.text,
                                    ),
                                  ),
                                  backgroundColor: _dailyPages == quota
                                      ? palette.track
                                      : palette.cardAlt,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    side: BorderSide(
                                      color: _dailyPages == quota ? palette.accent : Colors.transparent,
                                    ),
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _dailyPages = quota;
                                      _dailyPagesController.text = quota.toString();
                                    });
                                  },
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Days of week
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(child: Text(
                          'أيام التفعيل في الأسبوع:',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: palette.accent,
                          ),
                        )),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              if (_activeDays.length == 7) {
                                _activeDays = [DateTime.saturday];
                              } else {
                                _activeDays = [1, 2, 3, 4, 5, 6, 7];
                              }
                            });
                          },
                          child: Text(
                            _activeDays.length == 7 ? 'تخصيص' : 'كل الأيام',
                            style: TextStyle(
                              color: palette.accent,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final entry in _dayLabels.entries)
                          FilterChip(
                            label: Text(
                              entry.value,
                              style: TextStyle(
                                fontSize: 11,
                                color: _activeDays.contains(entry.key)
                                    ? palette.text
                                    : palette.mutedText,
                              ),
                            ),
                            selected: _activeDays.contains(entry.key),
                            selectedColor: palette.track,
                            backgroundColor: palette.cardAlt,
                            onSelected: (_) => _toggleDay(entry.key),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Auto Recurring toggle
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: palette.cardAlt,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.autorenew, color: palette.accent, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'تكرار التفعيل آلياً',
                                  style: TextStyle(
                                    color: palette.text,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  'يظل الورد متاحاً ويتجدد موقعه يومياً تلقائياً',
                                  style: TextStyle(color: palette.mutedText, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: _autoRecurring,
                            activeThumbColor: palette.onAccent,
                            onChanged: (val) => setState(() => _autoRecurring = val),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),
              // Action buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: palette.border),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text('إلغاء', style: TextStyle(color: palette.mutedText)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.accent,
                        foregroundColor: palette.onAccent,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _saveAndClose,
                      icon: const Icon(Icons.check_circle_outline, size: 20),
                      label: const Text(
                        'حفظ وتفعيل الورد',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.routine.isEnabled)
                TextButton(
                  onPressed: _stopPlan,
                  child: Text(
                    'إيقاف الخطة',
                    style: TextStyle(color: palette.danger, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNumberField({
    required String label,
    required TextEditingController controller,
    String? helperText,
    required ValueChanged<String> onChanged,
  }) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: palette.mutedText),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          style: TextStyle(color: palette.text, fontSize: 14),
          onChanged: (val) {
            final norm = normalizeArabicDigits(val);
            if (norm != val) {
              controller.value = TextEditingValue(
                text: norm,
                selection: TextSelection.collapsed(offset: norm.length),
              );
            }
            onChanged(norm);
          },
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: palette.cardAlt,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            helperText: helperText,
            helperStyle: TextStyle(color: palette.accent, fontSize: 10),
          ),
        ),
      ],
    );
  }
}
