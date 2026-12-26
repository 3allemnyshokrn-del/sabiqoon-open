// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../competitions_screen.dart';

class _CompetitionCard extends StatefulWidget {
  final Competition comp;
  final String currentUserId;
  final bool isJoined;

  const _CompetitionCard({
    required this.comp,
    required this.currentUserId,
    required this.isJoined,
  });

  @override
  State<_CompetitionCard> createState() => _CompetitionCardState();
}

class _CompetitionCardState extends State<_CompetitionCard> {
  bool _isExpanded = false;
  bool _isJoiningCompetition = false;
  Stream<bool>? _personalCompletionStream;

  @override
  void initState() {
    super.initState();
    _initPersonalCompletionStream();
  }

  @override
  void didUpdateWidget(covariant _CompetitionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.comp.id != widget.comp.id ||
        oldWidget.currentUserId != widget.currentUserId ||
        oldWidget.isJoined != widget.isJoined ||
        oldWidget.comp.startPage != widget.comp.startPage ||
        oldWidget.comp.endPage != widget.comp.endPage ||
        oldWidget.comp.cycleId != widget.comp.cycleId ||
        oldWidget.comp.type != widget.comp.type) {
      _initPersonalCompletionStream();
    }
  }

  void _initPersonalCompletionStream() {
    if (widget.isJoined && widget.currentUserId.isNotEmpty) {
      final competition = widget.comp;
      try {
        _personalCompletionStream = FirebaseFirestore.instance
            .collection('competitions')
            .doc(competition.id)
            .collection('progress')
            .doc(widget.currentUserId)
            .snapshots()
            .map((snap) {
              final data = snap.data();
              final completedPages =
                  (data?['completedPages'] as List?)
                      ?.whereType<num>()
                      .map((page) => page.toInt())
                      .toList() ??
                  <int>[];
              if (competition.type == 'tadabbur') {
                final eligibleCount = competition.tadabburEligiblePagesCount;
                return eligibleCount != null &&
                    eligibleCount > 0 &&
                    data?['cycleId'] == competition.cycleId &&
                    completedPages.length >= eligibleCount;
              }
              return CompetitionService.isCompetitionCompleteForCycle(
                competitionId: competition.id,
                competitionCycleId: competition.cycleId,
                progressCycleId: data?['cycleId'] as String?,
                completedPages: completedPages,
                startPage: competition.startPage,
                endPage: competition.endPage,
              );
            });
      } on FirebaseException catch (error) {
        // The completion badge is an optional decoration; keep the list
        // usable if Firebase has not been initialized in a preview/test host.
        debugPrint('Competition completion badge unavailable: $error');
        _personalCompletionStream = null;
      }
    } else {
      _personalCompletionStream = null;
    }
  }

  Future<void> _reactivateCompetition(
    BuildContext context,
    Competition comp,
  ) async {
    BuildContext? dialogCtx;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        dialogCtx = ctx;
        return const Center(child: CircularProgressIndicator());
      },
    );
    try {
      await context.read<CompetitionProvider>().reactivateCompetition(comp.id);
      if (dialogCtx != null && dialogCtx!.mounted) {
        Navigator.of(dialogCtx!).pop();
      }
      if (context.mounted) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('تمت إعادة التفعيل!')),
        );
      }
    } catch (e) {
      if (dialogCtx != null && dialogCtx!.mounted) {
        Navigator.of(dialogCtx!).pop();
      }
      if (context.mounted) {
        AppNotice.show(context, SnackBar(content: Text('خطأ: $e')));
      }
    }
  }

  Future<void> _joinCompetition(BuildContext context, Competition comp) async {
    String? outcome;
    if (mounted) {
      setState(() => _isJoiningCompetition = true);
    }
    BuildContext? dialogCtx;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        dialogCtx = ctx;
        return const Dialog(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text(
                  'جارٍ الانضمام إلى المنافسة...',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 12),
                ),
              ],
            ),
          ),
        );
      },
    );
    try {
      await context.read<CompetitionProvider>().joinCompetition(
        competitionId: comp.id,
        studentId: widget.currentUserId,
      );
      outcome = 'تم الانضمام!';
    } on FirebaseException catch (e) {
      // Keep the raw diagnostic in logs; never surface English SDK text.
      debugPrint('JOIN_COMPETITION_FAILED: ${e.code} ${e.message}');
      if (e.code == 'permission-denied' || e.code == 'unauthenticated') {
        outcome =
            'تعذر الانضمام إلى المنافسة: لا تملك صلاحية الانضمام أو أن جلستك منتهية. تحقق من الحساب ثم حاول مجددًا.';
      } else if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        outcome = 'تعذر الاتصال بالخادم. تحقق من اتصالك ثم حاول مجددًا.';
      } else {
        outcome = 'تعذر الانضمام إلى المنافسة. حاول مرة أخرى.';
      }
    } catch (e) {
      debugPrint('JOIN_COMPETITION_FAILED: $e');
      outcome = 'تعذر الانضمام إلى المنافسة. حاول مرة أخرى.';
    } finally {
      if (dialogCtx != null && dialogCtx!.mounted) {
        Navigator.of(dialogCtx!).pop();
      }
      if (mounted) {
        setState(() => _isJoiningCompetition = false);
      }
    }
    if (mounted) {
      AppNotice.showGlobal(SnackBar(content: Text(outcome)));
    }
  }

  String _formatDate(DateTime dt) {
    return "${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    final comp = widget.comp;
    final isCompleted =
        comp.status == 'completed' || comp.endDate.isBefore(DateTime.now());

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppPalette.of(context).card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.of(context).border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          setState(() {
            _isExpanded = !_isExpanded;
          });
        },
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Collapsed Header
              _ResponsiveCompetitionHeader(
                comp: comp,
                isCompleted: isCompleted,
                isExpanded: _isExpanded,
                isJoined: widget.isJoined,
                personalCompletionStream: _personalCompletionStream,
                isJoiningCompetition: _isJoiningCompetition,
                onReactivate: () => _reactivateCompetition(context, comp),
                onJoin: () => _joinCompetition(context, comp),
              ),

              // Expanded Content
              if (_isExpanded) ...[
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 12),
                Text(
                  comp.displayTitle,
                  style: TextStyle(
                    color: AppPalette.of(context).mutedText,
                    fontSize: 13,
                    fontFamily: 'Cairo',
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.date_range,
                      color: AppPalette.of(context).mutedText,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'الفترة: ${_formatDate(comp.startDate)} - ${_formatDate(comp.endDate)}',
                      style: TextStyle(
                        color: AppPalette.of(context).mutedText,
                        fontSize: 11,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.people,
                      color: AppPalette.of(context).accent,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'المشتركين: ${comp.participantsCount}',
                      style: TextStyle(
                        color: AppPalette.of(context).mutedText,
                        fontSize: 11,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Center(
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) =>
                              CompetitionDetailsScreen(competitionId: comp.id),
                        ),
                      );
                    },
                    icon: Icon(
                      Icons.open_in_new,
                      size: 16,
                      color: AppPalette.of(context).accent,
                    ),
                    label: Text(
                      'عرض التفاصيل ولوحة الشرف',
                      style: TextStyle(
                        color: AppPalette.of(context).accent,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
