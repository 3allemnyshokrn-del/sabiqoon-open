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

part 'study_plan_view/plan_view_cards.dart';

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
