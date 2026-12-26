// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../recitation_request_dialog.dart';

/// Which pages and extras are selected.
extension _RequestSelection on _RecitationRequestDialogState {
  Future<void> _changeExtraCount(
    int partId, {
    required bool forNew,
    required int delta,
  }) async {
    if (!_extraSelectionEnabled ||
        _plan == null ||
        _loadingExtraSuggestion ||
        !_canRequestExtraForPart(partId)) {
      return;
    }
    final extraMap = forNew
        ? _extraNewBoardIdsByPart
        : _extraReviewBoardIdsByPart;
    final selectedMap = forNew
        ? _selectedNewBoardIdsByPart
        : _selectedReviewBoardIdsByPart;
    final currentIds = Set<int>.of(extraMap[partId] ?? const {});
    final desiredCount = (currentIds.length + delta) < 0
        ? 0
        : currentIds.length + delta;
    if (desiredCount == currentIds.length) return;

    if (desiredCount < currentIds.length) {
      final idsToRemove = currentIds.toList()..sort();
      final keep = idsToRemove.take(desiredCount).toSet();
      final selected = Set<int>.of(selectedMap[partId] ?? const {});
      selected.removeWhere(
        (id) => currentIds.contains(id) && !keep.contains(id),
      );
      setState(() {
        extraMap[partId] = keep;
        selectedMap[partId] = selected;
        _selectionCustomized = true;
      });
      return;
    }

    final position = _plan!.positionForPart(partId);
    if (position == null) return;

    setState(() {
      _loadingExtraSuggestion = true;
      _selectionCustomized = true;
    });
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final inputKey =
          '${user.uid}|${_plan!.id}|${_plan!.planType}|${PlanCalendar.today(_plan!.calendarTimeZoneId)}';
      if (inputKey != _extraInputsKey) {
        _extraInputsKey = inputKey;
        _extraEvaluationsSnapshot = null;
        _extraSessionsSnapshot = null;
        _extraBoardsSnapshots.clear();
      }
      final futures = <Future<QuerySnapshot<Map<String, dynamic>>>>[];
      final missing = <String>[];
      if (_extraEvaluationsSnapshot == null) {
        missing.add('evaluations');
        futures.add(
          FirebaseFirestore.instance
              .collection('students')
              .doc(user.uid)
              .collection('evaluations')
              .get(),
        );
      }
      if (_plan!.planType == 'reading' && _extraSessionsSnapshot == null) {
        missing.add('sessions');
        futures.add(
          FirebaseFirestore.instance
              .collection('sessions')
              .where('studentUid', isEqualTo: user.uid)
              .where('status', isEqualTo: 'completed')
              .get(),
        );
      }
      if (!_extraBoardsSnapshots.containsKey(partId)) {
        missing.add('boards');
        futures.add(
          FirebaseFirestore.instance
              .collection('boards')
              .where('partId', isEqualTo: partId)
              .get(),
        );
      }
      final results = await Future.wait(futures);
      for (var i = 0; i < missing.length; i++) {
        switch (missing[i]) {
          case 'evaluations':
            _extraEvaluationsSnapshot = results[i];
          case 'sessions':
            _extraSessionsSnapshot = results[i];
          case 'boards':
            _extraBoardsSnapshots[partId] = results[i];
        }
      }
      final evalsSnapshot = _extraEvaluationsSnapshot!;
      final sessionsSnapshot = _plan!.planType == 'reading'
          ? _extraSessionsSnapshot
          : null;
      final boardSnapshot = _extraBoardsSnapshots[partId]!;
      final allBoards = <int, Board>{};
      final allIds = <int>[];
      final boardIdByDocId = <String, int>{};
      for (final doc in boardSnapshot.docs) {
        final board = Board.fromFirestore(doc.id, doc.data());
        allBoards[board.boardId] = board;
        allIds.add(board.boardId);
        boardIdByDocId[doc.id] = board.boardId;
      }
      allIds.sort();

      final officialNew = _scheduledNewBoardIdsByPart[partId] ?? const <int>{};
      final officialReview =
          _scheduledReviewBoardIdsByPart[partId] ?? const <int>{};
      final desiredNewCount = forNew ? desiredCount : currentIds.length;
      final desiredReviewCount = forNew
          ? (_extraReviewBoardIdsByPart[partId]?.length ?? 0)
          : desiredCount;
      final firstBoardId = allIds.isEmpty ? 1 : allIds.first;
      final rotationParts =
          position.lastRotatedBoardKey?.split(':') ?? const [];
      final partRotationId =
          rotationParts.length == 2 && int.tryParse(rotationParts[0]) == partId
          ? int.tryParse(rotationParts[1])
          : (position.partId == partId ? position.lastRotatedBoardId : null);
      final assignmentFreePosition = MemorizationPosition(
        id: position.id,
        partId: partId,
        startBoardId: position.partId == partId
            ? position.startBoardId
            : firstBoardId,
        currentBoardId: position.partId == partId
            ? position.currentBoardId
            : firstBoardId,
        schedule: position.schedule,
        lastRotatedBoardId: partRotationId,
      );
      final expanded = await PlanBoardSuggestionService.suggestForPosition(
        studentUid: user.uid,
        plan: _plan!,
        position: assignmentFreePosition,
        allBoards: allBoards,
        allIds: allIds,
        boardIdByDocId: boardIdByDocId,
        evalsSnapshot: evalsSnapshot,
        sessionDocs: sessionsSnapshot?.docs ?? const <QueryDocumentSnapshot>[],
        effectiveScheduleDate:
            PlanBoardSuggestionService.effectivePlanScheduleDate(
              _plan!,
              referenceDate: DateTime.now(),
            ),
        newBoardCountOverride: officialNew.length + desiredNewCount,
        reviewBoardCountOverride: officialReview.length + desiredReviewCount,
      );

      final currentExtraNew = _extraNewBoardIdsByPart[partId] ?? const <int>{};
      final currentExtraReview =
          _extraReviewBoardIdsByPart[partId] ?? const <int>{};
      final selectedNew = _selectedNewBoardIdsByPart[partId] ?? const <int>{};
      final selectedReview =
          _selectedReviewBoardIdsByPart[partId] ?? const <int>{};
      final blockedNew = <int>{
        ...selectedNew.difference(currentExtraNew),
        ...selectedReview.difference(currentExtraReview),
        ...currentExtraReview,
      };
      final blockedReview = <int>{
        ...selectedNew.difference(currentExtraNew),
        ...selectedReview.difference(currentExtraReview),
        ...currentExtraNew,
      };

      final suggestedNew = resizeExtraBoardSelection(
        current: currentExtraNew,
        desired: desiredNewCount,
        candidates: expanded.newBoards.map((board) => board.boardId),
        blocked: blockedNew,
      );
      final suggestedReview = resizeExtraBoardSelection(
        current: currentExtraReview,
        desired: desiredReviewCount,
        candidates: expanded.reviewBoards.map((board) => board.boardId),
        blocked: blockedReview,
      );

      if (!mounted) return;
      setState(() {
        _extraNewBoardIdsByPart[partId] = suggestedNew;
        _extraReviewBoardIdsByPart[partId] = suggestedReview;
        _selectedNewBoardIdsByPart[partId] = {...officialNew, ...suggestedNew};
        _selectedReviewBoardIdsByPart[partId] = {
          ...officialReview,
          ...suggestedReview,
        };
      });
    } catch (error) {
      debugPrint('Error loading extra suggestions for part $partId: $error');
    } finally {
      if (mounted) setState(() => _loadingExtraSuggestion = false);
    }
  }

  bool get _canRequestExtraSelection =>
      _selectedPartIds.isNotEmpty &&
      _selectedPartIds.every(_canRequestExtraForPart);

  void _clearExtraSelections() {
    for (final partId in _selectedPartIds) {
      final officialNew = _scheduledNewBoardIdsByPart[partId] ?? const <int>{};
      final officialReview =
          _scheduledReviewBoardIdsByPart[partId] ?? const <int>{};
      _selectedNewBoardIdsByPart[partId] = Set.of(officialNew);
      _selectedReviewBoardIdsByPart[partId] = Set.of(officialReview);
      _extraNewBoardIdsByPart[partId] = {};
      _extraReviewBoardIdsByPart[partId] = {};
    }
  }

  Map<int, Set<int>> _selectionMap(_RecitationBoardCategory category) {
    switch (category) {
      case _RecitationBoardCategory.newBoards:
        return _selectedNewBoardIdsByPart;
      case _RecitationBoardCategory.oldReview:
        return _selectedReviewBoardIdsByPart;
      case _RecitationBoardCategory.nearReview:
        return _selectedNearReviewBoardIdsByPart;
      case _RecitationBoardCategory.reinforcement:
        return _selectedReinforcementBoardIdsByPart;
    }
  }

  String _categoryTitle(_RecitationBoardCategory category) {
    switch (category) {
      case _RecitationBoardCategory.newBoards:
        return (_plan?.planType ?? widget.planType) == 'reading'
            ? 'التلاوة'
            : 'الجديد';
      case _RecitationBoardCategory.oldReview:
        return 'المراجعة القديمة';
      case _RecitationBoardCategory.nearReview:
        return 'المراجعة القريبة';
      case _RecitationBoardCategory.reinforcement:
        return 'التثبيت';
    }
  }

  Color _categoryAccent(_RecitationBoardCategory category) {
    switch (category) {
      case _RecitationBoardCategory.newBoards:
        return AppPalette.of(context).accent;
      case _RecitationBoardCategory.oldReview:
        return AppPalette.of(context).warning;
      case _RecitationBoardCategory.nearReview:
        return AppPalette.of(context).info;
      case _RecitationBoardCategory.reinforcement:
        return AppPalette.of(context).danger;
    }
  }

  int _selectionCount(Map<int, Set<int>> selection) =>
      selection.values.fold<int>(0, (total, boards) => total + boards.length);

  List<int> _partsWithSelection(Map<int, Set<int>> selection) {
    final parts =
        selection.entries
            .where((entry) => entry.value.isNotEmpty)
            .map((entry) => entry.key)
            .toList()
          ..sort();
    return parts;
  }

  String _partName(int partId) =>
      'الجزء $partId - ${RecitationRequestDialog.partLabels[partId - 1]}';

  void _toggleBoardSelection(
    _RecitationBoardCategory category,
    int partId,
    int boardId,
    bool selected,
  ) {
    _selectionCustomized = true;
    setState(() {
      for (final otherCategory in _RecitationBoardCategory.values) {
        if (otherCategory == category) continue;
        final otherSelection = Set<int>.of(
          _selectionMap(otherCategory)[partId] ?? const <int>{},
        )..remove(boardId);
        _selectionMap(otherCategory)[partId] = otherSelection;
      }
      final current = Set<int>.of(
        _selectionMap(category)[partId] ?? const <int>{},
      );
      if (selected) {
        current.add(boardId);
      } else {
        current.remove(boardId);
      }
      _selectionMap(category)[partId] = current;
    });
  }
}
