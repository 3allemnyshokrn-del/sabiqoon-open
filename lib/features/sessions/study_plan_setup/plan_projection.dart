part of '../study_plan_setup_screen.dart';

/// Dates and page counts of the plan being prepared.
extension _PlanProjection on _StudyPlanSetupScreenState {
  int _getPagesCountForJuz(int juzId) {
    if (juzId < 1 || juzId > 30) return 0;
    if (juzId == 1) return 21;
    if (juzId == 30) return 23;
    return 20;
  }

  int _getStartPageForJuz(int juzId) {
    int start = 1;
    for (int i = 1; i < juzId; i++) {
      start += _getPagesCountForJuz(i);
    }
    return start;
  }

  int _getEndPageForJuz(int juzId) {
    return _getStartPageForJuz(juzId) + _getPagesCountForJuz(juzId) - 1;
  }

  int _getPlannedPagesCountForPart(int partId) {
    final fullPartCount = _getPagesCountForJuz(partId);
    final matchingPositions = _positions.where((pos) => pos.partId == partId);
    if (matchingPositions.isEmpty) return fullPartCount;

    final startPage = _positions
        .firstWhere((pos) => pos.partId == partId)
        .startBoardId;
    final effectiveStart = startPage < _getStartPageForJuz(partId)
        ? _getStartPageForJuz(partId)
        : startPage;
    final endPage = _getEndPageForJuz(partId);
    return effectiveStart > endPage ? 0 : endPage - effectiveStart + 1;
  }

  List<int> _availablePartsForPosition(int index) {
    final usedByOthers = _positions
        .asMap()
        .entries
        .where((e) => e.key != index)
        .map((e) => e.value.partId)
        .toSet();
    final available = _targetParts
        .where((p) => !usedByOthers.contains(p))
        .toList();
    final current = _positions[index].partId;
    if (!available.contains(current)) {
      available.add(current);
    }
    available.sort();
    return available;
  }

  DateTime? _calculateTargetDate() {
    return _buildProjectionPlan()?.getProjectedTargetDate();
  }

  StudyPlan? _buildProjectionPlan() {
    if (_targetParts.isEmpty || _positions.isEmpty) return null;
    final positions = _positions.map((position) {
      final schedule = position.dayConfigs.entries
          .where((entry) => entry.value.isEnabled)
          .map(
            (entry) => DaySchedule(
              dayOfWeek: entry.key,
              newBoardsCount: entry.value.newBoardsCount,
              reviewBoardsCount: entry.value.reviewBoardsCount,
            ),
          )
          .toList();
      return MemorizationPosition(
        id: 'preview_${position.partId}',
        partId: position.partId,
        startBoardId: position.startBoardId,
        schedule: schedule,
      );
    }).toList();
    final startDate = PlanCalendar.dateOnly(_startDate);
    return StudyPlan(
      id: 'preview',
      studentUid: '',
      createdAt: startDate,
      startDate: startDate,
      calendarTimeZoneId: _calendarTimeZoneId,
      positions: positions,
      targetParts: _targetParts.toList(),
      planType: widget.planType,
    );
  }

  Map<String, DateTime?> _calculateTargetDatesByPosition() =>
      _buildProjectionPlan()?.getProjectedTargetDatesByPosition() ?? const {};

  String _formatPositionDate(DateTime? date) =>
      date == null ? 'لا يوجد موعد؛ أضف وردًا أكبر من صفر' : _formatDate(date);

  String _positionLabel(_PositionConfig position) => 'الجزء ${position.partId}';

  String _formatDate(DateTime date) {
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
      'الأثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد',
    ];
    return '${days[date.weekday - 1]}، ${date.day} ${months[date.month - 1]} ${date.year}';
  }
}
