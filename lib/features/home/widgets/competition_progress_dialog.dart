import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import '../../../providers/competition_provider.dart';
import '../../../core/models/competition.dart';
import '../../competitions/competition_details_screen.dart';
import '../../mushaf/mushaf_screen.dart';
import '../../../core/enums/app_mode.dart';
import '../../../providers/app_mode_provider.dart';
import '../../../core/services/competition_service.dart';
import '../../../core/ui/app_notice.dart';

class CompetitionProgressDialog extends StatelessWidget {
  final String currentUserId;

  const CompetitionProgressDialog({super.key, required this.currentUserId});

  @override
  Widget build(BuildContext context) {
    final compProv = context.read<CompetitionProvider>();
    final activeComps = compProv.userCompetitions
        .where((c) => DateTime.now().isBefore(c.endDate))
        .toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(Icons.emoji_events, color: AppPalette.of(context).accent),
            const SizedBox(width: 8),
            const Flexible(child: Text(
              'منافساتي النشطة',
              style: TextStyle(fontWeight: FontWeight.bold),
            )),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: activeComps.isEmpty
              ? Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'لا توجد منافسات نشطة',
                      style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 14),
                    ),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: activeComps.length,
                  itemBuilder: (context, index) {
                    return _CompetitionCard(
                      competition: activeComps[index],
                      currentUserId: currentUserId,
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }
}

class _CompetitionCard extends StatelessWidget {
  final Competition competition;
  final String currentUserId;

  const _CompetitionCard({
    required this.competition,
    required this.currentUserId,
  });

  @override
  Widget build(BuildContext context) {
    final comp = competition;
    final now = DateTime.now();
    final totalDays = comp.endDate.difference(comp.startDate).inDays;
    final elapsedDays = now.difference(comp.startDate).inDays;
    double timeLeftPercent = 0.0;
    if (totalDays > 0) {
      timeLeftPercent = (1.0 - (elapsedDays / totalDays)).clamp(0.0, 1.0);
    }

    return FutureBuilder<DocumentSnapshot>(
      future: FirebaseFirestore.instance
          .collection('competitions')
          .doc(comp.id)
          .collection('progress')
          .doc(currentUserId)
          .get(),
      builder: (context, snapshot) {
        double progressPercent = 0.0;
        List<int> completedPages = [];
        final totalPages = comp.type == 'tadabbur'
            ? (comp.tadabburEligiblePagesCount ?? 0)
            : comp.endPage - comp.startPage + 1;
        if (snapshot.hasData && snapshot.data!.exists) {
          final pData = snapshot.data!.data() as Map<String, dynamic>?;
          if (_progressBelongsToCurrentCycle(comp, pData)) {
            progressPercent =
                (pData?['progressPercent'] as num?)?.toDouble() ?? 0.0;
            completedPages =
                (pData?['completedPages'] as List?)
                    ?.whereType<num>()
                    .map((e) => e.toInt())
                    .toList() ??
                [];
          }
        }
        final progressData = snapshot.data?.data() as Map<String, dynamic>?;
        final isComplete = comp.type == 'tadabbur'
            ? totalPages > 0 &&
                  _progressBelongsToCurrentCycle(comp, progressData) &&
                  completedPages.toSet().length >= totalPages
            : CompetitionService.isCompetitionCompleteForCycle(
                competitionId: comp.id,
                competitionCycleId: comp.cycleId,
                progressCycleId: progressData?['cycleId'] as String?,
                completedPages: completedPages,
                startPage: comp.startPage,
                endPage: comp.endPage,
              );

        return Card(
          margin: const EdgeInsets.symmetric(vertical: 6),
          shape: RoundedRectangleBorder(
            side: BorderSide(color: AppPalette.of(context).border),
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
          color: AppPalette.of(context).card,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          CompetitionDetailsScreen(competitionId: comp.id),
                    ),
                  );
                },
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              comp.displayTitle,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppPalette.of(context).text,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                fontFamily: 'Cairo',
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: comp.type == 'hifz'
                                  ? AppPalette.of(context).accent.withValues(alpha: 0.12)
                                  : comp.type == 'tadabbur'
                                  ? AppPalette.of(context).violet.withValues(alpha: 0.12)
                                  : AppPalette.of(context).info.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              switch (comp.type) {
                                'hifz' => 'حفظ',
                                'tadabbur' => 'تدبر',
                                _ => 'تلاوة',
                              },
                              style: TextStyle(
                                color: comp.type == 'hifz'
                                    ? AppPalette.of(context).accent
                                    : comp.type == 'tadabbur'
                                    ? AppPalette.of(context).violet
                                    : AppPalette.of(context).info,
                                fontSize: 10,
                                fontFamily: 'Cairo',
                              ),
                            ),
                          ),
                          if (isComplete) const SizedBox(width: 4),
                          if (isComplete)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppPalette.of(context).success.withValues(
                                  alpha: 0.12,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'منجز ✅',
                                style: TextStyle(
                                  color: AppPalette.of(context).success,
                                  fontSize: 10,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              'الوقت المتبقي لانتهاء المنافسة',
                              style: TextStyle(
                                color: AppPalette.of(context).mutedText,
                                fontSize: 10,
                                fontFamily: 'Cairo',
                              ),
                            ),
                          ),
                          Text(
                            '${(timeLeftPercent * 100).toStringAsFixed(0)}%',
                            style: TextStyle(
                              color: AppPalette.of(context).accent,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: timeLeftPercent,
                          minHeight: 4,
                          backgroundColor: AppPalette.of(context).track,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppPalette.of(context).accent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        comp.type == 'tadabbur'
                            ? 'تم إنجاز ${completedPages.toSet().length} من أصل $totalPages صفحات تدبر'
                            : 'تم إنجاز ${completedPages.length} من أصل $totalPages صفحات',
                        style: TextStyle(
                          color: AppPalette.of(context).mutedText,
                          fontSize: 11,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              'إنجازك الفعلي الموثق',
                              style: TextStyle(
                                color: AppPalette.of(context).mutedText,
                                fontSize: 10,
                                fontFamily: 'Cairo',
                              ),
                            ),
                          ),
                          Text(
                            '${progressPercent.toStringAsFixed(1)}%',
                            style: TextStyle(
                              color: AppPalette.of(context).success,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: progressPercent / 100.0,
                          minHeight: 4,
                          backgroundColor: AppPalette.of(context).track,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppPalette.of(context).success,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (comp.type == 'recitation')
                      TextButton.icon(
                        onPressed: () => _navigateToBoardFromCompetition(
                          context,
                          comp,
                          currentUserId,
                        ),
                        icon: Icon(
                          Icons.menu_book,
                          size: 16,
                          color: AppPalette.of(context).accent,
                        ),
                        label: Text(
                          'بسم الله اقرأ',
                          style: TextStyle(
                            color: AppPalette.of(context).accent,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ),
                    if (comp.type == 'hifz')
                      TextButton.icon(
                        onPressed: () => _navigateToHifzFromCompetition(
                          context,
                          comp,
                          currentUserId,
                        ),
                        icon: Icon(
                          Icons.menu_book,
                          size: 16,
                          color: AppPalette.of(context).accent,
                        ),
                        label: Text(
                          'بسم الله اقرأ',
                          style: TextStyle(
                            color: AppPalette.of(context).accent,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ),
                    TextButton.icon(
                      onPressed: () {
                        final navigator = Navigator.of(context);
                        navigator.pop();
                        navigator.push(
                          MaterialPageRoute(
                            builder: (context) => CompetitionDetailsScreen(
                              competitionId: comp.id,
                            ),
                          ),
                        );
                      },
                      icon: Icon(
                        Icons.info_outline,
                        size: 16,
                        color: AppPalette.of(context).info,
                      ),
                      label: Text(
                        'تفاصيل المنافسة',
                        style: TextStyle(
                          color: AppPalette.of(context).info,
                          fontFamily: 'Cairo',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  bool _progressBelongsToCurrentCycle(
    Competition competition,
    Map<String, dynamic>? progress,
  ) {
    final savedCycle = (progress?['cycleId'] as String?)?.trim();
    final progressCycle = savedCycle?.isNotEmpty == true
        ? savedCycle
        : competition.id;
    return progressCycle == competition.cycleId;
  }

  Future<void> _navigateToBoardFromCompetition(
    BuildContext context,
    Competition comp,
    String currentUserId,
  ) async {
    final navigator = Navigator.of(context);
    final compProv = context.read<CompetitionProvider>();
    final modeProv = context.read<AppModeProvider>();

    navigator.pop();

    try {
      final res = await compProv.resolveRecitationCompetitionStart(
        competitionId: comp.id,
        studentId: currentUserId,
      );

      await modeProv.saveLastPosition(
        mode: AppMode.compReading,
        compId: comp.id,
      );

      navigator.push(
        MaterialPageRoute(
          builder: (_) => MushafScreen(
            initialMode: AppMode.compReading,
            initialCompetitionContext: res,
          ),
        ),
      );
    } catch (e) {
      AppNotice.showGlobal(
        SnackBar(
          content: Text(
            'تعذر إطلاق منافسة التلاوة: $e',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    }
  }

  Future<void> _navigateToHifzFromCompetition(
    BuildContext context,
    Competition comp,
    String currentUserId,
  ) async {
    final navigator = Navigator.of(context);
    final compProv = context.read<CompetitionProvider>();
    final modeProv = context.read<AppModeProvider>();

    navigator.pop();

    try {
      final res = await compProv.resolveHifzCompetitionStart(
        competitionId: comp.id,
        studentId: currentUserId,
      );

      await modeProv.saveLastPosition(
        mode: AppMode.compMemorization,
        compId: comp.id,
      );

      navigator.push(
        MaterialPageRoute(
          builder: (_) => MushafScreen(
            initialMode: AppMode.compMemorization,
            initialCompetitionContext: res,
          ),
        ),
      );
    } on NoRecitationPagesRemaining {
      AppNotice.showGlobal(
        const SnackBar(
          content: Text(
            'أحسنت! لقد أكملت جميع صفحات الحفظ في هذه المنافسة.',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    } catch (e) {
      AppNotice.showGlobal(
        SnackBar(
          content: Text(
            'تعذر فتح تحديث الحفظ: $e',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    }
  }
}
