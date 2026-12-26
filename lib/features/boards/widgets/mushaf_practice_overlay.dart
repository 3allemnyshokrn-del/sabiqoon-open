import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/services/speech_service.dart';
import '../../../core/services/quran_text_service.dart';
import '../../../core/services/madinah_page_layout_service.dart';
import '../../../core/utils/quran_matcher.dart';
import '../../../core/utils/quran_page_speech_aligner.dart';
import '../../../core/ui/app_notice.dart';

/// The input method used by the visual memorisation layer.
enum MushafPracticeInputMode { none, pen, eraser, keyboard, voice }

typedef MushafPageTextLoader = Future<String> Function(int pageNumber);

const int _practiceLineCount = 15;
const double _practiceEraserRadius = 18;

class _PracticeTextMetrics {
  final int lineCount;
  final double fontSize;
  final double lineHeight;
  final double lineSpacing;
  final double baselineOffset;
  final double topPadding;
  final double rightPadding;
  final double leftPadding;
  final double bottomPadding;
  final double contentWidth;
  final List<double> lineWidths;
  final TextScaler textScaler;

  const _PracticeTextMetrics({
    required this.lineCount,
    required this.fontSize,
    required this.lineHeight,
    required this.lineSpacing,
    required this.baselineOffset,
    required this.topPadding,
    required this.rightPadding,
    required this.leftPadding,
    required this.bottomPadding,
    required this.contentWidth,
    required this.lineWidths,
    required this.textScaler,
  });

  TextStyle get style => TextStyle(
    color: const Color(0xFFFFC107),
    fontSize: fontSize,
    height: lineHeight,
    fontFamily: 'Amiri',
    fontWeight: FontWeight.w600,
    shadows: const [Shadow(color: Colors.black87, blurRadius: 3)],
  );
}

typedef _PracticeLineWidthKey = ({
  double fontSize,
  double scaledFontSize,
  String text,
});

class _PracticeRuledLinesPainter extends CustomPainter {
  final _PracticeTextMetrics metrics;

  const _PracticeRuledLinesPainter({required this.metrics});

  @override
  void paint(Canvas canvas, Size size) {
    final startX = metrics.leftPadding;
    final endX = size.width - metrics.rightPadding;
    final firstY = metrics.topPadding + metrics.baselineOffset;
    if (endX <= startX || metrics.lineSpacing <= 0) return;

    final paint = Paint()
      ..color = const Color(0xFFF4E7B8).withValues(alpha: 0.22)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;

    for (var index = 0; index < metrics.lineCount; index++) {
      final y = firstY + (index * metrics.lineSpacing);
      final width = index < metrics.lineWidths.length
          ? metrics.lineWidths[index]
          : endX - startX;
      if (width <= 0) continue;
      final lineStartX = (size.width - width) / 2;
      canvas.drawLine(
        Offset(lineStartX, y),
        Offset(lineStartX + width, y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PracticeRuledLinesPainter oldDelegate) =>
      oldDelegate.metrics.lineCount != metrics.lineCount ||
      oldDelegate.metrics.fontSize != metrics.fontSize ||
      oldDelegate.metrics.lineSpacing != metrics.lineSpacing ||
      oldDelegate.metrics.baselineOffset != metrics.baselineOffset ||
      oldDelegate.metrics.topPadding != metrics.topPadding ||
      oldDelegate.metrics.rightPadding != metrics.rightPadding ||
      oldDelegate.metrics.leftPadding != metrics.leftPadding ||
      oldDelegate.metrics.bottomPadding != metrics.bottomPadding ||
      oldDelegate.metrics.lineWidths != metrics.lineWidths;
}

/// A non-destructive practice layer rendered above the Mushaf page.
///
/// The mask and all rendered annotations are pointer-transparent. While the
/// layer controls are open, the layer owns the page pointer stream so the
/// existing page tracker and InteractiveViewer cannot move the Mushaf behind
/// the controls.
class MushafPracticeOverlay extends StatefulWidget {
  static const double compactToolbarHeight = 34.0;

  final ValueChanged<bool>? onCaptureChanged;
  final double toolbarHeight;
  final double pageTopInset;
  final double? openButtonCenterOffsetFromPageCenter;
  final bool showOpenButton;
  final int? pageNumber;
  final bool enablePageWordValidation;
  final MushafPageTextLoader? pageTextLoader;
  final SpeechService? speechService;

  const MushafPracticeOverlay({
    super.key,
    this.onCaptureChanged,
    this.toolbarHeight = compactToolbarHeight,
    this.pageTopInset = compactToolbarHeight,
    this.openButtonCenterOffsetFromPageCenter,
    this.showOpenButton = true,
    this.pageNumber,
    this.enablePageWordValidation = false,
    this.pageTextLoader,
    this.speechService,
  });

  @override
  State<MushafPracticeOverlay> createState() => _MushafPracticeOverlayState();
}

class _MushafPracticeOverlayState extends State<MushafPracticeOverlay> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _textFocusNode = FocusNode();
  final _PracticeStrokeController _strokeController =
      _PracticeStrokeController();

  MushafPracticeInputMode _inputMode = MushafPracticeInputMode.none;
  bool _panelOpen = false;
  bool _maskEnabled = false;
  bool _ruledLinesEnabled = false;
  MadinahPageLayout? _pageLayout;
  Set<String> _pageWords = <String>{};
  bool _pageWordsReady = false;
  String? _alignedInputCache;
  List<List<QuranPageSpeechMatch?>>? _cachedAlignedLines;
  int _pageTextRequest = 0;
  double _maskOpacity = 0.92;
  int? _activePointer;
  Offset? _lastEraserPosition;
  bool _isVoiceListening = false;
  bool _showSpeechDiagnostics = false;
  int _voiceOperation = 0;
  SpeechService? _listeningSpeechService;
  final Map<_PracticeLineWidthKey, double> _lineWidthCache =
      <_PracticeLineWidthKey, double>{};

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onTextChanged);
    _loadPageWords();
  }

  @override
  void didUpdateWidget(covariant MushafPracticeOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageNumber != widget.pageNumber ||
        oldWidget.enablePageWordValidation != widget.enablePageWordValidation ||
        oldWidget.pageTextLoader != widget.pageTextLoader) {
      _loadPageWords();
    }
  }

  @override
  void dispose() {
    _textController.removeListener(_onTextChanged);
    final speechService = _listeningSpeechService;
    if (speechService != null) {
      speechService.recognizedTextNotifier.removeListener(
        _onVoiceTranscriptChanged,
      );
      speechService.isListeningNotifier.removeListener(
        _onVoiceListeningChanged,
      );
      speechService.cancelListening();
      _listeningSpeechService = null;
    }
    _removeKeyboardInputEntry();
    _textController.dispose();
    _textFocusNode.dispose();
    _strokeController.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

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

  List<String> _wordsInLayoutLine(MadinahPageLine line) {
    final source = line.type == 'basmala'
        ? 'بسم الله الرحمن الرحيم'
        : line.isText
        ? (line.words.isEmpty ? line.text : line.words.join(' '))
        : '';
    return [
      for (final match in RegExp(r'[\u0600-\u06FF]+').allMatches(source))
        if (_normalisePracticeText(match.group(0)!).isNotEmpty) match.group(0)!,
    ];
  }

  static const Map<String, List<List<String>>> _disjointLetterAliases = {
    'الم': [
      ['الف', 'لام', 'ميم'],
      ['ألف', 'لام', 'ميم'],
    ],
    'المص': [
      ['الف', 'لام', 'ميم', 'صاد'],
    ],
    'الر': [
      ['الف', 'لام', 'راء'],
      ['الف', 'لام', 'را'],
    ],
    'المر': [
      ['الف', 'لام', 'ميم', 'راء'],
      ['الف', 'لام', 'ميم', 'را'],
    ],
    'كهيعص': [
      ['كاف', 'هاء', 'ياء', 'عين', 'صاد'],
      ['كاف', 'ها', 'يا', 'عين', 'صاد'],
    ],
    'طه': [
      ['طاء', 'هاء'],
      ['طا', 'ها'],
    ],
    'طسم': [
      ['طاء', 'سين', 'ميم'],
      ['طا', 'سين', 'ميم'],
    ],
    'طس': [
      ['طاء', 'سين'],
      ['طا', 'سين'],
    ],
    'يس': [
      ['ياء', 'سين'],
      ['يا', 'سين'],
    ],
    'حم': [
      ['حاء', 'ميم'],
      ['حا', 'ميم'],
    ],
    'عسق': [
      ['عين', 'سين', 'قاف'],
    ],
    'ص': [
      ['صاد'],
    ],
    'ق': [
      ['قاف'],
    ],
    'ن': [
      ['نون'],
    ],
  };

  int _matchDisjointAlias(
    String expected,
    List<String> spokenWords,
    int start,
  ) {
    final aliases = _disjointLetterAliases[expected];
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
        disjointLetterAliases: _disjointLetterAliases,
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

  int _canonicalLineLetterCount(MadinahPageLine line) => _normalisePracticeText(
    _canonicalLineText(line),
  ).replaceAll(RegExp(r'\s+'), '').runes.length;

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

  Future<void> _setInputMode(MushafPracticeInputMode mode) async {
    if (_inputMode == mode) {
      if (mode == MushafPracticeInputMode.keyboard) {
        _removeKeyboardInputEntry();
        _textFocusNode.unfocus();
      }
      if (mode == MushafPracticeInputMode.voice) {
        await _stopVoiceInput();
      }
      if (!mounted) return;
      setState(() {
        _inputMode = MushafPracticeInputMode.none;
        _alignedInputCache = null;
        _cachedAlignedLines = null;
      });
      return;
    }

    if (mode == MushafPracticeInputMode.voice &&
        (!widget.enablePageWordValidation ||
            _pageLayout == null ||
            widget.speechService == null)) {
      AppNotice.show(context,
        const SnackBar(
          content: Text('المطابقة الصوتية غير متاحة للصفحة دي حالياً.'),
        ),
      );
      return;
    }

    if (_inputMode == MushafPracticeInputMode.voice) {
      await _stopVoiceInput();
    }
    if (mode != MushafPracticeInputMode.keyboard) {
      _removeKeyboardInputEntry();
      _textFocusNode.unfocus();
    }
    if (!mounted) return;
    setState(() {
      _inputMode = mode;
      _alignedInputCache = null;
      _cachedAlignedLines = null;
    });
    if (mode == MushafPracticeInputMode.keyboard) {
      _ensureKeyboardInputEntry();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _inputMode == MushafPracticeInputMode.keyboard) {
          _textFocusNode.requestFocus();
        }
      });
    } else if (mode == MushafPracticeInputMode.voice) {
      await _startVoiceInput();
    }
  }

  Future<void> _startVoiceInput() async {
    final speechService = widget.speechService;
    if (speechService == null) return;
    final operation = ++_voiceOperation;
    _alignedInputCache = null;
    _cachedAlignedLines = null;
    _textController.clear();

    try {
      // The same speech recognizer is used by the page reading tracker.
      // Finish any previous capture before starting the overlay session.
      if (speechService.isListening) {
        await speechService.stopListening();
      }
      final initialized = await speechService.init();
      if (!mounted ||
          operation != _voiceOperation ||
          _inputMode != MushafPracticeInputMode.voice) {
        return;
      }
      if (!initialized) {
        setState(() => _inputMode = MushafPracticeInputMode.none);
        AppNotice.show(context,
          const SnackBar(
            content: Text('تعذر تشغيل المايك. راجع إذن المايك وإعداد الصوت.'),
          ),
        );
        return;
      }

      _listeningSpeechService = speechService;
      speechService.recognizedTextNotifier.addListener(
        _onVoiceTranscriptChanged,
      );
      speechService.isListeningNotifier.addListener(_onVoiceListeningChanged);
      setState(() {
        _isVoiceListening = speechService.isListeningNotifier.value;
      });
      await speechService.startListening(partialResults: true);
    } catch (error) {
      if (!mounted || operation != _voiceOperation) return;
      _detachVoiceListeners(speechService);
      speechService.cancelListening();
      setState(() {
        _isVoiceListening = false;
        _inputMode = MushafPracticeInputMode.none;
      });
      AppNotice.show(context,
        const SnackBar(
          content: Text('حصلت مشكلة أثناء تشغيل المطابقة الصوتية.'),
        ),
      );
      debugPrint('MushafPracticeOverlay voice start failed: $error');
    }
  }

  void _onVoiceTranscriptChanged() {
    if (_inputMode != MushafPracticeInputMode.voice) return;
    final transcript =
        _listeningSpeechService?.recognizedTextNotifier.value ?? '';
    if (transcript == _textController.text) return;
    _textController.value = TextEditingValue(
      text: transcript,
      selection: TextSelection.collapsed(offset: transcript.length),
    );
  }

  void _onVoiceListeningChanged() {
    if (!mounted) return;
    final isListening =
        _listeningSpeechService?.isListeningNotifier.value ?? false;
    if (_isVoiceListening == isListening) return;
    setState(() => _isVoiceListening = isListening);
  }

  void _detachVoiceListeners(SpeechService speechService) {
    speechService.recognizedTextNotifier.removeListener(
      _onVoiceTranscriptChanged,
    );
    speechService.isListeningNotifier.removeListener(_onVoiceListeningChanged);
    if (identical(_listeningSpeechService, speechService)) {
      _listeningSpeechService = null;
    }
  }

  Future<void> _stopVoiceInput({bool keepFinalText = true}) async {
    ++_voiceOperation;
    final speechService = _listeningSpeechService ?? widget.speechService;
    if (speechService == null) return;
    _detachVoiceListeners(speechService);
    final finalText = await speechService.stopListening();
    if (mounted && _isVoiceListening) {
      setState(() => _isVoiceListening = false);
    }
    if (!keepFinalText || !mounted || finalText.trim().isEmpty) return;
    _textController.value = TextEditingValue(
      text: finalText,
      selection: TextSelection.collapsed(offset: finalText.length),
    );
  }

  void _setCapture(bool capture) {
    widget.onCaptureChanged?.call(capture);
  }

  void _openPanel() {
    _setCapture(true);
    setState(() => _panelOpen = true);
  }

  OverlayEntry? _keyboardInputEntry;

  void _ensureKeyboardInputEntry() {
    if (_keyboardInputEntry != null || !mounted) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final entry = OverlayEntry(
      builder: (context) {
        return Positioned(
          left: 0,
          top: 0,
          width: 180,
          height: 38,
          child: Opacity(
            opacity: 0.0,
            child: Material(
              type: MaterialType.transparency,
              child: TextField(
                controller: _textController,
                focusNode: _textFocusNode,
                autofocus: true,
                showCursor: false,
                enableInteractiveSelection: false,
                maxLines: 1,
                keyboardType: TextInputType.text,
                textDirection: TextDirection.rtl,
                decoration: const InputDecoration.collapsed(hintText: null),
              ),
            ),
          ),
        );
      },
    );
    _keyboardInputEntry = entry;
    overlay.insert(entry);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(_keyboardInputEntry, entry)) {
        _textFocusNode.requestFocus();
        Future<void>.delayed(const Duration(milliseconds: 120), () {
          if (mounted && identical(_keyboardInputEntry, entry)) {
            _textFocusNode.requestFocus();
          }
        });
      }
    });
  }

  void _removeKeyboardInputEntry() {
    final entry = _keyboardInputEntry;
    _keyboardInputEntry = null;
    if (entry != null) entry.remove();
  }

  Future<void> _clearAnnotations() async {
    final restartVoice = _inputMode == MushafPracticeInputMode.voice;
    if (restartVoice) {
      await _stopVoiceInput(keepFinalText: false);
    }
    if (!mounted) return;
    setState(() {
      _strokeController.clear();
      _textController.clear();
    });
    if (restartVoice && _inputMode == MushafPracticeInputMode.voice) {
      await _startVoiceInput();
    }
  }

  Future<void> _closePanel() async {
    if (_inputMode == MushafPracticeInputMode.voice) {
      await _stopVoiceInput();
    }
    _removeKeyboardInputEntry();
    _textFocusNode.unfocus();
    _setCapture(false);
    if (mounted) {
      setState(() {
        _panelOpen = false;
        _inputMode = MushafPracticeInputMode.none;
      });
    }
  }

  _PracticeStrokePoint _normalise(
    Offset position,
    Size size, {
    double pressure = 1.0,
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) {
    if (size.width <= 0 || size.height <= 0) {
      return const _PracticeStrokePoint(position: Offset.zero);
    }
    final effectivePressure = kind == PointerDeviceKind.stylus
        ? pressure.clamp(0.25, 1.0)
        : 1.0;
    return _PracticeStrokePoint(
      position: Offset(
        (position.dx / size.width).clamp(0.0, 1.0),
        (position.dy / size.height).clamp(0.0, 1.0),
      ),
      pressure: effectivePressure,
      kind: kind,
    );
  }

  void _startStroke(
    Offset position,
    Size size, {
    double pressure = 1.0,
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) {
    if (_inputMode != MushafPracticeInputMode.pen) return;
    _strokeController.startStroke(
      _normalise(position, size, pressure: pressure, kind: kind),
    );
  }

  void _updateStroke(
    Offset position,
    Size size, {
    double pressure = 1.0,
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) {
    if (_inputMode != MushafPracticeInputMode.pen) return;
    _strokeController.addPoint(
      _normalise(position, size, pressure: pressure, kind: kind),
    );
  }

  void _finishStroke({bool cancel = false}) {
    _activePointer = null;
    _lastEraserPosition = null;
    if (_inputMode == MushafPracticeInputMode.eraser) {
      _strokeController.cancelStroke();
      return;
    }
    if (_inputMode != MushafPracticeInputMode.pen || cancel) {
      _strokeController.cancelStroke();
      return;
    }
    _strokeController.finishStroke();
  }

  void _handlePointerDown(PointerDownEvent event, Size pageSize) {
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    if (_inputMode == MushafPracticeInputMode.eraser) {
      _eraseAt(event.localPosition, pageSize);
      return;
    }
    _startStroke(
      event.localPosition,
      pageSize,
      pressure: event.pressure,
      kind: event.kind,
    );
  }

  void _handlePointerMove(PointerMoveEvent event, Size pageSize) {
    if (_activePointer != event.pointer) return;
    if (_inputMode == MushafPracticeInputMode.eraser) {
      _eraseAt(event.localPosition, pageSize);
      return;
    }
    _updateStroke(
      event.localPosition,
      pageSize,
      pressure: event.pressure,
      kind: event.kind,
    );
  }

  void _eraseAt(Offset localPosition, Size pageSize) {
    final normalized = _normalise(localPosition, pageSize).position;
    final previous = _lastEraserPosition ?? normalized;
    _strokeController.eraseAlong(
      from: previous,
      to: normalized,
      pageSize: pageSize,
      radius: _practiceEraserRadius,
    );
    _lastEraserPosition = normalized;
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (_activePointer != event.pointer) return;
    _finishStroke();
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (_activePointer != event.pointer) return;
    _finishStroke(cancel: true);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final rootSize = constraints.biggest;
        final pageSize = Size(
          rootSize.width,
          math.max(0.0, rootSize.height - widget.pageTopInset),
        );
        final pageMetrics = _textMetrics(
          context,
          pageSize,
          inputText: _visibleText,
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (_panelOpen)
              Positioned(
                top: widget.pageTopInset,
                left: 0,
                right: 0,
                bottom: 0,
                child: Stack(
                  children: [
                    if (_maskEnabled)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: _maskOpacity),
                          ),
                        ),
                      ),
                    if (_maskEnabled && _ruledLinesEnabled)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _PracticeRuledLinesPainter(
                              metrics: pageMetrics,
                            ),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _textController,
                          builder: (context, _, child) {
                            final text = _visibleText;
                            if (text.isEmpty) return const SizedBox.shrink();
                            // Recalculate after every keyboard/dictation update.
                            // The outer LayoutBuilder does not rebuild when only
                            // the editing controller changes.
                            final textMetrics = _textMetrics(
                              context,
                              pageSize,
                              inputText: text,
                            );

                            return Align(
                              alignment: Alignment.topRight,
                              child: Padding(
                                padding: EdgeInsets.only(
                                  top: textMetrics.topPadding,
                                  right: textMetrics.rightPadding,
                                  left: textMetrics.leftPadding,
                                ),
                                child: SizedBox(
                                  width: math.max(
                                    0.0,
                                    pageSize.width -
                                        textMetrics.leftPadding -
                                        textMetrics.rightPadding,
                                  ),
                                  child: _pageLayout == null
                                      ? Text.rich(
                                          _buildValidatedTextSpan(
                                            text,
                                            textMetrics.style,
                                          ),
                                          textDirection: TextDirection.rtl,
                                          textAlign: TextAlign.justify,
                                          maxLines: textMetrics.lineCount,
                                          overflow: TextOverflow.clip,
                                          textScaler: textMetrics.textScaler,
                                        )
                                      : _buildJustifiedPageLines(
                                          text,
                                          textMetrics.style,
                                          textMetrics,
                                        ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring:
                            _inputMode != MushafPracticeInputMode.pen &&
                            _inputMode != MushafPracticeInputMode.eraser,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _PracticeStrokePainter(
                                    controller: _strokeController,
                                    completedStrokesOnly: true,
                                  ),
                                ),
                              ),
                            ),
                            Positioned.fill(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _PracticeStrokePainter(
                                    controller: _strokeController,
                                    completedStrokesOnly: false,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_inputMode == MushafPracticeInputMode.pen ||
                        _inputMode == MushafPracticeInputMode.eraser)
                      Positioned.fill(
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: (event) =>
                              _handlePointerDown(event, pageSize),
                          onPointerMove: (event) =>
                              _handlePointerMove(event, pageSize),
                          onPointerUp: _handlePointerUp,
                          onPointerCancel: _handlePointerCancel,
                          child: const SizedBox.expand(),
                        ),
                      ),
                  ],
                ),
              ),
            if (_panelOpen && _maskEnabled)
              Positioned(
                right: math.max(8.0, pageSize.width * 0.02),
                bottom: math.max(8.0, pageSize.height * 0.02),
                child: _buildRuledLinesButton(),
              ),
            if (_panelOpen && _showSpeechDiagnostics)
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                height: math.min(240.0, pageSize.height * 0.34),
                child: _buildSpeechDiagnostics(),
              ),
            if (_panelOpen)
              Positioned(
                top: 0,
                left: 4,
                right: 34,
                height: widget.toolbarHeight,
                child: _buildPanel(context),
              )
            else if (widget.showOpenButton)
              Positioned(
                top: widget.pageTopInset,
                left: widget.openButtonCenterOffsetFromPageCenter == null
                    ? 8
                    : (pageSize.width / 2 +
                              widget.openButtonCenterOffsetFromPageCenter! -
                              12)
                          .clamp(0.0, math.max(0.0, pageSize.width - 24)),
                width: 24,
                height: 24,
                child: _buildOpenButton(),
              ),
          ],
        );
      },
    );
  }

  Widget _buildRuledLinesButton() {
    final label = _ruledLinesEnabled ? 'إخفاء التسطير' : 'إظهار التسطير';
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: const Color(0xFF0A0F11).withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () =>
                setState(() => _ruledLinesEnabled = !_ruledLinesEnabled),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.format_align_justify,
                    size: 15,
                    color: _ruledLinesEnabled
                        ? Colors.tealAccent
                        : Colors.white70,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _ruledLinesEnabled ? 'التسطير' : 'سطور',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSpeechDiagnostics() {
    final speechService = widget.speechService;
    if (speechService == null) return const SizedBox.shrink();

    final acceptedWords = _pageLayout == null || _visibleText.isEmpty
        ? const <String>[]
        : _alignInputToPage(_visibleText)
              .expand((line) => line)
              .whereType<QuranPageSpeechMatch>()
              .map((match) => match.text)
              .toList(growable: false);

    Widget section(String title, String value) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              textDirection: TextDirection.rtl,
              style: const TextStyle(
                color: Colors.tealAccent,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            SelectableText(
              value.isEmpty ? 'لا يوجد نص حتى الآن' : value,
              textDirection: TextDirection.rtl,
              maxLines: 4,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ],
        ),
      );
    }

    return Material(
      color: const Color(0xF20A0F11),
      borderRadius: BorderRadius.circular(12),
      elevation: 14,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 10, end: 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'تشخيص الصوت — النتائج محلية على الجهاز',
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.close,
                    color: Colors.white70,
                    size: 18,
                  ),
                  tooltip: 'إغلاق التشخيص',
                  onPressed: () =>
                      setState(() => _showSpeechDiagnostics = false),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Colors.white24),
          Expanded(
            child: ValueListenableBuilder<List<SpeechRecognitionEvent>>(
              valueListenable: speechService.rawRecognitionEventsNotifier,
              builder: (context, events, _) {
                return ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  children: [
                    if (events.isEmpty)
                      section('النص الخام من المتصفح', 'مستني نتيجة من المايك')
                    else ...[
                      for (final event in events.reversed.take(4))
                        section(
                          event.isFinal
                              ? 'خام من المتصفح • نهائي'
                              : 'خام من المتصفح • مؤقت',
                          event.text.trim(),
                        ),
                    ],
                    section('النص الموحّد داخل التطبيق', _visibleText),
                    section(
                      'المثبت على الصفحة (${acceptedWords.length} كلمة)',
                      acceptedWords.join(' '),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOpenButton() {
    return Material(
      color: const Color(0xFF0A0F11).withValues(alpha: 0.82),
      shape: const CircleBorder(),
      child: SizedBox(
        width: 24,
        height: 24,
        child: Semantics(
          label: 'أدوات التدريب البصري',
          button: true,
          child: IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            iconSize: 14,
            icon: const Icon(Icons.layers_rounded, color: Colors.tealAccent),
            tooltip: null,
            onPressed: _openPanel,
          ),
        ),
      ),
    );
  }

  Widget _buildPanel(BuildContext context) {
    return Material(
      color: const Color(0xFF0A0F11).withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(12),
      elevation: 12,
      child: SizedBox(
        height: widget.toolbarHeight,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: TextDirection.rtl,
            children: [
              _compactToolButton(
                icon: Icons.visibility_off,
                label: 'إخفاء',
                selected: _maskEnabled,
                onPressed: () => setState(() => _maskEnabled = !_maskEnabled),
              ),
              _compactToolButton(
                icon: Icons.edit,
                label: 'قلم',
                selected: _inputMode == MushafPracticeInputMode.pen,
                onPressed: () => _setInputMode(MushafPracticeInputMode.pen),
              ),
              _compactToolButton(
                icon: Icons.cleaning_services_outlined,
                label: 'ممحاة',
                selected: _inputMode == MushafPracticeInputMode.eraser,
                onPressed: () => _setInputMode(MushafPracticeInputMode.eraser),
              ),
              _compactToolButton(
                icon: Icons.keyboard,
                label: 'لوحة',
                selected: _inputMode == MushafPracticeInputMode.keyboard,
                onPressed: () =>
                    _setInputMode(MushafPracticeInputMode.keyboard),
              ),
              if (widget.enablePageWordValidation &&
                  _pageLayout != null &&
                  widget.speechService != null)
                _compactToolButton(
                  icon: _isVoiceListening ? Icons.mic : Icons.mic_none,
                  label: _isVoiceListening ? 'بيسمع' : 'صوت',
                  selected: _inputMode == MushafPracticeInputMode.voice,
                  onPressed: () => _setInputMode(MushafPracticeInputMode.voice),
                ),
              if (widget.enablePageWordValidation &&
                  _pageLayout != null &&
                  widget.speechService != null)
                _compactToolButton(
                  icon: Icons.analytics_outlined,
                  label: 'تشخيص',
                  selected: _showSpeechDiagnostics,
                  onPressed: () => setState(
                    () => _showSpeechDiagnostics = !_showSpeechDiagnostics,
                  ),
                ),
              if (_maskEnabled)
                SizedBox(
                  width: 92,
                  height: widget.toolbarHeight,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 8,
                      ),
                    ),
                    child: Slider(
                      value: _maskOpacity,
                      min: 0.15,
                      max: 1.0,
                      divisions: 17,
                      activeColor: Colors.tealAccent,
                      label: '${(_maskOpacity * 100).round()}%',
                      onChanged: (value) =>
                          setState(() => _maskOpacity = value),
                    ),
                  ),
                ),
              Semantics(
                button: true,
                label: 'مسح الكتابة',
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.orangeAccent,
                    size: 19,
                  ),
                  onPressed: _clearAnnotations,
                ),
              ),
              Semantics(
                button: true,
                label: 'إغلاق الأدوات',
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.close,
                    color: Colors.white70,
                    size: 19,
                  ),
                  onPressed: _closePanel,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _compactToolButton({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: 42,
      height: widget.toolbarHeight,
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onPressed,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                color: selected ? Colors.tealAccent : Colors.white70,
                size: 16,
              ),
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.tealAccent : Colors.white70,
                  fontSize: 8,
                  height: 1.0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PracticeStrokePoint {
  final Offset position;
  final double pressure;
  final PointerDeviceKind kind;

  const _PracticeStrokePoint({
    required this.position,
    this.pressure = 1.0,
    this.kind = PointerDeviceKind.mouse,
  });
}

/// Keeps pointer updates local to the ink canvas.
///
/// The parent overlay must not rebuild for every pointer move: it also owns
/// the Mushaf text, mask, ruled lines, and toolbar. The painter listens to
/// this controller directly and repaints only its RepaintBoundary.
class _PracticeStrokeController extends ChangeNotifier {
  final List<List<_PracticeStrokePoint>> strokes =
      <List<_PracticeStrokePoint>>[];
  final List<_PracticeStrokePoint> activeStroke = <_PracticeStrokePoint>[];
  final ValueNotifier<int> completedStrokesRevision = ValueNotifier<int>(0);

  void startStroke(_PracticeStrokePoint point) {
    activeStroke
      ..clear()
      ..add(point);
    notifyListeners();
  }

  void addPoint(_PracticeStrokePoint point) {
    if (activeStroke.isEmpty) return;
    final previous = activeStroke.last;
    final movedEnough =
        (point.position - previous.position).distanceSquared >= 0.00000025;
    final pressureChanged = (point.pressure - previous.pressure).abs() >= 0.04;
    if (!movedEnough && !pressureChanged) return;
    activeStroke.add(point);
    notifyListeners();
  }

  void finishStroke() {
    if (activeStroke.length > 1) {
      strokes.add(List<_PracticeStrokePoint>.unmodifiable(activeStroke));
      completedStrokesRevision.value++;
    }
    activeStroke.clear();
    notifyListeners();
  }

  void cancelStroke() {
    activeStroke.clear();
    notifyListeners();
  }

  void eraseAlong({
    required Offset from,
    required Offset to,
    required Size pageSize,
    required double radius,
  }) {
    if (strokes.isEmpty || pageSize.isEmpty) return;

    // The visible nib is a few logical pixels wide, so include its half-width
    // in the eraser hit area to avoid leaving a thin edge behind.
    final effectiveRadius = radius + 2.5;
    final radiusSquared = effectiveRadius * effectiveRadius;
    final eraserStart = Offset(
      from.dx * pageSize.width,
      from.dy * pageSize.height,
    );
    final eraserEnd = Offset(to.dx * pageSize.width, to.dy * pageSize.height);
    final updatedStrokes = <List<_PracticeStrokePoint>>[];
    var changed = false;

    for (final stroke in strokes) {
      if (stroke.length == 1) {
        final point = _pointInPixels(stroke.first, pageSize);
        if (_distanceSquaredToSegment(point, eraserStart, eraserEnd) <=
            radiusSquared) {
          changed = true;
        } else {
          updatedStrokes.add(stroke);
        }
        continue;
      }

      final fragments = <List<_PracticeStrokePoint>>[];
      var fragment = <_PracticeStrokePoint>[];
      var strokeChanged = false;
      void finishFragment() {
        if (fragment.length > 1) {
          fragments.add(List<_PracticeStrokePoint>.unmodifiable(fragment));
        }
        fragment = <_PracticeStrokePoint>[];
      }

      for (var index = 0; index < stroke.length - 1; index++) {
        final start = stroke[index];
        final end = stroke[index + 1];
        final startInPixels = _pointInPixels(start, pageSize);
        final endInPixels = _pointInPixels(end, pageSize);
        final erased =
            _distanceSquaredBetweenSegments(
              startInPixels,
              endInPixels,
              eraserStart,
              eraserEnd,
            ) <=
            radiusSquared;

        if (erased) {
          changed = true;
          strokeChanged = true;
          if (fragment.isEmpty &&
              _distanceSquaredToSegment(startInPixels, eraserStart, eraserEnd) >
                  radiusSquared) {
            fragment.add(start);
          }
          finishFragment();
          if (_distanceSquaredToSegment(endInPixels, eraserStart, eraserEnd) >
              radiusSquared) {
            fragment.add(end);
          }
          continue;
        }

        if (fragment.isEmpty) {
          fragment.add(start);
        } else if (fragment.last.position != start.position) {
          fragment.add(start);
        }
        fragment.add(end);
      }

      finishFragment();
      if (strokeChanged) {
        updatedStrokes.addAll(fragments);
      } else {
        updatedStrokes.add(stroke);
      }
    }

    if (!changed) return;
    strokes
      ..clear()
      ..addAll(updatedStrokes);
    completedStrokesRevision.value++;
  }

  Offset _pointInPixels(_PracticeStrokePoint point, Size size) =>
      Offset(point.position.dx * size.width, point.position.dy * size.height);

  void clear() {
    if (strokes.isEmpty && activeStroke.isEmpty) return;
    final hadCompletedStrokes = strokes.isNotEmpty;
    strokes.clear();
    activeStroke.clear();
    if (hadCompletedStrokes) completedStrokesRevision.value++;
    notifyListeners();
  }

  @override
  void dispose() {
    completedStrokesRevision.dispose();
    super.dispose();
  }
}

double _distanceSquaredToSegment(Offset point, Offset start, Offset end) {
  final segment = end - start;
  final lengthSquared = segment.distanceSquared;
  if (lengthSquared == 0) return (point - start).distanceSquared;

  final projection =
      (((point - start).dx * segment.dx + (point - start).dy * segment.dy) /
              lengthSquared)
          .clamp(0.0, 1.0);
  final nearest = start + segment * projection;
  return (point - nearest).distanceSquared;
}

double _distanceSquaredBetweenSegments(
  Offset firstStart,
  Offset firstEnd,
  Offset secondStart,
  Offset secondEnd,
) {
  if (_segmentsIntersect(firstStart, firstEnd, secondStart, secondEnd)) {
    return 0;
  }
  return math.min(
    math.min(
      _distanceSquaredToSegment(firstStart, secondStart, secondEnd),
      _distanceSquaredToSegment(firstEnd, secondStart, secondEnd),
    ),
    math.min(
      _distanceSquaredToSegment(secondStart, firstStart, firstEnd),
      _distanceSquaredToSegment(secondEnd, firstStart, firstEnd),
    ),
  );
}

bool _segmentsIntersect(Offset a, Offset b, Offset c, Offset d) {
  const epsilon = 0.000001;
  double orientation(Offset p, Offset q, Offset r) =>
      (q.dx - p.dx) * (r.dy - p.dy) - (q.dy - p.dy) * (r.dx - p.dx);
  bool onSegment(Offset p, Offset q, Offset r) =>
      q.dx >= math.min(p.dx, r.dx) - epsilon &&
      q.dx <= math.max(p.dx, r.dx) + epsilon &&
      q.dy >= math.min(p.dy, r.dy) - epsilon &&
      q.dy <= math.max(p.dy, r.dy) + epsilon;

  final o1 = orientation(a, b, c);
  final o2 = orientation(a, b, d);
  final o3 = orientation(c, d, a);
  final o4 = orientation(c, d, b);
  if ((o1 > epsilon && o2 < -epsilon || o1 < -epsilon && o2 > epsilon) &&
      (o3 > epsilon && o4 < -epsilon || o3 < -epsilon && o4 > epsilon)) {
    return true;
  }
  return o1.abs() <= epsilon && onSegment(a, c, b) ||
      o2.abs() <= epsilon && onSegment(a, d, b) ||
      o3.abs() <= epsilon && onSegment(c, a, d) ||
      o4.abs() <= epsilon && onSegment(c, b, d);
}

class _PracticeStrokePainter extends CustomPainter {
  final _PracticeStrokeController controller;
  final bool completedStrokesOnly;

  _PracticeStrokePainter({
    required this.controller,
    required this.completedStrokesOnly,
  }) : super(
         repaint: completedStrokesOnly
             ? controller.completedStrokesRevision
             : controller,
       );

  // A fixed diagonal nib produces a broad-and-thin Arabic calligraphic stroke
  // without adding a smoothing delay. Pressure still changes its visual weight
  // when the platform exposes stylus pressure.
  static const double _nibAngle = -math.pi / 4;
  static final Offset _nibAxis = Offset(
    math.cos(_nibAngle),
    math.sin(_nibAngle),
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final paint = Paint()
      ..color = const Color(0xFFFFC107).withValues(alpha: 0.85)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    void drawStroke(List<_PracticeStrokePoint> stroke) {
      if (stroke.isEmpty) return;

      if (stroke.length == 1) {
        final point = stroke.first;
        final center = Offset(
          point.position.dx * size.width,
          point.position.dy * size.height,
        );
        final radius = 1.35 * point.pressure;
        canvas.drawOval(
          Rect.fromCenter(center: center, width: radius * 2.2, height: radius),
          paint..style = PaintingStyle.fill,
        );
        paint.style = PaintingStyle.stroke;
        return;
      }

      // Smooth touch/stylus input with quadratic midpoints, then apply the
      // same fixed chisel nib as mouse input. Drawing short segments keeps the
      // broad/thin contrast visible around Arabic curves without a laggy
      // outline-fill pass.
      final isTouchInput = stroke.any(
        (point) => point.kind != PointerDeviceKind.mouse,
      );
      final points = <_PracticeStrokePoint>[stroke.first];
      if (isTouchInput && stroke.length > 2) {
        for (var index = 1; index < stroke.length; index++) {
          final previous = stroke[index - 1];
          final current = stroke[index];
          final midpoint = Offset(
            (previous.position.dx + current.position.dx) / 2,
            (previous.position.dy + current.position.dy) / 2,
          );
          points.add(
            _PracticeStrokePoint(
              position: midpoint,
              pressure: (previous.pressure + current.pressure) / 2,
              kind: current.kind,
            ),
          );
        }
        points.add(stroke.last);
      } else {
        points.addAll(stroke.skip(1));
      }

      for (var index = 1; index < points.length; index++) {
        final previous = points[index - 1];
        final current = points[index];
        final start = Offset(
          previous.position.dx * size.width,
          previous.position.dy * size.height,
        );
        final end = Offset(
          current.position.dx * size.width,
          current.position.dy * size.height,
        );
        final delta = end - start;
        final length = delta.distance;
        if (length <= 0.01) continue;

        // The broad nib is fixed in screen space. Its projected width changes
        // with the direction of the stroke, which creates the chisel effect.
        final direction = delta / length;
        final broadness =
            (direction.dx * _nibAxis.dy - direction.dy * _nibAxis.dx).abs();
        final pressure = (previous.pressure + current.pressure) / 2;
        paint.strokeWidth = (1.8 + (3.8 * broadness)) * pressure;
        canvas.drawLine(start, end, paint);
      }
    }

    if (completedStrokesOnly) {
      for (final stroke in controller.strokes) {
        drawStroke(stroke);
      }
    } else {
      drawStroke(controller.activeStroke);
    }
  }

  @override
  bool shouldRepaint(covariant _PracticeStrokePainter oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.completedStrokesOnly != completedStrokesOnly;
}
