import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';
import '../../providers/app_config_provider.dart';
import '../../core/models/models.dart';
import '../../core/utils/plan_calendar.dart';
import '../../providers/study_plan_provider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../core/ui/app_notice.dart';

class StudyPlanSetupScreen extends StatefulWidget {
  final String planType;
  const StudyPlanSetupScreen({super.key, this.planType = 'memorization'});

  @override
  State<StudyPlanSetupScreen> createState() => _StudyPlanSetupScreenState();
}

class _StudyPlanSetupScreenState extends State<StudyPlanSetupScreen> {
  final List<_PositionConfig> _positions = [];
  final TextEditingController _notesController = TextEditingController();
  bool _isCreating = false;
  String? _existingPlanId;
  String? _calendarTimeZoneId = PlanCalendar.cachedDeviceTimezoneId;
  DateTime _startDate = PlanCalendar.today(PlanCalendar.cachedDeviceTimezoneId);
  bool _startDateExplicitlyChosen = false;
  final Set<int> _targetParts = {};

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadExistingPlan());
  }

  void _loadExistingPlan() {
    if (!mounted) return;
    final provider = context.read<StudyPlanProvider>();
    final plan = widget.planType == 'memorization'
        ? provider.currentPlan
        : provider.readingPlan;
    if (plan == null) return;

    _existingPlanId = plan.id;
    _calendarTimeZoneId =
        plan.calendarTimeZoneId ?? PlanCalendar.cachedDeviceTimezoneId;
    if (plan.notes != null) _notesController.text = plan.notes!;
    if (plan.startDate != null) {
      _startDate = _dateOnly(plan.startDate!);
      _startDateExplicitlyChosen = true;
    }

    _targetParts.clear();
    _targetParts.addAll(plan.targetParts);

    if (plan.positions.isEmpty) return;

    _positions.clear();
    for (final pos in plan.positions) {
      final config = _PositionConfig(
        partId: pos.partId,
        startBoardId: pos.startBoardId,
        dayConfigs: {
          for (var day in DayOfWeek.values)
            day: _DayConfig(
              isEnabled: pos.schedule.any(
                (s) => s.dayOfWeek == day && s.isEnabled,
              ),
              newBoardsCount:
                  pos.schedule
                      .where((s) => s.dayOfWeek == day)
                      .map((s) => s.newBoardsCount)
                      .firstOrNull ??
                  (widget.planType == 'reading'
                      ? 5
                      : context
                            .read<AppConfigProvider>()
                            .settings
                            .newBoardsCountPerDay),
              reviewBoardsCount:
                  pos.schedule
                      .where((s) => s.dayOfWeek == day)
                      .map((s) => s.reviewBoardsCount)
                      .firstOrNull ??
                  context
                      .read<AppConfigProvider>()
                      .settings
                      .reviewBoardsCountPerDay,
            ),
        },
      );
      _positions.add(config);
    }
    setState(() {});
  }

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

  Future<void> _selectStartDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      locale: const Locale('ar', 'AE'),
    );
    if (picked != null && picked != _startDate) {
      setState(() {
        _startDate = _dateOnly(picked);
        _startDateExplicitlyChosen = true;
      });
    }
  }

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
                        color: isSelected
                            ? palette.accent
                            : palette.border,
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
                Flexible(child: Text(
                  'توقعات خطة $planLabel',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: accentColor,
                  ),
                )),
              ],
            ),
            const Divider(height: 16),
            Text(
              'موعد كل موضع محسوب من جدوله وورده. تكتمل خطة $planLabel بعد انتهاء آخر موضع (${_targetParts.length} أجزاء، $totalPages صفحات):',
              style: TextStyle(
                fontSize: 13,
                color: accentColor,
                height: 1.5,
              ),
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

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  void _addPosition() {
    if (_targetParts.isEmpty) {
      AppNotice.show(context,
        const SnackBar(
          content: Text('اختر الأجزاء المستهدفة أولاً قبل إضافة المواضع'),
        ),
      );
      return;
    }
    final used = _positions.map((p) => p.partId).toSet();
    final free = _targetParts.where((p) => !used.contains(p)).toList()..sort();
    if (free.isEmpty) {
      AppNotice.show(context,
        const SnackBar(
          content: Text(
            'تم استخدام جميع الأجزاء المستهدفة، لا يمكن إضافة موضع آخر',
          ),
        ),
      );
      return;
    }
    final defaultPart = free.first;
    setState(() {
      _positions.add(
        _PositionConfig(
          partId: defaultPart,
          startBoardId: _getStartPageForJuz(defaultPart),
          dayConfigs: {
            for (var day in DayOfWeek.values)
              day: _DayConfig(
                isEnabled: false,
                newBoardsCount: widget.planType == 'reading'
                    ? 5
                    : context
                          .read<AppConfigProvider>()
                          .settings
                          .newBoardsCountPerDay,
                reviewBoardsCount: context
                    .read<AppConfigProvider>()
                    .settings
                    .reviewBoardsCountPerDay,
              ),
          },
        ),
      );
    });
  }

  void _removePosition(int index) {
    setState(() => _positions.removeAt(index));
  }

  Future<void> _saveStudyPlan() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // Validate: at least one target part selected
    if (_targetParts.isEmpty) {
      AppNotice.show(context,
        const SnackBar(content: Text('يرجى تحديد جزء مستهدف واحد على الأقل')),
      );
      return;
    }

    // Validate: at least one position
    if (_positions.isEmpty) {
      AppNotice.show(context,
        SnackBar(
          content: Text(
            widget.planType == 'reading'
                ? 'أضف موضع قراءة واحداً على الأقل'
                : 'أضف موضع حفظ واحداً على الأقل',
          ),
        ),
      );
      return;
    }

    // Validate: كل موضع ضمن الأجزاء المستهدفة ولا تكرار للأجزاء
    final partsValidation = StudyPlanProvider.validatePositionParts(
      targetParts: _targetParts.toList(),
      positionPartIds: _positions.map((p) => p.partId),
    );
    if (partsValidation != null) {
      AppNotice.show(context, SnackBar(content: Text(partsValidation)));
      return;
    }

    // Validate: each position has at least one enabled day
    for (final pos in _positions) {
      if (!pos.dayConfigs.values.any((d) => d.isEnabled)) {
        AppNotice.show(context,
          SnackBar(
            content: Text('اختر يوماً واحداً على الأقل للموضع ${pos.partId}'),
          ),
        );
        return;
      }
      if (!pos.dayConfigs.values.any(
        (day) => day.isEnabled && day.newBoardsCount > 0,
      )) {
        AppNotice.show(context,
          SnackBar(
            content: Text('حدد وردًا يوميًا أكبر من صفر للموضع ${pos.partId}'),
          ),
        );
        return;
      }
      if (pos.dayConfigs.values.any(
        (day) => day.isEnabled && day.newBoardsCount < 0,
      )) {
        AppNotice.show(context,
          SnackBar(
            content: Text(
              'قيمة الورد لا يمكن أن تكون سالبة للموضع ${pos.partId}',
            ),
          ),
        );
        return;
      }
    }

    setState(() => _isCreating = true);

    try {
      if (_existingPlanId == null) {
        _calendarTimeZoneId = await PlanCalendar.getDeviceTimezoneId(
          refresh: true,
        );
      } else {
        _calendarTimeZoneId ??= await PlanCalendar.getDeviceTimezoneId(
          refresh: true,
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isCreating = false);
      AppNotice.show(context,
        const SnackBar(
          content: Text(
            'تعذر تحديد توقيت الجهاز، تحقق من إعدادات الوقت وحاول مجددًا.',
          ),
        ),
      );
      debugPrint('StudyPlanSetupScreen: timezone lookup failed: $error');
      return;
    }

    if (!mounted) return;
    final provider = context.read<StudyPlanProvider>();
    final existingPlan = widget.planType == 'memorization'
        ? provider.currentPlan
        : provider.readingPlan;
    final planBeingEdited = existingPlan?.id == _existingPlanId
        ? existingPlan
        : null;
    final existingPositionsByPart = {
      for (final position in planBeingEdited?.positions ?? const [])
        position.partId: position,
    };
    final sortedTargetParts = _targetParts.toList()..sort();
    final existingRouteSignature =
        planBeingEdited?.routeOrderedPositions
            .map((position) => '${position.partId}:${position.startBoardId}')
            .toList() ??
        const <String>[];
    final nextRouteSignature = _positions
        .map((position) => '${position.partId}:${position.startBoardId}')
        .toList();
    final routeChanged =
        planBeingEdited != null &&
        (planBeingEdited.orderedTargetParts.join(',') !=
                sortedTargetParts.join(',') ||
            existingRouteSignature.join(',') != nextRouteSignature.join(','));
    final planDefinitionChanged =
        planBeingEdited != null &&
        (routeChanged ||
            (planBeingEdited.startDate != null &&
                !_dateOnly(
                  planBeingEdited.startDate!,
                ).isAtSameMomentAs(_dateOnly(_startDate))) ||
            planBeingEdited.calendarTimeZoneId != _calendarTimeZoneId);

    final positions = _positions.map<MemorizationPosition>((p) {
      final schedule = p.dayConfigs.entries
          .where((e) => e.value.isEnabled)
          .map(
            (e) => DaySchedule(
              dayOfWeek: e.key,
              newBoardsCount: e.value.newBoardsCount,
              reviewBoardsCount: e.value.reviewBoardsCount,
              isEnabled: true,
            ),
          )
          .toList();

      final previous = existingPositionsByPart[p.partId];
      final sameStartingPage = previous?.startBoardId == p.startBoardId;
      if (previous != null && sameStartingPage && !planDefinitionChanged) {
        return previous.copyWith(schedule: schedule);
      }

      return MemorizationPosition(
        id:
            previous?.id ??
            'pos_${p.partId}_${DateTime.now().millisecondsSinceEpoch}',
        partId: p.partId,
        startBoardId: p.startBoardId,
        currentBoardId: sameStartingPage
            ? previous!.currentBoardId
            : p.startBoardId,
        perfectBoardsCount: previous?.perfectBoardsCount ?? 0,
        readBoardsCount: previous?.readBoardsCount ?? 0,
        schedule: schedule,
      );
    }).toList();

    if (!mounted) return;
    final startDate = _startDateExplicitlyChosen || _existingPlanId != null
        ? _startDate
        : PlanCalendar.today(_calendarTimeZoneId);
    final notes = _notesController.text.isNotEmpty
        ? _notesController.text
        : null;
    final bool success;
    if (_existingPlanId != null) {
      success = await provider.updateActiveStudyPlan(
        studentUid: user.uid,
        planId: _existingPlanId!,
        positions: positions,
        notes: notes,
        clearNotes: notes == null,
        startDate: startDate,
        targetParts: sortedTargetParts,
        planType: widget.planType,
        calendarTimeZoneId: _calendarTimeZoneId!,
      );
    } else {
      success =
          await provider.createStudyPlan(
            studentUid: user.uid,
            positions: positions,
            notes: notes,
            startDate: startDate,
            targetParts: sortedTargetParts,
            planType: widget.planType,
            calendarTimeZoneId: _calendarTimeZoneId!,
          ) !=
          null;
    }

    if (mounted) {
      setState(() => _isCreating = false);
      if (success) {
        AppNotice.show(context,
          SnackBar(
            content: Text(
              _existingPlanId != null
                  ? 'تم تحديث الخطة بنجاح'
                  : widget.planType == 'reading'
                  ? 'تم إنشاء خطة ورد التلاوة بنجاح'
                  : 'تم إنشاء خطة الحفظ بنجاح',
            ),
          ),
        );
        Navigator.pop(context, true);
      } else {
        AppNotice.show(context, SnackBar(content: Text(provider.error ?? 'حدث خطأ')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _existingPlanId != null
              ? 'تعديل خطة ${widget.planType == 'reading' ? 'التلاوة' : 'الحفظ'}'
              : widget.planType == 'reading'
              ? 'إنشاء خطة ورد القراءة'
              : 'إنشاء خطة حفظ',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('تخطي', style: TextStyle(color: palette.accent)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // تنويه تعريف اللوح
            Card(
              color: palette.accent.withValues(alpha: 0.12),
              margin: const EdgeInsets.only(bottom: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: palette.border, width: 1),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.menu_book, color: palette.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'تنويه: الصفحة في هذا التطبيق هي الصفحة المطبوعة من مصحف المدينة المنورة (الطبعة الرسمية).',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: palette.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // بطاقة أهداف الخطة وتاريخ البدء
            _buildGoalsAndStartDateCard(),
            const SizedBox(height: 16),

            // قائمة المواضع
            ..._positions.asMap().entries.map(
              (entry) => _buildPositionCard(entry.key, entry.value),
            ),

            // زر إضافة موضع
            if (_positions.isNotEmpty) const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _addPosition,
              icon: const Icon(Icons.add),
              label: Text(
                widget.planType == 'reading'
                    ? 'إضافة موضع قراءة'
                    : 'إضافة موضع حفظ',
              ),
            ),

            // إذا لم تكن هناك مواضع، عرض رسالة
            if (_positions.isEmpty) ...[
              const SizedBox(height: 40),
              Icon(Icons.library_books, size: 64, color: palette.border),
              const SizedBox(height: 16),
              Text(
                widget.planType == 'reading'
                    ? 'لم تضف أي موضع قراءة بعد'
                    : 'لم تضف أي موضع حفظ بعد',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: palette.mutedText),
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed: _addPosition,
                icon: const Icon(Icons.add),
                label: const Text('أضف موضعك الأول'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.onAccent,
                ),
              ),
            ],

            const SizedBox(height: 16),

            // ملاحظات
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ملاحظات (اختياري)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _notesController,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: widget.planType == 'reading'
                            ? 'أضف أي ملاحظات عن خطة ورد التلاوة'
                            : 'أضف أي ملاحظات عن خطة الحفظ',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 24),

            // البانر التشجيعي وتوقعات خطة الحفظ
            _buildEncouragementBanner(),
            const SizedBox(height: 12),

            // زر الحفظ
            if (_positions.isNotEmpty)
              ElevatedButton.icon(
                onPressed: _isCreating ? null : _saveStudyPlan,
                icon: _isCreating
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(palette.onAccent),
                        ),
                      )
                    : const Icon(Icons.save),
                label: Text(
                  _isCreating
                      ? 'جاري الحفظ...'
                      : _existingPlanId != null
                      ? 'حفظ التعديلات'
                      : 'حفظ الخطة',
                ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  backgroundColor: palette.accent,
                  foregroundColor: palette.onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(30),
                  ),
                ),
              ),

            // مسافة أمان إضافية لرفع زر الحفظ فوق شريط التنقل الخاص بالنظام
            SizedBox(height: MediaQuery.of(context).padding.bottom + 24),
          ],
        ),
      ),
    );
  }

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
                        style: TextStyle(fontSize: 10, color: palette.mutedText),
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
      builder: (ctx) => AppThemed(child: AlertDialog(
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
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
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
                AppNotice.show(context,
                  const SnackBar(content: Text('الرجاء إدخال رقم بين 1 و 604')),
                );
                return;
              }
              Navigator.pop(ctx, entered);
            },
            child: const Text('موافق'),
          ),
        ],
      )),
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

class _PositionConfig {
  int partId;
  int startBoardId;
  Map<DayOfWeek, _DayConfig> dayConfigs;

  _PositionConfig({
    required this.partId,
    required this.startBoardId,
    required this.dayConfigs,
  });
}

class _DayConfig {
  bool isEnabled;
  int newBoardsCount;
  int reviewBoardsCount;

  _DayConfig({
    required this.isEnabled,
    required this.newBoardsCount,
    required this.reviewBoardsCount,
  });
}
