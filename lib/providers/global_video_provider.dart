import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

class GlobalVideoProvider extends ChangeNotifier {
  bool _isShowing = false;
  bool _isMinimized = false;
  String? _currentUrl;
  YoutubePlayerController? _videoController;

  bool get isShowing => _isShowing;
  bool get isMinimized => _isMinimized;
  String? get currentUrl => _currentUrl;
  YoutubePlayerController? get videoController => _videoController;
  
  bool get isShorts {
    if (_currentUrl == null) return false;
    return _currentUrl!.toLowerCase().contains('shorts');
  }

  void playVideo(String url) {
    if (_currentUrl == url && _videoController != null) {
      _isShowing = true;
      _isMinimized = false;
      notifyListeners();
      return;
    }

    _videoController?.close();

    _currentUrl = url;
    _isShowing = true;
    _isMinimized = false;

    String videoId = YoutubePlayerController.convertUrlToId(url) ?? '';
    if (videoId.isEmpty) {
      // Try to parse Shorts URL manually
      // Example: https://youtube.com/shorts/qaPubvJ8BRQ?feature=share
      // Example: https://www.youtube.com/shorts/qaPubvJ8BRQ
      if (url.contains('/shorts/')) {
        final regExp = RegExp(r'/shorts/([^/?#]+)');
        final match = regExp.firstMatch(url);
        if (match != null && match.groupCount >= 1) {
          videoId = match.group(1) ?? '';
        }
      }
    }

    _videoController = YoutubePlayerController.fromVideoId(
      videoId: videoId,
      autoPlay: true,
      params: const YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: true,
        mute: false,
        playsInline: true,
      ),
    );

    notifyListeners();
  }

  void minimize() {
    if (!_isShowing) return;
    _isMinimized = true;
    notifyListeners();
  }

  void maximize() {
    if (!_isShowing) return;
    _isMinimized = false;
    notifyListeners();
  }

  void closeVideo() {
    _isShowing = false;
    _isMinimized = false;
    _currentUrl = null;
    _videoController?.close();
    _videoController = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _videoController?.close();
    super.dispose();
  }
}
