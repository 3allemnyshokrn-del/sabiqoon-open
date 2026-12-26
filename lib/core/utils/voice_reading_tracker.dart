import 'quran_matcher.dart';

/// One word of the current page, in reading order.
class VoicePageWord {
  const VoicePageWord({
    required this.lineIndex,
    required this.wordIndexInLine,
    required this.wordsInLine,
    required this.normalized,
  });

  /// Index among the page's text lines (0 = first text line).
  final int lineIndex;

  /// Position of this word inside its line (0-based).
  final int wordIndexInLine;

  /// Number of counted words in the line (empty tokens excluded).
  final int wordsInLine;

  /// The word after Arabic normalization, used for matching.
  final String normalized;
}

/// One forward movement of the voice tracker.
class VoiceReadingAdvance {
  const VoiceReadingAdvance({
    required this.wordIndex,
    required this.lineIndex,
    required this.fractionInLine,
    required this.matchedWords,
    required this.isLastWordOnPage,
    this.isJump = false,
    this.skippedWords = 0,
  });

  /// Index of the matched word in the flattened page.
  final int wordIndex;

  /// Text-line index of the matched word.
  final int lineIndex;

  /// How far through its line the reader is: (word position + 1) / words.
  /// Always in (0, 1].
  final double fractionInLine;

  /// Length of the matched run of consecutive words (1 to 6).
  final int matchedWords;

  final bool isLastWordOnPage;

  /// True when the line moved past at least [VoiceReadingTracker.jumpWarnSkipWords]
  /// words that the recognizer did not hear. The caller shows a speed warning.
  final bool isJump;

  /// Words passed over without being heard: the distance minus the words heard
  /// since the line last moved.
  final int skippedWords;
}

/// Follows a reader's voice across one page of text.
///
/// The tracker keeps a cursor (the last confirmed word), moves it forward on
/// accepted matches, and can move it backward only during quiet-time recovery.
/// It takes the recognizer's cumulative transcript, uses its last few words,
/// and accepts a move only when the match is convincing (see [advance]). Exact
/// words, the common `لله`/`الله` spelling, and one-letter differences in
/// longer words are accepted. Diacritics and letter variants are ignored.
class VoiceReadingTracker {
  VoiceReadingTracker(
    List<List<String>> textLines, {
    this.followsEarlierRead = false,
  }) : _words = _flatten(textLines);

  /// True when this read follows another read of the same page. Android can
  /// deliver the last words of that read after this one has started.
  final bool followsEarlierRead;

  /// How long after [reset] late words from the earlier read may arrive.
  static const Duration leftoverSpeechWindow = Duration(seconds: 5);

  /// No reader gets further than this into a page: twelve words already spoken
  /// when listening starts, then six words each second.
  static const int leftoverSpeechBaseWords = 12;
  static const int leftoverSpeechWordsPerSecond = 6;

  /// Words searched ahead of the cursor on each update (about two lines).
  static const int forwardWindowWords = 30;

  /// Most recent spoken words compared against the page.
  static const int maxTailWords = 6;

  /// A single word is used alone only when it has at least this many letters.
  static const int minimumDistinctiveLetters = 4;

  /// Words that differ only by alifs must still have this many letters left
  /// after the alifs are removed. Short pairs such as قل and قال stay apart.
  static const int minimumAlifFreeLetters = 3;

  /// Consecutive matched words needed to re-anchor after the cursor lost its
  /// place (for example after a long jump or a manual drag).
  static const int minimumReanchorWords = 3;

  /// A short jump needs at least one distinctive matched word.
  static const int maximumSingleWordJump = 3;

  /// Medium jumps need a two-word run with enough letters.
  static const int maximumTwoWordJump = 10;
  static const int minimumTwoWordRunLetters = 6;

  /// Longer in-window jumps need a run of three words.
  static const int maximumDirectJump = forwardWindowWords;

  /// A jump may grow by four page words for each elapsed second.
  static const int reasonableJumpBaseWords = 6;
  static const int reasonableJumpWordsPerSecond = 4;

  /// Long re-anchors must repeat at least four words on the next update.
  static const int minimumPendingReanchorWords = 4;
  static const int pendingReanchorPositionTolerance = 1;

  /// Recovery looks back after five new tokens and four quiet seconds.
  static const int recoveryMinimumNewWords = 5;
  static const int recoveryQuietSeconds = 4;
  static const int recoveryLookBehindWords = 15;

  /// A repeated short phrase is ambiguous beyond this distance.
  static const int maximumAmbiguousJump = 10;

  /// A unique phrase this long beyond the window moves the line at once.
  static const int immediateFarRun = 5;

  /// A move that passes this many words the recognizer did not hear is a jump,
  /// about two lines of a typical page. The reader then gets a speed warning,
  /// as after a fast manual drag.
  static const int jumpWarnSkipWords = 16;

  static final RegExp _arabicRun = RegExp(r'[؀-ۿ]+');
  static final RegExp _extraDiacritics = RegExp(r'[ٓ-ٟ]');
  static final RegExp _whitespace = RegExp(r'\s+');
  // Arabic punctuation sits inside the Arabic block, so strip it explicitly.
  static final RegExp _arabicPunctuation = RegExp(
    r'[،؛؟٪-٭۔]',
  );

  final List<VoicePageWord> _words;
  int _cursor = -1;
  List<String>? _lastSpoken;
  List<String> _baselineTokens = const <String>[];
  DateTime? _resetAt;
  DateTime? _firstAdvanceAt;
  DateTime? _lastAcceptedAt;
  List<String>? _pendingReanchorWords;
  int? _pendingReanchorEnd;

  /// Words the recognizer has reported since the line last moved. Interim
  /// results replace one another, so each update adds only its new words.
  int _wordsHeard = 0;
  int _wordsHeardAtLastMove = 0;

  bool _heardLeftoverSpeech = false;

  /// True once this read received words of the earlier read. They never move
  /// the line. The caller should start a clean listening session.
  bool get heardLeftoverSpeech => _heardLeftoverSpeech;

  /// Index of the last confirmed word, or -1 before the first match.
  int get cursor => _cursor;

  /// Words the recognizer has reported so far. It rises only with new words.
  int get wordsHeard => _wordsHeard;

  int get wordCount => _words.length;

  /// Only recognizer-confirmed words contribute to the speed check.
  double get confirmedProgress => wordCount == 0 ? 0 : (_cursor + 1) / wordCount;

  /// Accounts for reading before the first result without crediting idle time
  /// beyond the words in that result.
  int initialRecognitionElapsedMs({
    required int elapsedMs,
    required int requiredSeconds,
  }) => elapsedMs.clamp(0, (requiredSeconds * 1000 * confirmedProgress).round());

  /// True once the cursor has reached the last word of the page.
  bool get isComplete => _words.isEmpty || _cursor >= _words.length - 1;

  void reset({DateTime? now}) {
    _cursor = -1;
    _baselineTokens = List<String>.of(_lastSpoken ?? const <String>[]);
    _resetAt = now ?? DateTime.now();
    _firstAdvanceAt = null;
    _lastAcceptedAt = null;
    _wordsHeard = 0;
    _wordsHeardAtLastMove = 0;
    _heardLeftoverSpeech = false;
    _clearPendingReanchor();
  }

  /// Moves the cursor to just before the first word of [lineIndex]. Used when
  /// the reader moves the line by hand, so the next match counts from there.
  void syncToLine(int lineIndex) {
    final index = _words.indexWhere((word) => word.lineIndex >= lineIndex);
    _cursor = index < 0 ? _words.length - 1 : index - 1;
    _clearPendingReanchor();
  }

  /// Moves the cursor to [wordIndex], clamped to the page's word range.
  void syncToWord(int wordIndex) {
    final lastWord = _words.length - 1;
    _cursor = wordIndex < -1
        ? -1
        : (wordIndex > lastWord ? lastWord : wordIndex);
    _clearPendingReanchor();
  }

  /// Continuous line position for a fractional word position. A whole number
  /// means the end of that word, so the line can ease between matched words.
  ({int lineIndex, double fractionInLine}) positionAt(double wordPosition) {
    if (_words.isEmpty) return (lineIndex: 0, fractionInLine: 0.0);
    final int last = _words.length - 1;
    final double clamped = wordPosition.clamp(0.0, last.toDouble()).toDouble();
    final int index = clamped.floor();
    final double partial = clamped - index;
    double linePosition(int wordIndex) {
      final word = _words[wordIndex];
      return word.lineIndex + (word.wordIndexInLine + 1) / word.wordsInLine;
    }

    final double position = index >= last
        ? linePosition(last)
        : linePosition(index) +
              (linePosition(index + 1) - linePosition(index)) * partial;
    final int lineIndex = position.floor();
    final double fraction =
        (position - lineIndex).clamp(0.0, 1.0).toDouble();
    return (lineIndex: lineIndex, fractionInLine: fraction);
  }

  /// Normalizes one word from the page or a transcript for comparison.
  ///
  /// A dagger alif after alif maksura (عَلَىٰ, إِلَىٰ) is dropped, because speech
  /// writes these words with a final ى: على, إلى.
  static String normalizeWord(String raw) => QuranMatcher.normalizeArabicText(
    raw.replaceAll('ىٰ', 'ى'),
  ).replaceAll(_extraDiacritics, '').replaceAll(_arabicPunctuation, '').trim();

  /// Splits a recognizer transcript into normalized Arabic words. Digits and
  /// punctuation are dropped.
  static List<String> tokenize(String transcript) => [
    for (final match in _arabicRun.allMatches(transcript))
      if (normalizeWord(match.group(0)!).isNotEmpty)
        normalizeWord(match.group(0)!),
  ];

  /// Whether a spoken word is the same as a page word.
  ///
  /// Uthmani spellings keep alifs that speech often leaves out (ذَٰلِكَ is read
  /// as ذلك), so words that match once every alif is removed are the same word
  /// when enough letters remain.
  static bool wordsMatch(String spoken, String page) {
    if (spoken == page) return true;
    if ((spoken == 'لله' && page == 'الله') ||
        (spoken == 'الله' && page == 'لله')) {
      return true;
    }
    final spokenCore = _withoutAlifs(spoken);
    if (spokenCore.length >= minimumAlifFreeLetters &&
        spokenCore == _withoutAlifs(page)) {
      return true;
    }
    final shorter = spoken.length < page.length ? spoken.length : page.length;
    return shorter >= minimumDistinctiveLetters &&
        _isAtMostOneEditApart(spoken, page);
  }

  static String _withoutAlifs(String word) => word.replaceAll('ا', '');

  /// Returns the new position when the transcript convincingly continues the
  /// reading, or null when it does not. Never moves backwards.
  ///
  /// 1. Match the recent transcript inside [forwardWindowWords], applying
  ///    distance, phrase length, ambiguity, and elapsed-time limits.
  /// 2. Confirm a long match outside the window on the next update.
  /// 3. After a quiet period, a clear phrase may move the cursor backward
  ///    internally without producing a visible advance.
  VoiceReadingAdvance? advance(String transcript, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final spoken = tokenize(transcript);
    // After a reset, old tokens are ignored only while the transcript still
    // begins with them. A recognizer that started a new transcript is fresh.
    final baselineApplies =
        _baselineTokens.isNotEmpty && _startsWithTokens(spoken, _baselineTokens);
    if (_baselineTokens.isNotEmpty && !baselineApplies) {
      _baselineTokens = const <String>[];
      _lastSpoken = null;
    }
    final previous = _lastSpoken;
    final newWords = spoken.length - _commonPrefixLength(previous, spoken);
    _lastSpoken = spoken;
    if (isComplete || spoken.isEmpty || newWords <= 0) {
      _clearPendingReanchor();
      return null;
    }
    _firstAdvanceAt ??= at;
    _wordsHeard += newWords;

    final activeStart = baselineApplies ? _baselineTokens.length : 0;
    final activeSpoken = spoken.sublist(activeStart);
    if (activeSpoken.isEmpty) {
      _clearPendingReanchor();
      return null;
    }
    final tail = activeSpoken.length > maxTailWords
        ? activeSpoken.sublist(activeSpoken.length - maxTailWords)
        : activeSpoken;

    final pendingWords = _pendingReanchorWords;
    final pendingEnd = _pendingReanchorEnd;
    _clearPendingReanchor();
    if (pendingWords != null &&
        pendingEnd != null &&
        _pendingPhraseAppears(activeSpoken, pendingWords)) {
      for (
        var offset = -pendingReanchorPositionTolerance;
        offset <= pendingReanchorPositionTolerance;
        offset++
      ) {
        final candidateEnd = pendingEnd + offset;
        if (_pagePhraseMatches(candidateEnd, pendingWords) &&
            _withinReasonableJump(candidateEnd - _cursor, at, newWords)) {
          return _accept(candidateEnd, pendingWords.length, at);
        }
      }
    }

    final windowEnd = _cursor + forwardWindowWords < _words.length - 1
        ? _cursor + forwardWindowWords
        : _words.length - 1;
    var bestEnd = -1;
    var bestRun = 0;
    var bestCandidates = 0;
    for (var end = _cursor + 1; end <= windowEnd; end++) {
      final run = _runEndingAt(end, tail);
      if (run > bestRun) {
        bestRun = run;
        bestEnd = end;
        bestCandidates = 1;
      } else if (run > 0 && run == bestRun) {
        bestCandidates++;
      }
    }
    // A unique phrase beyond the window is stronger evidence than a short
    // phrase inside it, which may be the ending of a repeated verse.
    var farEnd = -1;
    var farRun = 0;
    var farHits = 0;
    for (var end = windowEnd + 1; end < _words.length; end++) {
      final run = _runEndingAt(end, tail);
      if (run < minimumPendingReanchorWords) continue;
      if (run > farRun) {
        farRun = run;
        farEnd = end;
        farHits = 1;
      } else if (run == farRun) {
        farHits++;
      }
    }
    final farUnique = farRun >= minimumPendingReanchorWords && farHits == 1;

    if (farUnique &&
        farRun >= immediateFarRun &&
        bestRun < minimumReanchorWords) {
      return _accept(farEnd, farRun, at);
    }

    if (bestEnd >= 0 &&
        _isConvincing(bestEnd, bestRun, bestCandidates, newWords, at)) {
      return _accept(bestEnd, bestRun, at);
    }

    if (_tryRecovery(tail, newWords, at)) return null;

    if (farUnique) {
      _pendingReanchorWords = tail.sublist(tail.length - farRun);
      _pendingReanchorEnd = farEnd;
    }
    return null;
  }

  bool _isConvincing(
    int end,
    int run,
    int matchingCandidates,
    int newWords,
    DateTime now,
  ) {
    final distance = end - _cursor;
    if (distance <= 0 ||
        distance > maximumDirectJump ||
        newWords <= 0 ||
        !_withinReasonableJump(distance, now, newWords)) {
      return false;
    }
    if (run < minimumPendingReanchorWords &&
        matchingCandidates > 1 &&
        distance > maximumAmbiguousJump) {
      return false;
    }
    // A run of three or more words is strong evidence anywhere in the window.
    if (run >= minimumReanchorWords) return true;
    if (distance <= maximumSingleWordJump) {
      return run >= 1 &&
          _words[end].normalized.length >= minimumDistinctiveLetters;
    }
    if (distance <= maximumTwoWordJump) {
      return run >= 2 && _lettersEndingAt(end, run) >= minimumTwoWordRunLetters;
    }
    return false;
  }

  /// The allowance grows with elapsed time and with the words in this update.
  /// A recognizer's first result can already hold many spoken words, and those
  /// words were really read, so they must not count as a suspicious jump.
  bool _withinReasonableJump(int distance, DateTime now, int newWords) {
    final anchor = _lastAcceptedAt ?? _resetAt ?? _firstAdvanceAt ?? now;
    final elapsedMilliseconds = now.difference(anchor).inMilliseconds;
    final elapsedSeconds = elapsedMilliseconds > 0
        ? elapsedMilliseconds / Duration.millisecondsPerSecond
        : 0.0;
    final maximumDistance =
        reasonableJumpBaseWords +
        reasonableJumpWordsPerSecond * elapsedSeconds +
        newWords;
    return distance <= maximumDistance;
  }

  bool _startsWithTokens(List<String> value, List<String> prefix) {
    if (prefix.length > value.length) return false;
    for (var index = 0; index < prefix.length; index++) {
      if (value[index] != prefix[index]) return false;
    }
    return true;
  }

  int _commonPrefixLength(List<String>? previous, List<String> current) {
    if (previous == null) return 0;
    final limit = previous.length < current.length
        ? previous.length
        : current.length;
    var index = 0;
    while (index < limit && previous[index] == current[index]) {
      index++;
    }
    return index;
  }

  bool _tryRecovery(List<String> tail, int newWords, DateTime now) {
    if (newWords < recoveryMinimumNewWords) return false;
    final anchor = _lastAcceptedAt ?? _resetAt ?? _firstAdvanceAt ?? now;
    if (now.difference(anchor).inSeconds < recoveryQuietSeconds) return false;

    final earliestEnd = _cursor - recoveryLookBehindWords;
    var bestEnd = -1;
    var bestRun = 0;
    for (var end = _cursor - 1; end >= 0 && end >= earliestEnd; end--) {
      final run = _runEndingAt(end, tail);
      if (run > bestRun && run >= minimumReanchorWords) {
        bestEnd = end;
        bestRun = run;
      }
    }
    if (bestEnd < 0) return false;
    _cursor = bestEnd;
    _clearPendingReanchor();
    return true;
  }

  bool _pendingPhraseAppears(List<String> spoken, List<String> phrase) {
    if (phrase.isEmpty || spoken.length < phrase.length) return false;
    for (var start = 0; start + phrase.length <= spoken.length; start++) {
      var matches = true;
      for (var offset = 0; offset < phrase.length; offset++) {
        if (!wordsMatch(spoken[start + offset], phrase[offset])) {
          matches = false;
          break;
        }
      }
      if (matches) return true;
    }
    return false;
  }

  bool _pagePhraseMatches(int end, List<String> phrase) {
    final start = end - phrase.length + 1;
    if (phrase.isEmpty || start < 0 || end >= _words.length) return false;
    for (var offset = 0; offset < phrase.length; offset++) {
      if (!wordsMatch(phrase[offset], _words[start + offset].normalized)) {
        return false;
      }
    }
    return true;
  }

  void _clearPendingReanchor() {
    _pendingReanchorWords = null;
    _pendingReanchorEnd = null;
  }

  /// Whether a match at [end] is further than anyone can read since [reset],
  /// so its words must come from the earlier read of this page.
  bool _isLeftoverSpeech(int end, DateTime now) {
    final resetAt = _resetAt;
    if (!followsEarlierRead || resetAt == null) return false;
    final elapsed = now.difference(resetAt);
    if (elapsed >= leftoverSpeechWindow) return false;
    return end + 1 >
        leftoverSpeechBaseWords +
            leftoverSpeechWordsPerSecond *
                elapsed.inMilliseconds /
                Duration.millisecondsPerSecond;
  }

  VoiceReadingAdvance? _accept(int end, int run, DateTime now) {
    if (_isLeftoverSpeech(end, now)) {
      _heardLeftoverSpeech = true;
      return null;
    }
    final heardSince = _wordsHeard - _wordsHeardAtLastMove;
    final skipped = end - _cursor - heardSince;
    _lastAcceptedAt = now;
    _wordsHeardAtLastMove = _wordsHeard;
    return _commit(end, run, skipped: skipped);
  }

  /// Length of the longest suffix of [tail] that matches page words ending at
  /// [end] (the page words run backwards from [end]).
  int _runEndingAt(int end, List<String> tail) {
    var run = 0;
    for (var k = 0; k < tail.length; k++) {
      final pageIndex = end - k;
      if (pageIndex < 0) break;
      if (!wordsMatch(tail[tail.length - 1 - k], _words[pageIndex].normalized)) {
        break;
      }
      run++;
    }
    return run;
  }

  int _lettersEndingAt(int end, int run) {
    var letters = 0;
    for (var k = 0; k < run; k++) {
      letters += _words[end - k].normalized.length;
    }
    return letters;
  }

  VoiceReadingAdvance _commit(int end, int run, {int skipped = 0}) {
    _cursor = end;
    final word = _words[end];
    return VoiceReadingAdvance(
      wordIndex: end,
      lineIndex: word.lineIndex,
      fractionInLine: (word.wordIndexInLine + 1) / word.wordsInLine,
      matchedWords: run,
      isLastWordOnPage: end == _words.length - 1,
      isJump: skipped >= jumpWarnSkipWords,
      skippedWords: skipped < 0 ? 0 : skipped,
    );
  }

  static List<VoicePageWord> _flatten(List<List<String>> textLines) {
    final words = <VoicePageWord>[];
    for (var lineIndex = 0; lineIndex < textLines.length; lineIndex++) {
      final normalized = [
        for (final raw in textLines[lineIndex])
          for (final piece in raw.split(_whitespace))
            if (normalizeWord(piece).isNotEmpty) normalizeWord(piece),
      ];
      for (var index = 0; index < normalized.length; index++) {
        words.add(
          VoicePageWord(
            lineIndex: lineIndex,
            wordIndexInLine: index,
            wordsInLine: normalized.length,
            normalized: normalized[index],
          ),
        );
      }
    }
    return words;
  }

  /// True when [a] and [b] differ by at most one inserted, deleted or
  /// substituted letter. Equal strings also count.
  static bool _isAtMostOneEditApart(String a, String b) {
    if ((a.length - b.length).abs() > 1) return false;
    var i = 0;
    var j = 0;
    var edits = 0;
    while (i < a.length && j < b.length) {
      if (a.codeUnitAt(i) == b.codeUnitAt(j)) {
        i++;
        j++;
        continue;
      }
      edits++;
      if (edits > 1) return false;
      if (a.length > b.length) {
        i++;
      } else if (b.length > a.length) {
        j++;
      } else {
        i++;
        j++;
      }
    }
    edits += (a.length - i) + (b.length - j);
    return edits <= 1;
  }
}

/// Converts a position in the page's text block into a screen percentage.
///
/// The text lines are spread evenly across the text block of the page
/// (`_getPageBounds` in the reading screen). This is an approximation of the
/// drawn page and must be checked on a device.
class VoiceLineGeometry {
  const VoiceLineGeometry._();

  static double yPercent({
    required double topPercent,
    required double heightPercent,
    required int lineCount,
    required int lineIndex,
    required double fractionInLine,
  }) {
    final count = lineCount < 1 ? 1 : lineCount;
    final fraction = fractionInLine < 0
        ? 0.0
        : (fractionInLine > 1 ? 1.0 : fractionInLine);
    return topPercent + heightPercent * (lineIndex + fraction) / count;
  }
}
