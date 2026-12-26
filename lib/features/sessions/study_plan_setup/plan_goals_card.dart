// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../study_plan_setup_screen.dart';

/// Goals, start date and encouragement.
extension _PlanGoalsCard on _StudyPlanSetupScreenState {
  Widget _buildQuickSelectButton(String text, VoidCallback onPressed) {
    final palette = AppPalette.of(context);
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: palette.cardAlt,
          border: Border.all(color: palette.border),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: palette.text,
          ),
        ),
      ),
    );
  }

  Widget _buildGoalsAndStartDateCard() {
    final palette = AppPalette.of(context);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.flag, color: palette.accent),
                const SizedBox(width: 8),
                Text(
                  'أهداف الخطة وتاريخ البدء',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: palette.accent,
                  ),
                ),
              ],
            ),
            const Divider(height: 20),

            // تاريخ البدء
            Text(
              widget.planType == 'reading'
                  ? 'تاريخ بدء خطة التلاوة:'
                  : 'تاريخ بدء خطة الحفظ:',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: palette.text,
              ),
            ),
            const SizedBox(height: 8),
            InkWell(
              onTap: _selectStartDate,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: palette.border),
                  borderRadius: BorderRadius.circular(8),
                  color: palette.accent.withValues(alpha: 0.05),
                ),
                child: Row(
                  children: [
                    Icon(Icons.calendar_month, color: palette.accent),
                    const SizedBox(width: 8),
                    Text(
                      _formatDate(_startDate),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: palette.accent,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'تغيير التاريخ',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.accent,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // الأجزاء المستهدفة
            Row(
              children: [
                Text(
                  widget.planType == 'reading'
                      ? 'الأجزاء المستهدفة بالتلاوة:'
                      : 'الأجزاء المستهدفة بالحفظ:',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: palette.text,
                  ),
                ),
                const Spacer(),
                Text(
                  'تم اختيار ${_targetParts.length} أجزاء',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: palette.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              widget.planType == 'reading'
                  ? 'اختر الأجزاء التي تريد تلاوتها؛ يكفي موضع واحد، ويكمل التطبيق الصفحات بالترتيب بينها.'
                  : 'اختر الأجزاء التي تريد حفظها؛ يكفي موضع واحد، ويكمل التطبيق الصفحات بالترتيب بينها.',
              style: TextStyle(fontSize: 11, color: palette.mutedText),
            ),
            const SizedBox(height: 12),

            // أزرار الاختيار السريع
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildQuickSelectButton('تحديد الكل', () {
                  setState(() {
                    _targetParts.addAll(List.generate(30, (i) => i + 1));
                  });
                }),
                _buildQuickSelectButton('إلغاء الكل', () {
                  setState(() {
                    _targetParts.clear();
                  });
                }),
                _buildQuickSelectButton('الأجزاء الأولى (1-5)', () {
                  setState(() {
                    _targetParts.clear();
                    _targetParts.addAll([1, 2, 3, 4, 5]);
                  });
                }),
                _buildQuickSelectButton('الأجزاء الأخيرة (28-30)', () {
                  setState(() {
                    _targetParts.clear();
                    _targetParts.addAll([28, 29, 30]);
                  });
                }),
              ],
            ),
            const SizedBox(height: 12),

            // شبكة الأجزاء 1-30
            GridView.count(
              shrinkWrap: true,
              crossAxisCount: 6,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.1,
              children: List.generate(30, (index) {
                final juzId = index + 1;
                final isSelected = _targetParts.contains(juzId);
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      if (isSelected) {
                        _targetParts.remove(juzId);
                      } else {
                        _targetParts.add(juzId);
                      }
                    });
                  },
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: isSelected ? palette.accent : palette.cardAlt,
                      border: Border.all(
                        color: isSelected ? palette.accent : palette.border,
                        width: 1,
                      ),
                    ),
                    child: Text(
                      '$juzId',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: isSelected ? palette.onAccent : palette.text,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEncouragementBanner() {
    final palette = AppPalette.of(context);
    final targetDate = _calculateTargetDate();
    final positionDates = _calculateTargetDatesByPosition();
    final isReadingPlan = widget.planType == 'reading';
    final planLabel = isReadingPlan ? 'التلاوة' : 'الحفظ';
    final planPurpose = isReadingPlan ? 'للتلاوة' : 'للحفظ';

    if (targetDate == null) {
      return Card(
        color: palette.warning.withValues(alpha: 0.12),
        margin: const EdgeInsets.only(bottom: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.border, width: 1),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(Icons.info_outline, color: palette.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'يرجى تحديد الأجزاء المستهدفة $planPurpose وتفعيل الكمية اليومية لحساب تاريخ إنجاز هدفك.',
                  style: TextStyle(fontSize: 12, color: palette.text),
                ),
              ),
            ],
          ),
        ),
      );
    }

    int totalPages = 0;
    for (final juz in _targetParts) {
      totalPages += _getPlannedPagesCountForPart(juz);
    }

    final accentColor = isReadingPlan ? palette.info : palette.accent;

    return Card(
      color: palette.card,
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: accentColor, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Icon(Icons.stars, color: accentColor, size: 24),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'توقعات خطة $planLabel',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: accentColor,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 16),
            Text(
              'موعد كل موضع محسوب من جدوله وورده. تكتمل خطة $planLabel بعد انتهاء آخر موضع (${_targetParts.length} أجزاء، $totalPages صفحات):',
              style: TextStyle(fontSize: 13, color: accentColor, height: 1.5),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            ..._positions.map((position) {
              final date = positionDates['preview_${position.partId}'];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  '${_positionLabel(position)}: ${_formatPositionDate(date)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: accentColor,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
              );
            }),
            const SizedBox(height: 4),
            Text(
              'موعد اكتمال الخطة كلها:',
              style: TextStyle(
                fontSize: 12,
                color: accentColor,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _formatDate(targetDate),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: palette.onAccent,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 8),
            if (_calendarTimeZoneId != null)
              Text(
                'أيام الخطة حسب توقيت $_calendarTimeZoneId',
                style: TextStyle(fontSize: 10, color: accentColor),
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: 4),
            Text(
              'يا باغي الخير أقبل، وثابر فكل حرف بعشر حسنات 💫',
              style: TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: palette.accent,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
