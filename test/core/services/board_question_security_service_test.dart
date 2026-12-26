import 'package:alsheikh_app/core/services/board_question_security_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BoardQuestionSecurityService.splitQuestionSecrets', () {
    test(
      'removes correct indexes from public questions and preserves keys',
      () {
        final split = BoardQuestionSecurityService.splitQuestionSecrets({
          'title': 'صفحة اختبار',
          'questions': [
            {
              'question': 'السؤال الأول',
              'options': ['أ', 'ب', 'ج'],
              'correctIndex': 2,
              'isMandatory': true,
            },
          ],
          'tadabburQuestions': [
            {
              'question': 'سؤال التدبر',
              'options': ['أ', 'ب'],
              'correctIndex': 1,
              'second': 12,
            },
          ],
        });

        expect(split.publicBoard['title'], 'صفحة اختبار');
        expect(
          split.publicBoard['questions'][0].containsKey('correctIndex'),
          isFalse,
        );
        expect(
          split.publicBoard['tadabburQuestions'][0].containsKey('correctIndex'),
          isFalse,
        );
        expect(split.answerKeys['questions'], [2]);
        expect(split.answerKeys['tadabburQuestions'], [1]);
        expect(split.answerKeys.containsKey('preQuestions'), isFalse);
      },
    );

    test('rejects missing or out-of-range answer keys before any write', () {
      expect(
        () => BoardQuestionSecurityService.splitQuestionSecrets({
          'questions': [
            {
              'question': 'سؤال',
              'options': ['أ', 'ب'],
              'correctIndex': 8,
            },
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => BoardQuestionSecurityService.splitQuestionSecrets({
          'questions': [
            {
              'question': 'سؤال',
              'options': ['أ', 'ب'],
            },
          ],
        }),
        throwsFormatException,
      );
    });

    test('rejects malformed question lists before any write is attempted', () {
      expect(
        () => BoardQuestionSecurityService.splitQuestionSecrets({
          'tadabburQuestions': 'invalid',
        }),
        throwsFormatException,
      );
    });

    test(
      'passes teaser and page video fields without treating them as answers',
      () {
        final split = BoardQuestionSecurityService.splitQuestionSecrets({
          'tadabburTeaser': 'فقرة تشويقية.',
          'tadabburVideoUrl': 'https://youtu.be/abc123xyz00',
        });

        expect(split.publicBoard['tadabburTeaser'], 'فقرة تشويقية.');
        expect(
          split.publicBoard['tadabburVideoUrl'],
          'https://youtu.be/abc123xyz00',
        );
        expect(split.answerKeys.keys, ['schemaVersion']);
      },
    );
  });
}
