import 'dart:math' as math;

import 'quran_matcher.dart';

class QuranPageSpeechMatch {
  final String text;
  final bool matchesPage;

  const QuranPageSpeechMatch(this.text, {required this.matchesPage});
}

/// Aligns a speech recognizer's cumulative transcript with a page in reading
/// order. Voice matches are deliberately conservative: after the first exact
/// page word, a later word can only match within a short forward window.
class QuranPageSpeechAligner {
  static const int maxForwardLookahead = 4;
  static const double minimumFuzzySimilarity = 0.82;
  static const double minimumFuzzyMargin = 0.10;

  static final RegExp _arabicWordPattern = RegExp(r'[\u0600-\u06FF]+');
  static final RegExp _extraDiacritics = RegExp(r'[\u0653-\u065F]');

  static String _normalize(String text) => QuranMatcher.normalizeArabicText(
    text,
  ).replaceAll(_extraDiacritics, '').trim();

  static List<List<QuranPageSpeechMatch?>> align({
    required List<List<String>> pageLines,
    required String recognizedText,
    Map<String, List<List<String>>> disjointLetterAliases = const {},
  }) {
    final rendered = [
      for (final line in pageLines)
        List<QuranPageSpeechMatch?>.filled(line.length, null),
    ];
    final expected = <({int line, int word, String text, String normalized})>[];
    for (var lineIndex = 0; lineIndex < pageLines.length; lineIndex++) {
      for (
        var wordIndex = 0;
        wordIndex < pageLines[lineIndex].length;
        wordIndex++
      ) {
        final word = pageLines[lineIndex][wordIndex];
        expected.add((
          line: lineIndex,
          word: wordIndex,
          text: word,
          normalized: _normalize(word),
        ));
      }
    }

    final normalizedAliases = <String, List<List<String>>>{
      for (final entry in disjointLetterAliases.entries)
        _normalize(entry.key): [
          for (final alias in entry.value)
            [for (final word in alias) _normalize(word)],
        ],
    };
    final spokenWords = [
      for (final match in _arabicWordPattern.allMatches(recognizedText))
        if (_normalize(match.group(0)!).isNotEmpty) match.group(0)!,
    ];
    final normalizedSpoken = spokenWords
        .map(_normalize)
        .toList(growable: false);

    var expectedCursor = 0;
    var hasPageAnchor = false;
    for (var inputIndex = 0; inputIndex < spokenWords.length; inputIndex++) {
      if (expected.isEmpty) break;
      final searchEnd = hasPageAnchor
          ? math.min(expected.length, expectedCursor + maxForwardLookahead + 1)
          : expected.length;

      var matchedIndex = -1;
      var aliasEnd = -1;
      for (var candidate = expectedCursor; candidate < searchEnd; candidate++) {
        final candidateAliases =
            normalizedAliases[expected[candidate].normalized];
        if (candidateAliases == null) continue;
        for (final alias in candidateAliases) {
          if (inputIndex + alias.length > normalizedSpoken.length) continue;
          var matchesAlias = true;
          for (var offset = 0; offset < alias.length; offset++) {
            if (normalizedSpoken[inputIndex + offset] != alias[offset]) {
              matchesAlias = false;
              break;
            }
          }
          if (matchesAlias) {
            matchedIndex = candidate;
            aliasEnd = inputIndex + alias.length - 1;
            break;
          }
        }
        if (matchedIndex >= 0) break;
      }

      if (matchedIndex < 0) {
        for (
          var candidate = expectedCursor;
          candidate < searchEnd;
          candidate++
        ) {
          if (_isExactWordMatch(
            expected[candidate].normalized,
            normalizedSpoken[inputIndex],
          )) {
            matchedIndex = candidate;
            break;
          }
        }
      }

      // Do not fuzzy-anchor the start of a reading: one uncertain first word
      // can occur many times on the page. Once an exact word anchors the
      // reading, only a high, unambiguous similarity may recover a word.
      if (matchedIndex < 0 && hasPageAnchor) {
        matchedIndex = _findUnambiguousFuzzyMatch(
          expected,
          normalizedSpoken[inputIndex],
          expectedCursor,
          searchEnd,
        );
      }

      if (matchedIndex < 0) continue;

      final slot = expected[matchedIndex];
      rendered[slot.line][slot.word] = QuranPageSpeechMatch(
        slot.text,
        matchesPage: true,
      );
      hasPageAnchor = true;
      expectedCursor = matchedIndex + 1;
      if (aliasEnd >= inputIndex) inputIndex = aliasEnd;
    }

    return rendered;
  }

  static bool _isExactWordMatch(String expected, String spoken) {
    if (expected == spoken) return true;

    // Speech recognizers often write the common word "الله" with its
    // initial alif even when the Uthmani page form is "لله".
    return (expected == 'لله' && spoken == 'الله') ||
        (expected == 'الله' && spoken == 'لله');
  }

  static int _findUnambiguousFuzzyMatch(
    List<({int line, int word, String text, String normalized})> expected,
    String spoken,
    int start,
    int end,
  ) {
    var bestIndex = -1;
    var bestSimilarity = 0.0;
    var secondBestSimilarity = 0.0;
    for (var candidate = start; candidate < end; candidate++) {
      final similarity = _wordSimilarity(
        spoken,
        expected[candidate].normalized,
      );
      if (similarity > bestSimilarity) {
        secondBestSimilarity = bestSimilarity;
        bestSimilarity = similarity;
        bestIndex = candidate;
      } else if (similarity > secondBestSimilarity) {
        secondBestSimilarity = similarity;
      }
    }

    if (bestSimilarity < minimumFuzzySimilarity ||
        bestSimilarity - secondBestSimilarity < minimumFuzzyMargin) {
      return -1;
    }
    return bestIndex;
  }

  static double _wordSimilarity(String left, String right) {
    if (left == right) return 1.0;
    if (left.length < 3 || right.length < 3) return 0.0;

    var previous = List<int>.generate(right.length + 1, (index) => index);
    for (var leftIndex = 1; leftIndex <= left.length; leftIndex++) {
      final current = List<int>.filled(right.length + 1, 0);
      current[0] = leftIndex;
      for (var rightIndex = 1; rightIndex <= right.length; rightIndex++) {
        final substitutionCost =
            left.codeUnitAt(leftIndex - 1) == right.codeUnitAt(rightIndex - 1)
            ? 0
            : 1;
        current[rightIndex] = math.min(
          math.min(previous[rightIndex] + 1, current[rightIndex - 1] + 1),
          previous[rightIndex - 1] + substitutionCost,
        );
      }
      previous = current;
    }

    final editDistance = previous[right.length];
    final longerLength = math.max(left.length, right.length);
    return (1.0 - editDistance / longerLength).clamp(0.0, 1.0).toDouble();
  }
}
