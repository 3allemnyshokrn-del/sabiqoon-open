import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/services/tadabbur_reading_service.dart';

void main() {
  group('TadabburReadingService.extractExplanationText', () {
    test('removes marked Quranic spans and keeps the explanation order', () {
      const source =
          'مقدمة الشرح {قُلْنَا اهْبِطُوا مِنْهَا جَمِيعًا}\n'
          'ثم يوضح المعنى {فَمَنْ تَبِعَ هُدَايَ} في الفقرة التالية.';

      expect(
        TadabburReadingService.extractExplanationText(source),
        'مقدمة الشرح \nثم يوضح المعنى في الفقرة التالية.',
      );
    });

    test('returns an empty string when the content contains only verses', () {
      expect(
        TadabburReadingService.extractExplanationText(
          '{آية أولى}\n{آية ثانية}',
        ),
        isEmpty,
      );
    });

    test('does not collapse meaningful paragraph breaks', () {
      const source = 'شرح أول.\n\n\nشرح ثان.';

      expect(
        TadabburReadingService.extractExplanationText(source),
        'شرح أول.\n\nشرح ثان.',
      );
    });
  });
}
