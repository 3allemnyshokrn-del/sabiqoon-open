import 'package:flutter/material.dart';

/// State rendered by the pointer-transparent competition progress ticker.
class CompetitionProgressTickerSnapshot {
  final double percent;
  final bool isVisible;

  const CompetitionProgressTickerSnapshot({
    required this.percent,
    required this.isVisible,
  });
}

class CompetitionProgressTicker extends StatelessWidget {
  final CompetitionProgressTickerSnapshot snapshot;

  const CompetitionProgressTicker({super.key, required this.snapshot});

  @override
  Widget build(BuildContext context) {
    final percent = snapshot.percent.clamp(0.0, 100.0).toDouble();
    return IgnorePointer(
      child: AnimatedSlide(
        offset: snapshot.isVisible ? Offset.zero : const Offset(0, -0.35),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: snapshot.isVisible ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          child: Semantics(
            hidden: !snapshot.isVisible,
            label: 'إنجاز المنافسة',
            value: '${percent.toStringAsFixed(1)}٪',
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              decoration: BoxDecoration(
                color: const Color(0xF010171A),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: Colors.tealAccent.withValues(alpha: 0.48),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.24),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Text(
                    'إنجاز ${percent.toStringAsFixed(1)}٪',
                    style: const TextStyle(
                      color: Colors.tealAccent,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: percent / 100,
                        minHeight: 4,
                        backgroundColor: Colors.white.withValues(alpha: 0.14),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Colors.tealAccent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared short motion for milestone and final competition celebrations.
/// It never captures input, so reading tools remain usable during the motion.
class CompetitionCelebrationMotion extends StatefulWidget {
  final bool isFinal;
  final int completedPages;
  final int totalPages;
  final int? milestonePercent;
  final int actualPercent;
  final bool reachedDailyGoal;
  final int dayNumber;
  final int dailyTargetPages;

  const CompetitionCelebrationMotion({
    super.key,
    required this.isFinal,
    required this.completedPages,
    required this.totalPages,
    this.milestonePercent,
    required this.actualPercent,
    this.reachedDailyGoal = false,
    this.dayNumber = 0,
    this.dailyTargetPages = 0,
  });

  @override
  State<CompetitionCelebrationMotion> createState() =>
      _CompetitionCelebrationMotionState();
}

class _CompetitionCelebrationMotionState
    extends State<CompetitionCelebrationMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.isFinal ? 3200 : 2600),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<String> get _cardLabels {
    if (widget.isFinal) {
      return [
        '🎉 اكتملت المنافسة',
        '${widget.completedPages} من ${widget.totalPages} صفحة',
        '100٪ إنجاز',
        '👏 أحسنت، واصل طريقك',
      ];
    }
    final labels = <String>[
      '👏 أحسنت، استمر',
      '${widget.completedPages} من ${widget.totalPages} صفحة • ${widget.actualPercent}٪',
    ];
    if (widget.milestonePercent != null) {
      labels.insert(1, 'علامة ${widget.milestonePercent}٪');
    }
    if (widget.reachedDailyGoal) {
      labels.add(
        '🎯 هدف اليوم ${widget.dayNumber}: ${widget.dailyTargetPages} صفحة',
      );
    }
    return labels;
  }

  @override
  Widget build(BuildContext context) {
    final alignments = <Alignment>[
      const Alignment(-0.78, -0.48),
      const Alignment(0.78, -0.35),
      const Alignment(-0.68, 0.58),
      const Alignment(0.68, 0.46),
    ];
    final labels = _cardLabels;

    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          final opacity = Curves.easeInOut.transform(
            (t < 0.75
                ? (t / 0.18).clamp(0.0, 1.0)
                : ((1 - t) / 0.25).clamp(0.0, 1.0)),
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              if (!widget.isFinal)
                Center(
                  child: Opacity(
                    opacity: (1 - (t * 1.12)).clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 0.88 + (0.12 * Curves.easeOutBack.transform(t)),
                      child: _buildMilestoneCard(),
                    ),
                  ),
                ),
              for (var index = 0; index < labels.length; index++)
                Align(
                  alignment: alignments[index % alignments.length],
                  child: Opacity(
                    opacity: opacity,
                    child: Transform.translate(
                      offset: Offset(
                        (index.isEven ? -1 : 1) * 22 * t,
                        64 - 108 * t,
                      ),
                      child: _buildFlyingCard(labels[index], index),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMilestoneCard() {
    final milestone = widget.milestonePercent ?? widget.actualPercent;
    final details = <String>[
      'أنجزت ${widget.completedPages} من ${widget.totalPages} صفحة '
          '(${widget.actualPercent}٪)',
      if (widget.reachedDailyGoal)
        'وحققت هدف اليوم ${widget.dayNumber} '
            '(${widget.dailyTargetPages} صفحة)',
    ];
    return Container(
      constraints: const BoxConstraints(maxWidth: 340),
      margin: const EdgeInsets.symmetric(horizontal: 28),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xF0123D34),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.82)),
        boxShadow: const [
          BoxShadow(
            color: Colors.black45,
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '🌟 أحسنت، خطوة مباركة!',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 17,
              fontFamily: 'Cairo',
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            widget.milestonePercent == null
                ? 'حققت هدفك اليومي'
                : 'تجاوزت علامة $milestone٪',
            style: const TextStyle(
              color: Colors.tealAccent,
              fontWeight: FontWeight.bold,
              fontSize: 18,
              fontFamily: 'Cairo',
            ),
          ),
          const SizedBox(height: 4),
          Text(
            details.join(' • '),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              height: 1.4,
              fontFamily: 'Cairo',
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildFlyingCard(String label, int index) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 230),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: index.isEven ? const Color(0xED173D35) : const Color(0xED263238),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (index.isEven ? Colors.tealAccent : Colors.amberAccent)
              .withValues(alpha: 0.68),
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black38,
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          fontFamily: 'Cairo',
        ),
      ),
    );
  }
}
