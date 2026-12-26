import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../competition_standings_source.dart';

class CompetitionLeaderboard extends StatefulWidget {
  final CompetitionStandingsSource source;
  final String currentUserId;
  final String currentUserName;
  final bool isJoined;
  final bool showQuality;
  final int? totalPages;
  const CompetitionLeaderboard({
    super.key,
    required this.source,
    required this.currentUserId,
    required this.currentUserName,
    required this.isJoined,
    this.showQuality = true,
    this.totalPages,
  });

  @override
  State<CompetitionLeaderboard> createState() => _CompetitionLeaderboardState();
}

class _CompetitionLeaderboardState extends State<CompetitionLeaderboard> {
  StreamSubscription<CompetitionStandingsPage>? _subscription;
  Stream<CompetitionStanding?>? _userStream;
  CompetitionStandingsPage? _first;
  final List<CompetitionStanding> _additional = [];
  Object? _cursor;
  Object? _error;
  String? _moreError;
  bool _hasMore = false;
  bool _loadingMore = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _listen();
    _listenUser();
  }

  void _listenUser() {
    _userStream = widget.currentUserId.isEmpty
        ? null
        : widget.source.watchUser(widget.currentUserId);
  }

  @override
  void didUpdateWidget(CompetitionLeaderboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) _listen();
    if (oldWidget.source != widget.source ||
        oldWidget.currentUserId != widget.currentUserId) {
      _listenUser();
    }
  }

  void _listen() {
    _subscription?.cancel();
    _generation++;
    _first = null;
    _error = null;
    _additional.clear();
    _loadingMore = false;
    _subscription = widget.source.watchLeaders().listen(
      (page) {
        if (!mounted) return;
        setState(() {
          _generation++;
          _first = page;
          _additional.clear();
          _cursor = page.cursor;
          _hasMore = page.hasMore;
          _loadingMore = false;
          _error = null;
          _moreError = null;
        });
      },
      onError: (Object error) {
        if (mounted) setState(() => _error = error);
      },
    );
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _cursor == null) return;
    final generation = _generation;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final page = await widget.source.loadMore(_cursor!);
      if (!mounted || generation != _generation) return;
      setState(() {
        _additional.addAll(page.entries);
        _cursor = page.cursor;
        _hasMore = page.hasMore;
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _moreError = 'تعذر تحميل المزيد. حاول مجددًا.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loadingMore = false);
      }
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final byUser = <String, CompetitionStanding>{
      for (final entry in [...?_first?.entries, ..._additional])
        entry.userId: entry,
    };
    final entries = byUser.values.toList();
    final myCalculatedStanding = _first?.hasCalculatedRanks == true
        ? byUser[widget.currentUserId]
        : null;
    return Column(
      children: [
        if (widget.isJoined && widget.currentUserId.isNotEmpty)
          StreamBuilder<CompetitionStanding?>(
            stream: _userStream,
            builder: (context, snapshot) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: myCalculatedStanding == null && snapshot.hasError
                  ? Text(
                      'تعذر تحميل موضعك الآن',
                      style: TextStyle(color: AppPalette.of(context).warning),
                    )
                  : myCalculatedStanding == null &&
                        snapshot.connectionState == ConnectionState.waiting
                  ? Text(
                      'جارٍ تحميل موضعك…',
                      style: TextStyle(color: AppPalette.of(context).mutedText),
                    )
                  : CompetitionStandingTile(
                      key: const ValueKey('my-competition-standing'),
                      standing:
                          myCalculatedStanding ??
                          snapshot.data ??
                          CompetitionStanding(userId: widget.currentUserId),
                      name: widget.currentUserName,
                      isMe: true,
                      showQuality: widget.showQuality,
                      pinned: true,
                      isComplete: _isComplete(snapshot.data),
                    ),
            ),
          ),
        Expanded(
          child: _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'تعذر تحميل الترتيب',
                        style: TextStyle(color: AppPalette.of(context).mutedText),
                      ),
                      TextButton(
                        onPressed: () => setState(_listen),
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                )
              : _first == null
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  itemCount: entries.length + 1,
                  itemBuilder: (context, index) {
                    if (index == entries.length) {
                      if (_hasMore) {
                        return Column(
                          children: [
                            if (_moreError != null)
                              Text(
                                _moreError!,
                                style: TextStyle(
                                  color: AppPalette.of(context).warning,
                                ),
                              ),
                            TextButton.icon(
                              key: const ValueKey('more-competitors'),
                              onPressed: _loadingMore ? null : _loadMore,
                              icon: _loadingMore
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.expand_more),
                              label: const Text('عرض المزيد من المتنافسين'),
                            ),
                          ],
                        );
                      }
                      return entries.isEmpty
                          ? Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'لا يوجد ترتيب مسجل لهذه الدورة بعد',
                                style: TextStyle(color: AppPalette.of(context).mutedText),
                              ),
                            )
                          : const SizedBox.shrink();
                    }
                    final entry = entries[index];
                    final isMe = entry.userId == widget.currentUserId;
                    return FutureBuilder<String>(
                      future: isMe
                          ? Future.value(widget.currentUserName)
                          : widget.source.userName(entry.userId),
                      builder: (context, name) => CompetitionStandingTile(
                        key: ValueKey('standing-${entry.userId}'),
                        standing: entry,
                        name: name.data ?? 'متنافس',
                        isMe: isMe,
                        showQuality: widget.showQuality,
                        isComplete: _isComplete(entry),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  bool _isComplete(CompetitionStanding? standing) =>
      standing != null &&
      widget.totalPages != null &&
      widget.totalPages! > 0 &&
      standing.completedPages >= widget.totalPages!;
}

class CompetitionStandingTile extends StatelessWidget {
  final CompetitionStanding standing;
  final String name;
  final bool isMe;
  final bool pinned;
  final bool showQuality;
  final bool isComplete;
  const CompetitionStandingTile({
    super.key,
    required this.standing,
    required this.name,
    this.isMe = false,
    this.pinned = false,
    this.showQuality = true,
    this.isComplete = false,
  });

  @override
  Widget build(BuildContext context) {
    final podium = standing.rank != null && standing.rank! <= 3;
    final color = isMe
        ? AppPalette.of(context).accent
        : podium
        ? AppPalette.of(context).yellow
        : AppPalette.of(context).mutedText;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isComplete
            ? AppPalette.of(context).success.withValues(alpha: 0.10)
            : isMe
            ? AppPalette.of(context).accent.withValues(alpha: 0.10)
            : AppPalette.of(context).card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isComplete
              ? AppPalette.of(context).success
              : isMe
              ? AppPalette.of(context).accent
              : AppPalette.of(context).border,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              standing.rank == null ? '—' : '#${standing.rank}',
              textAlign: TextAlign.center,
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${pinned ? 'موضعك · ' : ''}${standing.isCreator ? '👑 ' : ''}$name${isMe ? ' (أنت)' : ''}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontWeight: FontWeight.bold),
                ),
                Text(
                  '${standing.completedPages} صفحة معتمدة',
                  style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 12),
                ),
                if (isComplete)
                  Text(
                    '👏 تم الإنجاز',
                    style: TextStyle(
                      color: AppPalette.of(context).success,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                if (showQuality && standing.severity.values.any((n) => n > 0))
                  Text(
                    [
                      for (final entry in standing.severity.entries)
                        if (entry.value > 0 &&
                            ['0', '1', '2', '3'].contains(entry.key))
                          '${['🟡', '🔵', '🟤', '🔴'][int.parse(entry.key)]}${entry.value}',
                    ].join('  '),
                    style: const TextStyle(fontSize: 11),
                  ),
                if (standing.rank == null)
                  Text(
                    'الترتيب قيد التحديث',
                    style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 11),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${standing.percent.toStringAsFixed(0)}%',
                style: TextStyle(color: color, fontWeight: FontWeight.bold),
              ),
              if (showQuality && standing.quality != null)
                Text(
                  'إتقان ${standing.quality!.toStringAsFixed(0)}%',
                  style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 11),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
