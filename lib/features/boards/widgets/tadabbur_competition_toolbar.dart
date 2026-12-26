import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/app_share_action.dart';
import '../../../providers/reading_preferences_provider.dart';
import '../../home/widgets/hijri_date_banner.dart';

class TadabburCompetitionToolbar extends StatefulWidget {
  const TadabburCompetitionToolbar({
    super.key,
    required this.toolsPanelOpen,
    required this.unreadCount,
    required this.progressTicker,
    required this.onMenuPressed,
    required this.onNotificationsPressed,
  });

  final bool toolsPanelOpen;
  final ValueListenable<int> unreadCount;
  final Widget progressTicker;
  final VoidCallback onMenuPressed;
  final VoidCallback onNotificationsPressed;

  @override
  State<TadabburCompetitionToolbar> createState() =>
      _TadabburCompetitionToolbarState();
}

class _TadabburCompetitionToolbarState
    extends State<TadabburCompetitionToolbar> {
  static const double _buttonSize = 48;
  static const double _progressTickerTop = 94;
  static const double _progressTickerHeight = 28;

  bool _fullscreen = false;

  Widget _button({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    Color color = Colors.white,
  }) {
    return SizedBox.square(
      dimension: _buttonSize,
      child: IconButton(
        icon: Icon(icon, color: color),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }

  Widget _buildNotificationsButton() {
    return ValueListenableBuilder<int>(
      valueListenable: widget.unreadCount,
      child: _button(
        icon: Icons.notifications,
        tooltip: 'الإشعارات',
        onPressed: widget.onNotificationsPressed,
      ),
      builder: (context, count, child) => Stack(
        clipBehavior: Clip.none,
        children: [
          child!,
          if (count > 0)
            Positioned(
              right: 4,
              top: 4,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  constraints: const BoxConstraints(
                    minWidth: 16,
                    minHeight: 16,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.red,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProgressTicker() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: SizedBox(
          width: double.infinity,
          height: _progressTickerHeight,
          child: widget.progressTicker,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.toolsPanelOpen) return const SizedBox.shrink();

    final hijri = context.watch<ReadingPreferencesProvider?>()?.hijriBannerMode ??
        HijriBannerMode.cycle;

    final top = MediaQuery.paddingOf(context).top;
    if (_fullscreen) {
      return SizedBox(
        height: top + 8 + _buttonSize,
        child: Stack(
          children: [
            Positioned(
              top: top + 18,
              left: 64,
              right: 8,
              child: _buildProgressTicker(),
            ),
            Positioned(
              top: top + 8,
              left: 8,
              child: _button(
                icon: Icons.fullscreen_exit,
                tooltip: 'الخروج من ملء الشاشة',
                onPressed: () => setState(() => _fullscreen = false),
              ),
            ),
          ],
        ),
      );
    }

    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: top + _progressTickerTop),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: _buildProgressTicker(),
            ),
          ],
        ),
        Positioned(
          top: top + 4,
          left: 8,
          right: 8,
          height: _buttonSize,
          child: Row(
            textDirection: TextDirection.ltr,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildNotificationsButton(),
              _button(
                icon: Icons.fullscreen,
                tooltip: 'ملء الشاشة',
                onPressed: () => setState(() => _fullscreen = true),
              ),
              AppShareIconButton(color: Colors.teal.shade200),
              _button(
                icon: Icons.menu,
                tooltip: 'القائمة',
                color: Colors.teal.shade200,
                onPressed: widget.onMenuPressed,
              ),
              _button(
                icon: Icons.arrow_forward,
                tooltip: 'رجوع',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
        if (hijri != HijriBannerMode.hidden)
          HijriDateBannerOverlay(fixed: hijri == HijriBannerMode.fixed),
      ],
    );
  }
}
