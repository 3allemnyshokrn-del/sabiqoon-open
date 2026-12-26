import 'package:youtube_player_iframe/youtube_player_iframe.dart';

class YouTubeVideoUrl {
  static const _allowedHosts = {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'youtu.be',
    'www.youtube-nocookie.com',
  };

  static String? videoId(String value) {
    final normalized = value.trim();
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        uri.scheme != 'https' ||
        !_allowedHosts.contains(uri.host.toLowerCase())) {
      return null;
    }
    final id = YoutubePlayerController.convertUrlToId(normalized);
    return id == null || id.trim().isEmpty ? null : id.trim();
  }

  static bool isValid(String value) => videoId(value) != null;
}
