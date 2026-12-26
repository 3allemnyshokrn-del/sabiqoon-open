part of '../board_viewer_screen.dart';

/// Both offsets are local to the reader, including below a fixed Hijri row.
class MushafDockLayout {
  const MushafDockLayout(this.bottomInset);
  final double bottomInset;
  static const height = 72.0;
  double get band => bottomInset + 48;
  double get reserved => band + height + 12;

  /// Whether a usable page and the whole dock fit in the screen.
  bool fits({
    required double pageHeight,
    required double pageBottom,
    required double stackHeight,
  }) =>
      pageHeight >= 48 &&
      pageBottom > 0 &&
      pageBottom + reserved <= stackHeight + 0.001;

  Widget arrow(PulsingNavArrow arrow) => Positioned(
    bottom: bottomInset,
    height: 48,
    width: 80,
    left: arrow.isLeft ? 8 : null,
    right: arrow.isLeft ? null : 8,
    child: FittedBox(fit: BoxFit.scaleDown, child: arrow),
  );

  Widget overlay(Widget dock) => Positioned(
    bottom: band,
    left: 12,
    right: 12,
    height: height,
    child: Center(child: dock),
  );
}

/// Page space held for the audio dock: while a start is pending, then for as
/// long as the dock is open. A reservation belongs to one start, so an older
/// close or failure can neither release a newer start's space nor leave the
/// page shrunken after a canceled one.
class MushafDockReservation {
  int? _token;

  void request(int token) => _token = token;

  void release(int token) {
    if (_token == token) _token = null;
  }

  bool holds({required int currentToken, required bool dockOpen}) =>
      dockOpen || _token == currentToken;
}

class MushafPageSlot extends StatelessWidget {
  const MushafPageSlot({
    super.key,
    required this.expand,
    required this.builder,
  });
  final bool expand;
  final Widget Function(double bleedInset) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, slot) {
      final width = slot.maxWidth;
      final pageWidth = math.min(
        width * (expand ? 1.10 : 1.0),
        slot.maxHeight * 0.65,
      );
      final pageHeight = pageWidth / 0.65;
      final bleeds = pageWidth > width;
      // One tree shape for every size: the page holds a GlobalKey and its own
      // LayoutBuilder, so moving it to another parent during layout (unfolding
      // a phone, opening the dock) throws.
      return ClipRect(
        clipBehavior: bleeds ? Clip.hardEdge : Clip.none,
        child: SizedBox(
          width: math.min(pageWidth, width),
          height: pageHeight,
          child: OverflowBox(
            minWidth: pageWidth,
            maxWidth: pageWidth,
            minHeight: pageHeight,
            maxHeight: pageHeight,
            child: builder(bleeds ? (pageWidth - width) / 2 : 0),
          ),
        ),
      );
    },
  );
}
