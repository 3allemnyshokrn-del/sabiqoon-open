import 'dart:async';

import 'package:flutter/material.dart';
import '../theme/app_palette.dart';
/// App-wide transient notice layer. Notices are inserted into the outer app
/// overlay so global players and route-level overlays cannot cover them.
class AppNotice {
  AppNotice._();

  static final GlobalKey<OverlayState> overlayKey = GlobalKey<OverlayState>();
  static OverlayEntry? _entry;
  static Timer? _dismissTimer;

  static void show(BuildContext context, SnackBar snackBar) {
    final overlay = overlayKey.currentState ??
        Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(snackBar);
      return;
    }

    _showInOverlay(overlay, snackBar);
  }

  /// Use when a caller already captured its messenger and may have crossed an
  /// asynchronous route transition before reporting the result.
  static void showGlobal(SnackBar snackBar) {
    final overlay = overlayKey.currentState;
    if (overlay != null) _showInOverlay(overlay, snackBar);
  }

  static void hide() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _removeEntry();
  }

  static void _showInOverlay(OverlayState overlay, SnackBar snackBar) {
    _dismissTimer?.cancel();
    _removeEntry();

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _NoticeLayer(
        snackBar: snackBar,
        onAction: () => _dismiss(entry),
      ),
    );
    _entry = entry;
    overlay.insert(entry);
    snackBar.onVisible?.call();
    _dismissTimer = Timer(snackBar.duration, () => _dismiss(entry));
  }

  static void _dismiss(OverlayEntry entry) {
    if (!identical(_entry, entry)) return;
    hide();
  }

  static void _removeEntry() {
    final entry = _entry;
    _entry = null;
    // An inserted entry may still be waiting for its first frame.
    if (entry != null) {
      entry.remove();
      entry.dispose();
    }
  }
}

class _NoticeLayer extends StatelessWidget {
  const _NoticeLayer({
    required this.snackBar,
    required this.onAction,
  });

  final SnackBar snackBar;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    // Legacy callers supply arbitrary status colours, including translucent
    // ones. Resolve an opaque surface before measuring foreground contrast.
    final backgroundColor = Color.alphaBlend(
      snackBar.backgroundColor ?? palette.text,
      palette.card,
    );
    final luminance = backgroundColor.computeLuminance();
    Color readable(Color? preferred) {
      if (preferred != null) {
        final value = Color.alphaBlend(
          preferred,
          backgroundColor,
        ).computeLuminance();
        final ratio = (value + 0.05) / (luminance + 0.05);
        if (ratio >= 4.5 || ratio <= 1 / 4.5) return preferred;
      }
      return luminance > 0.179 ? Colors.black : Colors.white;
    }
    final shape = snackBar.shape ??
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    final contentStyle = (theme.snackBarTheme.contentTextStyle ?? const TextStyle())
        .copyWith(color: readable(palette.background));

    return Positioned.fill(
      child: Stack(
        children: [
          Positioned.fill(child: IgnorePointer(child: SizedBox.expand())),
          Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsets.only(
                top: media.padding.top + kToolbarHeight + 8,
                left: 12,
                right: 12,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Semantics(
                  liveRegion: true,
                  child: Material(
                    color: backgroundColor,
                    shape: shape,
                    elevation: snackBar.elevation ?? 1,
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: snackBar.padding ??
                          const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Expanded(
                            child: DefaultTextStyle.merge(
                              style: contentStyle,
                              child: snackBar.content,
                            ),
                          ),
                          if (snackBar.action != null) ...[
                            const SizedBox(width: 12),
                            TextButton(
                              onPressed: () {
                                try {
                                  snackBar.action!.onPressed();
                                } finally {
                                  onAction();
                                }
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: readable(
                                  snackBar.action!.textColor ?? contentStyle.color,
                                ),
                              ),
                              child: Text(snackBar.action!.label),
                            ),
                          ],
                          if (snackBar.showCloseIcon == true) ...[
                            const SizedBox(width: 4),
                            IconButton(
                              tooltip: 'إغلاق الرسالة',
                              onPressed: onAction,
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.close,
                                color: readable(snackBar.closeIconColor ?? contentStyle.color),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
