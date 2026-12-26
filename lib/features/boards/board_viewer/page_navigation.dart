// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Moves between pages, parts and plan pages.
extension _PageNavigation on _BoardViewerScreenState {
  // ط¯ط§ظ„ط© ط°ظƒظٹط© ظ„ط¬ظ„ط¨ ظƒظ„ ط£ظ„ظˆط§ط­ ط§ظ„ط¬ط²ط، ظˆطھط±طھظٹط¨ظ‡ط§
  Future<void> _fetchPartData() async {
    final generation = ++_partDataLoadGeneration;
    try {
      int pId = widget.partId ?? (_initialRequestedBoard?.partId ?? 1);

      // For session mode without explicit partId, read from session doc
      if (widget.sessionMode &&
          widget.sessionId != null &&
          pId == 1 &&
          widget.partId == null) {
        final sessionDoc = await FirebaseFirestore.instance
            .collection('sessions')
            .doc(widget.sessionId!)
            .get();
        if (sessionDoc.exists) {
          final data = sessionDoc.data()!;
          final segments = data['segments'];
          if (segments is List && segments.isNotEmpty) {
            final first = segments.first;
            if (first is Map<String, dynamic>) {
              pId = (first['partId'] as int?) ?? pId;
            }
          }
        }
      }

      final query = await _loadBoardsForPart(pId);

      if (!mounted || generation != _partDataLoadGeneration) return;
      // A page jump only knows the page number, so the part's real board must
      // replace that placeholder instead of being matched against it.
      final resolvedBoard =
          _usesDuePageNavigation &&
              _allBoards.isNotEmpty &&
              !_requestedBoardIsPageAnchor
          ? _activeBoard
          : null;
      final resolvedIndex = resolvedBoard == null
          ? -1
          : query.indexWhere((board) => _isSameBoard(board, resolvedBoard));
      if (resolvedBoard != null && resolvedIndex < 0) {
        // A stale or partial catalog response cannot replace the due page.
        return;
      }
      if (resolvedBoard != null) {
        // Enrich navigation without resetting the resolved page or replacing
        // the Tadabbur content frozen in its manifest.
        final boards = List<Board>.of(query);
        boards[resolvedIndex] = resolvedBoard;
        setState(() {
          _allBoards = boards;
          _currentIndex = resolvedIndex;
          _isLoading = false;
        });
        return;
      }
      setState(() {
        if (query.isNotEmpty) {
          _allBoards = query;
          _currentIndex = _resolveRequestedIndex(_allBoards);
        }
        _isLoading = false;
      });
      _setupBoardState();
    } catch (e) {
      debugPrint("Error fetching part data: $e");
      if (mounted && generation == _partDataLoadGeneration) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<List<Board>> _loadBoardsForPart(int partId) async {
    final result = await FirestoreService().loadBoardsForParts({partId});
    final boards = result.boardsByPart[partId]!;
    boards.sort(
      (a, b) =>
          (a.pageNumber ?? a.boardId).compareTo(b.pageNumber ?? b.boardId),
    );
    return boards;
  }

  Future<void> _animateToBoard(
    int targetIndex, {
    List<Board>? targetBoards,
  }) async {
    if (widget.sessionMode && targetBoards != null) return;
    final navigationBoards = targetBoards ?? _allBoards;
    if (_isFlipping ||
        targetIndex < 0 ||
        targetIndex >= navigationBoards.length)
      return;

    if (_showTadabbur) _closeTadabburOverlay();
    // The video belongs to the page being left.
    if (_isVideoPanelOpen && _isTadabburVideoPlayback) _closeExplanationPanel();
    _stopTadabburReading();
    _readFlashTimer?.cancel();
    if (_showReadFlash) setState(() => _showReadFlash = false);

    _targetIndex = targetIndex;
    final currentBoard = _allBoards[_currentIndex];
    final targetBoard = navigationBoards[targetIndex];
    final pageNum = currentBoard.pageNumber;
    _fromImageUrl = pageNum != null
        ? _convertToDirectLink(QuranLibrary.getPageUrl(pageNum, _useMadina))
        : null;
    _fromFallbackUrl = pageNum != null
        ? _convertToDirectLink(
            QuranLibrary.getFallbackPageUrl(pageNum, _useMadina),
          )
        : null;
    _isFlipForward =
        targetBoards != null &&
            currentBoard.pageNumber != null &&
            targetBoard.pageNumber != null
        ? targetBoard.pageNumber! > currentBoard.pageNumber!
        : targetIndex > _currentIndex;
    setState(() {
      if (targetBoards != null) _allBoards = targetBoards;
      _currentIndex = _targetIndex;
      _isFlipping = true;
    });
    await _pageFlip.forward();
    if (!mounted) return;
    _resetZoom();
    setState(() {
      _isFlipping = false;
      _isBoardListExpanded = false;
    });
    _pageFlip.reset();
    _setupBoardState();
    final assignmentIndex = assignedBoardIndex(
      targetBoard,
      widget.requiredBoards,
    );
    final callbackIndex =
        widget.requiredBoards == null || widget.requiredBoards!.isEmpty
        ? _currentIndex
        : assignmentIndex;
    if (widget.sessionMode &&
        widget.isAssistantMode &&
        widget.competitionId == null &&
        widget.sessionId != null &&
        callbackIndex >= 0) {
      context.read<SessionProvider>().updateSessionBoardIndex(
        widget.sessionId!,
        callbackIndex,
      );
    }
    if (callbackIndex >= 0) widget.onBoardChanged?.call(callbackIndex);
    widget.onBoardChangedWithBoard?.call(targetBoard);
    unawaited(_applyPendingSessionBoardAssignment());
  }

  Future<void> _navigateToBoardRecord(Board targetBoard) async {
    final currentIndex = _allBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (currentIndex >= 0) {
      await _animateToBoard(currentIndex);
      return;
    }
    if (widget.sessionMode) return;

    final targetBoards = await _loadBoardsForPart(targetBoard.partId);
    if (!mounted || targetBoards.isEmpty) return;
    final targetIndex = targetBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (targetIndex < 0) return;

    final refreshedCurrentIndex = _allBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (refreshedCurrentIndex >= 0) {
      await _animateToBoard(refreshedCurrentIndex);
      return;
    }
    if (_allBoards.isEmpty) {
      // A session snapshot can arrive before the initial part query finishes.
      // Install its assigned target directly and invalidate that older query.
      _partDataLoadGeneration++;
      setState(() {
        _allBoards = targetBoards;
        _currentIndex = targetIndex;
        _isLoading = false;
        _isBoardListExpanded = false;
      });
      _setupBoardState();
      final assignmentIndex = assignedBoardIndex(
        targetBoard,
        widget.requiredBoards,
      );
      final callbackIndex =
          widget.requiredBoards == null || widget.requiredBoards!.isEmpty
          ? targetIndex
          : assignmentIndex;
      if (callbackIndex >= 0) widget.onBoardChanged?.call(callbackIndex);
      widget.onBoardChangedWithBoard?.call(targetBoard);
      unawaited(_applyPendingSessionBoardAssignment());
      return;
    }
    await _animateToBoard(targetIndex, targetBoards: targetBoards);
  }

  Future<void> _navigateToNextBoard() async {
    if (!widget.sessionMode && widget.mode == AppMode.planReading) {
      final nextUnreadBoard = await _nextUnreadReadingPlanBoard();
      if (nextUnreadBoard != null) {
        await _navigateManuallyToPlanBoard(nextUnreadBoard);
        return;
      }
    }

    final nextIndex = nextManualBoardIndex(
      mushafBoards: _allBoards,
      currentBoard: _activeBoard,
    );
    if (nextIndex != null) {
      _stopDockOnManualNavigation();
      if (_isPageSoundEnabled) {
        _sfxPlayer.stop().then(
          (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
        );
      }
      await _animateToBoard(nextIndex);
      return;
    }

    // At the end of the current part: transition to next part in Quran
    if (_allowsFreeMushafNavigation && _activeBoard.partId < 30) {
      await _navigateToNextPartStart();
    }
  }

  Future<void> _navigateToNextPartStart() async {
    final nextPartId = _activeBoard.partId + 1;
    _stopDockOnManualNavigation();
    if (_isPageSoundEnabled) {
      _sfxPlayer.stop().then(
        (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
      );
    }
    try {
      final nextPartBoards = await _loadBoardsForPart(nextPartId);
      if (nextPartBoards.isEmpty || !mounted) return;
      await _animateToBoard(0, targetBoards: nextPartBoards);
    } catch (e) {
      debugPrint('Failed to load next part: $e');
    }
  }

  Future<void> _navigateManuallyToPlanBoard(Board targetBoard) async {
    _stopDockOnManualNavigation();
    if (_isPageSoundEnabled) {
      _sfxPlayer.stop().then(
        (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
      );
    }
    final targetIndex = _allBoards.indexWhere(
      (board) => _isSameBoard(board, targetBoard),
    );
    if (targetIndex >= 0) {
      await _animateToBoard(targetIndex);
    } else {
      await _navigateToPlanPlaybackBoard(targetBoard);
    }
  }

  Future<void> _navigateToPreviousBoard() async {
    if (_currentIndex > 0) {
      _stopDockOnManualNavigation();
      if (_isPageSoundEnabled) {
        _sfxPlayer.stop().then(
          (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
        );
      }
      await _animateToBoard(_currentIndex - 1);
      return;
    }

    // At the beginning of current part: transition to end of previous part
    if (_allowsFreeMushafNavigation && _activeBoard.partId > 1) {
      await _navigateToPreviousPartEnd();
    }
  }

  Future<void> _navigateToPreviousPartEnd() async {
    final prevPartId = _activeBoard.partId - 1;
    _stopDockOnManualNavigation();
    if (_isPageSoundEnabled) {
      _sfxPlayer.stop().then(
        (_) => _sfxPlayer.play(AssetSource('audio/page-flip.mp3')),
      );
    }
    try {
      final prevPartBoards = await _loadBoardsForPart(prevPartId);
      if (prevPartBoards.isEmpty || !mounted) return;
      final targetIndex = prevPartBoards.length - 1;
      await _animateToBoard(targetIndex, targetBoards: prevPartBoards);
    } catch (e) {
      debugPrint('Failed to load previous part: $e');
    }
  }
}
