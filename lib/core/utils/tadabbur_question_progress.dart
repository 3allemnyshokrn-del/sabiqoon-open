import '../models/question.dart';

/// Tracks completion of the required post-reading Tadabbur questions.
/// Indices are used instead of timestamps because multiple cards can share a
/// timestamp and audio playback can be seeked.
class TadabburQuestionProgress {
  const TadabburQuestionProgress._();

  static const minimumPassingPercent = 70;

  static List<int> requiredIndexes(List<Question> questions) => [
    for (var index = 0; index < questions.length; index++)
      if (questions[index].isMandatory) index,
  ];

  static int? nextUnansweredRequiredIndex({
    required List<Question> questions,
    required Set<int> answeredIndexes,
  }) {
    for (final index in requiredIndexes(questions)) {
      if (!answeredIndexes.contains(index)) return index;
    }
    return null;
  }

  /// Returns the first required question whose audio point has been reached.
  /// This makes seeking forward unable to skip unanswered questions.
  static int? nextUnansweredDueIndex({
    required List<Question> questions,
    required Set<int> answeredIndexes,
    required int currentSecond,
  }) {
    for (final index in requiredIndexes(questions)) {
      if (questions[index].second <= currentSecond &&
          !answeredIndexes.contains(index)) {
        return index;
      }
    }
    return null;
  }

  static int correctRequiredCount({
    required List<Question> questions,
    required Set<int> correctIndexes,
  }) => requiredIndexes(questions).where(correctIndexes.contains).length;

  static int requiredCorrectForPassing(List<Question> questions) {
    final count = requiredIndexes(questions).length;
    if (count == 0) return 0;
    return (count * minimumPassingPercent / 100).ceil();
  }

  static double scorePercent({
    required List<Question> questions,
    required Set<int> correctIndexes,
  }) {
    final count = requiredIndexes(questions).length;
    if (count == 0) return 0;
    return correctRequiredCount(
          questions: questions,
          correctIndexes: correctIndexes,
        ) *
        100 /
        count;
  }

  static bool passesMinimumScore({
    required List<Question> questions,
    required Set<int> answeredIndexes,
    required Set<int> correctIndexes,
  }) {
    final requiredCount = requiredIndexes(questions).length;
    return requiredCount > 0 &&
        allRequiredAnswered(
          questions: questions,
          answeredIndexes: answeredIndexes,
        ) &&
        correctRequiredCount(
              questions: questions,
              correctIndexes: correctIndexes,
            ) >=
            requiredCorrectForPassing(questions);
  }

  static bool allRequiredAnswered({
    required List<Question> questions,
    required Set<int> answeredIndexes,
  }) {
    final required = requiredIndexes(questions);
    return required.isNotEmpty && required.every(answeredIndexes.contains);
  }
}
