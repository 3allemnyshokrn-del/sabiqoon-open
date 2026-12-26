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

part 'study_plan_setup/plan_projection.dart';
part 'study_plan_setup/plan_goals_card.dart';
part 'study_plan_setup/plan_position_card.dart';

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
