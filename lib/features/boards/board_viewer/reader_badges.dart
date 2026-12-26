part of '../board_viewer_screen.dart';

class _ColorBadge extends StatelessWidget {
  final Color color;
  final int count;
  final String label;

  const _ColorBadge({
    required this.color,
    required this.count,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: 0.15),
            border: Border.all(color: color, width: 2),
          ),
          alignment: Alignment.center,
          child: count > 0
              ? Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                )
              : Icon(
                  Icons.check_circle_outline,
                  size: 20,
                  color: AppPalette.of(context).success,
                ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: AppPalette.of(context).mutedText,
          ),
        ),
      ],
    );
  }
}

class _BoardAchievementBadges extends StatelessWidget {
  final bool hasTadabburCrown;
  final bool isHafiz;
  final double size;

  const _BoardAchievementBadges({
    required this.hasTadabburCrown,
    required this.isHafiz,
    required this.size,
  });

  Widget _buildBadge({
    required IconData icon,
    required Color color,
    required String label,
  }) {
    final iconSize = (size * 0.52).clamp(12.0, 19.0).toDouble();
    return Semantics(
      label: label,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(size * 0.22),
          border: Border.all(color: Colors.white, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: iconSize),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final badges = <Widget>[];
    if (hasTadabburCrown) {
      badges.add(
        _buildBadge(
          icon: Icons.workspace_premium,
          color: Colors.amber.shade700,
          label: 'متدبر',
        ),
      );
    }
    if (isHafiz) {
      badges.add(
        _buildBadge(
          icon: Icons.menu_book,
          color: Colors.blue.shade700,
          label: 'حافظ',
        ),
      );
    }

    if (badges.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < badges.length; i++) ...[
          badges[i],
          if (i < badges.length - 1) const SizedBox(height: 2),
        ],
      ],
    );
  }
}

class _DelayedIcon extends StatefulWidget {
  final IconData icon;
  final Duration delay;
  final Color color;
  const _DelayedIcon({
    required this.icon,
    required this.delay,
    required this.color,
  });

  @override
  State<_DelayedIcon> createState() => _DelayedIconState();
}

class _DelayedIconState extends State<_DelayedIcon>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _opacity;
  late Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _opacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.5)),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, 10),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
    Future.delayed(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: _slide,
      child: FadeTransition(
        opacity: _opacity,
        child: Icon(widget.icon, color: widget.color, size: 20),
      ),
    );
  }
}

/// Keeps taps on [child] from reaching a web video below it. The browser gives
/// them to the video's own frame unless an element stands between the two.
class _WebTapShield extends StatelessWidget {
  final Widget child;

  const _WebTapShield({required this.child});

  @override
  Widget build(BuildContext context) => !kIsWeb
      ? child
      : Stack(
          children: [
            Positioned.fill(
              child: HtmlElementView.fromTagName(
                tagName: 'div',
                isVisible: false,
              ),
            ),
            child,
          ],
        );
}
