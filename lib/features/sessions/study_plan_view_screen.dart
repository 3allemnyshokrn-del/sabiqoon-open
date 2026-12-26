import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';
import '../../core/models/models.dart';
import '../../providers/study_plan_provider.dart';
import '../../providers/auth_provider.dart' as app_auth;
import 'package:firebase_auth/firebase_auth.dart';
import 'study_plan_setup_screen.dart';
import '../../widgets/pulsing_wrapper.dart';
import '../../core/enums/app_mode.dart';
import '../mushaf/mushaf_screen.dart';
import '../../core/ui/app_notice.dart';
import '../mushaf/widgets/plan_status_line.dart';

class StudyPlanViewScreen extends StatefulWidget {
  final String? studentUid;
  final String planType;

  const StudyPlanViewScreen({
    super.key,
    this.studentUid,
    this.planType = 'memorization',
  });

  @override
  State<StudyPlanViewScreen> createState() => _StudyPlanViewScreenState();
}

class _StudyPlanViewScreenState extends State<StudyPlanViewScreen> {
  ({StudyPlan? memorization, StudyPlan? reading})? _studentPlans;
  bool _loadingStudentPlans = true;
  bool _studentPlansFailed = false;
  int _studentLoadGeneration = 0;

  String get _title => widget.studentUid != null
      ? (widget.planType == 'reading'
            ? 'خطة الطالب للتلاوة'
            : 'خطة الطالب للحفظ')
      : (widget.planType == 'reading' ? 'خطة التلاوة' : 'خطة الحفظ');

  @override
  void initState() {
    super.initState();
    _scheduleInitialLoad();
  }

  @override
  void didUpdateWidget(covariant StudyPlanViewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.studentUid == widget.studentUid) return;
    _studentLoadGeneration++;
    _studentPlans = null;
    _loadingStudentPlans = true;
    _studentPlansFailed = false;
    _scheduleInitialLoad();
  }

  void _scheduleInitialLoad() {
    final generation = _studentLoadGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (generation == _studentLoadGeneration) _loadStudyPlan(force: false);
    });
  }

  /// The user's own plans are already on the device and kept fresh by the
  /// provider, so opening the screen reads nothing from the server. Another
  /// student's plan, or a plan just edited, is loaded again.
  void _loadStudyPlan({bool force = true}) {
    if (!mounted) return;
    final studentUid = widget.studentUid;
    if (studentUid != null) {
      unawaited(_loadStudentPlans(studentUid));
      return;
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final provider = context.read<StudyPlanProvider>();
    if (!force && provider.hasFreshPlansFor(uid)) return;
    provider.loadStudyPlan(uid);
  }

  Future<void> _loadStudentPlans(String studentUid) async {
    final generation = ++_studentLoadGeneration;
    setState(() {
      _loadingStudentPlans = true;
      _studentPlansFailed = false;
    });
    try {
      final plans = await context.read<StudyPlanProvider>().loadPlansForStudent(
        studentUid,
      );
      if (!mounted || generation != _studentLoadGeneration) return;
      setState(() {
        _studentPlans = plans;
        _loadingStudentPlans = false;
      });
    } catch (e) {
      if (!mounted || generation != _studentLoadGeneration) return;
      debugPrint('Error loading student study plans: $e');
      setState(() {
        _studentPlansFailed = true;
        _loadingStudentPlans = false;
      });
    }
  }

  bool get _isOwnPlan => widget.studentUid == null;

  Future<void> _createNewPlan() async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => StudyPlanSetupScreen(planType: widget.planType),
      ),
    );
    if (result == true && mounted) _loadStudyPlan();
  }

  Future<void> _confirmDeactivatePlan(StudyPlanProvider provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AppThemed(child: Builder(builder: (themedContext) => AlertDialog(
        title: const Text('إلغاء الخطة'),
        content: Text(
          widget.planType == 'reading'
              ? 'هل تريد فعلاً إلغاء خطة التلاوة الحالية؟'
              : 'هل تريد فعلاً إلغاء خطة الحفظ الحالية؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('تراجع'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'نعم، إلغاء',
              style: TextStyle(color: AppPalette.of(themedContext).danger),
            ),
          ),
        ],
      ))),
    );
    if (confirmed == true) {
      final success = await provider.deactivateCurrentPlan(
        planType: widget.planType,
      );
      if (mounted) {
        if (success) {
          AppNotice.show(
            context,
            SnackBar(
              content: Text('تم إلغاء الخطة بنجاح'),
            ),
          );
        } else {
          await showDialog<void>(
            context: context,
            builder: (context) => AppThemed(child: AlertDialog(
              title: const Text('تعذر إلغاء الخطة'),
              content: Text(provider.error ?? 'حدث خطأ'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('حسنًا'),
                ),
              ],
            )),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Consumer<StudyPlanProvider>(
          builder: (context, provider, _) {
            final plans = _isOwnPlan
                ? (
                    memorization: provider.currentPlan,
                    reading: provider.readingPlan,
                  )
                : _studentPlans;
            final plan = widget.planType == 'memorization'
                ? plans?.memorization
                : plans?.reading;
            final isLoading = _isOwnPlan
                ? provider.isLoading
                : _loadingStudentPlans;

            // A background refresh keeps the plan on screen.
            if (isLoading && plan == null) {
              return Scaffold(
                appBar: AppBar(
                  title: Text(_title),
                ),
                body: const Center(child: CircularProgressIndicator()),
              );
            }

            if (plan == null) {
              return Scaffold(
                appBar: AppBar(
                  title: Text(_title),
                ),
                body: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.calendar_today,
                        size: 64,
                        color: palette.border,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        !_isOwnPlan && _studentPlansFailed
                            ? 'تعذر تحميل خطة الطالب'
                            : 'لا توجد خطة دراسية حالياً',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (_isOwnPlan) ...[
                        const SizedBox(height: 8),
                        Text(
                          'أنشئ خطة لتحديد مواضع الحفظ والأيام',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: palette.mutedText),
                        ),
                        const SizedBox(height: 24),
                        ElevatedButton.icon(
                          onPressed: _createNewPlan,
                          icon: const Icon(Icons.add),
                          label: const Text('إنشاء خطة جديدة'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: palette.accent,
                            foregroundColor: palette.onAccent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }

            return Scaffold(
              appBar: AppBar(
                title: Text(_title),
                actions: [
                  if (_isOwnPlan)
                    PopupMenuButton(
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          onTap: () {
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
                          child: const Text('تعديل'),
                        ),
                        PopupMenuItem(
                          onTap: () => _confirmDeactivatePlan(provider),
                          child: Text(
                            'إلغاء الخطة',
                            style: TextStyle(color: palette.danger),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildProgressCard(context, plan),
                    const SizedBox(height: 8),
                    // معلومات الخطة
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'معلومات الخطة',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.accent.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Text(
                                    'نشطة',
                                    style: TextStyle(
                                      color: palette.accent,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            _buildInfoRow(
                              'عدد المواضع:',
                              '${plan.positions.length} موضع',
                            ),
                            _buildInfoRow(
                              'تاريخ البدء:',
                              _formatArabicDate(
                                plan.startDate ?? plan.createdAt,
                              ),
                            ),

                            // الأجزاء المستهدفة
                            if (plan.targetParts.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                widget.planType == 'reading'
                                    ? 'الأجزاء المستهدفة للتلاوة:'
                                    : 'الأجزاء المستهدفة للحفظ:',
                                style: TextStyle(
                                  color: palette.mutedText,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.accent,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  _formatTargetParts(plan.targetParts),
                                  style: TextStyle(
                                    color: palette.onAccent,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],

                            if (plan.notes != null && plan.notes!.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  'ملاحظات: ${plan.notes}',
                                  style: TextStyle(
                                    color: palette.mutedText,
                                    fontSize: 13,
                                  ),
                                ),
                              ),

                            // التاريخ المتوقع لتحقيق هدفك
                            if (plan.getProjectedTargetDate() != null) ...[
                              const Divider(height: 24, thickness: 0.8),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          widget.planType == 'reading'
                                              ? 'موعد اكتمال كل مواضع القراءة:'
                                              : 'موعد إتمام الحفظ الجديد:',
                                          style: TextStyle(
                                            color: palette.accent,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                        SizedBox(height: 2),
                                        Text(
                                          'بإذن الله تعالى وتوفيقه 💫',
                                          style: TextStyle(
                                            color: palette.mutedText,
                                            fontSize: 10,
                                            fontStyle: FontStyle.italic,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(
                                      width: 8,
                                    ), // Add some spacing between text and container
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: palette.accent,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        _formatArabicDate(
                                          plan.getProjectedTargetDate()!,
                                        ),
                                        style: TextStyle(
                                          color: palette.onAccent,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (widget.planType == 'memorization')
                                Padding(
                                  padding: EdgeInsets.only(top: 6),
                                  child: Text(
                                    'هذا تقدير للحفظ الجديد فقط؛ المراجعة تستمر بعده.',
                                    style: TextStyle(
                                      color: palette.mutedText,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // المواضع
                    Text(
                      widget.planType == 'reading'
                          ? 'مواضع القراءة'
                          : 'مواضع الحفظ',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ...plan.positions.map(
                      (pos) => _buildPositionCard(
                        plan,
                        pos,
                        plan.getProjectedTargetDateForPosition(pos),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
  }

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
      Text(weekly, style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 11)),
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
                            planType == 'reading'
                                ? 'خطة التلاوة'
                                : 'خطة الحفظ',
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
                                    valueColor:
                                        AlwaysStoppedAnimation<Color>(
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
                            side: BorderSide(
                              color: palette.border,
                            ),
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

  Future<void> _navigateFromPlanToBoard(
    BuildContext context,
    StudyPlan plan,
    String planType,
  ) async {
    final user = context.read<app_auth.AuthProvider>().user;
    if (user == null || plan.positions.isEmpty) return;

    final planProvider = context.read<StudyPlanProvider>();
    final mode = planType == 'reading'
        ? AppMode.planReading
        : AppMode.planMemorization;

    Board? startBoard;
    PlanStartResult? planResult;
    try {
      planResult = await planProvider.resolvePlanStartPosition(
        studentUid: user.uid,
        plan: plan,
      );
      startBoard = planResult.startBoard;
    } catch (e) {
      debugPrint('StudyPlanView: failed to resolve plan start position: $e');
    }

    if (startBoard == null) {
      if (context.mounted) {
        AppNotice.show(
          context,
          SnackBar(
            content: Text(
              planResult?.completionNotice ?? 'لا توجد صفحات مقررة لليوم',
            ),
          ),
        );
      }
      return;
    }

    if (!context.mounted) return;
    final optionalProgressNotice = planResult?.optionalProgressNotice;
    if (optionalProgressNotice != null) {
      AppNotice.show(context, SnackBar(content: Text(optionalProgressNotice)));
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MushafScreen(
          initialMode: mode,
          initialBoard: startBoard,
          initialPlanBoards: planType == 'memorization'
              ? (planResult?.scheduledBoards ?? const <Board>[])
              : ((planResult?.scheduledBoards.isNotEmpty ?? false)
                    ? planResult!.scheduledBoards
                    : null),
          initialCategoryMap: mode == AppMode.planMemorization
              ? planResult?.categoryMap
              : null,
        ),
      ),
    );
  }
}
