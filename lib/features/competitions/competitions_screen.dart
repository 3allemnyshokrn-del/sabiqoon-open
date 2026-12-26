import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import '../../core/models/competition.dart';
import '../../core/services/competition_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/competition_provider.dart';
import 'competition_details_screen.dart';
import 'create_competition_screen.dart';
import 'competition_rules_screen.dart';
import 'widgets/competition_type_tabs.dart';
import '../home/widgets/competition_progress_dialog.dart';
import '../../core/ui/app_notice.dart';
import '../../core/ui/app_share_action.dart';

class CompetitionsScreen extends StatefulWidget {
  final String initialType;
  const CompetitionsScreen({super.key, this.initialType = 'hifz'});

  @override
  State<CompetitionsScreen> createState() => _CompetitionsScreenState();
}

class _CompetitionsScreenState extends State<CompetitionsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late CompetitionProvider _competitionProvider;
  String? _catalogUid;
  List<String> _catalogAssistants = const [];
  bool _catalogIsAdmin = false;
  int _catalogRequest = 0;
  bool _mineOnly = false;
  bool _showFinished = false;
  List<Competition> _history = const [];
  CompetitionHistoryCursor? _historyCursor;
  DateTime _historyBefore = DateTime.now();
  int _historyRequest = 0;
  bool _historyLoading = false;
  bool _historyFailed = false;

  @override
  void initState() {
    super.initState();
    _competitionProvider = context.read<CompetitionProvider>();
    final index = CompetitionTypeTabs.types.indexOf(widget.initialType);
    _tabController = TabController(
      length: 4,
      vsync: this,
      initialIndex: index < 0 ? 0 : index,
    );
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthProvider>();
    final uid = auth.user?.uid;
    final assistants = auth.user?.assistants ?? const <String>[];
    final isAdmin = auth.isAdmin;
    if (uid == _catalogUid &&
        isAdmin == _catalogIsAdmin &&
        listEquals(assistants, _catalogAssistants)) {
      return;
    }
    _catalogUid = uid;
    _catalogAssistants = List.of(assistants);
    _catalogIsAdmin = isAdmin;
    _resetHistory();
    final request = ++_catalogRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != _catalogRequest) return;
      if (uid == null) {
        _competitionProvider.detachCatalog();
      } else {
        _competitionProvider.attachCatalog(
          uid,
          assistantIds: _catalogAssistants,
          isAdmin: isAdmin,
        );
        if (_showFinished) unawaited(_loadHistory());
      }
    });
  }

  @override
  void dispose() {
    _competitionProvider.detachCatalog();
    _tabController.dispose();
    super.dispose();
  }

  void _resetHistory() {
    _historyRequest++;
    _historyBefore = DateTime.now();
    _historyCursor = null;
    _history = const [];
    _historyLoading = false;
    _historyFailed = false;
  }

  void _setFilters({required bool mine, required bool finished}) {
    if (_mineOnly == mine && _showFinished == finished) return;
    setState(() {
      _mineOnly = mine;
      _showFinished = finished;
      _resetHistory();
    });
    if (finished) unawaited(_loadHistory());
  }

  Future<void> _loadHistory() async {
    final uid = _catalogUid;
    if (uid == null || _historyLoading) return;
    final request = _historyRequest;
    setState(() {
      _historyLoading = true;
      _historyFailed = false;
    });

    try {
      final page = await _competitionProvider.loadCompetitionHistory(
        uid,
        assistantIds: _catalogAssistants,
        isAdmin: _catalogIsAdmin,
        membershipsOnly: _mineOnly,
        before: _historyBefore,
        after: _historyCursor,
      );
      if (!mounted || request != _historyRequest) return;
      final seen = _history.map((competition) => competition.id).toSet();
      setState(() {
        _history = [
          ..._history,
          ...page.competitions.where((competition) => seen.add(competition.id)),
        ];
        _historyCursor = page.nextCursor;
        _historyLoading = false;
      });
    } catch (error) {
      if (!mounted || request != _historyRequest) return;
      debugPrint('Error loading competition history: $error');
      setState(() {
        _historyLoading = false;
        _historyFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final currentUserId = auth.user?.uid ?? '';
    final currentUserAssistants = auth.user?.assistants ?? [];
    final isAdmin = auth.isAdmin;

    bool canSeeCompetition(Competition c) {
      if (currentUserId.isEmpty) return false;
      if (isAdmin || c.participants.contains(currentUserId)) return true;
      if (c.isGlobal) return true;
      if (c.creatorId == currentUserId) return true;
      if (currentUserAssistants.contains(c.creatorId)) return true;
      return false;
    }

    return Scaffold(
          appBar: AppBar(
            title: Text(
              'المنافسات',
              style: TextStyle(
                color: AppPalette.of(context).text,
                fontWeight: FontWeight.bold,
                fontSize: 18,
                fontFamily: 'Cairo',
              ),
            ),
            actions: [
              AppShareIconButton(color: AppPalette.of(context).accent),
              IconButton(
                onPressed: () {
                  if (currentUserId.isNotEmpty) {
                    showDialog(
                      context: context,
                      builder: (ctx) => CompetitionProgressDialog(
                        currentUserId: currentUserId,
                      ),
                    );
                  }
                },
                icon: Icon(Icons.auto_graph, color: AppPalette.of(context).accent),
                tooltip: 'متابعة التقدم',
              ),
              IconButton(
                icon: Icon(Icons.info_outline, color: AppPalette.of(context).accent),
                tooltip: 'قواعد المنافسات',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const CompetitionRulesScreen(),
                  ),
                ),
              ),
            ],
            bottom: CompetitionTypeTabs(
              selectedType: CompetitionTypeTabs.types[_tabController.index],
              onSelected: (type) => _tabController.animateTo(
                CompetitionTypeTabs.types.indexOf(type),
              ),
            ),
          ),
          body: Consumer<CompetitionProvider>(
            builder: (context, provider, _) {
              if (!_showFinished &&
                  provider.isLoading &&
                  provider.allCompetitions.isEmpty) {
                return const Center(
                  child: CircularProgressIndicator(),
                );
              }

              bool isCompCompleted(Competition c) =>
                  c.status == 'completed' || c.endDate.isBefore(DateTime.now());

              final allComps = <String, Competition>{
                for (final c in [
                  if (_showFinished)
                    ..._history
                  else ...[
                    ...provider.allCompetitions,
                    ...provider.userCompetitions,
                  ],
                ])
                  if (canSeeCompetition(c)) c.id: c,
              }.values.toList();

              return Column(
                children: [
                  if (_tabController.index < 3)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          _buildFilterChip(
                            'الكل',
                            !_mineOnly && !_showFinished,
                            () => _setFilters(mine: false, finished: false),
                          ),
                          _buildFilterChip(
                            'منافساتي',
                            _mineOnly,
                            () => _setFilters(
                              mine: !_mineOnly,
                              finished: _showFinished,
                            ),
                          ),
                          _buildFilterChip(
                            'المنتهية',
                            _showFinished,
                            () => _setFilters(
                              mine: _mineOnly,
                              finished: !_showFinished,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        for (final type in ['hifz', 'recitation', 'tadabbur'])
                          _buildCompetitionsList(
                            allComps
                                .where(
                                  (c) =>
                                      c.type == type &&
                                      (_showFinished || !isCompCompleted(c)) &&
                                      (!_mineOnly ||
                                          c.participants.contains(
                                            currentUserId,
                                          )),
                                )
                                .toList(),
                            currentUserId,
                            isMyTab: _mineOnly,
                          ),
                        for (final label in ['الحديث'])
                          Center(
                            child: Text(
                              'منافسات $label قريبًا',
                              style: TextStyle(
                                color: AppPalette.of(context).mutedText,
                                fontFamily: 'Cairo',
                                fontSize: 18,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_showFinished && _tabController.index < 3)
                    if (_historyLoading)
                      const LinearProgressIndicator()
                    else if (_historyFailed || _historyCursor != null)
                      SafeArea(
                        top: false,
                        child: TextButton(
                          onPressed: _loadHistory,
                          child: Text(
                            _historyFailed ? 'إعادة المحاولة' : 'تحميل المزيد',
                          ),
                        ),
                      ),
                ],
              );
            },
          ),
          floatingActionButton:
              auth.canCreateCompetitions && _tabController.index < 3
              ? FloatingActionButton.extended(
                  onPressed: () async {
                    final createdType = await Navigator.of(context)
                        .push<String>(
                          MaterialPageRoute<String>(
                            builder: (context) => CreateCompetitionScreen(
                              initialType: CompetitionTypeTabs
                                  .types[_tabController.index],
                            ),
                          ),
                        );
                    if (!mounted ||
                        createdType == null ||
                        !CompetitionTypeTabs.types
                            .take(3)
                            .contains(createdType)) {
                      return;
                    }
                    _setFilters(mine: false, finished: false);
                    _tabController.animateTo(
                      CompetitionTypeTabs.types.indexOf(createdType),
                    );
                  },
                  foregroundColor: AppPalette.of(context).onAccent,
                  backgroundColor: AppPalette.of(context).accent,
                  icon: const Icon(Icons.add),
                  label: Text(
                    'إنشاء منافسة جديدة',
                    style: TextStyle(
                      color: AppPalette.of(context).onAccent,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                    ),
                  ),
                )
              : null,
        );
  }

  Widget _buildFilterChip(String label, bool isSelected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: isSelected ? AppPalette.of(context).accent : AppPalette.of(context).mutedText,
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          fontFamily: 'Cairo',
        ),
      ),
      selected: isSelected,
      selectedColor: AppPalette.of(context).accent.withValues(alpha: 0.08),
      backgroundColor: AppPalette.of(context).card,
      side: BorderSide(
        color: isSelected ? AppPalette.of(context).accent : AppPalette.of(context).border,
        width: isSelected ? 1.5 : 0.5,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      onSelected: (_) => onTap(),
    );
  }

  Widget _buildCompetitionsList(
    List<Competition> list,
    String currentUserId, {
    required bool isMyTab,
  }) {
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isMyTab ? Icons.emoji_events_outlined : Icons.explore_outlined,
              size: 64,
              color: AppPalette.of(context).mutedText,
            ),
            const SizedBox(height: 16),
            Text(
              isMyTab ? 'لم تنضم إلى أي منافسة بعد' : 'لا توجد منافسات حالياً',
              style: TextStyle(
                color: AppPalette.of(context).mutedText,
                fontSize: 16,
                fontFamily: 'Cairo',
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final comp = list[index];
        final isJoined = comp.participants.contains(currentUserId);
        return _CompetitionCard(
          comp: comp,
          currentUserId: currentUserId,
          isJoined: isJoined,
        );
      },
    );
  }
}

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
        return const Center(
          child: CircularProgressIndicator(),
        );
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
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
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

class _ResponsiveCompetitionHeader extends StatelessWidget {
  final Competition comp;
  final bool isCompleted;
  final bool isExpanded;
  final bool isJoined;
  final Stream<bool>? personalCompletionStream;
  final bool isJoiningCompetition;
  final VoidCallback onReactivate;
  final VoidCallback onJoin;

  const _ResponsiveCompetitionHeader({
    required this.comp,
    required this.isCompleted,
    required this.isExpanded,
    required this.isJoined,
    required this.personalCompletionStream,
    required this.isJoiningCompetition,
    required this.onReactivate,
    required this.onJoin,
  });

  Widget _badge({
    required Widget child,
    required Color color,
    required Color borderColor,
    EdgeInsets margin = EdgeInsets.zero,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      margin: margin,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: borderColor, width: 0.5),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canReactivate = comp.canBeManuallyReactivatedBy(
      actorUid: auth.user?.uid,
      isAdmin: auth.isAdmin,
    );
    final typeBadge = _badge(
      color: switch (comp.type) {
        'hifz' => AppPalette.of(context).info.withValues(alpha: 0.12),
        'tadabbur' => AppPalette.of(context).violet.withValues(alpha: 0.12),
        _ => AppPalette.of(context).warning.withValues(alpha: 0.12),
      },
      borderColor: switch (comp.type) {
        'hifz' => AppPalette.of(context).info,
        'tadabbur' => AppPalette.of(context).violet,
        _ => AppPalette.of(context).warning,
      },
      margin: const EdgeInsets.only(left: 8),
      child: Text(
        switch (comp.type) {
          'hifz' => 'حفظ 📖',
          'tadabbur' => 'تدبر 💡',
          _ => 'تلاوة 🎙️',
        },
        style: TextStyle(
          color: switch (comp.type) {
            'hifz' => AppPalette.of(context).info,
            'tadabbur' => AppPalette.of(context).violet,
            _ => AppPalette.of(context).warning,
          },
          fontSize: 10,
          fontWeight: FontWeight.bold,
          fontFamily: 'Cairo',
        ),
      ),
    );

    final creatorIsAdmin = comp.creatorRole == 'admin';
    final creatorLabel = creatorIsAdmin ? 'من إنشاء المشرف' : 'من إنشاء مساعد';
    final creatorBadge = Tooltip(
      message: creatorLabel,
      child: _badge(
        color: creatorIsAdmin
            ? AppPalette.of(context).yellow.withValues(alpha: 0.12)
            : AppPalette.of(context).info.withValues(alpha: 0.12),
        borderColor: creatorIsAdmin
            ? AppPalette.of(context).yellow.withValues(alpha: 0.7)
            : AppPalette.of(context).info.withValues(alpha: 0.7),
        margin: const EdgeInsets.only(left: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              creatorIsAdmin ? Icons.shield_outlined : Icons.person_outline,
              size: 11,
              color: creatorIsAdmin ? AppPalette.of(context).yellow : AppPalette.of(context).info,
              semanticLabel: creatorLabel,
            ),
            const SizedBox(width: 3),
            Text(
              creatorLabel,
              style: TextStyle(
                color: creatorIsAdmin
                    ? AppPalette.of(context).yellow
                    : AppPalette.of(context).info,
                fontSize: 9,
                fontWeight: FontWeight.bold,
                fontFamily: 'Cairo',
              ),
            ),
          ],
        ),
      ),
    );

    final competitionTitle = comp.displayTitle.trim();
    final displayTitle = competitionTitle.isNotEmpty
        ? competitionTitle
        : 'منافسة من ص ${comp.startPage} إلى ص ${comp.endPage}';
    final title = Text(
      displayTitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      semanticsLabel: displayTitle,
      style: TextStyle(
        color: AppPalette.of(context).text,
        fontSize: 14,
        fontWeight: FontWeight.bold,
        fontFamily: 'Cairo',
      ),
    );

    final durationBadge = _badge(
      color: AppPalette.of(context).accent.withValues(alpha: 0.12),
      borderColor: AppPalette.of(context).accent.withValues(alpha: 0.3),
      child: Text(
        '${comp.durationDays} يوم',
        style: TextStyle(
          color: AppPalette.of(context).accent,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          fontFamily: 'Cairo',
        ),
      ),
    );

    final cycleBadge = comp.isWeeklyFriday
        ? _badge(
            color: AppPalette.of(context).info.withValues(alpha: 0.12),
            borderColor: AppPalette.of(context).info.withValues(alpha: 0.3),
            child: Text(
              'الدورة ${comp.cycleNumber}',
              style: TextStyle(
                color: AppPalette.of(context).info,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                fontFamily: 'Cairo',
              ),
            ),
          )
        : null;

    final statusBadge = _badge(
      color: isCompleted
          ? AppPalette.of(context).danger.withValues(alpha: 0.12)
          : AppPalette.of(context).success.withValues(alpha: 0.12),
      borderColor: isCompleted ? AppPalette.of(context).danger : AppPalette.of(context).success,
      child: Text(
        isCompleted ? 'منتهي 🔴' : 'نشط 🟢',
        style: TextStyle(
          color: isCompleted ? AppPalette.of(context).danger : AppPalette.of(context).success,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          fontFamily: 'Cairo',
        ),
      ),
    );

    final completionBadge = isJoined && personalCompletionStream != null
        ? StreamBuilder<bool>(
            stream: personalCompletionStream,
            builder: (context, snap) {
              if (snap.data != true) return const SizedBox.shrink();
              return _badge(
                color: AppPalette.of(context).yellow.withValues(alpha: 0.12),
                borderColor: AppPalette.of(context).yellow.withValues(alpha: 0.55),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('🏅', style: TextStyle(fontSize: 11)),
                    SizedBox(width: 3),
                    Text(
                      'تم الإنجاز',
                      style: TextStyle(
                        color: AppPalette.of(context).yellow,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ],
                ),
              );
            },
          )
        : null;

    final actionButton = isCompleted
        ? canReactivate
              ? ElevatedButton(
                  onPressed: onReactivate,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppPalette.of(context).info,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 0,
                    ),
                    minimumSize: const Size(0, 26),
                  ),
                  child: Text(
                    'إعادة تفعيل',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppPalette.of(context).onAccent,
                      fontFamily: 'Cairo',
                    ),
                  ),
                )
              : null
        : !isJoined
        ? ElevatedButton(
            onPressed: isJoiningCompetition ? null : onJoin,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPalette.of(context).accent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
              minimumSize: const Size(0, 26),
            ),
            child: Text(
              'انضمام',
              style: TextStyle(
                fontSize: 10,
                color: AppPalette.of(context).onAccent,
                fontFamily: 'Cairo',
              ),
            ),
          )
        : null;

    final leadingBadges = <Widget>[typeBadge, ?completionBadge, creatorBadge];
    final trailingBadges = <Widget>[
      durationBadge,
      ?cycleBadge,
      statusBadge,
      ?actionButton,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 560;
        final expandIcon = Icon(
          isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
          color: AppPalette.of(context).mutedText,
          semanticLabel: isExpanded
              ? 'طي تفاصيل المنافسة'
              : 'عرض تفاصيل المنافسة',
        );
        if (isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 6),
                  expandIcon,
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.start,
                children: [...leadingBadges, ...trailingBadges],
              ),
            ],
          );
        }
        return Row(
          children: [
            ...leadingBadges,
            Expanded(child: title),
            ...trailingBadges,
            const SizedBox(width: 4),
            expandIcon,
          ],
        );
      },
    );
  }
}
