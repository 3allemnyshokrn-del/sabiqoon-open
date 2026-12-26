part of '../study_plan_view_screen.dart';

/// The cards that describe the plan.
extension _PlanViewCards on _StudyPlanViewScreenState {
  Widget _buildPositionCard(
    StudyPlan plan,
    MemorizationPosition pos,
    DateTime? endDate,
  ) {
    final palette = AppPalette.of(context);
    final totalNew = pos.enabledDays.fold(0, (s, d) => s + d.newBoardsCount);
    final totalReview = pos.enabledDays.fold(
      0,
      (s, d) => s + d.reviewBoardsCount,
    );
    final positionLabel = widget.planType == 'reading'
        ? 'بداية القراءة:'
        : 'مؤشر الحفظ:';
    final positionBoardId = widget.planType == 'reading'
        ? pos.startBoardId
        : pos.currentBoardId;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bookmark, size: 18, color: palette.accent),
                const SizedBox(width: 6),
                Text(
                  'الجزء ${pos.partId}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                if (pos.label != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    pos.label!,
                    style: TextStyle(color: palette.mutedText, fontSize: 13),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            _buildPositionProgress(plan, pos),
            _buildInfoRow(positionLabel, 'الصفحة $positionBoardId'),
            _buildInfoRow(
              'الأسبوع:',
              widget.planType == 'reading'
                  ? '$totalNew قراءة على ${pos.enabledDays.length} أيام'
                  : '$totalNew جديد + $totalReview مراجعة على ${pos.enabledDays.length} أيام',
            ),
            _buildInfoRow(
              widget.planType == 'reading'
                  ? 'موعد إتمام القراءة في هذا الموضع:'
                  : 'موعد إتمام الحفظ الجديد في هذا الموضع:',
              endDate == null ? 'غير متاح' : _formatArabicDate(endDate),
            ),
            const SizedBox(height: 8),

            // أيام الموضع
            Text(
              'الأيام:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: palette.mutedText,
              ),
            ),
            const SizedBox(height: 4),
            ...pos.enabledDays.map(
              (day) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 60,
                      child: Text(
                        day.dayOfWeek.arabicName,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    if (day.newBoardsCount > 0)
                      Container(
                        margin: const EdgeInsets.only(left: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: palette.success.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          widget.planType == 'reading'
                              ? '${day.newBoardsCount} قراءة'
                              : '${day.newBoardsCount} جديد',
                          style: TextStyle(
                            fontSize: 11,
                            color: palette.success,
                          ),
                        ),
                      ),
                    if (day.reviewBoardsCount > 0 &&
                        widget.planType == 'memorization')
                      Container(
                        margin: const EdgeInsets.only(left: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: palette.yellow.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${day.reviewBoardsCount} مراجعة',
                          style: TextStyle(
                            fontSize: 11,
                            color: palette.warning,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPositionProgress(StudyPlan plan, MemorizationPosition pos) {
    final palette = AppPalette.of(context);
    final progress = plan.getPositionProgress(pos);
    final ratio = progress.total == 0 ? 0.0 : progress.done / progress.total;
    final verb = widget.planType == 'reading' ? 'قُرئ' : 'أُتقن';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '$verb ${progress.done} من ${progress.total} صفحة',
                style: TextStyle(color: palette.mutedText, fontSize: 12),
              ),
              Text(
                '${(ratio * 100).toStringAsFixed(0)}٪',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 5,
              backgroundColor: palette.track,
              valueColor: AlwaysStoppedAnimation<Color>(
                widget.planType == 'reading' ? palette.info : palette.accent,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// On-time status, days left and the weekly quota, all from the plan on
  /// the device.
  List<Widget> _buildPlanStats(StudyPlan plan) {
    final status = buildStudyPlanStatus(plan);
    // The first segment repeats the page count shown above it, unless the
    // plan is complete.
    final segments = status.length > 1 ? status.sublist(1) : status;
    final weeklyNew = plan.positions.fold<int>(
      0,
      (sum, pos) =>
          sum + pos.enabledDays.fold<int>(0, (s, d) => s + d.newBoardsCount),
    );
    final weeklyReview = plan.positions.fold<int>(
      0,
      (sum, pos) =>
          sum + pos.enabledDays.fold<int>(0, (s, d) => s + d.reviewBoardsCount),
    );
    final weekly = widget.planType == 'reading'
        ? 'حصة الأسبوع: $weeklyNew صفحة قراءة'
        : 'حصة الأسبوع: $weeklyNew صفحة جديدة + $weeklyReview مراجعة';
    return [
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final segment in segments)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppPalette.of(context).cardAlt,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                segment.text,
                style: TextStyle(
                  color: _statusColor(segment.tone),
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        weekly,
        style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 11),
      ),
    ];
  }

  Color _statusColor(PlanStatusTone tone) => switch (tone) {
    PlanStatusTone.good => AppPalette.of(context).success,
    PlanStatusTone.warning => AppPalette.of(context).warning,
    PlanStatusTone.done => AppPalette.of(context).yellow,
    PlanStatusTone.normal => AppPalette.of(context).text,
  };

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: AppPalette.of(context).mutedText,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
        ],
      ),
    );
  }

  String _formatArabicDate(DateTime date) {
    final months = [
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ];
    final days = [
      'الاثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد',
    ];
    final dayName = days[date.weekday - 1];
    return '$dayName، ${date.day} ${months[date.month - 1]} ${date.year}';
  }

  String _formatTargetParts(List<int> parts) {
    final sorted = List<int>.from(parts)..sort();
    if (sorted.length == 30) return 'القرآن كامل';
    bool isConsecutive = true;
    for (int i = 1; i < sorted.length; i++) {
      if (sorted[i] != sorted[i - 1] + 1) {
        isConsecutive = false;
        break;
      }
    }
    if (isConsecutive) return '${sorted.first}-${sorted.last}';
    return sorted.join('، ');
  }

  Widget _buildProgressCard(BuildContext context, StudyPlan plan) {
    final palette = AppPalette.of(context);
    final hasPlan = plan.isActive && plan.positions.isNotEmpty;
    final targetDate = plan.getProjectedTargetDate();
    final planType = widget.planType;

    return PulsingWrapper(
      isPulsing: !hasPlan,
      opacityBegin: 1,
      child: Card(
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 0,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: palette.card,
            border: Border.all(color: palette.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: palette.cardAlt,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        planType == 'reading'
                            ? Icons.menu_book
                            : Icons.calendar_month,
                        color: palette.text,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            planType == 'reading' ? 'خطة التلاوة' : 'خطة الحفظ',
                            style: TextStyle(
                              color: palette.text,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 2),
                          if (hasPlan) ...[
                            Text(
                              planType == 'reading'
                                  ? 'موعد اكتمال كل مواضع القراءة:'
                                  : 'موعد إتمام الحفظ الجديد:',
                              style: TextStyle(
                                color: planType == 'reading'
                                    ? palette.info
                                    : palette.accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              targetDate == null
                                  ? 'غير متاح حاليًا'
                                  : _formatArabicDate(targetDate),
                              style: TextStyle(
                                color: palette.text,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            if (planType == 'memorization') ...[
                              const SizedBox(height: 2),
                              Text(
                                'المراجعة تستمر بعد إتمام الحفظ الجديد.',
                                style: TextStyle(
                                  color: palette.accent,
                                  fontSize: 9,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  planType == 'reading'
                                      ? 'التقدم: تمت التلاوة ${plan.getCompletedPagesCount()} صفحة من أصل ${plan.getTotalPagesCount()}'
                                      : 'التقدم: تم حفظ ${plan.getCompletedPagesCount()} صفحة من أصل ${plan.getTotalPagesCount()}',
                                  style: TextStyle(
                                    color: planType == 'reading'
                                        ? palette.info
                                        : palette.accent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Text(
                                  '${(plan.getProgressPercentage() * 100).toStringAsFixed(0)}٪',
                                  style: TextStyle(
                                    color: palette.text,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            TweenAnimationBuilder<double>(
                              tween: Tween<double>(
                                begin: 0.0,
                                end: plan.getProgressPercentage(),
                              ),
                              duration: const Duration(milliseconds: 1200),
                              curve: Curves.easeOutCubic,
                              builder: (context, value, _) {
                                return ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: value,
                                    minHeight: 6,
                                    backgroundColor: palette.track,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      palette.success,
                                    ),
                                  ),
                                );
                              },
                            ),
                            ..._buildPlanStats(plan),
                          ] else ...[
                            Text(
                              planType == 'reading'
                                  ? 'لم تقم بإنشاء خطة تلاوة بعد. اضغط للبدء!'
                                  : 'لم تقم بإنشاء خطة حفظ بعد. اضغط للبدء!',
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (hasPlan && _isOwnPlan)
                Padding(
                  padding: const EdgeInsets.only(
                    left: 16,
                    right: 16,
                    bottom: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.menu_book, size: 16),
                          label: const Text('بسم الله اقرأ'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: palette.success,
                            foregroundColor: palette.onAccent,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: () =>
                              _navigateFromPlanToBoard(context, plan, planType),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.edit, size: 16),
                          label: const Text('تعديل'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.accent,
                            side: BorderSide(color: palette.border),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => StudyPlanSetupScreen(
                                  planType: widget.planType,
                                ),
                              ),
                            ).then((_) {
                              if (mounted) _loadStudyPlan();
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
