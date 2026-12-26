// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../mushaf_practice_overlay.dart';

/// Pen, eraser, keyboard and voice input.
extension _PracticeInput on _MushafPracticeOverlayState {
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
      AppNotice.show(
        context,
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
        AppNotice.show(
          context,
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
      AppNotice.show(
        context,
        const SnackBar(
          content: Text('حصلت مشكلة أثناء تشغيل المطابقة الصوتية.'),
        ),
      );
      debugPrint('MushafPracticeOverlay voice start failed: $error');
    }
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
}
