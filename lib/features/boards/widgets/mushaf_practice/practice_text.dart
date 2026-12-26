// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../mushaf_practice_overlay.dart';

/// Aligns typed or spoken text with the words of the page.
extension _PracticeText on _MushafPracticeOverlayState {
  String get _visibleText {
    return _textController.text.trim();
  }

  Future<void> _loadPageWords() async {
    final pageNumber = widget.pageNumber;
    final request = ++_pageTextRequest;
    if (pageNumber == null) {
      if (mounted && request == _pageTextRequest) {
        setState(() {
          _pageLayout = null;
          _pageWords = <String>{};
          _pageWordsReady = false;
          _alignedInputCache = null;
          _cachedAlignedLines = null;
        });
      }
      return;
    }

    if (_pageLayout?.pageNumber != pageNumber && mounted) {
      setState(() {
        _pageLayout = null;
        _pageWords = <String>{};
        _pageWordsReady = false;
        _alignedInputCache = null;
        _cachedAlignedLines = null;
      });
    }

    try {
      final layout = await MadinahPageLayoutService.getPageLayout(pageNumber);
      if (!mounted || request != _pageTextRequest) return;
      if (layout != null) {
        final words = _normaliseWords(
          '${layout.lines.expand((line) => line.words).join(' ')} بسم الله الرحمن الرحيم',
        );
        setState(() {
          _pageLayout = layout;
          _pageWords = words;
          _pageWordsReady = widget.enablePageWordValidation && words.isNotEmpty;
          _alignedInputCache = null;
          _cachedAlignedLines = null;
        });
        return;
      }

      final loader = widget.pageTextLoader ?? QuranTextService.getPageText;
      final pageText = await loader(pageNumber);
      if (!mounted || request != _pageTextRequest) return;
      final words = _normaliseWords(pageText);
      setState(() {
        _pageLayout = null;
        _pageWords = words;
        // Fail open when the page text is unavailable: never mark all input
        // red merely because the network/cache could not provide the page.
        _pageWordsReady = widget.enablePageWordValidation && words.isNotEmpty;
        _alignedInputCache = null;
        _cachedAlignedLines = null;
      });
    } catch (_) {
      if (!mounted || request != _pageTextRequest) return;
      setState(() {
        _pageLayout = null;
        _pageWords = <String>{};
        _pageWordsReady = false;
        _alignedInputCache = null;
        _cachedAlignedLines = null;
      });
    }
  }

  Set<String> _normaliseWords(String text) {
    return _normalisePracticeText(text)
        .split(RegExp(r'\s+'))
        .map((word) => word.trim())
        .where((word) => word.isNotEmpty)
        .toSet();
  }

  String _normalisePracticeText(String text) =>
      QuranMatcher.normalizeArabicText(
        text,
      ).replaceAll(RegExp(r'[\u0653-\u065F]'), '');

  bool _isInvalidWord(String word, {required bool isTrailingWord}) {
    if (!_pageWordsReady) return false;
    final normalized = _normalisePracticeText(word).trim();
    if (normalized.isEmpty || _pageWords.contains(normalized)) return false;

    // Keep a still-growing final word neutral while it remains a possible
    // prefix of a word on this page. This prevents false red flashes while
    // the user is typing or while speech recognition is producing a partial
    // result.
    if (isTrailingWord &&
        _pageWords.any((pageWord) => pageWord.startsWith(normalized))) {
      return false;
    }
    return true;
  }

  TextSpan _buildValidatedTextSpan(String text, TextStyle style) {
    final spans = <TextSpan>[];
    final wordPattern = RegExp(r'[\u0600-\u06FF]+');
    var cursor = 0;
    for (final match in wordPattern.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final word = match.group(0)!;
      final isTrailingWord = match.end == text.length;
      spans.add(
        TextSpan(
          text: word,
          style: _isInvalidWord(word, isTrailingWord: isTrailingWord)
              ? style.copyWith(color: const Color(0xFFFF5D5D))
              : null,
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return TextSpan(style: style, children: spans);
  }

  int _matchDisjointAlias(
    String expected,
    List<String> spokenWords,
    int start,
  ) {
    final aliases =
        _MushafPracticeOverlayState._disjointLetterAliases[expected];
    if (aliases == null) return -1;
    for (final alias in aliases) {
      if (start + alias.length > spokenWords.length) continue;
      var matches = true;
      for (var offset = 0; offset < alias.length; offset++) {
        if (_normalisePracticeText(spokenWords[start + offset]).trim() !=
            _normalisePracticeText(alias[offset]).trim()) {
          matches = false;
          break;
        }
      }
      if (matches) return start + alias.length - 1;
    }
    return -1;
  }

  List<List<QuranPageSpeechMatch?>> _alignInputToPage(String text) {
    if (_alignedInputCache == text && _cachedAlignedLines != null) {
      return _cachedAlignedLines!;
    }
    final layout = _pageLayout!;
    final expectedByLine = layout.lines
        .map(_wordsInLayoutLine)
        .toList(growable: false);

    if (_inputMode == MushafPracticeInputMode.voice) {
      final aligned = QuranPageSpeechAligner.align(
        pageLines: expectedByLine,
        recognizedText: text,
        disjointLetterAliases:
            _MushafPracticeOverlayState._disjointLetterAliases,
      );
      _alignedInputCache = text;
      _cachedAlignedLines = aligned;
      return aligned;
    }

    final rendered = [
      for (final words in expectedByLine)
        List<QuranPageSpeechMatch?>.filled(words.length, null),
    ];
    final expected = <({int line, int word, String normalized, String text})>[];
    for (var lineIndex = 0; lineIndex < expectedByLine.length; lineIndex++) {
      for (
        var wordIndex = 0;
        wordIndex < expectedByLine[lineIndex].length;
        wordIndex++
      ) {
        expected.add((
          line: lineIndex,
          word: wordIndex,
          text: expectedByLine[lineIndex][wordIndex],
          normalized: _normalisePracticeText(
            expectedByLine[lineIndex][wordIndex],
          ).trim(),
        ));
      }
    }

    final spokenWords = [
      for (final match in RegExp(r'[\u0600-\u06FF]+').allMatches(text))
        if (_normalisePracticeText(match.group(0)!).isNotEmpty) match.group(0)!,
    ];
    var expectedCursor = 0;
    var hasPageAnchor = false;
    for (var inputIndex = 0; inputIndex < spokenWords.length; inputIndex++) {
      if (expected.isEmpty) break;
      final spoken = spokenWords[inputIndex];
      final normalized = _normalisePracticeText(spoken).trim();

      // Readers may begin partway down the page or skip a word. Find the
      // next exact page word instead of shifting every following word.
      // The first word may start anywhere on the page. Once anchored, keep
      // resynchronisation local so a common short word cannot jump the
      // overlay several lines ahead on a transcript hiccup.
      final searchEnd = hasPageAnchor
          ? math.min(expected.length, expectedCursor + 24)
          : expected.length;
      var matchedIndex = -1;
      var disjointLetterEnd = -1;
      for (var candidate = expectedCursor; candidate < searchEnd; candidate++) {
        final aliasEnd = _matchDisjointAlias(
          expected[candidate].normalized,
          spokenWords,
          inputIndex,
        );
        if (aliasEnd >= inputIndex) {
          matchedIndex = candidate;
          disjointLetterEnd = aliasEnd;
          break;
        }
      }

      if (matchedIndex < 0) {
        // Prefer the first exact occurrence in reading order. This keeps
        // repeated words anchored to their next appearance and avoids doing
        // edit-distance work for ordinary, correctly recognised words.
        for (
          var candidate = expectedCursor;
          candidate < searchEnd;
          candidate++
        ) {
          if (expected[candidate].normalized == normalized) {
            matchedIndex = candidate;
            break;
          }
        }
      }

      final matchedPageWord = matchedIndex >= 0;
      if (matchedIndex < 0) {
        if (expectedCursor >= expected.length) break;
        matchedIndex = expectedCursor;
      }

      final slot = expected[matchedIndex];
      final isDisjointAlias = disjointLetterEnd >= inputIndex;
      final isCorrect = isDisjointAlias || matchedPageWord;
      rendered[slot.line][slot.word] = QuranPageSpeechMatch(
        isCorrect ? slot.text : spoken,
        matchesPage: isCorrect,
      );
      if (isCorrect) {
        hasPageAnchor = true;
        expectedCursor = matchedIndex + 1;
      }
      if (isDisjointAlias) inputIndex = disjointLetterEnd;
    }
    _alignedInputCache = text;
    _cachedAlignedLines = rendered;
    return rendered;
  }

  double _measureLineWidth(
    String text,
    double fontSize, {
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    if (text.trim().isEmpty) return 0;
    final cacheKey = (
      fontSize: fontSize,
      scaledFontSize: textScaler.scale(fontSize),
      text: text,
    );
    final cachedWidth = _lineWidthCache[cacheKey];
    if (cachedWidth != null) return cachedWidth;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontFamily: 'Amiri',
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.rtl,
      textScaler: textScaler,
    )..layout();
    final width = painter.width;
    if (_lineWidthCache.length >= 512) {
      _lineWidthCache.remove(_lineWidthCache.keys.first);
    }
    _lineWidthCache[cacheKey] = width;
    return width;
  }

  String _canonicalLineText(MadinahPageLine line) => line.type == 'basmala'
      ? 'بسم الله الرحمن الرحيم'
      : line.isText
      ? line.text
      : '';

  double _canonicalLineExtent(
    MadinahPageLine line,
    double measuredWidth,
    double contentWidth,
  ) {
    if (!line.isText || measuredWidth <= 0) return measuredWidth;
    final currentLength = _canonicalLineLetterCount(line);
    final longestLength = _pageLayout == null
        ? currentLength
        : _pageLayout!.lines
              .where((candidate) => candidate.isText)
              .map(_canonicalLineLetterCount)
              .fold<int>(0, math.max);
    if (longestLength > 0 && currentLength >= longestLength * 0.52) {
      // Madinah mushaf lines are justified to the text block. The measured
      // fallback font is not the printed mushaf font, so its raw width is not
      // a reliable boundary on Android and mobile browsers.
      return contentWidth * 0.97;
    }
    return measuredWidth.clamp(contentWidth * 0.36, contentWidth);
  }

  Widget _buildJustifiedPageLines(
    String text,
    TextStyle style,
    _PracticeTextMetrics metrics,
  ) {
    final alignedLines = _alignInputToPage(text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var lineIndex = 0; lineIndex < alignedLines.length; lineIndex++)
          SizedBox(
            height: metrics.lineSpacing,
            child:
                alignedLines[lineIndex].isEmpty ||
                    alignedLines[lineIndex].every((word) => word == null)
                ? const SizedBox.expand()
                : Builder(
                    builder: (context) {
                      final layoutLine = _pageLayout!.lines[lineIndex];
                      final lineWords = _wordsInLayoutLine(layoutLine);
                      final canonicalWidth = _canonicalLineExtent(
                        layoutLine,
                        _measureLineWidth(
                          _canonicalLineText(layoutLine),
                          metrics.fontSize,
                          textScaler: metrics.textScaler,
                        ),
                        metrics.contentWidth,
                      );
                      final enteredWords = alignedLines[lineIndex]
                          .whereType<QuranPageSpeechMatch>()
                          .toList(growable: false);
                      final isCompleteLine =
                          enteredWords.length >= alignedLines[lineIndex].length;
                      final isBasmalah = layoutLine.type == 'basmala';
                      return Align(
                        alignment: isBasmalah || isCompleteLine
                            ? Alignment.center
                            : Alignment.centerRight,
                        child: SizedBox(
                          width: canonicalWidth,
                          height: metrics.lineSpacing,
                          child: Row(
                            textDirection: TextDirection.rtl,
                            mainAxisSize: MainAxisSize.max,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              for (
                                var wordIndex = 0;
                                wordIndex < alignedLines[lineIndex].length;
                                wordIndex++
                              )
                                SizedBox(
                                  width: _measureLineWidth(
                                    lineWords[wordIndex],
                                    metrics.fontSize,
                                    textScaler: metrics.textScaler,
                                  ),
                                  height: metrics.lineSpacing,
                                  child:
                                      alignedLines[lineIndex][wordIndex] == null
                                      ? const SizedBox.shrink()
                                      : _buildAlignedWord(
                                          alignedLines[lineIndex][wordIndex]!,
                                          style,
                                          textScaler: metrics.textScaler,
                                          isTrailingWord:
                                              wordIndex ==
                                              alignedLines[lineIndex]
                                                  .lastIndexWhere(
                                                    (word) => word != null,
                                                  ),
                                        ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
      ],
    );
  }

  Widget _buildAlignedWord(
    QuranPageSpeechMatch word,
    TextStyle style, {
    required TextScaler textScaler,
    required bool isTrailingWord,
  }) {
    final partialMatch =
        isTrailingWord &&
        _pageWords.any(
          (pageWord) => pageWord.startsWith(_normalisePracticeText(word.text)),
        );
    final color = word.matchesPage || !_pageWordsReady || partialMatch
        ? style.color
        : const Color(0xFFFF5D5D);
    return Text(
      word.text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.clip,
      textScaler: textScaler,
      style: style.copyWith(color: color),
    );
  }

  _PracticeTextMetrics _textMetrics(
    BuildContext context,
    Size pageSize, {
    String inputText = '',
  }) {
    final textScaler = MediaQuery.textScalerOf(context);
    final topPadding = pageSize.height * 0.012;
    final bottomPadding = pageSize.height * 0.02;
    final availableHeight = math.max(
      1.0,
      pageSize.height - topPadding - bottomPadding,
    );
    final lineCount = _pageLayout?.lines.length ?? _practiceLineCount;
    final lineBoxHeight = availableHeight / math.max(lineCount, 1);
    final preferredFontSize = (pageSize.width * 0.048)
        .clamp(14.0, 24.0)
        .toDouble();
    var fontSize = math.min(preferredFontSize, lineBoxHeight / 1.3);
    final contentWidth = math.max(
      1.0,
      pageSize.width - (pageSize.width * 0.075) - (pageSize.width * 0.07),
    );
    if (_pageLayout != null) {
      var scale = 1.0;
      for (
        var lineIndex = 0;
        lineIndex < _pageLayout!.lines.length;
        lineIndex++
      ) {
        final canonicalWidth = _measureLineWidth(
          _canonicalLineText(_pageLayout!.lines[lineIndex]),
          fontSize,
          textScaler: textScaler,
        );
        if (canonicalWidth > contentWidth && canonicalWidth > 0) {
          scale = math.min(scale, contentWidth / canonicalWidth * 0.97);
        }

        if (inputText.trim().isNotEmpty) {
          final aligned = _alignInputToPage(inputText)[lineIndex]
              .whereType<QuranPageSpeechMatch>()
              .map((word) => word.text)
              .join(' ');
          final enteredWidth = _measureLineWidth(
            aligned,
            fontSize,
            textScaler: textScaler,
          );
          if (enteredWidth > canonicalWidth && enteredWidth > 0) {
            scale = math.min(scale, canonicalWidth / enteredWidth * 0.97);
          }
        }
      }
      fontSize *= scale;
    }
    final scaledFontSize = textScaler.scale(fontSize);
    final lineHeight = lineBoxHeight / math.max(scaledFontSize, 1.0);
    final style = TextStyle(
      fontSize: fontSize,
      height: lineHeight,
      fontFamily: 'Amiri',
      fontWeight: FontWeight.w600,
    );
    final painter = TextPainter(
      text: TextSpan(text: 'ا', style: style),
      textDirection: TextDirection.rtl,
      textScaler: textScaler,
    )..layout();
    final lineMetrics = painter.computeLineMetrics();
    final firstLine = lineMetrics.isEmpty ? null : lineMetrics.first;
    final lineWidths = _pageLayout == null
        ? List<double>.filled(lineCount, contentWidth)
        : [
            for (final line in _pageLayout!.lines)
              _canonicalLineExtent(
                line,
                _measureLineWidth(
                  _canonicalLineText(line),
                  fontSize,
                  textScaler: textScaler,
                ),
                contentWidth,
              ),
          ];

    return _PracticeTextMetrics(
      lineCount: lineCount,
      fontSize: fontSize,
      lineHeight: lineHeight,
      lineSpacing: lineBoxHeight,
      baselineOffset: firstLine?.baseline ?? fontSize * 0.82,
      topPadding: topPadding,
      rightPadding: pageSize.width * 0.075,
      leftPadding: pageSize.width * 0.07,
      bottomPadding: bottomPadding,
      contentWidth: contentWidth,
      lineWidths: lineWidths,
      textScaler: textScaler,
    );
  }
}
