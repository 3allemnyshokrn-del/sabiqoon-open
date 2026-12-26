class AudioSyncValidator {
  AudioSyncValidator._();

  static const double expectedWordsPerMinute = 120;
  static const double tolerancePercent = 0.15;

  static const Map<String, double> averageBoardDurations = {
    'default': 5.0,
  };

  static AudioSyncResult validateSync({
    required Duration audioDuration,
    required int estimatedWordCount,
    String? boardType,
    double? customExpectedMinutes,
  }) {
    double expectedMinutes = customExpectedMinutes ??
        (estimatedWordCount / expectedWordsPerMinute);

    double actualMinutes = audioDuration.inSeconds / 60.0;
    double ratio = actualMinutes / expectedMinutes;

    bool isWithinTolerance =
        (ratio - 1.0).abs() <= tolerancePercent;

    String paceDescription = _describePace(ratio);
    String recommendation = _recommendation(ratio, isWithinTolerance);

    return AudioSyncResult(
      audioDuration: audioDuration,
      expectedMinutes: expectedMinutes,
      actualMinutes: actualMinutes,
      ratio: ratio,
      isWithinTolerance: isWithinTolerance,
      paceDescription: paceDescription,
      recommendation: recommendation,
    );
  }

  static AudioSyncResult validateQuestionTiming({
    required Duration timeBetweenQuestions,
    required int estimatedWordsBetween,
    double toleranceMultiplier = 1.5,
  }) {
    double expectedSeconds =
        (estimatedWordsBetween / expectedWordsPerMinute) * 60;
    double actualSeconds = timeBetweenQuestions.inSeconds.toDouble();
    double deviation = (actualSeconds - expectedSeconds).abs();

    bool isAcceptable = deviation <= expectedSeconds * toleranceMultiplier;

    return AudioSyncResult(
      audioDuration: timeBetweenQuestions,
      expectedMinutes: expectedSeconds / 60,
      actualMinutes: actualSeconds / 60,
      ratio: actualSeconds / expectedSeconds,
      isWithinTolerance: isAcceptable,
      paceDescription: isAcceptable ? 'مناسب' : 'غير متناسق',
      recommendation: isAcceptable
          ? 'التوقيت بين الأسئلة مناسب'
          : 'يوجد تباعد كبير/صغير بين الأسئلة',
    );
  }

  static List<AudioSegmentSync> validateSegments({
    required Duration totalDuration,
    required List<QuestionTiming> questionTimings,
    required int totalWordCount,
  }) {
    List<AudioSegmentSync> results = [];
    double averageSecondsPerWord = totalDuration.inSeconds / totalWordCount;

    for (int i = 0; i < questionTimings.length; i++) {
      var timing = questionTimings[i];
      double expectedDuration = timing.wordCount * averageSecondsPerWord;
      double actualDuration = timing.duration.inSeconds.toDouble();
      double deviation =
          ((actualDuration - expectedDuration) / expectedDuration).abs();

      results.add(AudioSegmentSync(
        questionIndex: i,
        questionText: timing.questionText,
        expectedSeconds: expectedDuration,
        actualSeconds: actualDuration,
        deviationPercent: deviation * 100,
        isAcceptable: deviation <= tolerancePercent,
      ));
    }

    return results;
  }

  static String _describePace(double ratio) {
    if (ratio < 0.85) return 'سريع';
    if (ratio > 1.15) return 'بطيء';
    return 'متوازن';
  }

  static String _recommendation(double ratio, bool withinTolerance) {
    if (withinTolerance) return 'التوقيت مناسب للحفظ';
    if (ratio < 0.85) return 'المقطع سريع جداً، يحتاج إبطاء';
    return 'المقطع بطيء، يمكن تسريعه';
  }
}

class AudioSyncResult {
  final Duration audioDuration;
  final double expectedMinutes;
  final double actualMinutes;
  final double ratio;
  final bool isWithinTolerance;
  final String paceDescription;
  final String recommendation;

  AudioSyncResult({
    required this.audioDuration,
    required this.expectedMinutes,
    required this.actualMinutes,
    required this.ratio,
    required this.isWithinTolerance,
    required this.paceDescription,
    required this.recommendation,
  });
}

class AudioSegmentSync {
  final int questionIndex;
  final String questionText;
  final double expectedSeconds;
  final double actualSeconds;
  final double deviationPercent;
  final bool isAcceptable;

  AudioSegmentSync({
    required this.questionIndex,
    required this.questionText,
    required this.expectedSeconds,
    required this.actualSeconds,
    required this.deviationPercent,
    required this.isAcceptable,
  });
}

class QuestionTiming {
  final String questionText;
  final int wordCount;
  final Duration duration;

  QuestionTiming({
    required this.questionText,
    required this.wordCount,
    required this.duration,
  });
}
