import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';

import '../../../core/models/competition.dart';
import '../competition_standings_source.dart';

/// Pages that make up a competition's size. This is the denominator that
/// [CompetitionStanding.fromData] uses for its percentage, so the "X من Y"
/// label always describes the same total as the percentage shown beside it.
int competitionSizeInPages(Competition competition) =>
    competition.type == 'tadabbur'
    ? (competition.tadabburEligiblePagesCount ?? 0)
    : competition.endPage - competition.startPage + 1;

/// Date as yyyy/MM/dd, the same format the details screen already uses.
String formatCompetitionDate(DateTime date) =>
    '${date.year}/${date.month.toString().padLeft(2, '0')}/'
    '${date.day.toString().padLeft(2, '0')}';

enum CompetitionTimePhase { upcoming, running, ended }

/// Where a competition stands in time, computed from its stored start and end
/// dates. Day counts use calendar dates, so they match what the calendar shows.
class CompetitionTimeProgress {
  final CompetitionTimePhase phase;

  /// Share of the competition window that has passed, from 0 to 1.
  final double elapsedFraction;

  /// Whole percent for the label. It floors, so it reads 100 only once the
  /// end time has passed.
  final int percent;

  /// Calendar days from today to the start date.
  final int daysUntilStart;

  /// Calendar days from today to the end date.
  final int daysRemaining;

  const CompetitionTimeProgress._({
    required this.phase,
    required this.elapsedFraction,
    required this.percent,
    required this.daysUntilStart,
    required this.daysRemaining,
  });

  factory CompetitionTimeProgress.compute({
    required DateTime startDate,
    required DateTime endDate,
    required DateTime now,
  }) {
    final phase = now.isBefore(startDate)
        ? CompetitionTimePhase.upcoming
        : now.isAfter(endDate)
        ? CompetitionTimePhase.ended
        : CompetitionTimePhase.running;

    final double fraction;
    final int percent;
    switch (phase) {
      case CompetitionTimePhase.upcoming:
        fraction = 0;
        percent = 0;
      case CompetitionTimePhase.ended:
        fraction = 1;
        percent = 100;
      case CompetitionTimePhase.running:
        final spanMicros = endDate.difference(startDate).inMicroseconds;
        if (spanMicros <= 0) {
          // A zero-length window has no time left to pass.
          fraction = 1;
          percent = 100;
        } else {
          final elapsedMicros = now.difference(startDate).inMicroseconds;
          fraction = elapsedMicros / spanMicros;
          percent = elapsedMicros * 100 ~/ spanMicros;
        }
    }

    return CompetitionTimeProgress._(
      phase: phase,
      elapsedFraction: fraction,
      percent: percent,
      daysUntilStart: _calendarDaysBetween(now, startDate),
      daysRemaining: _calendarDaysBetween(now, endDate),
    );
  }

  /// Arabic status line shown beside the time bar.
  String get statusText => switch (phase) {
    CompetitionTimePhase.upcoming =>
      daysUntilStart <= 0
          ? 'تبدأ اليوم'
          : 'تبدأ بعد ${_countAfterBa(daysUntilStart)}',
    CompetitionTimePhase.running =>
      daysRemaining <= 0
          ? 'ينتهي اليوم'
          : 'باقي ${_countRemaining(daysRemaining)}',
    CompetitionTimePhase.ended => 'انتهت',
  };

  static int _calendarDaysBetween(DateTime from, DateTime to) {
    final fromDay = DateTime.utc(from.year, from.month, from.day);
    final toDay = DateTime.utc(to.year, to.month, to.day);
    return toDay.difference(fromDay).inDays;
  }
}

/// Day count after بعد: "يوم"، "يومين"، "3 أيام"، "11 يومًا".
String _countAfterBa(int days) => switch (days) {
  1 => 'يوم',
  2 => 'يومين',
  >= 3 && <= 10 => '$days أيام',
  _ => '$days يومًا',
};

/// Day count after باقي: "يوم"، "يومان"، "3 أيام"، "11 يومًا".
String _countRemaining(int days) => switch (days) {
  1 => 'يوم',
  2 => 'يومان',
  >= 3 && <= 10 => '$days أيام',
  _ => '$days يومًا',
};

TextStyle _captionStyle(BuildContext context) => TextStyle(
  color: AppPalette.of(context).mutedText,
  fontSize: 11,
  fontFamily: 'Cairo',
);

/// Time bar for a competition's window. It refreshes its own labels once a
/// minute, so the screen stays right while it is open without new data.
class CompetitionTimeProgressIndicator extends StatefulWidget {
  final DateTime startDate;
  final DateTime endDate;

  /// Clock for the labels. Tests pass a fixed time; the app uses the real one.
  final DateTime Function()? clock;

  const CompetitionTimeProgressIndicator({
    super.key,
    required this.startDate,
    required this.endDate,
    this.clock,
  });

  @override
  State<CompetitionTimeProgressIndicator> createState() =>
      _CompetitionTimeProgressIndicatorState();
}

class _CompetitionTimeProgressIndicatorState
    extends State<CompetitionTimeProgressIndicator> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = CompetitionTimeProgress.compute(
      startDate: widget.startDate,
      endDate: widget.endDate,
      now: (widget.clock ?? DateTime.now)(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'من ${formatCompetitionDate(widget.startDate)} '
                'إلى ${formatCompetitionDate(widget.endDate)}',
                style: _captionStyle(context),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              progress.statusText,
              style: TextStyle(
                color: AppPalette.of(context).yellow,
                fontSize: 11,
                fontWeight: FontWeight.bold,
                fontFamily: 'Cairo',
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        _ProgressBarRow(
          value: progress.elapsedFraction,
          label: '${progress.percent}%',
          color: AppPalette.of(context).yellow,
          semanticsLabel: 'الزمن المنقضي من المنافسة',
        ),
      ],
    );
  }
}

/// The signed-in member's own progress bar. It reads the same progress
/// document and the same percentage formula as the leaderboard's pinned row.
class CompetitionPagesProgressIndicator extends StatefulWidget {
  final FirebaseFirestore firestore;
  final Competition competition;
  final String userId;

  const CompetitionPagesProgressIndicator({
    super.key,
    required this.firestore,
    required this.competition,
    required this.userId,
  });

  @override
  State<CompetitionPagesProgressIndicator> createState() =>
      _CompetitionPagesProgressIndicatorState();
}

class _CompetitionPagesProgressIndicatorState
    extends State<CompetitionPagesProgressIndicator> {
  late Stream<CompetitionStanding?> _standing;

  static (String, String, String, int, int, int?, String) _watchKey(
    CompetitionPagesProgressIndicator widget,
  ) {
    final competition = widget.competition;
    return (
      competition.id,
      competition.cycleId,
      competition.type,
      competition.startPage,
      competition.endPage,
      competition.tadabburEligiblePagesCount,
      widget.userId,
    );
  }

  @override
  void initState() {
    super.initState();
    _standing = _watchStanding();
  }

  @override
  void didUpdateWidget(CompetitionPagesProgressIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.firestore != widget.firestore ||
        _watchKey(oldWidget) != _watchKey(widget)) {
      _standing = _watchStanding();
    }
  }

  // One stream per mounted card. A single-subscription stream must not be
  // reused after its StreamBuilder has been disposed, so it is never cached.
  Stream<CompetitionStanding?> _watchStanding() {
    final competition = widget.competition;
    final userId = widget.userId;
    return widget.firestore
        .collection('competitions')
        .doc(competition.id)
        .collection('progress')
        .doc(userId)
        .snapshots()
        .map(
          (snapshot) => CompetitionStanding.fromData(
            competition,
            userId,
            snapshot.data(),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<CompetitionStanding?>(
      stream: _standing,
      builder: (context, snapshot) {
        // StreamBuilder can carry the old subscription's error while waiting
        // on the new one. A null event is valid once the stream responds.
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _StatusLine('جارٍ تحميل تقدمك…', color: AppPalette.of(context).mutedText);
        }
        if (snapshot.hasError) {
          return _StatusLine(
            'تعذر تحميل تقدمك الآن',
            color: AppPalette.of(context).warning,
          );
        }
        final standing = snapshot.data;
        final completed = standing?.completedPages ?? 0;
        final percent = (standing?.percent ?? 0)
            .toDouble()
            .clamp(0.0, 100.0)
            .toDouble();
        final total = competitionSizeInPages(widget.competition);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              total > 0
                  ? 'أنجزت $completed من $total صفحة'
                  : 'أنجزت $completed صفحة',
              style: _captionStyle(context),
            ),
            const SizedBox(height: 4),
            _ProgressBarRow(
              value: percent / 100,
              label: '${percent.toStringAsFixed(1)}%',
              color: AppPalette.of(context).accent,
              semanticsLabel: 'تقدمك في المنافسة',
            ),
          ],
        );
      },
    );
  }
}

class _StatusLine extends StatelessWidget {
  final String text;
  final Color color;

  const _StatusLine(this.text, {required this.color});

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(color: color, fontSize: 11, fontFamily: 'Cairo'),
  );
}

class _ProgressBarRow extends StatelessWidget {
  final double value;
  final String label;
  final Color color;
  final String semanticsLabel;

  const _ProgressBarRow({
    required this.value,
    required this.label,
    required this.color,
    required this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 6,
            color: color,
            backgroundColor: AppPalette.of(context).track,
            semanticsLabel: semanticsLabel,
            semanticsValue: label,
          ),
        ),
      ),
      const SizedBox(width: 8),
      SizedBox(
        width: 40,
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.bold,
            fontFamily: 'Cairo',
          ),
        ),
      ),
    ],
  );
}
