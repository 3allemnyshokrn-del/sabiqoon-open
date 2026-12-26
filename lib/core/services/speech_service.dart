import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import '../utils/quran_matcher.dart';
import '../utils/speech_browser_capabilities_stub.dart'
    if (dart.library.js_interop) '../utils/speech_browser_capabilities_web.dart'
    as browser_capabilities;

class SpeechRecognitionEvent {
  final String text;
  final bool isFinal;

  const SpeechRecognitionEvent({required this.text, required this.isFinal});
}

class SpeechService {
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isInitialized = false;

  /// Asks for the microphone. Tests pass a fake; the app uses permission_handler.
  SpeechService({Future<bool> Function()? requestMicPermission})
    : _requestMicPermission = requestMicPermission ?? _defaultMicPermission;

  final Future<bool> Function() _requestMicPermission;

  static Future<bool> _defaultMicPermission() async {
    final status = await Permission.microphone.request();
    return status == PermissionStatus.granted;
  }

  final ValueNotifier<bool> isListeningNotifier = ValueNotifier(false);
  final ValueNotifier<double> soundLevel = ValueNotifier(0.0);
  final ValueNotifier<String> recognizedTextNotifier = ValueNotifier('');
  /// Recent raw browser recognizer results for on-device troubleshooting.
  /// This stays in memory and is never sent to a server.
  final ValueNotifier<List<SpeechRecognitionEvent>> rawRecognitionEventsNotifier =
      ValueNotifier(const []);
  String _sessionAccumulatedWords = '';
  String _currentSegmentWords = '';
  bool _shouldBeListening = false;
  bool allowAutoRestart = false;
  bool _startPending = false;
  int _listenGeneration = 0;
  bool _partialResults = true;

  void _recordRawRecognitionEvent(String text, bool isFinal) {
    if (kDebugMode) {
      debugPrint('STT result: final=$isFinal characters=${text.length}');
    }
    final next = [
      ...rawRecognitionEventsNotifier.value,
      SpeechRecognitionEvent(text: text, isFinal: isFinal),
    ];
    if (next.length > 8) next.removeRange(0, next.length - 8);
    rawRecognitionEventsNotifier.value = List.unmodifiable(next);
  }

  List<String> _mergeTokens(String text) => [
    for (final match in RegExp(r'[\u0600-\u06FF]+').allMatches(text))
      QuranMatcher.normalizeArabicText(
        match.group(0)!,
      ).replaceAll(RegExp(r'[\u0653-\u065F]'), '').trim(),
  ].where((word) => word.isNotEmpty).toList(growable: false);

  Future<bool> init() async {
    if (_isInitialized) return true;
    if (!kIsWeb) {
      if (!await _requestMicPermission()) {
        debugPrint('Microphone permission denied.');
        return false;
      }
    }
    _isInitialized = await _speech.initialize(
      // Chrome on Android can aggregate separate browser recognition phrases
      // into duplicate text. Keep the plugin's default on other platforms.
      options: browser_capabilities.isAndroidChrome
          ? [stt.SpeechToText.webDoNotAggregate]
          : null,
      onError: _onPluginError,
      onStatus: _onPluginStatus,
    );
    // The plugin is shared. If another service initialized it first, initialize()
    // registers nothing, so this service must claim the callbacks itself.
    _claimPlatformCallbacks();
    return _isInitialized;
  }

  /// speech_to_text is one shared object, and its first initialize() keeps only
  /// the callbacks of the first SpeechService. Each service claims the callbacks
  /// before it starts a session, so a later service hears its own recognizer.
  void _claimPlatformCallbacks() {
    _speech.statusListener = _onPluginStatus;
    _speech.errorListener = _onPluginError;
  }

  void _onPluginError(Object error) {
    debugPrint('STT Error: $error');
  }

  Future<void> _onPluginStatus(String status) async {
    debugPrint('STT Status: $status');
    if (status == 'listening' && !_shouldBeListening) {
      // A browser can deliver a queued `listening` event after stop/cancel.
      // Do not resurrect the UI state, and abort the stale recognizer too.
      isListeningNotifier.value = false;
      _traceCall('stale listening status');
      if (_isInitialized) {
        await _speech.cancel();
      }
      return;
    }
    isListeningNotifier.value = (status == 'listening');

    // Auto-restart if Android stops the mic prematurely
    if (status == 'notListening' && _shouldBeListening) {
      final generation = _listenGeneration;
      if (_currentSegmentWords.trim().isNotEmpty) {
        _sessionAccumulatedWords = mergeSpeechStrings(
          _sessionAccumulatedWords,
          _currentSegmentWords,
        );
        _currentSegmentWords = '';
        recognizedTextNotifier.value = _sessionAccumulatedWords;
      }
      // Let the platform finish the ended session first. A listen that
      // follows a stop at once is rejected by Android (error_client).
      await Future.delayed(const Duration(milliseconds: 800));
      if (_shouldBeListening &&
          allowAutoRestart &&
          generation == _listenGeneration &&
          !_startPending) {
        _startPending = true;
        try {
          await _startListenInternal(generation);
        } finally {
          _startPending = false;
        }
      }
    }
  }

  String mergeSpeechStrings(String accumulated, String current) {
    final acc = accumulated.trim();
    final curr = current.trim();
    if (acc.isEmpty) return curr;
    if (curr.isEmpty) return acc;
    final wordsA = acc.split(RegExp(r'\s+'));
    final wordsC = curr.split(RegExp(r'\s+'));
    final normalizedA = _mergeTokens(acc);
    final normalizedC = _mergeTokens(curr);
    if (normalizedA.isNotEmpty && normalizedC.isNotEmpty) {
      if (_sameTokenSequence(normalizedA, normalizedC)) return acc;
      if (_startsWithTokens(normalizedC, normalizedA)) return curr;
      if (_endsWithTokens(normalizedA, normalizedC)) return acc;
    }

    int maxOverlap = wordsA.length < wordsC.length
        ? wordsA.length
        : wordsC.length;
    for (int k = maxOverlap; k > 0; k--) {
      bool match = true;
      for (int i = 0; i < k; i++) {
        if (!_sameMergeWord(wordsA[wordsA.length - k + i], wordsC[i])) {
          match = false;
          break;
        }
      }
      if (match) {
        final List<String> merged = List.from(wordsA);
        merged.addAll(wordsC.sublist(k));
        return merged.join(' ');
      }
    }

    return '$acc $curr';
  }

  bool _sameMergeWord(String left, String right) {
    final a = QuranMatcher.normalizeArabicText(
      left,
    ).replaceAll(RegExp(r'[\u0653-\u065F]'), '').trim();
    final b = QuranMatcher.normalizeArabicText(
      right,
    ).replaceAll(RegExp(r'[\u0653-\u065F]'), '').trim();
    return a.isNotEmpty && a == b;
  }

  bool _sameTokenSequence(List<String> left, List<String> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  bool _startsWithTokens(List<String> value, List<String> prefix) {
    if (prefix.length < 2 || prefix.length > value.length) return false;
    for (var index = 0; index < prefix.length; index++) {
      if (value[index] != prefix[index]) return false;
    }
    return true;
  }

  bool _endsWithTokens(List<String> value, List<String> suffix) {
    if (suffix.length < 2 || suffix.length > value.length) return false;
    final offset = value.length - suffix.length;
    for (var index = 0; index < suffix.length; index++) {
      if (value[offset + index] != suffix[index]) return false;
    }
    return true;
  }

  Future<void> startListening({
    bool partialResults = true,
    bool autoRestart = true,
  }) async {
    if (_startPending) return;
    _startPending = true;
    final generation = ++_listenGeneration;
    _traceCall('startListening gen=$generation');
    try {
      if (!_isInitialized) {
        final success = await init();
        if (!success || generation != _listenGeneration) return;
      }

      if (generation != _listenGeneration) return;
      if (_speech.isListening && _shouldBeListening) return;
      if (_speech.isListening) {
        await _speech.cancel();
        // Android rejects a listen that follows a cancel at once (error_client).
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (generation != _listenGeneration) return;
      }

      _shouldBeListening = true;
      allowAutoRestart = autoRestart;
      _partialResults = partialResults;
      _sessionAccumulatedWords = '';
      _currentSegmentWords = '';
      rawRecognitionEventsNotifier.value = const [];
      recognizedTextNotifier.value = '';

      await _startListenInternal(generation);
    } finally {
      _startPending = false;
    }
  }

  Future<void> _startListenInternal(int generation) async {
    if (generation != _listenGeneration || !_shouldBeListening) return;
    if (_speech.isListening) return;
    // Claim the callbacks first, so this session's events reach this service.
    _claimPlatformCallbacks();

    await _speech.listen(
      onResult: (result) {
        final rawWords = result.recognizedWords;
        _recordRawRecognitionEvent(rawWords, result.finalResult);
        final words = rawWords.trim();
        if (words.isEmpty) return;
        if (result.finalResult) {
          // A final result is already the complete current utterance. Commit
          // it once and clear the interim buffer so the following status event
          // cannot append it a second time.
          _sessionAccumulatedWords = mergeSpeechStrings(
            _sessionAccumulatedWords,
            words,
          );
          _currentSegmentWords = '';
          recognizedTextNotifier.value = _sessionAccumulatedWords;
        } else {
          // Interim results replace one another; they are not separate
          // phrases. Keep them visible without committing duplicates.
          _currentSegmentWords = words;
          recognizedTextNotifier.value = mergeSpeechStrings(
            _sessionAccumulatedWords,
            _currentSegmentWords,
          );
        }
      },
      onSoundLevelChange: (level) {
        soundLevel.value = level;
      },
      listenOptions: stt.SpeechListenOptions(
        localeId: 'ar-SA',
        cancelOnError: false,
        partialResults: _partialResults,
        listenMode: stt.ListenMode.dictation,
        listenFor: const Duration(minutes: 30),
        pauseFor: const Duration(minutes: 30),
      ),
    );

    // Web Speech starts asynchronously. If a close/stop happened while
    // listen() was waiting for the browser, abort the late start immediately.
    _traceCall('listen returned gen=$generation');
    if (generation != _listenGeneration || !_shouldBeListening) {
      _traceCall('tail cancel gen=$generation');
      await _speech.cancel();
    }
  }

  Future<String> stopListening() async {
    _traceCall('stopListening');
    ++_listenGeneration;
    _shouldBeListening = false;
    allowAutoRestart = false;
    isListeningNotifier.value = false;
    // The plugin's isListening flag can lag behind the platform session, so
    // always ask the platform to stop. Stopping an idle recognizer is harmless.
    if (_isInitialized) {
      await _speech.stop();
    }
    soundLevel.value = 0.0;

    String finalWords = mergeSpeechStrings(
      _sessionAccumulatedWords,
      _currentSegmentWords,
    );
    recognizedTextNotifier.value = finalWords;
    _sessionAccumulatedWords = '';
    _currentSegmentWords = '';
    return finalWords;
  }

  Future<void> cancelListening() async {
    _traceCall('cancelListening');
    ++_listenGeneration;
    _shouldBeListening = false;
    allowAutoRestart = false;
    isListeningNotifier.value = false;
    soundLevel.value = 0.0;
    // Always ask the platform to cancel, even when the plugin's isListening
    // flag reads false: that flag can be stale while a session is still open.
    if (_isInitialized) {
      await _speech.cancel();
    }
  }

  /// Debug-only trace of every call that starts, stops, or cancels the
  /// platform recognizer, with the calling frames. Release builds print nothing.
  void _traceCall(String what) {
    if (!kDebugMode) return;
    final frames = StackTrace.current
        .toString()
        .split('\n')
        .skip(1)
        .take(5)
        .map((line) => line.trim())
        .join(' | ');
    debugPrint(
      'STT call: $what gen=$_listenGeneration shouldBe=$_shouldBeListening '
      'pending=$_startPending platformListening=${_speech.isListening} '
      'from: $frames',
    );
  }

  String get currentWords => _currentSegmentWords;
  /// Whether the platform recognizer reports an open session (diagnostics only).
  bool get platformListening => _speech.isListening;
  bool get isListening => _shouldBeListening || _startPending;
}
