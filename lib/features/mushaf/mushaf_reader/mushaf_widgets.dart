part of '../mushaf_screen.dart';

class _HamburgerButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _HamburgerButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withValues(alpha: 0.5),
          border: Border.all(color: Colors.teal.shade300, width: 1),
        ),
        child: Icon(Icons.menu, color: Colors.teal.shade200, size: 20),
      ),
    );
  }
}

String formatVerifiedPageCount(int value) {
  if (value < 1000) return '$value';
  if (value < 1000000) {
    final fraction = (value % 1000)
        .toString()
        .padLeft(3, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    final suffix = fraction.isEmpty ? '' : '.$fraction';
    return '${value ~/ 1000}$suffix ألف';
  }
  if (value < 1000000000) {
    return '${_trimDecimal(value / 1000000)} مليون';
  }
  return '${_trimDecimal(value / 1000000000)} مليار';
}

String _trimDecimal(double value) {
  final decimals = value < 10 ? 1 : 0;
  return value.toStringAsFixed(decimals).replaceFirst(RegExp(r'\.0$'), '');
}

class _VerifiedSwipePageReadsBadge extends StatelessWidget {
  final int count;

  const _VerifiedSwipePageReadsBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    final exactLabel = 'إجمالي الصفحات المثبتة: $count صفحة';
    return Semantics(
      label: exactLabel,
      child: Tooltip(
        message: exactLabel,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 112),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFF0A0F11).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: Colors.tealAccent.withValues(alpha: 0.65),
              width: 0.8,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.menu_book_outlined,
                  color: Colors.tealAccent,
                  size: 13,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    formatVerifiedPageCount(count),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      height: 1.0,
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

class ReaderSessionAlerts extends StatelessWidget {
  const ReaderSessionAlerts({super.key, required this.panelOpen});
  final bool panelOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // Desktop adds a scrollbar that would swallow every tap on the page below.
    builder: (context, box) => ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        hitTestBehavior: HitTestBehavior.deferToChild,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: IntrinsicHeight(
            child: Column(
              children: [
                const ReaderAlertFrame(child: SessionBanner()),
                const ReaderAlertFrame(child: ScheduledSessionBanner()),
                // Fills what is left: the accepted card sits at its top and the
                // waiting pill at its bottom.
                Expanded(child: SessionRequestBanner(hideWaiting: panelOpen)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
