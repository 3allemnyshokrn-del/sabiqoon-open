// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

class GiftBox extends StatefulWidget {
  final VoidCallback onOpened;
  const GiftBox({super.key, required this.onOpened});

  @override
  State<GiftBox> createState() => _GiftBoxState();
}

class _GiftBoxState extends State<GiftBox> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  bool _lidOpen = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) {
        setState(() => _lidOpen = false);
      }
    });
    _controller.forward();
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) {
        setState(() => _lidOpen = true);
        widget.onOpened();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double scale = _controller.value;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.scale(
          scale: scale < 0.5
              ? 4.0 * scale * scale
              : 1.0 + 0.2 * (1.0 - (scale - 0.5) / 0.5),
          child: SizedBox(
            width: 100,
            height: 100,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Box body
                Container(
                  width: 100,
                  height: 80,
                  decoration: BoxDecoration(
                    color: Colors.amber,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                // Box interior (revealed when lid opens)
                if (_lidOpen)
                  Positioned(
                    top: 12,
                    left: 0,
                    right: 0,
                    child: Container(
                      height: 68,
                      decoration: const BoxDecoration(
                        color: Colors.tealAccent,
                        borderRadius: BorderRadius.vertical(
                          bottom: Radius.circular(8),
                        ),
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        color: Colors.white,
                        size: 36,
                      ),
                    ),
                  ),
                // Left ribbon
                Positioned(
                  left: 0,
                  top: 0,
                  child: Container(
                    width: 12,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Colors.amber.shade800,
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(_lidOpen ? 0 : 8),
                      ),
                    ),
                  ),
                ),
                // Right ribbon
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    width: 12,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Colors.amber.shade800,
                      borderRadius: BorderRadius.horizontal(
                        right: Radius.circular(_lidOpen ? 0 : 8),
                      ),
                    ),
                  ),
                ),
                // Lid
                Positioned(
                  top: _lidOpen ? -24 : 0,
                  left: 0,
                  right: 0,
                  child: Transform.rotate(
                    angle: _lidOpen ? -0.15 : 0.0,
                    child: Container(
                      height: 12,
                      decoration: BoxDecoration(
                        color: Colors.amber.shade800,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                // Rising icons when open
                if (_lidOpen) ...[
                  _buildRisingIcon(Icons.thumb_up, 200, 0),
                  _buildRisingIcon(Icons.star, 400, 1),
                  _buildRisingIcon(Icons.favorite, 600, 2),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildRisingIcon(IconData icon, int delayMs, int index) {
    return Positioned(
      top: -40.0 - (index * 28.0),
      left: 20.0 + (index * 30.0),
      child: _DelayedIcon(
        icon: icon,
        delay: Duration(milliseconds: delayMs),
        color: index == 0
            ? Colors.amber
            : index == 1
            ? Colors.tealAccent
            : Colors.redAccent,
      ),
    );
  }
}
