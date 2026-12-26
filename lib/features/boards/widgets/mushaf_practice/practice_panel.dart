// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../mushaf_practice_overlay.dart';

/// The practice panel and its buttons.
extension _PracticePanel on _MushafPracticeOverlayState {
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
