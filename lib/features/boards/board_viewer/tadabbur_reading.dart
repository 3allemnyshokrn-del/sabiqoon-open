// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Reads the tadabbur text aloud and highlights its paragraphs.
extension _TadabburReading on _BoardViewerScreenState {
  void _setTadabburReadingState({required bool active, bool paused = false}) {
    if (!mounted) return;
    setState(() {
      _isTadabburReading = active;
      _isTadabburReadingPaused = paused;
    });
  }

  List<TadabburReadingVoice> get _tadabburReadingVoicesForLanguage =>
      _availableTadabburReadingVoices
          .where(
            (voice) => voice.language
                .toLowerCase()
                .replaceAll('_', '-')
                .startsWith(_tadabburReadingLanguage == 'en' ? 'en' : 'ar'),
          )
          .toList(growable: false);

  String? get _effectiveTadabburReadingVoiceName {
    final selected = _tadabburReadingVoiceName;
    if (selected == null || selected.trim().isEmpty) return null;
    return _tadabburReadingVoicesForLanguage.any(
          (voice) => voice.name == selected,
        )
        ? selected
        : null;
  }

  Future<void> _loadTadabburReadingSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final savedLanguage = prefs.getString('tadabbur_reading_language');
    final savedVoice = prefs.getString('tadabbur_reading_voice');
    final savedRate = prefs.getDouble('tadabbur_reading_rate');
    if (mounted) {
      setState(() {
        _tadabburReadingLanguage = savedLanguage == 'en' ? 'en' : 'ar';
        _tadabburReadingVoiceName = savedVoice?.isNotEmpty == true
            ? savedVoice
            : null;
        _tadabburReadingRate = savedRate == null
            ? 1
            : savedRate.clamp(.75, 1.25).toDouble();
      });
    }

    final voices = await _tadabburReadingService.getVoices();
    if (mounted) {
      setState(() => _availableTadabburReadingVoices = voices);
    }
  }

  Future<void> _refreshTadabburReadingVoices() async {
    final voices = await _tadabburReadingService.getVoices();
    if (!mounted) return;
    final current = _availableTadabburReadingVoices;
    final changed =
        voices.length != current.length ||
        voices.asMap().entries.any(
          (entry) =>
              entry.key >= current.length ||
              entry.value.name != current[entry.key].name ||
              entry.value.language != current[entry.key].language,
        );
    if (changed) {
      setState(() => _availableTadabburReadingVoices = voices);
    }
  }

  Future<void> _saveTadabburReadingSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'tadabbur_reading_language',
      _tadabburReadingLanguage,
    );
    await prefs.setDouble('tadabbur_reading_rate', _tadabburReadingRate);
    final selectedVoice = _tadabburReadingVoiceName;
    if (selectedVoice == null || selectedVoice.isEmpty) {
      await prefs.remove('tadabbur_reading_voice');
    } else {
      await prefs.setString('tadabbur_reading_voice', selectedVoice);
    }
  }

  Future<void> _changeTadabburReadingLanguage(String language) async {
    if (language != 'ar' && language != 'en') return;
    if (language == _tadabburReadingLanguage) return;
    final restart = _isTadabburReading;
    await _tadabburReadingService.stop();
    if (!mounted) return;
    setState(() {
      _tadabburReadingLanguage = language;
      _tadabburReadingVoiceName = null;
      _isTadabburReading = false;
      _isTadabburReadingPaused = false;
    });
    await _saveTadabburReadingSettings();
    if (restart) unawaited(_speakTadabburReading());
  }

  Future<void> _selectTadabburReadingVoice(String? voiceName) async {
    final restart = _isTadabburReading;
    await _tadabburReadingService.stop();
    if (!mounted) return;
    setState(() {
      _tadabburReadingVoiceName = voiceName?.isNotEmpty == true
          ? voiceName
          : null;
      _isTadabburReading = false;
      _isTadabburReadingPaused = false;
    });
    await _saveTadabburReadingSettings();
    if (restart) unawaited(_speakTadabburReading());
  }

  void _stopTadabburReading({
    bool updateState = true,
    bool clearParagraph = true,
  }) {
    final wasReading = _isTadabburReading || _isTadabburReadingPaused;
    unawaited(_tadabburReadingService.stop());
    if (updateState && wasReading) {
      _setTadabburReadingState(active: false);
    }
    if (clearParagraph) _clearActiveTadabburParagraph();
  }

  void _stopAiTadabburReading({
    bool updateState = true,
    bool clearParagraph = true,
  }) {
    _aiTadabburRequestGeneration++;
    _isAiTadabburSequenceRunning = false;
    final completion = _aiTadabburAudioCompletion;
    _aiTadabburAudioCompletion = null;
    if (completion != null && !completion.isCompleted) {
      completion.complete();
    }
    unawaited(_aiTadabburPlayer.stop());
    if (updateState &&
        mounted &&
        (_isAiTadabburReading || _isAiTadabburLoading)) {
      setState(() {
        _isAiTadabburReading = false;
        _isAiTadabburLoading = false;
      });
    }
    if (clearParagraph) _clearActiveTadabburParagraph();
  }

  Future<void> _playAiTadabburParagraphs(String source, int generation) async {
    final paragraphs = _tadabburParagraphs(source);
    _isAiTadabburSequenceRunning = true;

    try {
      for (var index = 0; index < paragraphs.length; index++) {
        if (!mounted || generation != _aiTadabburRequestGeneration) return;

        final explanation = TadabburReadingService.extractExplanationText(
          paragraphs[index],
        );
        if (explanation.isEmpty) continue;

        await _playAiTadabburChunks(
          explanation,
          generation,
          paragraphIndex: index,
          paragraphCount: paragraphs.length,
        );
      }

      if (mounted && generation == _aiTadabburRequestGeneration) {
        setState(() {
          _isAiTadabburReading = false;
          _isAiTadabburLoading = false;
        });
        _clearActiveTadabburParagraph();
      }
    } finally {
      _isAiTadabburSequenceRunning = false;
      final completion = _aiTadabburAudioCompletion;
      _aiTadabburAudioCompletion = null;
      if (completion != null && !completion.isCompleted) {
        completion.complete();
      }
    }
  }

  List<String> _splitAiTtsText(String text, {int maxCharacters = 1800}) {
    final words = text.trim().split(RegExp(r'\s+'));
    final chunks = <String>[];
    final current = StringBuffer();
    var currentLength = 0;

    for (final word in words) {
      if (word.isEmpty) continue;
      final separatorLength = currentLength == 0 ? 0 : 1;
      if (currentLength > 0 &&
          currentLength + separatorLength + word.length > maxCharacters) {
        chunks.add(current.toString());
        current
          ..clear()
          ..write(word);
        currentLength = word.length;
      } else {
        if (separatorLength > 0) current.write(' ');
        current.write(word);
        currentLength += separatorLength + word.length;
      }
    }
    if (currentLength > 0) chunks.add(current.toString());
    return chunks;
  }

  Future<void> _playAiTadabburChunks(
    String text,
    int generation, {
    int? paragraphIndex,
    int? paragraphCount,
  }) async {
    for (final chunk in _splitAiTtsText(text)) {
      if (!mounted || generation != _aiTadabburRequestGeneration) return;

      final audio = await AiTtsService.generateSpeech(
        chunk,
        voice: _selectedAiTadabburVoice,
      );
      if (!mounted || generation != _aiTadabburRequestGeneration) return;

      final completion = Completer<void>();
      _aiTadabburAudioCompletion = completion;
      await _aiTadabburPlayer.play(
        ap.BytesSource(audio, mimeType: 'audio/wav'),
      );
      if (!mounted || generation != _aiTadabburRequestGeneration) return;

      if (_isAiTadabburLoading || !_isAiTadabburReading) {
        setState(() {
          _isAiTadabburLoading = false;
          _isAiTadabburReading = true;
        });
      }
      if (paragraphIndex != null && paragraphCount != null) {
        _setActiveTadabburParagraph(
          paragraphIndex,
          paragraphCount: paragraphCount,
        );
      }

      await completion.future;
      if (identical(_aiTadabburAudioCompletion, completion)) {
        _aiTadabburAudioCompletion = null;
      }
    }
  }

  Future<void> _toggleAiTadabburReading() async {
    if (_isAiTadabburLoading) return;
    if (_isAiTadabburReading) {
      _stopAiTadabburReading();
      return;
    }

    final source = _activeBoard.tadabburText ?? '';
    final explanation = TadabburReadingService.extractExplanationText(source);
    if (explanation.isEmpty) {
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('لا يوجد نص رمادي قابل للقراءة.')),
        );
      }
      return;
    }

    _stopTadabburReading();
    final generation = ++_aiTadabburRequestGeneration;
    if (mounted) setState(() => _isAiTadabburLoading = true);

    try {
      if (_isAutoSyncEnabled) {
        await _playAiTadabburParagraphs(source, generation);
        return;
      }

      await _playAiTadabburChunks(explanation, generation);
      if (!mounted || generation != _aiTadabburRequestGeneration) return;
      if (mounted &&
          generation == _aiTadabburRequestGeneration &&
          _isAiTadabburReading) {
        setState(() {
          _isAiTadabburLoading = false;
          _isAiTadabburReading = true;
        });
      }
    } catch (error) {
      if (!mounted || generation != _aiTadabburRequestGeneration) return;
      setState(() {
        _isAiTadabburLoading = false;
        _isAiTadabburReading = false;
      });
      _clearActiveTadabburParagraph();
      AppNotice.show(
        context,
        SnackBar(content: Text('تعذر تشغيل قارئ الذكاء الاصطناعي: $error')),
      );
    }
  }

  Future<void> _toggleTadabburReading() async {
    if (!_tadabburReadingService.supported) {
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('القراءة الصوتية غير متاحة على هذه المنصة.'),
          ),
        );
      }
      return;
    }

    if (_isTadabburReading) {
      if (_isTadabburReadingPaused) {
        await _tadabburReadingService.resume();
        _setTadabburReadingState(active: true);
      } else {
        await _tadabburReadingService.pause();
        _setTadabburReadingState(active: true, paused: true);
      }
      return;
    }

    unawaited(_speakTadabburReading());
  }

  Future<void> _speakTadabburReading() async {
    final source = _activeBoard.tadabburText ?? '';
    final readableText = TadabburReadingService.extractExplanationText(source);
    if (readableText.isEmpty) {
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('لا يوجد نص شرح قابل للقراءة بعد تجاوز الآيات.'),
          ),
        );
      }
      return;
    }

    _setTadabburReadingState(active: true);
    void handleStarted() => _setTadabburReadingState(active: true);
    void handleFinished() {
      _setTadabburReadingState(active: false);
      _clearActiveTadabburParagraph();
    }

    void handleParagraphStarted(int index) {
      _setActiveTadabburParagraph(
        index,
        paragraphCount: _tadabburParagraphs(source).length,
      );
    }

    void handleError(Object error) {
      _setTadabburReadingState(active: false);
      _clearActiveTadabburParagraph();
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text('تعذر تشغيل القراءة الصوتية: $error')),
        );
      }
    }

    if (_isAutoSyncEnabled) {
      await _tadabburReadingService.speakParagraphs(
        _tadabburParagraphs(source),
        language: _tadabburReadingLanguage,
        rate: _tadabburReadingRate,
        voiceName: _effectiveTadabburReadingVoiceName,
        onStarted: handleStarted,
        onParagraphStarted: handleParagraphStarted,
        onFinished: handleFinished,
        onError: handleError,
      );
      return;
    }

    await _tadabburReadingService.speak(
      source,
      language: _tadabburReadingLanguage,
      rate: _tadabburReadingRate,
      voiceName: _effectiveTadabburReadingVoiceName,
      onStarted: handleStarted,
      onFinished: handleFinished,
      onError: handleError,
    );
  }

  void _toggleTadabburAutoSync() {
    final enable = !_isAutoSyncEnabled;
    final restartBrowserReading = _isTadabburReading;
    final restartAiReading = _isAiTadabburReading || _isAiTadabburLoading;

    setState(() {
      _isAutoSyncEnabled = enable;
      if (!enable) _activeParagraphIndex = -1;
    });

    if (restartBrowserReading) {
      _stopTadabburReading();
      unawaited(_speakTadabburReading());
    }
    if (restartAiReading) {
      _stopAiTadabburReading();
      unawaited(_toggleAiTadabburReading());
    }
  }

  void _closeTadabburOverlay() {
    _stopTadabburReading();
    _stopAiTadabburReading();
    if (mounted) setState(() => _showTadabbur = false);
  }

  Future<void> _showFullscreenTadabburChooser() async {
    if (_isTadabburChooserBusy || !mounted) return;
    // The button shows a spinner while this check runs, so no notice is needed.
    setState(() => _isTadabburChooserBusy = true);
    final openedBoard = _activeBoard;
    bool isCurrentPage() => _isSameBoard(_activeBoard, openedBoard);

    try {
      final competition = widget.tadabburCompetitionContext;
      final pageNum = openedBoard.pageNumber ?? openedBoard.boardId;
      final audioUrl = _explanationUrlForPage(
        openedBoard.pageNumber ?? _currentPage,
      );
      final knownAudio = _knownFullscreenAudio(audioUrl);
      var pendingAudio = knownAudio == null
          ? _hasAvailableFullscreenExplanationAudio(audioUrl)
          : null;
      var hasAudio = knownAudio ?? false;

      String? text = openedBoard.tadabburText;
      String videoUrl = _effectiveTadabburVideoUrl;
      if (competition == null &&
          (text ?? '').trim().isEmpty &&
          videoUrl.isEmpty) {
        try {
          var query = await FirebaseFirestore.instance
              .collection('boards')
              .where('pageNumber', isEqualTo: pageNum)
              .limit(1)
              .get();
          if (query.docs.isEmpty) {
            query = await FirebaseFirestore.instance
                .collection('boards')
                .where('boardId', isEqualTo: pageNum)
                .limit(1)
                .get();
          }
          if (!mounted || !isCurrentPage()) return;
          if (query.docs.isNotEmpty) {
            final data = query.docs.first.data();
            text = data['tadabburText']?.toString() ?? text;
            final fetchedTadabburVideoUrl =
                data['tadabburVideoUrl']?.toString() ??
                _activeBoard.tadabburVideoUrl;
            final fetchedLegacyVideoUrl =
                data['videoUrl']?.toString() ?? _activeBoard.videoUrl;
            videoUrl = YouTubeVideoUrl.isValid(fetchedTadabburVideoUrl)
                ? fetchedTadabburVideoUrl
                : (YouTubeVideoUrl.isValid(fetchedLegacyVideoUrl)
                      ? fetchedLegacyVideoUrl
                      : '');
            _allBoards[_currentIndex] = _activeBoard.copyWith(
              tadabburText: text,
              tadabburVideoUrl: fetchedTadabburVideoUrl,
              videoUrl: fetchedLegacyVideoUrl,
              tadabburTeaser:
                  data['tadabburTeaser']?.toString() ??
                  _activeBoard.tadabburTeaser,
              // A page cached before its content was added has no questions.
              tadabburQuestions: Board.fromFirestore(
                query.docs.first.id,
                data,
              ).tadabburQuestions,
            );
          }
        } catch (e) {
          debugPrint('Error live-fetching page tadabbur resources: $e');
        }
      }
      if (!mounted || !isCurrentPage()) return;
      final hasText = (text ?? '').trim().isNotEmpty;
      final hasVideo = videoUrl.isNotEmpty;
      if (!hasText && !hasVideo && pendingAudio != null) {
        hasAudio = await pendingAudio;
        pendingAudio = null;
        if (!mounted || !isCurrentPage()) return;
      }

      final available = <String>[
        if (hasText) 'reading',
        if (hasAudio) 'audio',
        if (hasVideo) 'video',
      ];
      if (available.isEmpty) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('لم يتم إضافة التدبر بعد لهذه الصفحة')),
        );
        return;
      }
      AppNotice.hide();

      if (pendingAudio == null &&
          available.length == 1 &&
          available.single == 'reading') {
        await _openTadabburReadingWithPreQuestions();
        return;
      }

      final choice = available.length == 1 && pendingAudio == null
          ? available.single
          : await showModalBottomSheet<String>(
              context: context,
              backgroundColor: Colors.transparent,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              builder: _themedReaderSheet(
                (context) => SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'اختر نوع التدبر',
                          style: TextStyle(
                            color: AppPalette.of(context).text,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (hasText)
                        ListTile(
                          leading: Icon(
                            Icons.menu_book,
                            color: AppPalette.of(context).warning,
                          ),
                          title: Text(
                            'تدبر قراءة',
                            style: TextStyle(
                              color: AppPalette.of(context).text,
                            ),
                          ),
                          subtitle: Text(
                            'قراءة نص التدبر المرفق',
                            style: TextStyle(
                              color: AppPalette.of(context).mutedText,
                            ),
                          ),
                          onTap: () => Navigator.pop(context, 'reading'),
                        ),
                      if (hasAudio || pendingAudio != null)
                        FutureBuilder<bool>(
                          future: pendingAudio,
                          initialData: hasAudio,
                          builder: (context, audio) {
                            if (audio.data != true)
                              return const SizedBox.shrink();
                            return ListTile(
                              leading: Icon(
                                Icons.headset,
                                color: AppPalette.of(context).accent,
                              ),
                              title: Text(
                                'تدبر صوتي',
                                style: TextStyle(
                                  color: AppPalette.of(context).text,
                                ),
                              ),
                              subtitle: Text(
                                'الاستماع للشرح الصوتي للصفحة الحالية',
                                style: TextStyle(
                                  color: AppPalette.of(context).mutedText,
                                ),
                              ),
                              onTap: () => Navigator.pop(context, 'audio'),
                            );
                          },
                        ),
                      if (hasVideo)
                        ListTile(
                          leading: Icon(
                            Icons.video_library_outlined,
                            color: AppPalette.of(context).danger,
                          ),
                          title: Text(
                            'تدبر فيديو',
                            style: TextStyle(
                              color: AppPalette.of(context).text,
                            ),
                          ),
                          subtitle: Text(
                            'مشاهدة الفيديو الخاص بهذه الصفحة',
                            style: TextStyle(
                              color: AppPalette.of(context).mutedText,
                            ),
                          ),
                          onTap: () => Navigator.pop(context, 'video'),
                        ),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
              ),
            );
      if (!mounted || !isCurrentPage() || choice == null) return;
      if (choice == 'reading') {
        await _openTadabburReadingWithPreQuestions();
        return;
      }
      final proceed = await _showTadabburIntro();
      if (!proceed || !mounted) return;
      if (choice == 'audio') {
        if (widget.tadabburCompetitionContext != null) {
          setState(() => _showTadabbur = true);
        }
        await _startFullscreenExplanation();
      } else if (choice == 'video') {
        await _startTadabburVideo(videoUrl);
      }
    } finally {
      if (mounted) {
        setState(() => _isTadabburChooserBusy = false);
      }
    }
  }

  Future<bool> _showTadabburIntro() async {
    if (!mounted) return false;
    final teaser = _activeBoard.tadabburTeaser.trim();
    if (teaser.isNotEmpty) {
      final proceed = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: _themedReaderSheet(
          (_) => _TadabburTeaserBottomSheet(teaser: teaser),
        ),
      );
      return proceed == true && mounted;
    }
    if (widget.tadabburCompetitionContext == null &&
        _activeBoard.preQuestions.isNotEmpty) {
      final proceed = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: _themedReaderSheet(
          (_) =>
              _PreQuestionsBottomSheet(preQuestions: _activeBoard.preQuestions),
        ),
      );
      return proceed == true && mounted;
    }
    return true;
  }

  List<String> _tadabburParagraphs(String text) => text
      .split('\n')
      .where((paragraph) => paragraph.trim().isNotEmpty)
      .toList(growable: false);

  void _setActiveTadabburParagraph(
    int index, {
    required int paragraphCount,
    bool scroll = true,
    double? scrollRatio,
  }) {
    if (!mounted || paragraphCount <= 0) return;

    if (_activeParagraphIndex != index) {
      setState(() => _activeParagraphIndex = index);
    }

    if (!scroll || !_tadabburScrollController.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isAutoSyncEnabled) return;
      final paragraphContext = _tadabburParagraphKeys[index]?.currentContext;
      if (paragraphContext != null) {
        // Keep the active paragraph comfortably below the fixed toolbar rather
        // than placing its first line under the top edge of the scroll view.
        unawaited(
          Scrollable.ensureVisible(
            paragraphContext,
            alignment: 0.18,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          ),
        );
        return;
      }

      // Fallback for the first frame, before the paragraph has a RenderObject.
      final maxScroll = _tadabburScrollController.position.maxScrollExtent;
      final ratio =
          scrollRatio ??
          (paragraphCount <= 1 ? 0.0 : index / (paragraphCount - 1));
      unawaited(
        _tadabburScrollController.animateTo(
          (maxScroll * ratio).clamp(0.0, maxScroll).toDouble(),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  void _clearActiveTadabburParagraph() {
    if (mounted && _activeParagraphIndex != -1) {
      setState(() => _activeParagraphIndex = -1);
    }
  }

  Widget _buildTadabburParagraph(String text, int index) {
    bool isActive = _isAutoSyncEnabled && _activeParagraphIndex == index;

    // Regex ظ„ظ„ط¨ط­ط« ط¹ظ† ط§ظ„ط£ظ‚ظˆط§ط³ {ط§ظ„ط¢ظٹط©}
    final RegExp exp = RegExp(r'\{([^}]+)\}');
    final Iterable<RegExpMatch> matches = exp.allMatches(text);

    List<TextSpan> spans = [];
    int currentIndex = 0;

    if (matches.isNotEmpty) {
      for (final match in matches) {
        if (match.start > currentIndex) {
          spans.add(TextSpan(text: text.substring(currentIndex, match.start)));
        }
        spans.add(
          TextSpan(
            text: ' ${match.group(1)} ',
            style: TextStyle(
              color: Colors.amber,
              fontWeight: FontWeight.bold,
              fontFamily: 'Amiri',
              fontSize: _tadabburFontSize + 2,
            ),
          ),
        );
        currentIndex = match.end;
      }
    }

    if (currentIndex < text.length) {
      spans.add(TextSpan(text: text.substring(currentIndex)));
    }

    return AnimatedContainer(
      key: _tadabburParagraphKeys.putIfAbsent(index, GlobalKey.new),
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isActive
            ? Colors.tealAccent.withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: isActive
            ? Border.all(
                color: Colors.tealAccent.withValues(alpha: 0.8),
                width: 1.5,
              )
            : Border.all(color: Colors.transparent),
        boxShadow: isActive
            ? [
                BoxShadow(
                  color: Colors.tealAccent.withValues(alpha: 0.18),
                  blurRadius: 10,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: RichText(
        textAlign: TextAlign.justify,
        text: TextSpan(
          style: TextStyle(
            color: isActive ? Colors.white : Colors.white70,
            fontSize: _tadabburFontSize,
            height: 1.8,
            shadows: isActive
                ? [const Shadow(color: Colors.tealAccent, blurRadius: 2)]
                : null,
          ),
          children: spans,
        ),
      ),
    );
  }

  Widget _buildTadabburContent(String text) {
    final paragraphs = _tadabburParagraphs(text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: List.generate(paragraphs.length, (index) {
        return _buildTadabburParagraph(paragraphs[index], index);
      }),
    );
  }

  Future<void> _openTadabburCompetitionMenu() async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'القائمة',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (ctx, anim1, anim2) => AppThemed(
        child: Align(
          alignment: Alignment.centerRight,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
                .animate(
                  CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic),
                ),
            child: HamburgerMenu(
              onSurahSelected: null,
              onTadabburPromptRequested: null,
              onTadabburVideoRequested: null,
              onDownloadRequested: () {
                if (!mounted) return;
                showDialog<void>(
                  context: context,
                  builder: _themedReaderDialog(
                    (_) => DownloadManagerDialog(
                      currentPage: _activeBoard.pageNumber ?? 1,
                    ),
                  ),
                );
              },
              onAdviceRequested: () {
                if (!mounted) return;
                BoardViewerScreen.showAdviceDialog(context);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _withTadabburCompetitionToolbar(Widget body) {
    if (widget.tadabburCompetitionContext == null) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TadabburCompetitionToolbar(
          toolsPanelOpen: _isToolsPanelOpen,
          unreadCount: NotificationService().unreadCount,
          progressTicker: (ModalRoute.isCurrentOf(context) ?? true)
              ? ValueListenableBuilder<CompetitionProgressTickerSnapshot>(
                  valueListenable: _competitionProgressTicker,
                  builder: (context, snapshot, _) =>
                      CompetitionProgressTicker(snapshot: snapshot),
                )
              : const SizedBox.shrink(),
          onMenuPressed: _openTadabburCompetitionMenu,
          onNotificationsPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const NotificationsScreen()),
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}
