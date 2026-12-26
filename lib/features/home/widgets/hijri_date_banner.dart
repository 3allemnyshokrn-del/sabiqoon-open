import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/hijri_calendar.dart';

/// Timing of the home-screen Hijri date line.
///
/// The existing progress indicator is the competition ticker in the reading
/// screen (`board_viewer_screen.dart`, `_showCompetitionProgressTicker`). Its
/// real timing is: shown for 2 s, hidden for 18 s, repeated, so one 20 s cycle
/// that starts at second 0 with the indicator visible in seconds 0 to 2.
///
/// The Hijri line uses the same 20 s cycle but is visible only in seconds 2 to
/// 7 and hidden in seconds 7 to 22. It therefore never shows while that
/// indicator is shown, and it is pointer-transparent so no button is blocked.
class HijriDateCycle {
  HijriDateCycle._();

  static const Duration period = Duration(seconds: 20);
  static const Duration visibleFrom = Duration(seconds: 2);
  static const Duration visibleUntil = Duration(seconds: 7);

  static const Duration visibleLength = Duration(
    seconds: 5,
  ); // visibleUntil - visibleFrom
  static const Duration hiddenLength = Duration(seconds: 15); // period - visible

  /// Whether the Hijri line is shown [elapsed] after the cycle started.
  static bool isVisibleAt(Duration elapsed) {
    final phaseMicros =
        elapsed.inMicroseconds % period.inMicroseconds;
    final phase = Duration(microseconds: phaseMicros);
    return phase >= visibleFrom && phase < visibleUntil;
  }
}

/// Positions the Hijri line in the same top slot as the reading-screen
/// progress indicator (`padding.top + 54`, centred, at most 300 px wide).
///
/// Place it directly inside a [Stack].
class HijriDateBannerOverlay extends StatelessWidget {
  const HijriDateBannerOverlay({super.key, this.today, this.fixed = false});

  final bool fixed;

  /// Date to show. Defaults to the current date; tests pass a fixed date.
  final DateTime? today;

  static const double topBelowStatusBar = 54;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    return Positioned(
      top: mediaQuery.padding.top + topBelowStatusBar,
      left: 0,
      right: 0,
      child: Center(
        child: SizedBox(
          width: math.min(mediaQuery.size.width - 40, 300),
          child: HijriDateBanner(today: today, fixed: fixed),
        ),
      ),
    );
  }
}

/// Reserve a separate row so the reader and its controls keep the same origin.
class HijriReaderLayout extends StatelessWidget {
  const HijriReaderLayout({super.key, required this.fixed, required this.child});

  final bool fixed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (fixed)
          const SafeArea(bottom: false, child: FixedHijriRow()),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: fixed,
            child: child,
          ),
        ),
      ],
    );
  }
}

class FixedHijriRow extends StatelessWidget {
  const FixedHijriRow({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 2),
      child: Center(
        child: SizedBox(width: 300, child: HijriDateBanner(fixed: true)),
      ),
    );
  }
}

/// The compact Hijri date line. It follows [HijriDateCycle] unless fixed.
class HijriDateBanner extends StatefulWidget {
  const HijriDateBanner({super.key, this.today, this.fixed = false});

  final DateTime? today;
  final bool fixed;

  @override
  State<HijriDateBanner> createState() => _HijriDateBannerState();
}

class _HijriDateBannerState extends State<HijriDateBanner> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(HijriDateBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fixed != widget.fixed) _start();
  }

  void _start() {
    _timer?.cancel();
    _visible = widget.fixed;
    if (!widget.fixed) {
      _timer = Timer(HijriDateCycle.visibleFrom, _show);
    } else if (widget.today == null) {
      final now = DateTime.now();
      final midnight = DateTime(now.year, now.month, now.day + 1);
      _timer = Timer(midnight.difference(now), () => setState(_start));
    }
  }

  void _show() {
    if (!mounted) return;
    setState(() => _visible = true);
    _timer = Timer(HijriDateCycle.visibleLength, _hide);
  }

  void _hide() {
    if (!mounted) return;
    setState(() => _visible = false);
    _timer = Timer(HijriDateCycle.hiddenLength, _show);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = HijriCalendar.formatArabic(widget.today ?? DateTime.now());

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        child: Semantics(
          hidden: !_visible,
          label: 'التاريخ الهجري',
          value: label,
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: Colors.teal.shade900.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Colors.tealAccent.withValues(alpha: 0.45),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.calendar_month,
                  size: 14,
                  color: Colors.tealAccent,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
