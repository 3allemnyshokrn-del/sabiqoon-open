import 'package:flutter/material.dart';
import '../../../core/theme/app_themed.dart';
import '../../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import '../../../core/enums/app_mode.dart';
import '../../../core/models/competition.dart';
import '../../../core/models/study_plan.dart';
import '../../../providers/competition_provider.dart';
import '../../../providers/study_plan_provider.dart';
import '../../../core/services/competition_service.dart';
import '../../competitions/competition_standings_source.dart';
import '../../competitions/widgets/competition_intent_section.dart';
import '../../../providers/auth_provider.dart' as app_auth;
import '../../sessions/study_plan_setup_screen.dart';
import '../../competitions/competitions_screen.dart';
import '../../competitions/competition_details_screen.dart';
import '../../competitions/create_competition_screen.dart';
import '../../boards/board_viewer_screen.dart';
import '../../sessions/widgets/plan_chooser_dialog.dart';
import '../../sessions/widgets/local_schedule_location_dialog.dart';
import '../../sessions/widgets/tadabbur_routine_setup_dialog.dart';
import '../../../core/models/user_routine_plan.dart';
import '../../../providers/user_routines_provider.dart';
import '../../../core/ui/app_notice.dart';
import '../../sessions/study_plan_view_screen.dart';
import 'plan_status_line.dart';

class ModeSelectorResult {
  final AppMode mode;
  final String? selectedCompId;
  final String? selectedCompTitle;
  final int? targetJumpPage;
  final String? routineTitle;
  final String? routineType;
  final List<int>? routinePages;

  ModeSelectorResult({
    required this.mode,
    this.selectedCompId,
    this.selectedCompTitle,
    this.targetJumpPage,
    this.routineTitle,
    this.routineType,
    this.routinePages,
  });
}

class ModeSelectorDialog extends StatefulWidget {
  final AppMode currentMode;
  final StudyPlan? currentPlan;
  final StudyPlan? readingPlan;
  final CompetitionStandingsSource Function(Competition)? standingsSourceFor;

  const ModeSelectorDialog({
    super.key,
    required this.currentMode,
    this.currentPlan,
    this.readingPlan,
    this.standingsSourceFor,
  });

  @override
  State<ModeSelectorDialog> createState() => _ModeSelectorDialogState();
}

class _ModeSelectorDialogState extends State<ModeSelectorDialog> {
  final ScrollController _scrollController = ScrollController();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final userId = context.read<app_auth.AuthProvider>().user?.uid;
      if (userId != null) context.read<CompetitionProvider>().init(userId);
    });
  }

  void _browseCompetitions(String type) {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(builder: (_) => CompetitionsScreen(initialType: type)),
    );
  }

  void _openCompetition(Competition competition) {
    if (competition.type == 'tadabbur') {
      _openTadabburCompetition(competition);
      return;
    }
    Navigator.pop(
      context,
      ModeSelectorResult(
        mode: competition.type == 'hifz'
            ? AppMode.compMemorization
            : AppMode.compReading,
        selectedCompId: competition.id,
        selectedCompTitle: competition.displayTitle,
      ),
    );
  }

  Future<void> _openTadabburCompetition(Competition competition) async {
    final navigator = Navigator.of(context);
    final provider = context.read<CompetitionProvider>();
    final userId = context.read<app_auth.AuthProvider>().user?.uid;
    if (userId == null || userId.isEmpty) {
      AppNotice.showGlobal(
        const SnackBar(content: Text('سجّل الدخول لمتابعة المنافسة.')),
      );
      return;
    }

    showDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => AppThemed(child: const Center(
        child: CircularProgressIndicator(),
      )),
    );
    try {
      final launch = await provider.resolveTadabburCompetitionStart(
        competitionId: competition.id,
        studentId: userId,
      );
      if (!mounted) return;
      navigator.pop(); // loading dialog
      navigator.pop(); // mode selector
      navigator.push(
        MaterialPageRoute(
          builder: (_) => BoardViewerScreen(
            board: launch.board,
            partId: launch.board.partId,
            studentUid: userId,
            allBoards: [launch.board],
            requiredBoards: [launch.board],
            currentBoardIndex: 0,
            tadabburCompetitionContext: launch,
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      navigator.pop(); // loading dialog
      AppNotice.showGlobal(
        SnackBar(
          content: Text(
            error is NoTadabburPagesRemaining
                ? error.message
                : 'تعذر بدء منافسة التدبر: $error',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    }
  }

  void _openCompetitionDetails(Competition competition) {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) => CompetitionDetailsScreen(competitionId: competition.id),
      ),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.of(context).card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Scrollbar(
        controller: _scrollController,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _scrollController,
          child: _buildModeList(),
        ),
      ),
    );
  }

  Widget _buildActionBtn(String text, VoidCallback onTap) {
    return ElevatedButton(
      onPressed: onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppPalette.of(context).accent,
        foregroundColor: AppPalette.of(context).onAccent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
        minimumSize: const Size(60, 32),
        textStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          fontFamily: 'Tajawal',
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      child: Text(text),
    );
  }

  /// Opens the same plan screen as the side menu.
  Widget _buildPlanDetailsBtn(String planType) {
    return _buildFooterBtn(
      key: 'plan-details-$planType',
      label: 'تفاصيل الخطة',
      onPressed: () {
        final navigator = Navigator.of(context);
        navigator.pop();
        navigator.push(
          MaterialPageRoute(
            builder: (_) => StudyPlanViewScreen(planType: planType),
          ),
        );
      },
    );
  }

  /// The tadabbur plan keeps its details and editing in its setup dialog.
  void _openTadabburSetup(UserRoutinePlan? routine) {
    // The sheet closes first, so open setup from the navigator.
    final navigatorContext = Navigator.of(context).context;
    Navigator.pop(context);
    TadabburRoutineSetupDialog.show(
      navigatorContext,
      routine ??
          UserRoutinePlan.defaultPresets().firstWhere(
            (plan) => plan.id == 'daily_tadabbur',
          ),
    );
  }

  Widget _buildFooterBtn({
    required String key,
    required String label,
    required VoidCallback onPressed,
  }) {
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: TextButton(
        key: ValueKey(key),
        onPressed: onPressed,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(0, 28),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(
          label,
          style: TextStyle(color: AppPalette.of(context).accent, fontSize: 12),
        ),
      ),
    );
  }

  Color _toneColor(PlanStatusTone tone) => switch (tone) {
    PlanStatusTone.good => AppPalette.of(context).success,
    PlanStatusTone.warning => AppPalette.of(context).warning,
    PlanStatusTone.done => AppPalette.of(context).yellow,
    PlanStatusTone.normal => AppPalette.of(context).mutedText,
  };

  Widget _buildStatusLine(List<PlanStatusSegment> segments) {
    final spans = <InlineSpan>[];
    for (var i = 0; i < segments.length; i++) {
      if (i > 0) {
        spans.add(const TextSpan(text: ' · '));
      }
      final segment = segments[i];
      spans.add(
        TextSpan(
          text: segment.text,
          style: TextStyle(
            color: _toneColor(segment.tone),
            fontWeight: segment.tone == PlanStatusTone.normal
                ? FontWeight.normal
                : FontWeight.bold,
          ),
        ),
      );
    }
    return Text.rich(
      TextSpan(children: spans),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: AppPalette.of(context).mutedText),
    );
  }

  Widget _buildModeList() {
    final palette = AppPalette.of(context);
    final routinesProv = context.watch<UserRoutinesProvider>();
    final studyPlanProvider = context.watch<StudyPlanProvider?>();
    final currentPlan = studyPlanProvider == null
        ? widget.currentPlan
        : studyPlanProvider.currentPlan;
    final readingPlan = studyPlanProvider == null
        ? widget.readingPlan
        : studyPlanProvider.readingPlan;
    final kahf = routinesProv.getRoutine('friday_kahf');
    final mulk = routinesProv.getRoutine('night_mulk');
    final tadabbur = routinesProv.getRoutine('daily_tadabbur');
    final tadabburActive = tadabbur != null && tadabbur.isEnabled;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 12),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: palette.mutedText,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          '🎯 ماذا تنوي الآن؟',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: palette.text,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'اختر ما تريد فعله ليضبط المصحف حسب اختيارك',
          style: TextStyle(fontSize: 12, color: palette.mutedText),
        ),
        const SizedBox(height: 20),
        _buildOption(
          icon: Icons.auto_stories,
          label: 'قراءة حرة',
          desc: 'تصفح المصحف واقرأ وردك اليومي بحرية',
          isSelected: widget.currentMode == AppMode.freeReading,
          onTap: () => Navigator.pop(
            context,
            ModeSelectorResult(mode: AppMode.freeReading),
          ),
        ),
        _buildSectionHeader(
          'الخطط القرآنية',
          Icons.calendar_today_rounded,
          palette.accent,
        ),
        _buildOption(
          icon: Icons.psychology,
          iconWidget: const Text('🧠', style: TextStyle(fontSize: 25)),
          iconColor: palette.violet,
          iconBgColor: palette.violet.withValues(alpha: .12),
          label: 'خطة الحفظ',
          desc: 'ليس لديك خطة حفظ',
          statusSegments: currentPlan == null
              ? null
              : buildStudyPlanStatus(currentPlan),
          footer: currentPlan == null
              ? null
              : _buildPlanDetailsBtn('memorization'),
          isSelected: widget.currentMode == AppMode.planMemorization,
          enabled: currentPlan != null,
          trailingAction: currentPlan == null
              ? _buildActionBtn('إعداد', () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          const StudyPlanSetupScreen(planType: 'memorization'),
                    ),
                  );
                })
              : null,
          onTap: () => Navigator.pop(
            context,
            ModeSelectorResult(mode: AppMode.planMemorization),
          ),
        ),
        _buildOption(
          icon: Icons.menu_book,
          iconColor: palette.accent,
          iconBgColor: palette.accent.withValues(alpha: .12),
          label: 'خطة التلاوة',
          desc: 'ليس لديك خطة تلاوة',
          statusSegments: readingPlan == null
              ? null
              : buildStudyPlanStatus(readingPlan),
          footer: readingPlan == null ? null : _buildPlanDetailsBtn('reading'),
          isSelected: widget.currentMode == AppMode.planReading,
          enabled: readingPlan != null,
          trailingAction: readingPlan == null
              ? _buildActionBtn('إعداد', () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          const StudyPlanSetupScreen(planType: 'reading'),
                    ),
                  );
                })
              : null,
          onTap: () => Navigator.pop(
            context,
            ModeSelectorResult(mode: AppMode.planReading),
          ),
        ),
        // Shown like the other plans: off, it offers its setup.
        _buildOption(
          icon: Icons.favorite_rounded,
          iconColor: palette.text,
          iconBgColor: palette.text.withValues(alpha: .12),
          label: 'خطة التدبر',
          desc: 'ليس لديك خطة تدبر',
          statusSegments: tadabburActive
              ? [
                  PlanStatusSegment(
                    'ص ${tadabbur.currentPage} من ${tadabbur.endPage}',
                  ),
                  if (tadabbur.isCompletedInCurrentCycle)
                    const PlanStatusSegment(
                      'تدبرت اليوم ✓',
                      PlanStatusTone.good,
                    )
                  else if (tadabbur.isCurrentlyActive)
                    const PlanStatusSegment(
                      'لم تتدبر اليوم بعد',
                      PlanStatusTone.warning,
                    ),
                ]
              : null,
          footer: tadabburActive
              ? _buildFooterBtn(
                  key: 'plan-details-tadabbur',
                  label: 'تفاصيل وتعديل الخطة',
                  onPressed: () => _openTadabburSetup(tadabbur),
                )
              : null,
          isSelected: false,
          enabled: tadabburActive,
          trailingAction: tadabburActive
              ? null
              : _buildActionBtn('إعداد', () => _openTadabburSetup(tadabbur)),
          onTap: () => Navigator.pop(
            context,
            ModeSelectorResult(
              mode: AppMode.freeReading,
              // Tappable only while active, so the plan exists here.
              targetJumpPage: tadabbur!.currentPage,
              routineTitle: 'خطة التدبر 🤍',
              routineType: 'daily_tadabbur',
              routinePages: tadabbur.targetPages,
            ),
          ),
        ),
        _buildSectionHeader(
          'المنافسات',
          Icons.emoji_events_rounded,
          palette.yellow,
        ),
        Consumer<CompetitionProvider>(
          builder: (context, provider, _) {
            final userId =
                context.read<app_auth.AuthProvider>().user?.uid ?? '';
            final hasWeeklyFridayCompetition = provider.userCompetitions.any(
              (competition) =>
                  competition.isWeeklyFriday &&
                  competition.participants.contains(userId),
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasWeeklyFridayCompetition &&
                    !routinesProv.hasSolarLocation)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: OutlinedButton.icon(
                      onPressed: () {
                        LocalScheduleLocationDialog.showPicker(context);
                      },
                      icon: const Icon(Icons.location_on_outlined),
                      label: const Text(
                        'حدد موقعك لعرض منافسة الجمعة في موعدها',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                CompetitionIntentSection(
                  competitions: provider.userCompetitions,
                  userId: userId,
                  isLoading: provider.isLoading,
                  weeklyFridayWindowOpen: routinesProv.isFridayScheduleActive,
                  onBrowse: _browseCompetitions,
                  onOpen: _openCompetition,
                  onDetails: _openCompetitionDetails,
                  sourceFor: widget.standingsSourceFor,
                ),
              ],
            );
          },
        ),
        if ((kahf != null && kahf.isEnabled) ||
            (mulk != null && mulk.isEnabled))
          _buildSectionHeader(
            'الأوراد والسنن الدورية',
            Icons.auto_awesome,
            palette.success,
          ),
        if (kahf != null &&
            kahf.isEnabled &&
            routinesProv.isRoutineCurrentlyActive(kahf))
          _buildOption(
            icon: Icons.auto_awesome,
            iconColor: palette.success,
            iconBgColor: palette.success.withValues(alpha: .12),
            label: 'نور الجمعة — سورة الكهف',
            desc: 'موعدها الآن حتى غروب الجمعة (ص 293 - 304)',
            isSelected: false,
            onTap: () => Navigator.pop(
              context,
              ModeSelectorResult(
                mode: AppMode.freeReading,
                targetJumpPage: 293,
                routineTitle: 'نور الجمعة 🌿',
                routineType: 'friday_kahf',
                routinePages: kahf.targetPages,
              ),
            ),
          ),
        if (mulk != null &&
            mulk.isEnabled &&
            routinesProv.isRoutineCurrentlyActive(mulk))
          _buildOption(
            icon: Icons.nightlight_round,
            iconColor: palette.info,
            iconBgColor: palette.info.withValues(alpha: .12),
            label: 'منجيات الليل — السجدة وتَبارَك',
            desc: 'وقتها الآن حتى الفجر (السجدة 415 + الملك 562)',
            isSelected: false,
            onTap: () => Navigator.pop(
              context,
              ModeSelectorResult(
                mode: AppMode.freeReading,
                targetJumpPage: 415,
                routineTitle: 'منجيات الليل 🌙',
                routineType: 'night_mulk',
                routinePages: mulk.targetPages,
              ),
            ),
          ),
        Divider(color: palette.border, height: 28),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openPlanChooser(context),
                  icon: Icon(
                    Icons.playlist_add_check,
                    size: 16,
                    color: palette.accent,
                  ),
                  label: Text(
                    'أضف أو عدّل خطة',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: palette.text,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: palette.accent.withValues(alpha: 0.5)),
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CreateCompetitionScreen(),
                      ),
                    );
                  },
                  icon: Icon(
                    Icons.emoji_events_outlined,
                    size: 16,
                    color: palette.yellow,
                  ),
                  label: Text(
                    'أنشئ منافسة',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: palette.text,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: palette.yellow.withValues(alpha: 0.5),
                    ),
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildSectionHeader(String title, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
      child: Row(
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: color,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Divider(color: color.withValues(alpha: 0.2), thickness: 1),
          ),
        ],
      ),
    );
  }

  Widget _buildOption({
    required IconData icon,
    Widget? iconWidget,
    required String label,
    required String desc,
    bool isSelected = false,
    bool enabled = true,
    required VoidCallback onTap,
    Widget? trailingAction,
    Widget? trailingWidget,
    Color? iconColor,
    Color? iconBgColor,
    List<PlanStatusSegment>? statusSegments,
    Widget? footer,
  }) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        color: isSelected
            ? palette.accent.withValues(alpha: .12)
            : palette.cardAlt,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: enabled ? onTap : null,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: isSelected
                  ? Border.all(
                      color: palette.accent.withValues(alpha: 0.6),
                      width: 1.5,
                    )
                  : Border.all(color: palette.border),
            ),
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color:
                        iconBgColor ??
                        (isSelected
                            ? palette.accent.withValues(alpha: .12)
                            : palette.text.withValues(alpha: 0.1)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child:
                      iconWidget ??
                      Icon(
                        icon,
                        color:
                            iconColor ??
                            (isSelected
                                ? palette.accent
                                : palette.mutedText),
                        size: 22,
                      ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: enabled
                                    ? palette.text
                                    : palette.mutedText,
                              ),
                            ),
                          ),
                          if (isSelected) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: palette.card,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '✓ مفعّل',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: palette.accent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      if (statusSegments != null)
                        _buildStatusLine(statusSegments)
                      else
                        Text(
                          desc,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.mutedText,
                          ),
                        ),
                      ?footer,
                    ],
                  ),
                ),
                if (trailingWidget != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: trailingWidget,
                  ),
                if (!enabled && trailingAction != null) trailingAction,
                if (!enabled && trailingAction == null)
                  Icon(Icons.lock, color: palette.mutedText, size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openPlanChooser(BuildContext context) {
    Navigator.pop(context);
    PlanChooserDialog.show(context);
  }
}
