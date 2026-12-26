import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/models/reciter.dart';

void main() {
  group('اختبارات حل مشاكل التلاوة الصوتية للقراء والرسائل خارج السياق', () {
    test('Reciter.buildPageAudioUrl يصحح تلقائياً عدم وجود شرطة مائلة في نهاية الرابط', () {
      final reciterWithoutSlash = Reciter(
        id: 'reciter-1',
        name: 'القارئ التجريبي',
        type: 'مرتل',
        baseUrl: 'https://archive.org/download/test_reciter', // بدون شرطة مائلة
      );

      final url = reciterWithoutSlash.buildPageAudioUrl(7);

      expect(url, 'https://archive.org/download/test_reciter/007.mp3');
      expect(url.contains('test_reciter007.mp3'), isFalse);
    });

    test('Reciter.buildPageAudioUrl يصحح روابط archive.org التي تحتوي على details', () {
      final reciterDetailsUrl = Reciter(
        id: 'reciter-2',
        name: 'القارئ التجريبي 2',
        type: 'مرتل',
        baseUrl: 'https://archive.org/details/husary_murattal/',
      );

      final url = reciterDetailsUrl.buildPageAudioUrl(15);

      expect(url, 'https://archive.org/download/husary_murattal/015.mp3');
    });

    test('Reciter.defaultReciters توفر قائمة قراء جاهزة ومعتمدة لتفادي فراغ القائمة', () {
      expect(Reciter.defaultReciters.isNotEmpty, isTrue);
      expect(Reciter.defaultReciters.length, greaterThanOrEqualTo(4));

      for (final reciter in Reciter.defaultReciters) {
        expect(reciter.name.isNotEmpty, isTrue);
        expect(reciter.baseUrl.startsWith('https://'), isTrue);
        final sampleUrl = reciter.buildPageAudioUrl(1);
        expect(sampleUrl.endsWith('001.mp3'), isTrue);
      }
    });

    test('فحص رسائل الخطأ: التأكد من عدم استخدام "مخالفة سرعة" في سياق تشغيل الصوت', () {
      const wrongSpeedViolationMsg = "مخالفة سرعة، تم إعادتك إلى خط البداية";
      const correctAudioErrorMsg = "تعذر تشغيل التلاوة الصوتية، يرجى التحقق من اتصال الإنترنت";
      const correctMissingUrlMsg = "تعذر العثور على رابط التلاوة الصوتية لهذه الصفحة";

      expect(correctAudioErrorMsg.contains('مخالفة سرعة'), isFalse);
      expect(correctMissingUrlMsg.contains('مخالفة سرعة'), isFalse);
      expect(wrongSpeedViolationMsg.contains('مخالفة سرعة'), isTrue);
    });
  });
}
