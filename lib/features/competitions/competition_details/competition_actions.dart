// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../competition_details_screen.dart';

/// The action area at the bottom.
extension _CompetitionActions on _CompetitionDetailsScreenState {
  Widget _buildBottomActionArea(
    Competition comp,
    String currentUserId,
    bool isJoined,
    bool isExpired,
  ) {
    if (isExpired) {
      return Container(
        color: AppPalette.of(context).card,
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          mathMax(20, MediaQuery.of(context).padding.bottom + 12),
        ),
        child: Center(
          child: Text(
            'لقد انتهت هذه المنافسة وتم حجب المشاركات.',
            style: TextStyle(
              color: AppPalette.of(context).danger,
              fontWeight: FontWeight.bold,
              fontSize: 13,
              fontFamily: 'Cairo',
            ),
          ),
        ),
      );
    }

    if (!isJoined) {
      return Container(
        color: AppPalette.of(context).card,
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          mathMax(20, MediaQuery.of(context).padding.bottom + 12),
        ),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isJoiningCompetition
                ? null
                : () async {
                    String? outcome;
                    if (mounted) {
                      setState(() => _isJoiningCompetition = true);
                    }
                    BuildContext? joinDialogCtx;
                    showDialog(
                      context: context,
                      barrierDismissible: false,
                      builder: (ctx) {
                        joinDialogCtx = ctx;
                        return const Dialog(
                          child: Padding(
                            padding: EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(),
                                SizedBox(height: 16),
                                Text(
                                  'جارٍ الانضمام إلى المنافسة...',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 14,
                                  ),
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
                        studentId: currentUserId,
                      );
                      outcome =
                          'تم الانضمام للمنافسة، استعن بالله وابدأ التقدم!';
                    } catch (e) {
                      debugPrint('JOIN_COMPETITION_FAILED: $e');
                      outcome = e is StateError
                          ? e.message
                          : 'تعذر الانضمام إلى المنافسة. حاول مرة أخرى.';
                    } finally {
                      if (joinDialogCtx != null && joinDialogCtx!.mounted) {
                        Navigator.of(joinDialogCtx!).pop();
                      }
                      if (mounted) {
                        setState(() => _isJoiningCompetition = false);
                      }
                    }
                    if (mounted) {
                      AppNotice.showGlobal(SnackBar(content: Text(outcome)));
                    }
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPalette.of(context).accent,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(
              'الانضمام للمنافسة والمشاركة',
              style: TextStyle(
                color: AppPalette.of(context).onAccent,
                fontWeight: FontWeight.bold,
                fontSize: 15,
                fontFamily: 'Cairo',
              ),
            ),
          ),
        ),
      );
    }

    // إذا كان مشتركاً
    return Container(
      color: AppPalette.of(context).card,
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        mathMax(20, MediaQuery.of(context).padding.bottom + 12),
      ),
      child: Row(
        children: [
          if (comp.type == 'tadabbur')
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final provider = context.read<CompetitionProvider>();
                  BuildContext? loadingContext;
                  showDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (dialogContext) {
                      loadingContext = dialogContext;
                      return const Center(child: CircularProgressIndicator());
                    },
                  );
                  try {
                    final launch = await provider
                        .resolveTadabburCompetitionStart(
                          competitionId: comp.id,
                          studentId: currentUserId,
                        );
                    if (loadingContext != null && loadingContext!.mounted) {
                      Navigator.of(loadingContext!).pop();
                    }
                    navigator.push(
                      MaterialPageRoute(
                        builder: (_) => BoardViewerScreen(
                          board: launch.board,
                          partId: launch.board.partId,
                          studentUid: currentUserId,
                          allBoards: [launch.board],
                          requiredBoards: [launch.board],
                          currentBoardIndex: 0,
                          tadabburCompetitionContext: launch,
                        ),
                      ),
                    );
                  } catch (error) {
                    if (loadingContext != null && loadingContext!.mounted) {
                      Navigator.of(loadingContext!).pop();
                    }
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
                },
                icon: Icon(
                  Icons.lightbulb_outline,
                  color: AppPalette.of(context).onAccent,
                ),
                label: Text(
                  'متابعة التدبر',
                  style: TextStyle(
                    color: AppPalette.of(context).onAccent,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPalette.of(context).accent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          if (comp.type == 'hifz')
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () async {
                  final outerContext = context;
                  final user = outerContext.read<AuthProvider>().user;
                  if (user != null && !user.scheduleCompleted) {
                    showDialog(
                      context: outerContext,
                      builder: (dialogContext) => AlertDialog(
                        title: Text(
                          "تنبيه هام",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppPalette.of(context).warning,
                          ),
                        ),
                        content: const Text(
                          "يجب أولاً تحديد مواعيد التسميع المناسبة لك في البروفايل حتى تتمكن من طلب تسميع.",
                          textAlign: TextAlign.center,
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            child: const Text("إلغاء"),
                          ),
                          ElevatedButton(
                            onPressed: () {
                              Navigator.pop(dialogContext);
                              if (outerContext.mounted) {
                                Navigator.push(
                                  outerContext,
                                  MaterialPageRoute(
                                    builder: (_) => const ProfileScreen(),
                                  ),
                                );
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppPalette.of(context).accent,
                            ),
                            child: Text(
                              "حسناً",
                              style: TextStyle(
                                color: AppPalette.of(context).onAccent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                    return;
                  }

                  showDialog(
                    context: context,
                    barrierDismissible: true,
                    builder: (_) =>
                        const Center(child: CircularProgressIndicator()),
                  );
                  final navigator = Navigator.of(context);

                  int pageToStart = comp.startPage;
                  List<int> missingPages = [];
                  try {
                    final target =
                        await CompetitionService.resolveRecitationRequestTarget(
                          comp: comp,
                          studentId: currentUserId,
                          firestore: _firestore,
                        );
                    pageToStart = target.pageToStart;
                    missingPages = target.missingPages;
                  } catch (e) {
                    debugPrint('Error fetching progress: $e');
                  }

                  if (mounted) {
                    navigator.pop();

                    final sessionProv = context.read<SessionProvider>();
                    try {
                      bool hasActive = false;
                      for (int attempt = 0; attempt < 3; attempt++) {
                        final activeToken = await sessionProv
                            .findActiveRecitationRequest(currentUserId);
                        if (activeToken == null) {
                          hasActive = false;
                          break;
                        }
                        hasActive = true;
                        if (!mounted) return;
                        final proceed = await showActiveRequestWarning(
                          context,
                          sessionProv,
                          activeToken,
                          actingUid: currentUserId,
                        );
                        if (!proceed || !mounted) return;
                      }
                      if (hasActive) {
                        final stillActive = await sessionProv
                            .findActiveRecitationRequest(currentUserId);
                        if (stillActive != null) {
                          if (mounted) {
                            AppNotice.show(
                              context,
                              const SnackBar(
                                content: Text(
                                  'تعذر إلغاء الطلب النشط حالياً، يرجى المحاولة مرة أخرى لاحقاً.',
                                ),
                              ),
                            );
                          }
                          return;
                        }
                      }

                      if (!mounted) return;
                      showHifzRequestDialog(
                        context: context,
                        competition: comp,
                        studentId: currentUserId,
                        suggestedStartPage: pageToStart,
                        missingPages: missingPages,
                        firestore: _firestore,
                      );
                    } catch (e) {
                      if (mounted) {
                        AppNotice.show(
                          context,
                          SnackBar(
                            content: Text(
                              'حدث خطأ أثناء فحص الطلبات النشطة: $e',
                            ),
                          ),
                        );
                      }
                    }
                  }
                },
                icon: Icon(
                  Icons.record_voice_over,
                  color: AppPalette.of(context).onAccent,
                  size: 20,
                ),
                label: Text(
                  'طلب تسميع',
                  style: TextStyle(
                    color: AppPalette.of(context).onAccent,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPalette.of(context).accent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          if (comp.type == 'recitation')
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final compProv = context.read<CompetitionProvider>();
                  final appModeProvider = context.read<AppModeProvider>();

                  BuildContext? dialogContext;
                  showDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (dContext) {
                      dialogContext = dContext;
                      return const Center(child: CircularProgressIndicator());
                    },
                  );

                  try {
                    final resolvedContext = await compProv
                        .resolveRecitationCompetitionStart(
                          competitionId: comp.id,
                          studentId: currentUserId,
                        );

                    if (dialogContext != null && dialogContext!.mounted) {
                      Navigator.of(dialogContext!).pop();
                    }

                    await appModeProvider.saveLastPosition(
                      mode: AppMode.compReading,
                      compId: comp.id,
                    );

                    navigator.push(
                      MaterialPageRoute(
                        builder: (_) => MushafScreen(
                          initialMode: AppMode.compReading,
                          initialCompetitionContext: resolvedContext,
                        ),
                      ),
                    );
                  } catch (e) {
                    if (dialogContext != null && dialogContext!.mounted) {
                      Navigator.of(dialogContext!).pop();
                    }
                    AppNotice.showGlobal(
                      SnackBar(
                        content: Text(
                          'تعذر إطلاق منافسة التلاوة: $e',
                          style: const TextStyle(fontFamily: 'Cairo'),
                        ),
                      ),
                    );
                  }
                },
                icon: Icon(
                  Icons.play_circle_fill,
                  color: AppPalette.of(context).onAccent,
                  size: 20,
                ),
                label: Text(
                  'بدء القراءة والتلاوة',
                  style: TextStyle(
                    color: AppPalette.of(context).onAccent,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPalette.of(context).accent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
