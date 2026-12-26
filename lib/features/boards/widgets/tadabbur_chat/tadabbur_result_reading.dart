// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../tadabbur_floating_button.dart';

/// Reads the answer aloud.
extension _TadabburResultReading on _TadabburResultSheetState {
  List<TadabburReadingVoice> get _voicesForLanguage => _availableVoices
      .where(
        (voice) => voice.language
            .toLowerCase()
            .replaceAll('_', '-')
            .startsWith(_contentLanguage == 'en' ? 'en' : 'ar'),
      )
      .toList(growable: false);

  Future<void> _saveReadingSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('tadabbur_reading_language', _contentLanguage);
    if (_readingVoiceName == null) {
      await prefs.remove('tadabbur_reading_voice');
    } else {
      await prefs.setString('tadabbur_reading_voice', _readingVoiceName!);
    }
  }

  Future<void> _changeReadingLanguage(String language) async {
    if (language != 'ar' && language != 'en') return;
    if (language == _contentLanguage) return;
    await _stopReading();
    if (!mounted) return;
    setState(() {
      _contentLanguage = language;
      _readingVoiceName = null;
    });
    await _saveReadingSettings();
  }

  Future<void> _speakResult() async {
    if (!(_latestGeneratedContent?.isAnswered ?? false)) return;
    final text = TadabburReadingService.extractExplanationText(_latestResult);
    if (text.isEmpty) return;
    if (mounted) {
      setState(() {
        _readingActive = true;
        _readingPaused = false;
      });
    }
    await _readingService.speak(
      text,
      language: _contentLanguage,
      rate: _readingRate,
      voiceName: _readingVoiceName,
      onStarted: () {
        if (mounted) setState(() => _readingActive = true);
      },
      onFinished: () {
        if (mounted) {
          setState(() {
            _readingActive = false;
            _readingPaused = false;
          });
        }
      },
      onError: (error) {
        if (mounted) {
          setState(() {
            _readingActive = false;
            _readingPaused = false;
          });
          AppNotice.show(
            context,
            SnackBar(content: Text('تعذر تشغيل الصوت: $error')),
          );
        }
      },
    );
  }

  Future<void> _pauseReading() async {
    await _readingService.pause();
    if (mounted) setState(() => _readingPaused = true);
  }

  Future<void> _resumeReading() async {
    await _readingService.resume();
    if (mounted) setState(() => _readingPaused = false);
  }

  Future<void> _stopReading() async {
    await _readingService.stop();
    if (mounted) {
      setState(() {
        _readingActive = false;
        _readingPaused = false;
      });
    }
  }

  Future<void> _selectReadingVoice(String? voiceName) async {
    setState(() => _readingVoiceName = voiceName);
    await _saveReadingSettings();
    if (mounted && _latestResult.trim().isNotEmpty) {
      await _speakResult();
    }
  }

  Widget _buildReadingControls() {
    final palette = AppPalette.of(context);
    if (!(_latestGeneratedContent?.isAnswered ?? false)) {
      return const SizedBox.shrink();
    }
    final voices = _voicesForLanguage;
    final isActive = _readingActive && !_readingPaused;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton(
          tooltip: isActive ? 'إيقاف مؤقت' : 'تشغيل آخر رد صوتيًا',
          onPressed: !_readingService.supported
              ? null
              : isActive
              ? _pauseReading
              : _readingPaused
              ? _resumeReading
              : _speakResult,
          icon: Icon(
            isActive ? Icons.pause_circle_outline : Icons.volume_up_outlined,
            color: palette.accent,
          ),
        ),
        IconButton(
          tooltip: 'إيقاف القراءة',
          onPressed: _readingActive ? _stopReading : null,
          icon: Icon(Icons.stop_circle_outlined, color: palette.mutedText),
        ),
        PopupMenuButton<String>(
          tooltip: 'لغة الردود الجديدة والصوت',
          onSelected: _changeReadingLanguage,
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'ar', child: Text('العربية')),
            PopupMenuItem(value: 'en', child: Text('English')),
          ],
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              _contentLanguage == 'ar' ? 'العربية' : 'English',
              style: TextStyle(color: palette.mutedText, fontSize: 12),
            ),
          ),
        ),
        PopupMenuButton<String>(
          enabled: _readingService.supported && voices.isNotEmpty,
          tooltip: voices.isEmpty ? 'لا توجد أصوات متاحة' : 'اختيار الصوت',
          onSelected: (value) =>
              _selectReadingVoice(value.isEmpty ? null : value),
          itemBuilder: (_) => [
            const PopupMenuItem<String>(value: '', child: Text('تلقائي')),
            for (final voice in voices)
              PopupMenuItem<String>(
                value: voice.name,
                child: Text(voice.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          child: Padding(
            padding: EdgeInsets.all(8),
            child: Icon(
              Icons.record_voice_over_outlined,
              color: palette.mutedText,
            ),
          ),
        ),
        PopupMenuButton<double>(
          tooltip: 'سرعة القراءة',
          onSelected: (value) {
            setState(() => _readingRate = value);
            if (_readingActive) _speakResult();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: .75, child: Text('بطيء 0.75×')),
            PopupMenuItem(value: 1, child: Text('عادي 1×')),
            PopupMenuItem(value: 1.25, child: Text('سريع 1.25×')),
          ],
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              '$_readingRate×',
              style: TextStyle(color: palette.mutedText),
            ),
          ),
        ),
      ],
    );
  }
}
