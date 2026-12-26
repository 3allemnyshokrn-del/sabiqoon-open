import 'package:alsheikh_app/core/models/question.dart';
import 'package:alsheikh_app/core/utils/tadabbur_question_progress.dart';
import 'package:flutter_test/flutter_test.dart';

Question _question({bool required = true, int second = 0}) => Question(
  second: second,
  questionText: 'سؤال',
  options: const ['أ', 'ب'],
  correctIndex: 0,
  isMandatory: required,
);

void main() {
  group('TadabburQuestionProgress', () {
    test('cannot pass by answering only the final question', () {
      final questions = [
        _question(second: 10),
        _question(second: 20),
        _question(second: 30),
      ];

      expect(
        TadabburQuestionProgress.allRequiredAnswered(
          questions: questions,
          answeredIndexes: {2},
        ),
        isFalse,
      );
      expect(
        TadabburQuestionProgress.nextUnansweredRequiredIndex(
          questions: questions,
          answeredIndexes: {2},
        ),
        0,
      );
    });

    test('requires all required questions but ignores optional cards', () {
      final questions = [_question(), _question(required: false), _question()];

      expect(
        TadabburQuestionProgress.allRequiredAnswered(
          questions: questions,
          answeredIndexes: {0},
        ),
        isFalse,
      );
      expect(
        TadabburQuestionProgress.allRequiredAnswered(
          questions: questions,
          answeredIndexes: {0, 2},
        ),
        isTrue,
      );
    });

    test('does not treat an empty question set as completion', () {
      expect(
        TadabburQuestionProgress.allRequiredAnswered(
          questions: const [],
          answeredIndexes: const {},
        ),
        isFalse,
      );
    });

    test('does not collapse questions that share an audio second', () {
      final questions = [_question(second: 20), _question(second: 20)];

      expect(
        TadabburQuestionProgress.allRequiredAnswered(
          questions: questions,
          answeredIndexes: {0},
        ),
        isFalse,
      );
      expect(
        TadabburQuestionProgress.allRequiredAnswered(
          questions: questions,
          answeredIndexes: {0, 1},
        ),
        isTrue,
      );
    });

    test(
      'a forward audio seek queues earlier unanswered required questions',
      () {
        final questions = [
          _question(second: 10),
          _question(second: 20),
          _question(second: 30),
        ];

        expect(
          TadabburQuestionProgress.nextUnansweredDueIndex(
            questions: questions,
            answeredIndexes: const {},
            currentSecond: 30,
          ),
          0,
        );
        expect(
          TadabburQuestionProgress.nextUnansweredDueIndex(
            questions: questions,
            answeredIndexes: {0, 1},
            currentSecond: 30,
          ),
          2,
        );
      },
    );

    test('70% uses whole required questions, rounded up', () {
      expect(
        TadabburQuestionProgress.requiredCorrectForPassing([
          _question(),
          _question(),
          _question(),
        ]),
        3,
      );
      expect(
        TadabburQuestionProgress.requiredCorrectForPassing([
          _question(),
          _question(),
          _question(),
          _question(),
        ]),
        3,
      );
      expect(
        TadabburQuestionProgress.requiredCorrectForPassing([
          _question(),
          _question(),
          _question(),
          _question(),
          _question(),
        ]),
        4,
      );
    });

    test(
      'a score below 70% fails after all required questions are answered',
      () {
        final questions = List.generate(10, (_) => _question());

        expect(
          TadabburQuestionProgress.passesMinimumScore(
            questions: questions,
            answeredIndexes: {0, 1, 2, 3, 4, 5, 6, 7, 8, 9},
            correctIndexes: {0, 1, 2, 3, 4, 5},
          ),
          isFalse,
        );
        expect(
          TadabburQuestionProgress.passesMinimumScore(
            questions: questions,
            answeredIndexes: {0, 1, 2, 3, 4, 5, 6, 7, 8, 9},
            correctIndexes: {0, 1, 2, 3, 4, 5, 6},
          ),
          isTrue,
        );
      },
    );
  });
}
