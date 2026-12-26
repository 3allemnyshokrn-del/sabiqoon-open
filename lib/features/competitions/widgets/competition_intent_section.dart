import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/models/competition.dart';
import '../competition_standings_source.dart';

class CompetitionIntentSection extends StatefulWidget {
  final List<Competition> competitions;
  final String userId;
  final bool isLoading;
  final bool weeklyFridayWindowOpen;
  final ValueChanged<String> onBrowse;
  final ValueChanged<Competition> onOpen;
  final ValueChanged<Competition> onDetails;
  final CompetitionStandingsSource Function(Competition)? sourceFor;

  /// Off by default: the cards load their rank when the sheet opens and do
  /// not poll it while the sheet stays open (B2-14). When on, at most the
  /// first page of cards refreshes periodically.
  final bool refreshRankPeriodically;
  const CompetitionIntentSection({
    super.key,
    required this.competitions,
    required this.userId,
    required this.onBrowse,
    required this.onOpen,
    required this.onDetails,
    this.isLoading = false,
    this.weeklyFridayWindowOpen = true,
    this.sourceFor,
    this.refreshRankPeriodically = false,
  });

  @override
  State<CompetitionIntentSection> createState() =>
      _CompetitionIntentSectionState();
}

class _CompetitionIntentSectionState extends State<CompetitionIntentSection> {
  static const _batchSize = 10;
  int _visible = _batchSize;
  final Map<String, Stream<CompetitionStanding?>> _standings = {};
  final Map<String, Stream<CompetitionStanding?>> _firstPlaces = {};
  final Map<String, CompetitionStandingsSource> _sources = {};
  final Set<String> _completedVisibleCompetitions = {};

  String _key(Competition competition) =>
      '${widget.userId}:${competition.id}:${competition.cycleId}';

  String _streamKey(
    Competition competition, {
    bool refreshRankPeriodically = true,
  }) =>
      '${_key(competition)}:${refreshRankPeriodically ? 'periodic' : 'initial'}';

  void _recordCompletion(String key, bool isComplete) {
    if (_completedVisibleCompetitions.contains(key) == isComplete) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _completedVisibleCompetitions.contains(key) == isComplete) {
        return;
      }
      setState(() {
        if (isComplete) {
          _completedVisibleCompetitions.add(key);
        } else {
          _completedVisibleCompetitions.remove(key);
        }
      });
    });
  }

  CompetitionStandingsSource _source(
    Competition competition, {
    bool refreshRankPeriodically = true,
  }) => _sources.putIfAbsent(
    _streamKey(competition, refreshRankPeriodically: refreshRankPeriodically),
    () =>
        widget.sourceFor?.call(competition) ??
        FirestoreCompetitionStandings(competition),
  );

  Stream<CompetitionStanding?> _standing(
    Competition competition, {
    bool refreshRankPeriodically = true,
  }) => _standings.putIfAbsent(
    _streamKey(competition, refreshRankPeriodically: refreshRankPeriodically),
    () => _source(competition, refreshRankPeriodically: refreshRankPeriodically)
        .watchUser(
          widget.userId,
          refreshRankPeriodically: refreshRankPeriodically,
        ),
  );

  Stream<CompetitionStanding?> _firstPlace(
    Competition competition, {
    bool refreshRankPeriodically = true,
  }) => _firstPlaces.putIfAbsent(
    _streamKey(competition, refreshRankPeriodically: refreshRankPeriodically),
    () => _source(
      competition,
      refreshRankPeriodically: refreshRankPeriodically,
    ).watchFirstPlace(),
  );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final active =
        widget.competitions
            .where(
              (c) =>
                  c.participants.contains(widget.userId) &&
                  c.status == 'active' &&
                  c.endDate.isAfter(now) &&
                  (!c.isWeeklyFriday || widget.weeklyFridayWindowOpen) &&
                  (c.type == 'hifz' ||
                      c.type == 'recitation' ||
                      c.type == 'tadabbur'),
            )
            .toList()
          ..sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
    final activeKeys = active.map(_key).toSet();
    _completedVisibleCompetitions.removeWhere(
      (key) => !activeKeys.contains(key),
    );
    final visibleActive = active
        .take(_visible)
        .where(
          (competition) =>
              !_completedVisibleCompetitions.contains(_key(competition)),
        )
        .toList();
    // The streams are cached only while their cards are mounted. In
    // particular, watchUser is a per-listener stream; retaining a canceled
    // instance and reusing it if a card re-enters the visible page can fail on
    // a second subscription and keep a stale timer/source alive.
    final periodicRankKeys = widget.refreshRankPeriodically
        ? visibleActive.take(_batchSize).map(_key).toSet()
        : const <String>{};
    bool shouldRefreshRankPeriodically(Competition competition) =>
        periodicRankKeys.contains(_key(competition));
    final visibleStreamKeys = visibleActive
        .map(
          (competition) => _streamKey(
            competition,
            refreshRankPeriodically: shouldRefreshRankPeriodically(competition),
          ),
        )
        .toSet();
    _standings.removeWhere((key, _) => !visibleStreamKeys.contains(key));
    _firstPlaces.removeWhere((key, _) => !visibleStreamKeys.contains(key));
    _sources.removeWhere((key, _) => !visibleStreamKeys.contains(key));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final type in ['hifz', 'recitation', 'tadabbur'])
            Card(
              color: AppPalette.of(context).cardAlt,
              child: ListTile(
                key: ValueKey('browse-$type'),
                leading: Icon(
                  type == 'hifz'
                      ? Icons.emoji_events_outlined
                      : type == 'tadabbur'
                      ? Icons.lightbulb_outline
                      : Icons.menu_book_outlined,
                  color: AppPalette.of(context).yellow,
                ),
                title: Text(switch (type) {
                  'hifz' => 'منافسات الحفظ',
                  'tadabbur' => 'منافسات التدبر',
                  _ => 'منافسات التلاوة',
                }, style: TextStyle(color: AppPalette.of(context).text)),
                trailing: Text(
                  'تصفح',
                  style: TextStyle(color: AppPalette.of(context).accent),
                ),
                onTap: () => widget.onBrowse(type),
              ),
            ),
          if (widget.isLoading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: LinearProgressIndicator(),
            ),
          if (visibleActive.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'منافساتك النشطة',
                  style: TextStyle(color: AppPalette.of(context).yellow),
                ),
              ),
            ),
          if (visibleActive.isEmpty &&
              active.take(_visible).isNotEmpty &&
              _completedVisibleCompetitions.isNotEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'أحسنت! أتممت منافساتك الحالية 👏',
                style: TextStyle(color: AppPalette.of(context).accent),
                textAlign: TextAlign.center,
              ),
            ),
          for (final competition in visibleActive)
            StreamBuilder<CompetitionStanding?>(
              key: ValueKey(
                _streamKey(
                  competition,
                  refreshRankPeriodically: shouldRefreshRankPeriodically(
                    competition,
                  ),
                ),
              ),
              stream: _standing(
                competition,
                refreshRankPeriodically: shouldRefreshRankPeriodically(
                  competition,
                ),
              ),
              builder: (context, snapshot) {
                final standing = snapshot.data;
                return StreamBuilder<CompetitionStanding?>(
                  stream: _firstPlace(
                    competition,
                    refreshRankPeriodically: shouldRefreshRankPeriodically(
                      competition,
                    ),
                  ),
                  builder: (context, leadersSnapshot) {
                    final firstPlace = leadersSnapshot.data;
                    final totalPages = competition.type == 'tadabbur'
                        ? (competition.tadabburEligiblePagesCount ?? 0)
                        : competition.endPage - competition.startPage + 1;
                    final isComplete =
                        standing != null &&
                        totalPages > 0 &&
                        standing.completedPages >= totalPages;
                    final competitionKey = _key(competition);
                    _recordCompletion(competitionKey, isComplete);
                    if (isComplete) return const SizedBox.shrink();
                    final ownRank = standing?.rank;
                    final gap = firstPlace == null || standing == null
                        ? null
                        : (firstPlace.completedPages - standing.completedPages)
                              .clamp(0, totalPages);
                    return Card(
                      color: AppPalette.of(context).accent.withValues(alpha: 0.10),
                      child: Column(
                        children: [
                          ListTile(
                            key: ValueKey('open-competition-${competition.id}'),
                            leading: Icon(
                              Icons.emoji_events,
                              color: AppPalette.of(context).yellow,
                            ),
                            title: Text(
                              competition.displayTitle,
                              style: TextStyle(
                                color: AppPalette.of(context).text,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Text(
                                  switch (competition.type) {
                                    'hifz' => 'حفظ',
                                    'tadabbur' => 'تدبر',
                                    _ => 'تلاوة',
                                  },
                                  style: TextStyle(color: AppPalette.of(context).mutedText),
                                ),
                                Text(
                                  'ترتيبك ${ownRank ?? '—'}/${competition.participantsCount} متنافسون',
                                  style: TextStyle(color: AppPalette.of(context).mutedText),
                                ),
                                Text(
                                  'أنجزت ${standing?.completedPages ?? '—'}/$totalPages صفحة',
                                  style: TextStyle(color: AppPalette.of(context).mutedText),
                                ),
                                Text(
                                  ownRank == 1
                                      ? '🥇 مركزك الأول'
                                      : gap == null
                                      ? leadersSnapshot.hasError
                                            ? 'فارق المركز الأول غير متاح'
                                            : 'جارٍ تحميل فارق المركز الأول'
                                      : '$gap صفحة عن المركز الأول',
                                  style: TextStyle(
                                    color: ownRank == 1
                                        ? AppPalette.of(context).yellow
                                        : AppPalette.of(context).mutedText,
                                    fontWeight: ownRank == 1
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                              ],
                            ),
                            trailing: Icon(
                              Icons.menu_book_outlined,
                              color: AppPalette.of(context).accent,
                            ),
                            onTap: () => widget.onOpen(competition),
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              key: ValueKey(
                                'competition-details-${competition.id}',
                              ),
                              onPressed: () => widget.onDetails(competition),
                              child: Text(
                                'تفاصيل المنافسة',
                                style: TextStyle(color: AppPalette.of(context).accent),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          if (active.length > _visible)
            TextButton(
              onPressed: () => setState(() => _visible += _batchSize),
              child: const Text('عرض المزيد من منافساتك'),
            ),
        ],
      ),
    );
  }
}
