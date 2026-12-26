import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

class AppShareService {
  static const String applicationUrl = 'https://sabiqoon.web.app';
  static const Set<String> _youtubeHosts = {
    'youtu.be',
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'youtube-nocookie.com',
    'www.youtube-nocookie.com',
  };

  static bool isValidYoutubeVideoUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.userInfo.isNotEmpty ||
        !_youtubeHosts.contains(uri.host.toLowerCase())) {
      return false;
    }

    if (uri.host.toLowerCase() == 'youtu.be') {
      return uri.pathSegments.any((segment) => segment.isNotEmpty);
    }
    if (uri.pathSegments.isEmpty) return false;
    if (uri.pathSegments.first == 'watch') {
      return (uri.queryParameters['v'] ?? '').trim().isNotEmpty;
    }
    return uri.pathSegments.length >= 2 &&
        const {'embed', 'shorts', 'live', 'v'}.contains(uri.pathSegments.first) &&
        uri.pathSegments[1].trim().isNotEmpty;
  }

  static String composeMessage({
    required String message,
    required String youtubeVideoUrl,
  }) {
    final sections = <String>[];
    final trimmedMessage = message.trim();
    if (trimmedMessage.isNotEmpty) sections.add(trimmedMessage);

    final videoUrl = youtubeVideoUrl.trim();
    if (isValidYoutubeVideoUrl(videoUrl)) {
      sections.add('شاهد الفيديو التعريفي:\n$videoUrl');
    }
    sections.add('رابط التطبيق:\n$applicationUrl');
    return sections.join('\n\n');
  }

  static Future<ShareResult> share({
    required BuildContext context,
    required String message,
    required String youtubeVideoUrl,
  }) {
    final renderObject = context.findRenderObject();
    final shareOrigin = renderObject is RenderBox && renderObject.hasSize
        ? renderObject.localToGlobal(Offset.zero) & renderObject.size
        : null;

    return SharePlus.instance.share(
      ShareParams(
        title: 'سابقون',
        subject: 'تعرّف على تطبيق سابقون',
        text: composeMessage(
          message: message,
          youtubeVideoUrl: youtubeVideoUrl,
        ),
        sharePositionOrigin: shareOrigin,
      ),
    );
  }
}
