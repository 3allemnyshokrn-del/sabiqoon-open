// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../study_plan_setup_screen.dart';

/// One position of the plan.
extension _PlanPositionCard on _StudyPlanSetupScreenState {
  Widget _buildPositionCard(int index, _PositionConfig pos) {
    final palette = AppPalette.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // رأس الموضع
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'موضع ${index + 1}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'موضع واحد يكفي لتغطية الأجزاء المختارة بالترتيب. أضف موضعاً آخر لو عايز تقسم المسار وتحدد ورداً مستقلاً لكل مسار.',
                        style: TextStyle(
                          fontSize: 10,
                          color: palette.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_positions.length > 1)
                  IconButton(
                    icon: Icon(
                      Icons.delete_outline,
                      color: palette.danger,
                      size: 20,
                    ),
                    onPressed: () => _removePosition(index),
                  ),
              ],
            ),
            const SizedBox(height: 8),

            // اختيار الجزء ورقم البداية
            Row(
              children: [
                Expanded(
                  child: DropdownButton<int>(
                    isExpanded: true,
                    value: pos.partId,
                    items: _availablePartsForPosition(index)
                        .map(
                          (p) => DropdownMenuItem(
                            value: p,
                            child: Text('الجزء $p'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          pos.partId = v;
                          pos.startBoardId = _getStartPageForJuz(v);
                        });
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    decoration: const InputDecoration(
                      labelText: 'بداية من صفحة',
                      border: OutlineInputBorder(),
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                    isExpanded: true,
                    key: ValueKey('startBoard_${pos.startBoardId}'),
                    initialValue:
                        _getEndPageForJuz(pos.partId) >= pos.startBoardId &&
                            pos.startBoardId >= _getStartPageForJuz(pos.partId)
                        ? pos.startBoardId
                        : _getStartPageForJuz(pos.partId),
                    items: List.generate(
                      _getEndPageForJuz(pos.partId) -
                          _getStartPageForJuz(pos.partId) +
                          1,
                      (i) {
                        final pageNum = _getStartPageForJuz(pos.partId) + i;
                        return DropdownMenuItem(
                          value: pageNum,
                          child: Text('صفحة $pageNum'),
                        );
                      },
                    ),
                    onChanged: (v) {
                      if (v != null) setState(() => pos.startBoardId = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'ابدأ من الصفحة دي، وبعدها يكمل التطبيق بالترتيب في بقية الأجزاء التابعة للموضع.',
              style: TextStyle(fontSize: 11, color: palette.mutedText),
            ),
            const SizedBox(height: 12),

            // جدول الأيام أو الورد
            if (widget.planType == 'reading') ...[
              const Text(
                'كمية الورد اليومي (عدد الصفحات):',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              _buildStepper(
                pos.dayConfigs[DayOfWeek.saturday]!.newBoardsCount,
                (v) {
                  setState(() {
                    for (var day in DayOfWeek.values) {
                      pos.dayConfigs[day]!.newBoardsCount = v;
                    }
                  });
                },
                true,
              ),
              const SizedBox(height: 12),
              const Text(
                'أيام القراءة لهذا الموضع:',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: DayOfWeek.values.map((day) {
                  final config = pos.dayConfigs[day]!;
                  return InkWell(
                    onTap: () =>
                        setState(() => config.isEnabled = !config.isEnabled),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: config.isEnabled
                            ? palette.accent
                            : palette.track,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        day.arabicName,
                        style: TextStyle(
                          color: config.isEnabled
                              ? palette.onAccent
                              : palette.text,
                          fontWeight: config.isEnabled
                              ? FontWeight.bold
                              : FontWeight.normal,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ] else ...[
              const Text(
                'أيام التسميع لهذا الموضع:',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              // Header
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Row(
                  children: [
                    SizedBox(
                      width: 85,
                      child: Text(
                        'اليوم',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        'جديد',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        'مراجعة',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              ...DayOfWeek.values.map(
                (day) => _buildDayRow(day, pos.dayConfigs[day]!),
              ),
            ],

            const SizedBox(height: 8),
            // ملخص الأسبوع
            Text(
              _weeklySummary(pos.dayConfigs),
              style: TextStyle(fontSize: 11, color: palette.mutedText),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDayRow(DayOfWeek day, _DayConfig config) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 85,
            child: InkWell(
              onTap: () => setState(() => config.isEnabled = !config.isEnabled),
              borderRadius: BorderRadius.circular(4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: config.isEnabled,
                    activeColor: palette.accent,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) =>
                        setState(() => config.isEnabled = v ?? false),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    day.arabicName,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: config.isEnabled
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: config.isEnabled
                          ? palette.accent
                          : palette.mutedText,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _buildStepper(config.newBoardsCount, (v) {
              setState(() => config.newBoardsCount = v);
            }, config.isEnabled),
          ),
          Expanded(
            child: _buildStepper(config.reviewBoardsCount, (v) {
              setState(() => config.reviewBoardsCount = v);
            }, config.isEnabled),
          ),
        ],
      ),
    );
  }

  Widget _buildStepper(int value, Function(int) onChanged, bool isEnabled) {
    final palette = AppPalette.of(context);
    final activeColor = isEnabled ? palette.accent : palette.mutedText;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          icon: Icon(
            Icons.remove,
            size: 16,
            color: value > 0 && isEnabled ? activeColor : palette.border,
          ),
          onPressed: (value > 0 && isEnabled)
              ? () => onChanged(value - 1)
              : null,
          constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(24, 24),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        GestureDetector(
          onTap: isEnabled
              ? () => _showNumberInputDialog(value, onChanged)
              : null,
          child: Container(
            width: 42,
            height: 32,
            decoration: isEnabled
                ? BoxDecoration(
                    color: palette.accent.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: palette.accent.withValues(alpha: 0.3),
                    ),
                  )
                : null,
            alignment: Alignment.center,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: isEnabled ? palette.text : palette.mutedText,
              ),
            ),
          ),
        ),
        IconButton(
          icon: Icon(
            Icons.add,
            size: 16,
            color: isEnabled ? activeColor : palette.border,
          ),
          onPressed: isEnabled ? () => onChanged(value + 1) : null,
          constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(24, 24),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }

  Future<void> _showNumberInputDialog(
    int currentValue,
    Function(int) onChanged,
  ) async {
    final controller = TextEditingController(text: '$currentValue');
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AppThemed(
        child: AlertDialog(
          title: const Text('تحديد العدد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'اختر عدد الصفحات (من 1 إلى 604)',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                autofocus: true,
                decoration: InputDecoration(
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  hintText: '1 - 604',
                ),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () {
                final entered = int.tryParse(controller.text);
                if (entered == null || entered < 1 || entered > 604) {
                  AppNotice.show(
                    context,
                    const SnackBar(
                      content: Text('الرجاء إدخال رقم بين 1 و 604'),
                    ),
                  );
                  return;
                }
                Navigator.pop(ctx, entered);
              },
              child: const Text('موافق'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) {
      onChanged(result);
    }
  }

  String _weeklySummary(Map<DayOfWeek, _DayConfig> configs) {
    final enabled = configs.values.where((c) => c.isEnabled).toList();
    final totalNew = enabled.fold(0, (s, c) => s + c.newBoardsCount);
    final days = enabled.length;
    if (widget.planType == 'reading') {
      return 'المجموع الأسبوعي: $totalNew صفحة قراءة، على $days أيام';
    }
    final totalReview = enabled.fold(0, (s, c) => s + c.reviewBoardsCount);
    return 'المجموع الأسبوعي: $totalNew صفحة جديدة، $totalReview مراجعة، على $days أيام';
  }
}
