// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Recitation audio, reciters and continuous playback.
extension _ContinuousPlayback on _BoardViewerScreenState {
  List<int> _planRoutePartOrder(StudyPlan? plan) {
    if (plan == null) return const [];
    final seen = <int>{};
    final orderedParts = <int>[];
    for (final position in plan.routeOrderedPositions) {
      for (final partId in plan.partsForPosition(position)) {
        if (seen.add(partId)) orderedParts.add(partId);
      }
    }
    return orderedParts;
  }

  List<Board> get _contextualPlanBoardsInRouteOrder {
    final scheduledBoards = widget.contextualPlanBoards;
    if (widget.mode?.isPlan != true) {
      return const [];
    }
    return orderPlanBoardsByRoute(
      boards: scheduledBoards ?? const <Board>[],
      extraBoards: widget.contextualPlanExtraBoards,
      orderedRouteParts: _planRoutePartOrder(_planForProgressBadge),
    );
  }

  List<Board> get _scheduledPlanPlaybackBoards =>
      (widget.mode == AppMode.planReading ||
          widget.mode == AppMode.planMemorization)
      ? _contextualPlanBoardsInRouteOrder
      : const [];

  bool get _hasRoutinePlanScope =>
      widget.routineTitle != null &&
      widget.requiredBoards != null &&
      widget.requiredBoards!.isNotEmpty;

  bool get _hasContextualPlanScope =>
      (widget.mode?.isPlan == true && _planForProgressBadge != null) ||
      _hasRoutinePlanScope;

  bool get _usesScheduledPlanPlayback =>
      (widget.mode == AppMode.planReading ||
          widget.mode == AppMode.planMemorization) &&
      _continuousPlaybackSettings?.scope ==
          _ContinuousPlaybackScope.contextualPlan;

  bool _isSameBoard(Board first, Board second) =>
      first.partId == second.partId && first.boardId == second.boardId;

  String get _contextualPlanScopeLabel {
    if (_hasRoutinePlanScope) {
      return 'مقرر ${widget.routineTitle}';
    }
    switch (widget.mode) {
      case AppMode.planMemorization:
        return 'مقرر الحفظ';
      case AppMode.planReading:
        return 'مقرر التلاوة';
      default:
        return 'المقرر';
    }
  }

  int? _findPageIndex(int pageNumber) {
    for (var index = 0; index < _allBoards.length; index++) {
      if (_allBoards[index].pageNumber == pageNumber) return index;
    }
    return null;
  }

  Future<_ContinuousPlaybackSettings?> _showContinuousPlaybackDialog() async {
    if (!mounted || _allBoards.isEmpty || widget.sessionMode) return null;

    final hasPlanScope = _hasContextualPlanScope;
    var selectedScope =
        _continuousPlaybackSettings?.scope ??
        (hasPlanScope
            ? _ContinuousPlaybackScope.contextualPlan
            : _ContinuousPlaybackScope.currentPage);
    if (!hasPlanScope &&
        selectedScope == _ContinuousPlaybackScope.contextualPlan) {
      selectedScope = _ContinuousPlaybackScope.currentPage;
    }

    var repeatCount = _continuousPlaybackSettings?.repeatCount ?? 1;
    const repeatChoices = <int>[1, 2, 3, 5, 0];
    if (!repeatChoices.contains(repeatCount)) repeatCount = 1;

    final currentPage = _activeBoard.pageNumber ?? _currentPage;
    final endPageController = TextEditingController(
      text:
          _continuousPlaybackSettings?.endPageNumber?.toString() ??
          currentPage.toString(),
    );

    final result = await showDialog<_ContinuousPlaybackSettings>(
      context: context,
      barrierDismissible: true,
      builder: _themedReaderDialog((dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            String? pageError;
            final pageText = endPageController.text.trim();
            if (selectedScope == _ContinuousPlaybackScope.toPage) {
              if (pageText.isEmpty) {
                pageError = 'حدد صفحة النهاية';
              } else {
                final pageNumber = int.tryParse(pageText);
                final targetIndex = pageNumber == null
                    ? null
                    : _findPageIndex(pageNumber);
                if (pageNumber == null || targetIndex == null) {
                  pageError = 'أدخل صفحة متاحة في هذا السياق';
                } else if (targetIndex < _currentIndex) {
                  pageError = 'يجب أن تكون الصفحة بعد الصفحة الحالية';
                }
              }
            }

            final scopeItems = <DropdownMenuItem<_ContinuousPlaybackScope>>[
              const DropdownMenuItem(
                value: _ContinuousPlaybackScope.currentPage,
                child: Text('الصفحة الحالية'),
              ),
              if (hasPlanScope)
                DropdownMenuItem(
                  value: _ContinuousPlaybackScope.contextualPlan,
                  child: Text(_contextualPlanScopeLabel),
                ),
              const DropdownMenuItem(
                value: _ContinuousPlaybackScope.toPage,
                child: Text('إلى صفحة محددة'),
              ),
            ];

            return AlertDialog(
              backgroundColor: AppPalette.of(context).card,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 24,
              ),
              titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              contentPadding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
              actionsPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              title: Text(
                'إعداد التشغيل المتواصل',
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: AppPalette.of(context).text,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<_ContinuousPlaybackScope>(
                      initialValue: selectedScope,
                      isDense: true,
                      dropdownColor: AppPalette.of(context).cardAlt,
                      style: TextStyle(
                        color: AppPalette.of(context).text,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        labelText: 'النطاق',
                        labelStyle: TextStyle(
                          color: AppPalette.of(context).mutedText,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(
                            color: AppPalette.of(context).border,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(
                            color: AppPalette.of(context).accent,
                          ),
                        ),
                      ),
                      items: scopeItems,
                      onChanged: (value) {
                        if (value == null) return;
                        setDialogState(() => selectedScope = value);
                      },
                    ),
                    if (selectedScope == _ContinuousPlaybackScope.toPage) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: endPageController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          color: AppPalette.of(context).text,
                          fontSize: 14,
                        ),
                        decoration: InputDecoration(
                          labelText: 'صفحة النهاية',
                          labelStyle: TextStyle(
                            color: AppPalette.of(context).mutedText,
                          ),
                          errorText: pageError,
                          enabledBorder: OutlineInputBorder(
                            borderSide: BorderSide(
                              color: AppPalette.of(context).border,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderSide: BorderSide(
                              color: AppPalette.of(context).accent,
                            ),
                          ),
                        ),
                        onChanged: (_) => setDialogState(() {}),
                      ),
                    ],
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int>(
                      initialValue: repeatCount,
                      isDense: true,
                      dropdownColor: AppPalette.of(context).cardAlt,
                      style: TextStyle(
                        color: AppPalette.of(context).text,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        labelText: 'عدد المرات',
                        labelStyle: TextStyle(
                          color: AppPalette.of(context).mutedText,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(
                            color: AppPalette.of(context).border,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(
                            color: AppPalette.of(context).accent,
                          ),
                        ),
                      ),
                      items: repeatChoices
                          .map(
                            (value) => DropdownMenuItem<int>(
                              value: value,
                              child: Text(value == 0 ? 'مستمر' : '$value مرة'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setDialogState(() => repeatCount = value);
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('إلغاء'),
                ),
                FilledButton(
                  onPressed: pageError != null
                      ? null
                      : () {
                          final endPage =
                              selectedScope == _ContinuousPlaybackScope.toPage
                              ? int.tryParse(endPageController.text.trim())
                              : null;
                          Navigator.of(dialogContext).pop(
                            _ContinuousPlaybackSettings(
                              scope: selectedScope,
                              repeatCount: repeatCount,
                              endPageNumber: endPage,
                            ),
                          );
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppPalette.of(context).accent,
                    foregroundColor: AppPalette.of(context).onAccent,
                  ),
                  child: const Text('تفعيل'),
                ),
              ],
            );
          },
        );
      }),
    );
    endPageController.dispose();
    return result;
  }

  Future<void> _configureContinuousPlayback({
    bool forFullscreenRecitation = false,
  }) async {
    final settings = await _showContinuousPlaybackDialog();
    if (!mounted || settings == null || _allBoards.isEmpty) return;

    final requestedScheduledPlanScope =
        (widget.mode == AppMode.planReading ||
            widget.mode == AppMode.planMemorization) &&
        settings.scope == _ContinuousPlaybackScope.contextualPlan;
    var scheduledPlanBoards = const <Board>[];
    if (requestedScheduledPlanScope) {
      try {
        scheduledPlanBoards = await _loadPendingScheduledPlanPlaybackBoards();
      } catch (error) {
        debugPrint('Failed to refresh pending plan playback: $error');
        if (!mounted) return;
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('تعذر تحديث صفحات المقرر، حاول مرة أخرى'),
          ),
        );
        return;
      }
      if (!mounted) return;
      if (scheduledPlanBoards.isEmpty) {
        final message = widget.mode == AppMode.planReading
            ? 'لا توجد صفحات متبقية غير مقروءة في مقرر اليوم'
            : 'لا توجد صفحات متبقية غير مسمعة في مقرر اليوم';
        AppNotice.show(context, SnackBar(content: Text(message)));
        return;
      }
    }
    final usesScheduledPlanScope =
        requestedScheduledPlanScope && scheduledPlanBoards.isNotEmpty;
    final scheduledStartBoard = usesScheduledPlanScope
        ? _startingScheduledPlanPlaybackBoard(scheduledPlanBoards)
        : null;

    if (usesScheduledPlanScope && scheduledStartBoard == null) {
      AppNotice.show(
        context,
        const SnackBar(
          content: Text(
            'لا توجد صفحات متبقية بعد الصفحة الحالية في مقرر اليوم',
          ),
        ),
      );
      return;
    }

    final startIndex = settings.scope == _ContinuousPlaybackScope.contextualPlan
        ? (_hasRoutinePlanScope
              ? _currentIndex
              : (usesScheduledPlanScope
                    ? _allBoards.indexWhere(
                        (board) => _isSameBoard(board, scheduledStartBoard!),
                      )
                    : widget.mode == AppMode.planReading
                    ? _currentIndex
                    : 0))
        : _currentIndex;
    final endIndex = settings.scope == _ContinuousPlaybackScope.contextualPlan
        ? _allBoards.length - 1
        : settings.scope == _ContinuousPlaybackScope.currentPage
        ? _currentIndex
        : _findPageIndex(settings.endPageNumber ?? -1) ?? _currentIndex;
    final wasPlaying =
        _isPlaying &&
        (forFullscreenRecitation
            ? _fullscreenAudioMode == _FullscreenAudioMode.recitation
            : _fullscreenAudioMode == _FullscreenAudioMode.none);

    setState(() {
      _continuousPlaybackSettings = settings;
      _continuousPlanPlaybackBoards = usesScheduledPlanScope
          ? List<Board>.unmodifiable(scheduledPlanBoards)
          : const [];
      if (!usesScheduledPlanScope) {
        _continuousPlanPlaybackRouteParts = const [];
      }
      _continuousPlaybackStartIndex = startIndex < 0
          ? _currentIndex
          : startIndex;
      _continuousPlaybackEndIndex = endIndex;
      _continuousPlaybackCyclesCompleted = 0;
      _isRecitationLooping = false;
      if (forFullscreenRecitation) {
        _isFullscreenContinuous = true;
        _isContinuousPlay = false;
      } else {
        _isContinuousPlay = true;
        _isFullscreenContinuous = false;
      }
    });

    if (usesScheduledPlanScope) {
      final targetBoard = scheduledStartBoard!;
      if (!_isSameBoard(_activeBoard, targetBoard)) {
        if (wasPlaying) {
          await _audioPlayer.stop();
          if (mounted) setState(() => _isPlaying = false);
        }
        final navigated = await _navigateToPlanPlaybackBoard(
          targetBoard,
          fullscreenToken: forFullscreenRecitation
              ? _fullscreenAudioToken
              : null,
        );
        if (!mounted || !navigated || !wasPlaying) return;

        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        if (forFullscreenRecitation) {
          await _startFullscreenRecitation(isAutoAdvance: true);
        } else {
          await _toggleAudio();
        }
      }
      return;
    }

    if (startIndex != _currentIndex) {
      if (wasPlaying) {
        await _audioPlayer.stop();
        if (mounted) setState(() => _isPlaying = false);
      }
      await _navigateToContinuousIndex(startIndex);
      if (!mounted || !wasPlaying) return;

      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      if (forFullscreenRecitation) {
        await _startFullscreenRecitation(isAutoAdvance: true);
      } else {
        await _toggleAudio();
      }
    }
  }

  Board? _startingScheduledPlanPlaybackBoard(List<Board> orderedBoards) {
    return startingPlanBoardForPlayback(
      orderedBoards: orderedBoards,
      currentBoard: _activeBoard,
      orderedRouteParts: _continuousPlanPlaybackRouteParts.isNotEmpty
          ? _continuousPlanPlaybackRouteParts
          : _planRoutePartOrder(_planForProgressBadge),
    );
  }

  Future<List<Board>> _loadPendingScheduledPlanPlaybackBoards() async {
    final displayedPlan = _planForProgressBadge;
    if (displayedPlan == null) {
      throw StateError('The active study plan is unavailable.');
    }
    final studentUid = widget.studentUid ?? displayedPlan.studentUid;
    if (studentUid.isEmpty) {
      throw StateError('The study plan has no student.');
    }

    final now = DateTime.now();
    final studyPlanProvider = context.read<StudyPlanProvider>();
    final latestPlan = await FirestoreService().getStudyPlan(
      studentUid,
      planType: displayedPlan.planType,
      recalculateProgress: false,
    );
    if (latestPlan == null || latestPlan.id != displayedPlan.id) {
      throw StateError('The active study plan changed.');
    }
    final scheduled = await studyPlanProvider.getTodayScheduledBoards(
      studentUid: studentUid,
      plan: latestPlan,
      referenceDate: now,
    );
    if (!mounted) return const [];

    final routeParts = _planRoutePartOrder(latestPlan);
    final routeBoards = orderPlanBoardsByRoute(
      boards: scheduled.allSortedBoards,
      extraBoards: widget.contextualPlanExtraBoards,
      orderedRouteParts: routeParts,
    );
    final completedBoardKeys = <String>{};
    final today = PlanCalendar.today(
      latestPlan.calendarTimeZoneId,
      instant: now,
    );

    if (latestPlan.planType == 'reading') {
      for (final entry
          in scheduled.completedReadingBoardIdsTodayByPart.entries) {
        for (final boardId in entry.value) {
          completedBoardKeys.add(boardCompositeKey(entry.key, boardId));
        }
      }
      if (_readingPlanLocalCompletionDate == today) {
        completedBoardKeys.addAll(_readingPlanLocallyNewCompletionBoardKeys);
      }
      if (_hasCurrentReadingPlanAssignmentSnapshot(latestPlan, today)) {
        completedBoardKeys.addAll(_readingPlanExtraBoardKeys);
      }
    } else {
      final sessions = await FirebaseFirestore.instance
          .collection('sessions')
          .where('studentUid', isEqualTo: studentUid)
          .where('status', isEqualTo: 'completed')
          .get();
      final completedDocIdsToday = <String>{};
      for (final doc in sessions.docs) {
        final data = doc.data();
        if (data['planId'] != latestPlan.id ||
            (data['planType'] != null &&
                data['planType'] != latestPlan.planType)) {
          continue;
        }
        final endedAt =
            _dateFromSessionValue(data['endedAt']) ??
            _dateFromSessionValue(data['completedAt']) ??
            _dateFromSessionValue(data['requestedAt']);
        if (endedAt == null ||
            PlanCalendar.dayForInstant(
                  endedAt,
                  latestPlan.calendarTimeZoneId,
                ) !=
                today) {
          continue;
        }
        final completedDocIds = data['completedBoardDocIds'] as List?;
        if (completedDocIds == null) continue;
        completedDocIdsToday.addAll(completedDocIds.map((id) => id.toString()));
      }
      for (final board in routeBoards) {
        if (board.id != null && completedDocIdsToday.contains(board.id)) {
          completedBoardKeys.add(
            boardCompositeKey(board.partId, board.boardId),
          );
        }
      }
    }

    _continuousPlanPlaybackRouteParts = List<int>.unmodifiable(routeParts);
    return pendingPlanBoards(
      orderedBoards: routeBoards,
      completedBoardKeys: completedBoardKeys,
    );
  }

  DateTime? _dateFromSessionValue(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  Future<void> _toggleNormalContinuousPlayback() async {
    if (_isContinuousPlay) {
      if (mounted) {
        setState(() => _isContinuousPlay = false);
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('تم إيقاف التشغيل المتواصل'),
            duration: Duration(seconds: 1),
          ),
        );
      }
      return;
    }
    await _configureContinuousPlayback();
  }

  Future<void> _navigateToContinuousIndex(int targetIndex) async {
    if (!mounted || targetIndex == _currentIndex) return;
    if (targetIndex < 0 || targetIndex >= _allBoards.length) return;
    if (_isPageSoundEnabled) {
      _sfxPlayer.stop().then(
        (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
      );
    }
    await _animateToBoard(targetIndex);
  }

  bool _consumeContinuousCycle() {
    _continuousPlaybackCyclesCompleted++;
    final settings = _continuousPlaybackSettings;
    if (settings == null) return false;
    return settings.repeatCount == 0 ||
        _continuousPlaybackCyclesCompleted < settings.repeatCount;
  }

  Future<void> _continueNormalContinuousPlayback() async {
    final settings = _continuousPlaybackSettings;
    if (!_isContinuousPlay || settings == null) return;

    if (_usesScheduledPlanPlayback) {
      final targetBoard = _nextScheduledPlanPlaybackBoard();
      if (targetBoard == null) {
        if (mounted) setState(() => _isContinuousPlay = false);
        return;
      }
      final navigated = await _navigateToPlanPlaybackBoard(targetBoard);
      if (!mounted) return;
      if (!navigated) {
        setState(() => _isContinuousPlay = false);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (mounted && _isContinuousPlay && !_isPlaying) {
        await _toggleAudio();
      }
      return;
    }

    final reachedEnd = _currentIndex >= _continuousPlaybackEndIndex;
    final targetIndex = reachedEnd
        ? (_consumeContinuousCycle()
              ? _continuousPlaybackStartIndex
              : _currentIndex)
        : _currentIndex + 1;

    if (!_isContinuousPlay) return;
    if (reachedEnd && targetIndex == _currentIndex) {
      if (mounted) setState(() => _isContinuousPlay = false);
      return;
    }
    await _navigateToContinuousIndex(targetIndex);
    if (!mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (mounted && _isContinuousPlay && !_isPlaying) {
      await _toggleAudio();
    }
  }

  Future<void> _stopAudio() async {
    try {
      await _audioPlayer.stop();
      setState(() {
        _isPlaying = false;
        _showRecitationPlayer =
            false; // Add this state variable to toggle visibility of audio track UI
      });
    } catch (e) {
      debugPrint("Error stopping audio: $e");
    }
  }

  Future<void> _toggleAudio() async {
    if (_isAudioLoading) return;
    try {
      if (_isPlaying) {
        await _audioPlayer.pause();
        setState(() => _isPlaying = false);
      } else {
        setState(() {
          _showRecitationPlayer = true;
          _isAudioLoading = true;
          _fullscreenAudioMode = _FullscreenAudioMode.none;
        });
        String? finalAudioUrl;

        final reciterProvider = context.read<ReciterProvider>();
        final selectedReciter = reciterProvider.selectedReciter;
        final pageToUse = _activeBoard.pageNumber ?? _currentPage;

        if (selectedReciter != null && pageToUse > 0) {
          finalAudioUrl = selectedReciter.buildPageAudioUrl(pageToUse);
        } else {
          finalAudioUrl = _activeBoard.audioUrl;
          if (finalAudioUrl.isEmpty && pageToUse > 0) {
            finalAudioUrl = QuranLibrary.getAudioUrl(pageToUse);
          }
        }

        String directAudioUrl = _convertToDirectLink(finalAudioUrl);
        if (directAudioUrl.isNotEmpty) {
          // Pause explanation if it's playing
          if (_isVideoPlaying) {
            if (_isAudioExplanation) {
              _explanationAudioPlayer.pause();
            } else if (_isVideoInitialized) {
              _videoController?.pauseVideo();
            }
          }

          bool isCurrentPage() =>
              (_activeBoard.pageNumber ?? _currentPage) == pageToUse;
          try {
            final opened = await _openRecitation(
              directAudioUrl,
              isCurrent: isCurrentPage,
            );
            if (!opened) return;
          } catch (audioError) {
            if (!mounted || !isCurrentPage()) return;
            // محاولة احتياطية للصوت الافتراضي للمصحف في حال تعثر رابط القارئ المحدد
            if (selectedReciter != null && pageToUse > 0) {
              final defaultAudio = _convertToDirectLink(
                QuranLibrary.getAudioUrl(pageToUse),
              );
              if (defaultAudio.isNotEmpty && defaultAudio != directAudioUrl) {
                final fallbackSource = ap.UrlSource(defaultAudio);
                await _audioPlayer.play(fallbackSource);
                if (mounted) {
                  AppNotice.show(
                    context,
                    const SnackBar(
                      content: Text(
                        'تعذر تشغيل صوت القارئ المحدد، تم التبديل للصوت الافتراضي',
                      ),
                      duration: Duration(seconds: 3),
                    ),
                  );
                }
              } else {
                rethrow;
              }
            } else {
              rethrow;
            }
          }
          await _audioPlayer.setPlaybackRate(_playbackSpeed);
          if (mounted) setState(() => _isPlaying = true);
        }
      }
    } catch (e) {
      debugPrint("Recitation audio error: $e");
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text(
              "تعذر تشغيل التلاوة الصوتية، يرجى التحقق من اتصال الإنترنت",
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isAudioLoading = false);
      }
    }
  }

  void _showRecitersBottomSheet({bool showPlayerAfterSelection = false}) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: _themedReaderSheet((context) {
        return Consumer<ReciterProvider>(
          builder: (context, provider, child) {
            final reciters = provider.reciters;
            if (reciters.isEmpty) {
              return Padding(
                padding: EdgeInsets.all(20.0),
                child: Text(
                  'لا يوجد قراء متاحون حالياً.',
                  style: TextStyle(color: AppPalette.of(context).text),
                ),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Text(
                    'اختر القارئ المفضل',
                    style: TextStyle(
                      color: AppPalette.of(context).text,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: reciters.length,
                    itemBuilder: (context, index) {
                      final reciter = reciters[index];
                      final isSelected =
                          provider.selectedReciter?.id == reciter.id;
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isSelected
                              ? AppPalette.of(context).accent
                              : AppPalette.of(context).cardAlt,
                          child: Icon(
                            Icons.person,
                            color: isSelected
                                ? AppPalette.of(context).onAccent
                                : AppPalette.of(context).mutedText,
                          ),
                        ),
                        title: Text(
                          reciter.name,
                          style: TextStyle(color: AppPalette.of(context).text),
                        ),
                        subtitle: Text(
                          reciter.type,
                          style: TextStyle(
                            color: AppPalette.of(context).mutedText,
                          ),
                        ),
                        trailing: isSelected
                            ? Icon(
                                Icons.check_circle,
                                color: AppPalette.of(context).accent,
                              )
                            : null,
                        onTap: () async {
                          await provider.selectReciter(reciter.id);
                          if (!context.mounted) return;
                          Navigator.pop(context);
                          AppNotice.show(
                            context,
                            SnackBar(
                              content: Text(
                                'تم اختيار القارئ: ${reciter.name}',
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                          if (showPlayerAfterSelection) {
                            _startFullscreenRecitation(autoPlay: false);
                          }
                        },
                      );
                    },
                  ),
                ),
                ListTile(
                  leading: Icon(
                    Icons.restore,
                    color: AppPalette.of(context).warning,
                  ),
                  title: Text(
                    'الافتراضي (المصحف المعلم الأساسي)',
                    style: TextStyle(color: AppPalette.of(context).text),
                  ),
                  onTap: () async {
                    await provider.clearReciter();
                    if (!context.mounted) return;
                    Navigator.pop(context);
                  },
                ),
                const SizedBox(height: 10),
              ],
            );
          },
        );
      }),
    );
  }

  Future<void> _refreshReaderPosition() async {
    if (_isRefreshingReaderPosition || _isFlipping || _allBoards.isEmpty) {
      return;
    }
    setState(() => _isRefreshingReaderPosition = true);
    try {
      final tadabburCompetition = widget.tadabburCompetitionContext;
      if (tadabburCompetition != null) {
        final studentUid = widget.studentUid?.trim().isNotEmpty == true
            ? widget.studentUid!.trim()
            : FirebaseAuth.instance.currentUser?.uid.trim() ?? '';
        if (studentUid.isEmpty) {
          throw StateError('يلزم تسجيل الدخول لتحديث منافسة التدبر.');
        }
        final launch = await context
            .read<CompetitionProvider>()
            .resolveTadabburCompetitionStart(
              competitionId: tadabburCompetition.competitionId,
              studentId: studentUid,
              serverFresh: true,
            );
        if (!mounted) return;
        unawaited(
          Navigator.of(context).pushReplacement<void, void>(
            MaterialPageRoute<void>(
              builder: (_) => BoardViewerScreen(
                board: launch.board,
                partId: launch.board.partId,
                studentUid: studentUid,
                allBoards: [launch.board],
                requiredBoards: [launch.board],
                currentBoardIndex: 0,
                tadabburCompetitionContext: launch,
              ),
            ),
          ),
        );
        return;
      }
      if (widget.mode?.isCompetition == true) {
        await _pendingCompetitionProgressWrite;
      }
      if (widget.mode == AppMode.planReading) {
        await _pendingReadingPlanWrite;
        if (!mounted) return;
        final uid =
            widget.studentUid ??
            context.read<app_auth.AuthProvider>().user?.uid;
        // Mushaf's refresh callback reloads the plan and replaces the viewer.
        if (uid == null) return;
        if (context.read<EvaluationProvider>().hasPendingSwipesFor(uid)) {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text('القراءات بانتظار المزامنة. حاول التحديث لاحقًا.'),
            ),
          );
          return;
        }
      }
      if (!mounted) return;
      final refreshRequested = widget.onRefreshRequested;
      if (refreshRequested != null) {
        await refreshRequested();
      } else {
        // Standalone viewers still get a fresh evaluation/mistake snapshot
        // without rebuilding the application shell.
        await _animateToBoard(_currentIndex);
      }
    } catch (error) {
      debugPrint('BoardViewerScreen: reader refresh failed: $error');
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(
            content: Text(switch (error) {
              NoTadabburPagesRemaining(:final message) => message,
              NoRecitationPagesRemaining(:final message) => message,
              _ => 'تعذر تحديث موضع القراءة. حاول مرة أخرى.',
            }),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRefreshingReaderPosition = false);
      }
    }
  }

  Future<String?> _resolveRecitationDirectUrl() async =>
      _recitationUrlFor(_activeBoard, _activeBoard.pageNumber ?? _currentPage);

  String? _recitationUrlFor(Board board, int page) {
    final selectedReciter = context.read<ReciterProvider>().selectedReciter;
    String url;
    if (selectedReciter != null && page > 0) {
      url = selectedReciter.buildPageAudioUrl(page);
    } else {
      url = board.audioUrl;
      if (url.isEmpty && page > 0) url = QuranLibrary.getAudioUrl(page);
    }
    final direct = _convertToDirectLink(url);
    return direct.isNotEmpty ? direct : null;
  }

  /// Opens a page's recitation from the device, then from the copy fetched
  /// while the previous page was playing, then from the network.
  /// [isCurrent] stops a failed copy from starting a page the reader has left;
  /// the result is then false.
  Future<bool> _openRecitation(
    String url, {
    required bool Function() isCurrent,
    bool autoPlay = true,
  }) async {
    Future<bool> open(ap.Source source) async {
      await (autoPlay
          ? _audioPlayer.play(source)
          : _audioPlayer.setSource(source));
      return true;
    }

    final service = DownloadService();
    if (kIsWeb && service.hasFileSync(url)) {
      final bytes = await service.getLocalFileBytes(url);
      if (!mounted || !isCurrent()) return false;
      return open(ap.BytesSource(bytes!));
    }
    final localPath = service.getLocalFilePathSync(url);
    if (localPath != null) return open(ap.DeviceFileSource(localPath));

    final preloaded = _recitationPreloader.bytesFor(url);
    if (preloaded != null) {
      try {
        return await open(ap.BytesSource(preloaded, mimeType: 'audio/mpeg'));
      } catch (error) {
        debugPrint('Preloaded recitation failed, streaming instead: $error');
        _recitationPreloader.forget(url);
        if (!mounted || !isCurrent()) return false;
      }
    }
    return open(ap.UrlSource(url));
  }

  /// The page that follows, without consuming a repeat cycle.
  Board? _peekNextRecitationBoard() {
    final isContinuous = _isContinuousPlay || _isFullscreenContinuous;
    final settings = _continuousPlaybackSettings;
    final repeats =
        settings != null &&
        (settings.repeatCount == 0 ||
            _continuousPlaybackCyclesCompleted + 1 < settings.repeatCount);
    if (isContinuous && _usesScheduledPlanPlayback) {
      final boards = _continuousPlanPlaybackBoards.isNotEmpty
          ? _continuousPlanPlaybackBoards
          : _scheduledPlanPlaybackBoards;
      final index = boards.indexWhere(
        (board) => _isSameBoard(board, _activeBoard),
      );
      if (index < 0) return null;
      if (index < boards.length - 1) return boards[index + 1];
      return repeats ? boards.first : null;
    }
    var index = _currentIndex + 1;
    if (isContinuous &&
        settings != null &&
        _currentIndex >= _continuousPlaybackEndIndex) {
      if (!repeats) return null;
      index = _continuousPlaybackStartIndex;
    }
    return index >= 0 && index < _allBoards.length ? _allBoards[index] : null;
  }
}
