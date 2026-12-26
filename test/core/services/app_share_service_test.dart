import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/services/app_share_service.dart';

void main() {
  group('AppShareService', () {
    test('accepts standard YouTube video URL formats', () {
      expect(
        AppShareService.isValidYoutubeVideoUrl(
          'https://www.youtube.com/watch?v=video123',
        ),
        isTrue,
      );
      expect(
        AppShareService.isValidYoutubeVideoUrl(
          'https://youtu.be/video123',
        ),
        isTrue,
      );
      expect(
        AppShareService.isValidYoutubeVideoUrl(
          'https://youtube.com/shorts/video123',
        ),
        isTrue,
      );
    });

    test('rejects non-YouTube, malformed, and non-video URLs', () {
      expect(
        AppShareService.isValidYoutubeVideoUrl('https://youtube.com'),
        isFalse,
      );
      expect(
        AppShareService.isValidYoutubeVideoUrl(
          'https://youtube.com.example.org/watch?v=video123',
        ),
        isFalse,
      );
      expect(
        AppShareService.isValidYoutubeVideoUrl('javascript:alert(1)'),
        isFalse,
      );
      expect(AppShareService.isValidYoutubeVideoUrl('not a URL'), isFalse);
    });

    test('includes the app link and only a valid optional video link', () {
      final message = AppShareService.composeMessage(
        message: 'رسالة تعريفية',
        youtubeVideoUrl: 'https://youtu.be/video123',
      );

      expect(message, contains('رسالة تعريفية'));
      expect(message, contains('https://youtu.be/video123'));
      expect(message, contains(AppShareService.applicationUrl));

      final withoutVideo = AppShareService.composeMessage(
        message: 'رسالة تعريفية',
        youtubeVideoUrl: 'https://example.org/video',
      );
      expect(withoutVideo, isNot(contains('example.org')));
      expect(withoutVideo, contains(AppShareService.applicationUrl));
    });
  });
}
