import 'dart:math' as math;

import 'package:alsheikh_app/core/utils/voice_display_smoother.dart';
import 'package:alsheikh_app/core/utils/voice_reading_tracker.dart';

class VoiceSimConfig {
  const VoiceSimConfig({
    required this.wordsPerSecond,
    this.sessionSeconds = 1e9,
    this.gapSeconds = 0.85,
    this.partialPeriodSeconds = 0.3,
    this.latencySeconds = 0.0,
    this.totalSeconds = 60.0,
    this.tickSeconds = 1 / 15,
  });

  final double wordsPerSecond;
  final double sessionSeconds;
  final double gapSeconds;
  final double partialPeriodSeconds;
  final double latencySeconds;
  final double totalSeconds;
  final double tickSeconds;
}

class VoiceSimResult {
  const VoiceSimResult({
    required this.wordCount,
    required this.firstMatchSeconds,
    required this.sessions,
    required this.wordsSpoken,
    required this.wordsLostInGaps,
    required this.trackerAdvances,
    required this.trackerRejections,
    required this.meanLagWords,
    required this.p95LagWords,
    required this.maxLagWords,
    required this.maxStallSeconds,
    required this.maxCursorLagAfterGapWords,
  });

  final int wordCount;
  final double? firstMatchSeconds;
  final int sessions;
  final int wordsSpoken;
  final int wordsLostInGaps;
  final int trackerAdvances;
  final int trackerRejections;
  final double meanLagWords;
  final double p95LagWords;
  final double maxLagWords;
  final double maxStallSeconds;
  final double maxCursorLagAfterGapWords;
}

class _Emission {
  const _Emission(this.time, this.transcript, this.tokenCount);
  final double time;
  final String transcript;
  final int tokenCount;
}

VoiceSimResult runVoiceSimulation(
  List<List<String>> textLines,
  VoiceSimConfig config,
) {
  final words = textLines.expand((line) => line).toList(growable: false);
  final count = words.length;
  final tracker = VoiceReadingTracker(textLines);
  final smoother = VoiceDisplaySmoother(
    wordsPerSecond: config.wordsPerSecond,
  );
  final emissions = <_Emission>[];
  final sessionStarts = <double>[];
  final finals = <String>[];
  var wordsSpoken = 0;
  var lost = 0;
  for (var k = 0; k < count; k++) {
    if (k / config.wordsPerSecond <= config.totalSeconds) wordsSpoken++;
  }

  var start = 0.0;
  while (start <= config.totalSeconds) {
    final end = start + config.sessionSeconds;
    sessionStarts.add(start);
    final recognized = <int>[];
    for (var k = 0; k < count; k++) {
      final spokenAt = k / config.wordsPerSecond;
      if (spokenAt > config.totalSeconds) continue;
      if (spokenAt >= start && spokenAt < end) {
        recognized.add(k);
      } else if (spokenAt >= end && spokenAt < end + config.gapSeconds) {
        lost++;
      }
    }

    String transcriptFor(Iterable<int> ids) => ids.map((i) => words[i]).join(' ');
    final sessionFinal = transcriptFor(recognized);
    var j = 1;
    while (true) {
      final tau = start + j * config.partialPeriodSeconds;
      if (!(tau < end && tau <= config.totalSeconds)) break;
      final visible = recognized.where(
        (k) => k / config.wordsPerSecond + config.latencySeconds <= tau,
      );
      final current = transcriptFor(visible);
      final transcript = <String>[...finals, if (current.isNotEmpty) current]
          .where((part) => part.isNotEmpty)
          .join(' ');
      emissions.add(_Emission(tau, transcript, _tokenCount(transcript)));
      j++;
    }
    if (end <= config.totalSeconds) {
      finals.add(sessionFinal);
      final transcript = finals.where((part) => part.isNotEmpty).join(' ');
      emissions.add(_Emission(end, transcript, _tokenCount(transcript)));
    }
    if (config.sessionSeconds >= 1e9) break;
    start = end + config.gapSeconds;
  }

  var advances = 0;
  var rejections = 0;
  var previousTokenCount = 0;
  double? firstMatch;
  final lags = <double>[];
  var maxStallTicks = 0;
  var stallTicks = 0;
  var maxCursorGapLag = 0.0;
  double? previousDisplay;
  for (var tick = 0; ; tick++) {
    final t = tick * config.tickSeconds;
    if (t > config.totalSeconds) break;
    while (emissions.isNotEmpty && emissions.first.time <= t) {
      final emission = emissions.removeAt(0);
      final result = tracker.advance(
        emission.transcript,
        now: DateTime.utc(2026, 1, 1).add(
          Duration(microseconds: (emission.time * 1e6).round()),
        ),
      );
      if (result != null) {
        advances++;
        firstMatch ??= emission.time;
        smoother.onMatch(result.wordIndex, emission.time);
      } else if (emission.tokenCount > previousTokenCount) {
        rejections++;
      }
      previousTokenCount = emission.tokenCount;
    }
    final displayed = smoother.displayWordAt(t);
    if (firstMatch != null && t >= firstMatch) {
      final trueIndex = math.min((t * config.wordsPerSecond).floor(), count - 1);
      final lag = trueIndex - displayed;
      lags.add(lag.toDouble());
      if (previousDisplay != null && displayed == previousDisplay && lag >= 1) {
        stallTicks++;
      } else {
        maxStallTicks = math.max(maxStallTicks, stallTicks);
        stallTicks = 0;
      }
      maxStallTicks = math.max(maxStallTicks, stallTicks);
    }
    previousDisplay = displayed;
    for (var i = 0; i + 1 < sessionStarts.length; i++) {
      final afterStart = sessionStarts[i + 1];
      if (t >= afterStart && t <= afterStart + 3) {
        final trueIndex = math.min((t * config.wordsPerSecond).floor(), count - 1);
        maxCursorGapLag = math.max(
          maxCursorGapLag,
          (trueIndex - tracker.cursor).toDouble(),
        );
      }
    }
  }

  lags.sort();
  final meanLag = lags.isEmpty ? 0.0 : lags.reduce((a, b) => a + b) / lags.length;
  final p95 = lags.isEmpty ? 0.0 : lags[(0.95 * (lags.length - 1)).floor()];
  return VoiceSimResult(
    wordCount: count,
    firstMatchSeconds: firstMatch,
    sessions: sessionStarts.length,
    wordsSpoken: wordsSpoken,
    wordsLostInGaps: lost,
    trackerAdvances: advances,
    trackerRejections: rejections,
    meanLagWords: meanLag,
    p95LagWords: p95,
    maxLagWords: lags.isEmpty ? 0.0 : lags.last,
    maxStallSeconds: maxStallTicks * config.tickSeconds,
    maxCursorLagAfterGapWords: maxCursorGapLag,
  );
}

int _tokenCount(String transcript) =>
    transcript.trim().isEmpty ? 0 : transcript.trim().split(RegExp(r'\s+')).length;
