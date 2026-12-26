// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// The result summary shown when a session ends.
extension _SessionSummary on _BoardViewerScreenState {
  double _computePercentage(int boardCount, Map<int, int> counts) {
    final totalWeight = counts.entries.fold<int>(
      0,
      (acc, e) =>
          acc +
          (e.value * (_BoardViewerScreenState._severityWeights[e.key] ?? 0)),
    );
    final damping = boardCount > 0 ? math.sqrt(boardCount.toDouble()) : 1.0;
    final deduction = totalWeight / damping;
    return (100.0 - deduction).clamp(0.0, 100.0);
  }

  _SessionSummaryData _computeSessionSummary({
    required Map<int, int> severityCounts,
    required int boardCount,
    required int? sessionSeconds,
    int? requiredCount,
    int? recitedCount,
    int? accreditedCount,
    List<int>? repeatPages,
  }) {
    final total = severityCounts.values.fold(0, (a, b) => a + b);
    final critical = severityCounts[3] ?? 0;
    final pct = _computePercentage(boardCount, severityCounts);

    String gradeText, gradeMessage, gradeIcon;
    Color gradeColor;

    if (pct >= 95) {
      gradeText = 'ممتاز';
      gradeMessage = 'تلاوة متقنة، بارك الله فيك!';
      gradeColor = Colors.green;
      gradeIcon = '🏆';
    } else if (pct >= 85) {
      gradeText = 'جيد جداً';
      gradeMessage = 'أداء جيد، واصل التقدم!';
      gradeColor = Colors.teal;
      gradeIcon = '⭐';
    } else if (pct >= 70) {
      gradeText = 'جيد';
      gradeMessage = 'أحسنت، ركز على مواضع التحسين';
      gradeColor = Colors.orange;
      gradeIcon = '👍';
    } else if (pct >= 50) {
      gradeText = 'يحتاج مراجعة';
      gradeMessage = 'حاول مرة أخرى، ستتحسن بإذن الله';
      gradeColor = Colors.red.shade300;
      gradeIcon = '⚠️';
    } else {
      gradeText = 'إعادة حفظ';
      gradeMessage = 'خذ وقتك في المراجعة ثم عد للتسميع';
      gradeColor = Colors.red;
      gradeIcon = '🔄';
    }

    return _SessionSummaryData(
      totalMistakes: total,
      totalCritical: critical,
      severityCounts: severityCounts,
      boardCount: boardCount,
      sessionSeconds: sessionSeconds,
      percentage: pct,
      gradeText: gradeText,
      gradeMessage: gradeMessage,
      gradeColor: gradeColor,
      gradeIcon: gradeIcon,
      requiredCount: requiredCount,
      recitedCount: recitedCount,
      accreditedCount: accreditedCount,
      repeatPages: repeatPages,
    );
  }

  Future<_SessionSummaryData> _getAggregatedSessionData(
    bool isAssistant,
  ) async {
    final isCompetition = widget.competitionId != null;
    final assistantEvalProvider = isAssistant
        ? context.read<EvaluationProvider>()
        : null;
    final counts = {0: 0, 1: 0, 2: 0, 3: 0};
    int? requiredCount;
    int? recitedCount;
    int? accreditedCount;
    List<int>? repeatPages;
    int? savedSeconds;
    int effectiveBoardCount = (widget.requiredBoards?.length ?? 1).clamp(
      1,
      999,
    );

    if (isCompetition) {
      final reqPages = (widget.requiredBoards ?? _allBoards)
          .where((b) => b.pageNumber != null)
          .map((b) => b.pageNumber!)
          .toSet()
          .toList();
      requiredCount = reqPages.isNotEmpty
          ? reqPages.length
          : (widget.requiredBoards?.length ?? 1);
      recitedCount = _visitedSessionBoardDocIds.length;

      List<int> accreditedPages = [];
      if (widget.sessionId != null) {
        try {
          final compSessionDoc = await FirebaseFirestore.instance
              .collection('competitions')
              .doc(widget.competitionId!)
              .collection('sessions')
              .doc(widget.sessionId!)
              .get();
          if (compSessionDoc.exists) {
            final sData = compSessionDoc.data();
            savedSeconds = savedSessionSeconds(sData);
            if (sData != null) {
              accreditedPages = List<int>.from(
                sData['completedPages'] as List? ?? [],
              );
              if (sData.containsKey('recitedCount')) {
                recitedCount =
                    (sData['recitedCount'] as num?)?.toInt() ?? recitedCount;
              }
              final mistakesData = sData['mistakes'] as Map<String, dynamic>?;
              final mistakesList = mistakesData?['list'] as List? ?? [];
              for (final m in mistakesList) {
                if (m is Map) {
                  final sev = (m['severity'] as num?)?.toInt() ?? 0;
                  counts[sev] = (counts[sev] ?? 0) + 1;
                }
              }
            }
          }
        } catch (_) {}
      }

      accreditedCount = accreditedPages.length;
      repeatPages = reqPages.where((p) => !accreditedPages.contains(p)).toList()
        ..sort();
      final safeAccredited = accreditedPages.length;
      final safeRecited = recitedCount ?? 0;
      effectiveBoardCount = safeAccredited > 0
          ? safeAccredited
          : (safeRecited > 0 ? safeRecited : requiredCount);
    }

    if (!isCompetition || counts.values.every((c) => c == 0)) {
      if (isAssistant) {
        // المساعد: البيانات في الذاكرة (EvaluationProvider)
        final evalProv = assistantEvalProvider!;
        for (final mistake in evalProv.allSessionMistakes) {
          if (evalProv.newMistakeIdsThisSession.contains(mistake.id)) {
            counts[mistake.severity] = (counts[mistake.severity] ?? 0) + 1;
          }
        }
      } else if (!isCompetition) {
        // الطالب في الجلسة العادية: نجلب من Firestore
        final boards = widget.requiredBoards ?? [];
        if (boards.isNotEmpty && widget.studentUid != null) {
          final futures = boards.where((b) => b.id != null).map((board) async {
            final snap = await FirebaseFirestore.instance
                .collection('students')
                .doc(widget.studentUid)
                .collection('evaluations')
                .doc(board.id)
                .collection('mistakes')
                .where('sessionId', isEqualTo: widget.sessionId)
                .get();
            for (final doc in snap.docs) {
              final sev = (doc.data()['severity'] as num?)?.toInt() ?? 0;
              counts[sev] = (counts[sev] ?? 0) + 1;
            }
          });
          await Future.wait(futures);
        }
      }
    }

    if (!isCompetition && widget.sessionId != null) {
      try {
        final saved = await _sessionDocRef.get();
        savedSeconds = savedSessionSeconds(saved.data());
        // The result counts the approved pages, not the requested ones.
        final approved = saved.data()?['completedBoardDocIds'];
        if (approved is List && approved.isNotEmpty) {
          effectiveBoardCount = approved.toSet().length;
        }
      } on FirebaseException {
        // Never substitute the local room timer for a missing final duration.
      }
    }
    return _computeSessionSummary(
      severityCounts: counts,
      boardCount: effectiveBoardCount,
      sessionSeconds: savedSeconds,
      requiredCount: requiredCount,
      recitedCount: recitedCount,
      accreditedCount: accreditedCount,
      repeatPages: repeatPages,
    );
  }

  // â”€â”€â”€ Widget ط§ظ„ط¨ط·ط§ظ‚ط© ط§ظ„ط¬ط¯ظٹط¯ط© â”€â”€â”€
  Widget _buildSessionSummaryCard(_SessionSummaryData data) =>
      Builder(builder: (context) => _summaryCard(AppPalette.of(context), data));

  Widget _summaryCard(AppPalette palette, _SessionSummaryData data) {
    final grade = switch (data.gradeColor) {
      Colors.green => palette.success,
      Colors.teal => palette.accent,
      Colors.orange => palette.warning,
      _ => palette.danger,
    };
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // â”€â”€ Header â”€â”€
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  grade.withValues(alpha: 0.12),
                  grade.withValues(alpha: 0.05),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: grade.withValues(alpha: 0.3)),
            ),
            child: Column(
              children: [
                Text(data.gradeIcon, style: const TextStyle(fontSize: 48)),
                const SizedBox(height: 8),
                Text(
                  data.gradeText,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: grade,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  data.gradeMessage,
                  style: TextStyle(fontSize: 13, color: grade),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // â”€â”€ ظ…ظ‚ظٹط§ط³ ط§ظ„ط¥طھظ‚ط§ظ† â”€â”€
          Row(
            children: [
              Text(
                'مقياس الإتقان',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: palette.mutedText,
                ),
              ),
              const Spacer(),
              Text(
                '${data.percentage.toStringAsFixed(1)}%',
                style: TextStyle(fontWeight: FontWeight.bold, color: grade),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: data.percentage / 100.0,
              backgroundColor: palette.track,
              valueColor: AlwaysStoppedAnimation<Color>(grade),
              minHeight: 12,
            ),
          ),
          const SizedBox(height: 16),

          // â”€â”€ ط¯ظˆط§ط¦ط± ط§ظ„ط£ظ„ظˆط§ظ† â”€â”€
          Text(
            'أخطاء الجلسة (${data.totalMistakes})',
            style: TextStyle(fontSize: 13, color: palette.mutedText),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _ColorBadge(
                color: palette.yellow,
                count: data.severityCounts[0] ?? 0,
                label: 'أصفر',
              ),
              _ColorBadge(
                color: palette.info,
                count: data.severityCounts[1] ?? 0,
                label: 'أزرق',
              ),
              _ColorBadge(
                color: palette.brown,
                count: data.severityCounts[2] ?? 0,
                label: 'بني',
              ),
              _ColorBadge(
                color: palette.danger,
                count: data.severityCounts[3] ?? 0,
                label: 'أحمر',
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (data.requiredCount != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              decoration: BoxDecoration(
                color: palette.cardAlt,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.border),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Text(
                        'المطلوب: ${data.requiredCount}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      Text(
                        'تم تسميعه: ${data.recitedCount ?? 0}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      Text(
                        'المعتمد: ${data.accreditedCount ?? 0}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: palette.success,
                          fontFamily: 'Cairo',
                        ),
                      ),
                    ],
                  ),
                  if (data.repeatPages != null &&
                      data.repeatPages!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'تحتاج إعادة: صفحة ${data.repeatPages!.join('، ')}',
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.danger,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            decoration: BoxDecoration(
              color: palette.cardAlt,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.timer_outlined, size: 16, color: palette.mutedText),
                const SizedBox(width: 4),
                Text(
                  data.sessionSeconds == null
                      ? '—'
                      : _formatDuration(
                          Duration(seconds: data.sessionSeconds!),
                        ),
                  style: TextStyle(color: palette.mutedText),
                ),
                const Spacer(),
                Icon(Icons.auto_stories, size: 16, color: palette.mutedText),
                const SizedBox(width: 4),
                Text(
                  '${data.accreditedCount ?? data.boardCount}',
                  style: TextStyle(color: palette.mutedText),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showDetailedSessionSummary(
    bool isAssistant,
    Session? session, {
    bool navigateAfterDismiss = true,
  }) async {
    if (!mounted) return;
    debugPrint(
      'DEBUG_SESSION: _showDetailedSessionSummary called, isAssistant=$isAssistant, session?.status=${session?.status}',
    );
    setState(() => _isEndingSession = true);

    if (isAssistant) await Future.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;

    final data = await _getAggregatedSessionData(isAssistant);
    if (!mounted) return;

    final isCompetitionSession = widget.competitionId != null;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: _themedReaderDialog(
        (ctx) => AlertDialog(
          title: Text(
            isCompetitionSession
                ? 'نتيجة جلسة تسميع المنافسة'
                : 'نتيجة جلسة التسميع',
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isAssistant
                      ? (isCompetitionSession
                            ? 'تم اعتماد التسميع في المنافسة بنجاح:'
                            : 'تم إنهاء الجلسة بنجاح')
                      : (isCompetitionSession
                            ? 'تم اعتماد تسميعك في المنافسة، وهذه نتيجتك:'
                            : 'قام المساعد بإنهاء الجلسة'),
                ),
                const SizedBox(height: 16),
                Flexible(child: _buildSessionSummaryCard(data)),
              ],
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('موافق'),
            ),
          ],
        ),
      ),
    );

    if (mounted && navigateAfterDismiss) {
      MushafScreen.navigateToMushaf(context);
    }
  }
}
