import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/services/speech_service.dart';
import '../../../core/services/quran_text_service.dart';
import '../../../core/services/madinah_page_layout_service.dart';
import '../../../core/utils/quran_matcher.dart';
import '../../../core/utils/quran_page_speech_aligner.dart';
import '../../../core/ui/app_notice.dart';

part 'mushaf_practice/practice_strokes.dart';
part 'mushaf_practice/practice_lines.dart';
part 'mushaf_practice/practice_text.dart';
part 'mushaf_practice/practice_input.dart';
part 'mushaf_practice/practice_panel.dart';

/// The input method used by the visual memorisation layer.
enum MushafPracticeInputMode { none, pen, eraser, keyboard, voice }

typedef MushafPageTextLoader = Future<String> Function(int pageNumber);

const int _practiceLineCount = 15;
const double _practiceEraserRadius = 18;

typedef _PracticeLineWidthKey = ({
  double fontSize,
  double scaledFontSize,
  String text,
});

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

  int _canonicalLineLetterCount(MadinahPageLine line) => _normalisePracticeText(
    _canonicalLineText(line),
  ).replaceAll(RegExp(r'\s+'), '').runes.length;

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

  OverlayEntry? _keyboardInputEntry;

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
}
