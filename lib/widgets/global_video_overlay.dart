import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import 'package:url_launcher/url_launcher.dart';
import '../providers/global_video_provider.dart';
import '../core/ui/app_notice.dart';
import '../core/ui/app_popup_route_observer.dart';

class GlobalVideoOverlay extends StatefulWidget {
  final Widget child;

  const GlobalVideoOverlay({super.key, required this.child});

  @override
  State<GlobalVideoOverlay> createState() => _GlobalVideoOverlayState();
}

class _GlobalVideoOverlayState extends State<GlobalVideoOverlay> {
  Offset _minimizedPosition = const Offset(16, 16);
  bool _isInitPosition = true;

  @override
  Widget build(BuildContext context) {
    return Overlay(
      key: AppNotice.overlayKey,
      initialEntries: [
        OverlayEntry(
          builder: (overlayContext) {
            return Consumer<GlobalVideoProvider>(
              builder: (context, provider, _) {
                return ValueListenableBuilder<bool>(
                  valueListenable: appPopupRouteObserver.hasPopupRoute,
                  builder: (context, hasPopupRoute, _) => Stack(
                    children: [
                      widget.child,
                      if (!hasPopupRoute &&
                          provider.isShowing &&
                          provider.videoController != null)
                        provider.isMinimized
                            ? _buildMinimizedPlayer(context, provider)
                            : _buildMaximizedPlayer(context, provider),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildMaximizedPlayer(BuildContext context, GlobalVideoProvider provider) {
    final screenSize = MediaQuery.of(context).size;
    
    // Calculate size
    double height = screenSize.height * 0.85;
    double width = (height * 9) / 16;
    if (width > screenSize.width * 0.95) {
      width = screenSize.width * 0.95;
      height = (width * 16) / 9;
    }

    return Container(
      color: Colors.black.withValues(alpha: 0.7), // dim background
      alignment: Alignment.center,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: width,
          height: height + 45, // 45 for the header bar
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(color: Colors.black54, blurRadius: 20, spreadRadius: 5),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _buildHeaderBar(provider),
              Expanded(
                child: YoutubePlayer(controller: provider.videoController!),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderBar(GlobalVideoProvider provider) {
    return Container(
      height: 45,
      color: Colors.teal.shade800,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          const Icon(Icons.play_circle_fill, color: Colors.white, size: 20),
          const SizedBox(width: 8),
          const Text(
            'فيديو تعريفي',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.open_in_new, color: Colors.white, size: 20),
            tooltip: 'المشاهدة على يوتيوب مباشرة',
            onPressed: () async {
              if (provider.currentUrl != null) {
                final url = Uri.tryParse(provider.currentUrl!);
                if (url != null && await canLaunchUrl(url)) {
                  await launchUrl(url, mode: LaunchMode.externalApplication);
                }
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.minimize, color: Colors.white, size: 20),
            tooltip: 'تصغير الشاشة',
            padding: EdgeInsets.zero,
            onPressed: () => provider.minimize(),
          ),
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white, size: 20),
            tooltip: 'إغلاق',
            padding: EdgeInsets.zero,
            onPressed: () => provider.closeVideo(),
          ),
        ],
      ),
    );
  }

  Widget _buildMinimizedPlayer(BuildContext context, GlobalVideoProvider provider) {
    final screenSize = MediaQuery.of(context).size;
    
    const width = 100.0;
    const height = 177.0;

    if (_isInitPosition) {
      _minimizedPosition = Offset(
        16, // left side by default for RTL languages
        screenSize.height - height - 100, // Above FAB
      );
      _isInitPosition = false;
    }
    
    // Clamp
    final safeX = _minimizedPosition.dx.clamp(0.0, screenSize.width - width);
    final safeY = _minimizedPosition.dy.clamp(0.0, screenSize.height - height);
    _minimizedPosition = Offset(safeX, safeY);

    return Positioned(
      left: _minimizedPosition.dx,
      top: _minimizedPosition.dy,
      child: Material(
        color: Colors.transparent,
        child: GestureDetector(
          onPanUpdate: (details) {
            setState(() {
              _minimizedPosition += details.delta;
            });
          },
          onTap: () => provider.maximize(),
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [
                BoxShadow(color: Colors.black45, blurRadius: 10, spreadRadius: 2),
              ],
              border: Border.all(color: Colors.teal, width: 2),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                YoutubePlayer(controller: provider.videoController!),
                
                // Intercept touches for PiP drag & tap
                Positioned.fill(
                  child: Container(color: Colors.transparent),
                ),
                
                Positioned(
                  top: -5,
                  right: -5,
                  child: IconButton(
                    icon: const Icon(Icons.cancel, color: Colors.redAccent, size: 24),
                    onPressed: () => provider.closeVideo(),
                  ),
                ),
                
                Positioned(
                  bottom: 4,
                  left: 4,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.open_in_full, color: Colors.white, size: 16),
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
