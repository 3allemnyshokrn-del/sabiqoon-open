import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/study_plan_provider.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../../core/models/models.dart';
import '../../core/services/plan_board_suggestion_service.dart';
import '../../core/utils/extra_board_selection.dart';
import '../../core/utils/plan_calendar.dart';

import '../social/social_screen.dart';
import '../../core/ui/app_notice.dart';

enum _RecitationBoardCategory {
  newBoards,
  oldReview,
  nearReview,
  reinforcement,
}

class RecitationRequestDialog extends StatefulWidget {
  final String? competitionId;
  final String planType;
  final Map<int, List<int>> initialExtraNewBoardIdsByPart;
  final Map<int, List<int>> initialExtraReadingBoardIdsByPart;
  final VoidCallback? onRequestSubmitted;

  const RecitationRequestDialog({
    super.key,
    this.competitionId,
    this.planType = 'memorization',
    this.initialExtraNewBoardIdsByPart = const {},
    this.initialExtraReadingBoardIdsByPart = const {},
    this.onRequestSubmitted,
  });

  static const partLabels = [
    'الم', 'سيقول', 'تلك الرسل', 'لن تنالوا', 'والمحصنات',
    'لا يحب الله', 'وإذا سمعوا', 'ولو أننا', 'قال الملأ', 'واعلموا',
    'يعتذرون', 'وما من دابة', 'وما أبرئ', 'ربما', 'سبحان',
    'قال ألم', 'اقترب', 'قد أفلح', 'وقال الذين', 'أمن خلق',
    'اتل ما أوحي', 'ومن يقنت', 'وما لي', 'فمن أظلم', 'إليه يرد',
    'حم', 'قال فما خطبكم', 'قد سمع', 'تبارك', 'عمّ',
  ];

  @override
  State<RecitationRequestDialog> createState() =>
      _RecitationRequestDialogState();
}

class _RecitationRequestDialogState extends State<RecitationRequestDialog> {
  final Set<int> _selectedPartIds = {};
  final Set<String> _expandedSections = {};
  final Map<int, Set<int>> _selectedNewBoardIdsByPart = {};
  final Map<int, Set<int>> _selectedReviewBoardIdsByPart = {};
  final Map<int, Set<int>> _selectedNearReviewBoardIdsByPart = {};
  final Map<int, Set<int>> _selectedReinforcementBoardIdsByPart = {};
  final Map<int, Map<int, String>> _boardNamesByPart = {};
  final Map<int, List<int>> _allBoardIdsByPart = {};
  final Map<int, Set<int>> _scheduledNewBoardIdsByPart = {};
  final Map<int, Set<int>> _scheduledReviewBoardIdsByPart = {};
  final Map<int, Set<int>> _extraNewBoardIdsByPart = {};
  final Map<int, Set<int>> _extraReviewBoardIdsByPart = {};
  String? _extraInputsKey;
  QuerySnapshot<Map<String, dynamic>>? _extraEvaluationsSnapshot;
  QuerySnapshot<Map<String, dynamic>>? _extraSessionsSnapshot;
  final Map<int, QuerySnapshot<Map<String, dynamic>>> _extraBoardsSnapshots = {};
  bool _extraSelectionEnabled = false;
  bool _loadingExtraSuggestion = false;
  bool _isSubmitting = false;
  bool _selectionCustomized = false;
  bool _isPreparing = true;
  bool _loadingSuggestion = true;
  String? _preparationError;
  String? _preparationNotice;
  StudyPlan? _plan;
  List<Map<String, dynamic>> _assistantsProfiles = [];
  String? _selectedAssistantUid;
  String? _selectedAssistantName;
  int _validityHours = 1;
  bool _isScheduled = false;
  DateTime? _selectedDate;
  TimeOfDay? _selectedTime;
  bool _isRecurring = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPlan());
  }

  Future<void> _loadPlan() async {
    if (mounted) {
      setState(() {
        _isPreparing = true;
        _loadingSuggestion = true;
        _selectionCustomized = false;
        _expandedSections.clear();
        _preparationError = null;
        _preparationNotice = null;
        _plan = null;
        _selectedPartIds.clear();
        _selectedNewBoardIdsByPart.clear();
        _selectedReviewBoardIdsByPart.clear();
        _selectedNearReviewBoardIdsByPart.clear();
        _selectedReinforcementBoardIdsByPart.clear();
        _boardNamesByPart.clear();
        _allBoardIdsByPart.clear();
        _scheduledNewBoardIdsByPart.clear();
        _scheduledReviewBoardIdsByPart.clear();
        _extraNewBoardIdsByPart.clear();
        _extraReviewBoardIdsByPart.clear();
        _extraInputsKey = null;
        _extraEvaluationsSnapshot = null;
        _extraSessionsSnapshot = null;
        _extraBoardsSnapshots.clear();
        _extraSelectionEnabled = false;
        _loadingExtraSuggestion = false;
      });
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) {
        setState(() {
          _isPreparing = false;
          _loadingSuggestion = false;
          _preparationError =
              'تعذر تحديد المستخدم الحالي. يرجى المحاولة مرة أخرى.';
        });
      }
      return;
    }
    final provider = context.read<StudyPlanProvider>();

    // Fetch assistants
    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      final ids = List<String>.from(userDoc.data()?['assistants'] ?? []);
      final cleanIds = ids
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toList();
      if (cleanIds.isNotEmpty) {
        final profiles = <Map<String, dynamic>>[];
        for (var i = 0; i < cleanIds.length; i += 10) {
          final chunk = cleanIds.skip(i).take(10).toList();
          final querySnapshot = await FirebaseFirestore.instance
              .collection('publicProfiles')
              .where('uid', whereIn: chunk)
              .limit(10)
              .get();
          profiles.addAll(querySnapshot.docs.map((doc) => doc.data()));
        }
        if (mounted) {
          setState(() {
            _assistantsProfiles = profiles;
          });
        }
      }
    } catch (e) {
      debugPrint('Error fetching assistants: $e');
    }

    final plan = await provider.loadPlanForScheduling(
      user.uid,
      planType: widget.planType,
    );
    if (!mounted) return;
    if (plan == null) {
      if (provider.error != null) {
        setState(() {
          _isPreparing = false;
          _loadingSuggestion = false;
          _preparationError = widget.planType == 'reading'
              ? 'تعذر تحميل خطة التلاوة. يرجى المحاولة مرة أخرى.'
              : 'تعذر تحميل خطة الحفظ. يرجى المحاولة مرة أخرى.';
        });
      } else {
        setState(() {
          _isPreparing = false;
          _loadingSuggestion = false;
          _preparationNotice = widget.planType == 'reading'
              ? 'لا توجد خطة تلاوة حالية؛ اختر الأجزاء يدويًا.'
              : 'لا توجد خطة حفظ حالية؛ اختر الأجزاء يدويًا.';
        });
      }
      return;
    }

    final referenceInstant = DateTime.now();
    final today = PlanCalendar.today(
      plan.calendarTimeZoneId,
      instant: referenceInstant,
    );
    final effectiveScheduleDate =
        PlanBoardSuggestionService.effectivePlanScheduleDate(
          plan,
          referenceDate: referenceInstant,
        );
    final hasScheduleToday = plan.positions.any(
      (position) => position.getScheduleForDate(today) != null,
    );
    if (!hasScheduleToday) {
      if (effectiveScheduleDate != null) {
        final nextDate = effectiveScheduleDate;
        final day = DayOfWeekExtension.fromWeekdayIndex(nextDate.weekday);
        _preparationNotice =
            'اليوم خارج أيام الخطة؛ يظهر لك مقرر ${day.arabicName} القادم.';
      }
    }

    setState(() {
      _plan = plan;
      _loadingSuggestion = true;
    });

    ScheduledBoardsResult? preparedSchedule;
    try {
      preparedSchedule = await provider.getTodayScheduledBoards(
        studentUid: user.uid,
        plan: plan,
        referenceDate: today,
      );
      if (preparedSchedule.reviewUnavailablePartIds.isNotEmpty) {
        final parts = preparedSchedule.reviewUnavailablePartIds.toList()
          ..sort();
        _preparationNotice =
            'لا توجد حاليًا صفحات مؤهلة للمراجعة القديمة في الجزء/الأجزاء '
            '${parts.join('، ')}. سيُحتفظ بإعداد المراجعة، وتبدأ تلقائيًا '
            'بعد تأهل الصفحات، بينما يستمر الجديد والمراجعة القريبة والتثبيت '
            'بصورة طبيعية.';
      }
    } catch (e) {
      debugPrint('Error loading recitation preparation data: $e');
      if (mounted) {
        setState(() {
          _isPreparing = false;
          _loadingSuggestion = false;
          _preparationError =
              'تعذر تحميل بيانات التقدم. يرجى المحاولة مرة أخرى.';
        });
      }
      return;
    }

    if (!mounted) return;

    if (plan.planType == 'reading') {
      var hasAssignedReadingPage = false;
      var hasUnreadAssignedReadingPage = false;
      for (final partId in plan.orderedRouteParts.toSet()) {
        final assignedBoards = preparedSchedule.newBoards
            .where((board) => board.partId == partId)
            .where((board) => board.id != null)
            .toList();
        if (assignedBoards.isEmpty) continue;
        hasAssignedReadingPage = true;
        final completedIds =
            preparedSchedule.completedReadingBoardIdsByPart[partId] ??
            const <int>{};
        if (assignedBoards.any(
          (board) => !completedIds.contains(board.boardId),
        )) {
          hasUnreadAssignedReadingPage = true;
          break;
        }
      }
      if (hasAssignedReadingPage && !hasUnreadAssignedReadingPage) {
        _preparationNotice =
            'مقرر التلاوة لليوم اتقري كله؛ تقدر تختار صفحات إضافية، وهتفضل منفصلة عن المقرر.';
      }
    }

    // Pre-select the complete target route and prepare its boards together.
    final partIds = plan.orderedRouteParts.toSet().toList()..sort();
    for (final partId in partIds) {
      _selectedPartIds.add(partId);
      _selectedNewBoardIdsByPart[partId] = {};
      _selectedReviewBoardIdsByPart[partId] = {};
      _selectedNearReviewBoardIdsByPart[partId] = {};
      _selectedReinforcementBoardIdsByPart[partId] = {};
    }

    final loadedResults = await Future.wait(
      partIds.map(
        (partId) => _loadBoardsAndSuggest(
          plan,
          partId,
          preparedSchedule: preparedSchedule,
          effectiveScheduleDate: effectiveScheduleDate,
        ),
      ),
    );
    final failedPartIndex = loadedResults.indexWhere((loaded) => !loaded);
    if (failedPartIndex != -1) {
      if (mounted) {
        setState(() {
          _isPreparing = false;
          _loadingSuggestion = false;
          _preparationError =
              'تعذر تحميل صفحات الجزء ${partIds[failedPartIndex]}. يرجى المحاولة مرة أخرى.';
        });
      }
      return;
    }

    var hasInitialExtraSelection = false;
    final initialExtraByPart = <int, List<int>>{
      ...(widget.planType == 'reading'
          ? widget.initialExtraReadingBoardIdsByPart
          : widget.initialExtraNewBoardIdsByPart),
    };
    for (final entry in initialExtraByPart.entries) {
      final partId = entry.key;
      if (!_allBoardIdsByPart.containsKey(partId)) continue;
      final officialIds = <int>{
        ...(_scheduledNewBoardIdsByPart[partId] ?? const <int>{}),
        ...(_scheduledReviewBoardIdsByPart[partId] ?? const <int>{}),
        ...(_selectedNearReviewBoardIdsByPart[partId] ?? const <int>{}),
        ...(_selectedReinforcementBoardIdsByPart[partId] ?? const <int>{}),
      };
      final extraIds = entry.value
          .where(
            (id) =>
                _allBoardIdsByPart[partId]!.contains(id) &&
                !officialIds.contains(id),
          )
          .toSet();
      if (extraIds.isEmpty) continue;
      _extraNewBoardIdsByPart[partId] = extraIds;
      _selectedNewBoardIdsByPart[partId] = {
        ...(_selectedNewBoardIdsByPart[partId] ?? const <int>{}),
        ...extraIds,
      };
      hasInitialExtraSelection = true;
    }

    if (mounted) {
      setState(() {
        _extraSelectionEnabled = hasInitialExtraSelection;
        _selectionCustomized = hasInitialExtraSelection;
        _loadingSuggestion = false;
        _isPreparing = false;
      });
    }
  }

  Future<bool> _loadBoardsAndSuggest(
    StudyPlan? plan,
    int partId, {
    QuerySnapshot? evalsSnapshot,
    QuerySnapshot? sessionsSnapshot,
    ScheduledBoardsResult? preparedSchedule,
    DateTime? effectiveScheduleDate,
  }) async {
    try {
      final hasPreparedBoards =
          preparedSchedule?.allBoardsByPart.containsKey(partId) ?? false;
      final boardsForPart = hasPreparedBoards
          ? preparedSchedule!.allBoardsByPart[partId]!
          : (await FirebaseFirestore.instance
                    .collection('boards')
                    .where('partId', isEqualTo: partId)
                    .get())
                .docs
                .map((doc) => Board.fromFirestore(doc.id, doc.data()))
                .toList();
      if (!mounted) return false;

      final allIds = <int>[];
      final boardNames = <int, String>{};
      final boardIdByDocId = <String, int>{};
      for (final board in boardsForPart) {
        allIds.add(board.boardId);
        boardNames[board.boardId] = board.title.isNotEmpty
            ? board.title
            : 'صفحة ${board.boardId}';
        if (board.id != null) boardIdByDocId[board.id!] = board.boardId;
      }
      allIds.sort();

      final newSuggested = <int>{};
      final reviewSuggested = <int>{};
      final nearReviewSuggested = <int>{};
      final reinforcementSuggested = <int>{};

      if (plan != null) {
        QuerySnapshot? resolvedEvalsSnapshot;
        QuerySnapshot? resolvedSessionsSnapshot;
        late final ScheduledBoardsResult result;
        if (preparedSchedule != null) {
          result = ScheduledBoardsResult(
            newBoards: preparedSchedule.newBoards
                .where((board) => board.partId == partId)
                .toList(),
            reviewBoards: preparedSchedule.reviewBoards
                .where((board) => board.partId == partId)
                .toList(),
            nearReviewBoards: preparedSchedule.nearReviewBoards
                .where((board) => board.partId == partId)
                .toList(),
            reinforcementBoards: preparedSchedule.reinforcementBoards
                .where((board) => board.partId == partId)
                .toList(),
            reviewUnavailablePartIds:
                preparedSchedule.reviewUnavailablePartIds.contains(partId)
                ? {partId}
                : const {},
          );
        } else {
          resolvedEvalsSnapshot =
              evalsSnapshot ??
              await FirebaseFirestore.instance
                  .collection('students')
                  .doc(FirebaseAuth.instance.currentUser!.uid)
                  .collection('evaluations')
                  .get();
          if (plan.planType == 'reading') {
            resolvedSessionsSnapshot =
                sessionsSnapshot ??
                await FirebaseFirestore.instance
                    .collection('sessions')
                    .where(
                      'studentUid',
                      isEqualTo: FirebaseAuth.instance.currentUser!.uid,
                    )
                    .where('status', isEqualTo: 'completed')
                    .get();
          }
          final allBoards = <int, Board>{};
          for (final board in boardsForPart) {
            allBoards[board.boardId] = board;
          }
          final owner = plan.positionForPart(partId) ?? plan.positions.first;
          final localStartBoardId = partId == owner.partId
              ? owner.startBoardId
              : (allIds.isEmpty ? 1 : allIds.first);
          List<int> localPendingIds(List<String> keys, List<int> legacy) {
            final ids = <int>[];
            for (final key in keys) {
              final pieces = key.split(':');
              if (pieces.length == 2 && int.tryParse(pieces[0]) == partId) {
                final id = int.tryParse(pieces[1]);
                if (id != null) ids.add(id);
              }
            }
            return ids.isNotEmpty
                ? ids
                : (partId == owner.partId ? legacy : const <int>[]);
          }

          final rotationParts =
              owner.lastRotatedBoardKey?.split(':') ?? const [];
          final rotationId =
              rotationParts.length == 2 &&
                  int.tryParse(rotationParts[0]) == partId
              ? int.tryParse(rotationParts[1])
              : (partId == owner.partId ? owner.lastRotatedBoardId : null);
          final matchingPos = MemorizationPosition(
            id: owner.id,
            partId: partId,
            startBoardId: localStartBoardId,
            currentBoardId: partId == owner.partId
                ? owner.currentBoardId
                : localStartBoardId,
            schedule: owner.schedule,
            lastRotatedBoardId: rotationId,
            pendingNewBoardIds: localPendingIds(
              owner.pendingNewBoardKeys,
              owner.pendingNewBoardIds,
            ),
            pendingReviewBoardIds: localPendingIds(
              owner.pendingReviewBoardKeys,
              owner.pendingReviewBoardIds,
            ),
            pendingNearReviewBoardIds: localPendingIds(
              owner.pendingNearReviewBoardKeys,
              owner.pendingNearReviewBoardIds,
            ),
            pendingReinforcementBoardIds: localPendingIds(
              owner.pendingReinforcementBoardKeys,
              owner.pendingReinforcementBoardIds,
            ),
          );
          result = await PlanBoardSuggestionService.suggestForPosition(
            studentUid: FirebaseAuth.instance.currentUser!.uid,
            plan: plan,
            position: matchingPos,
            allBoards: allBoards,
            allIds: allIds,
            boardIdByDocId: boardIdByDocId,
            evalsSnapshot: resolvedEvalsSnapshot,
            sessionDocs: plan.planType == 'reading'
                ? resolvedSessionsSnapshot!.docs
                : const <QueryDocumentSnapshot>[],
            effectiveScheduleDate: effectiveScheduleDate,
          );
        }

        if (plan.planType == 'reading') {
          final owner = plan.positionForPart(partId) ?? plan.positions.first;
          final completedReadingIds =
              preparedSchedule?.completedReadingBoardIdsByPart[partId] ??
              PlanBoardSuggestionService.completedReadingBoardIdsForPosition(
                plan: plan,
                position: MemorizationPosition(
                  id: owner.id,
                  partId: partId,
                  startBoardId: partId == owner.partId
                      ? owner.startBoardId
                      : (allIds.isEmpty ? 1 : allIds.first),
                  schedule: owner.schedule,
                ),
                boardIdByDocId: boardIdByDocId,
                evalDocs: resolvedEvalsSnapshot!.docs,
                sessionDocs: resolvedSessionsSnapshot!.docs,
              );
          newSuggested.addAll(
            result.newBoards
                .where((board) => !completedReadingIds.contains(board.boardId))
                .map((board) => board.boardId),
          );
        } else {
          newSuggested.addAll(result.newBoards.map((b) => b.boardId));
        }
        reviewSuggested.addAll(result.reviewBoards.map((b) => b.boardId));
        nearReviewSuggested.addAll(
          result.nearReviewBoards.map((b) => b.boardId),
        );
        reinforcementSuggested.addAll(
          result.reinforcementBoards.map((b) => b.boardId),
        );
      }

      if (!mounted) return false;
      setState(() {
        _allBoardIdsByPart[partId] = allIds;
        _selectedNewBoardIdsByPart[partId] = newSuggested;
        _selectedReviewBoardIdsByPart[partId] = reviewSuggested;
        _scheduledNewBoardIdsByPart[partId] = Set.of(newSuggested);
        _scheduledReviewBoardIdsByPart[partId] = Set.of(reviewSuggested);
        _extraNewBoardIdsByPart[partId] = {};
        _extraReviewBoardIdsByPart[partId] = {};
        _selectedNearReviewBoardIdsByPart[partId] = nearReviewSuggested;
        _selectedReinforcementBoardIdsByPart[partId] = reinforcementSuggested;
        _boardNamesByPart[partId] = boardNames;
      });
      return true;
    } catch (e) {
      debugPrint('Error loading boards for part $partId: $e');
      return false;
    }
  }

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
        futures.add(FirebaseFirestore.instance
            .collection('students').doc(user.uid).collection('evaluations').get());
      }
      if (_plan!.planType == 'reading' && _extraSessionsSnapshot == null) {
        missing.add('sessions');
        futures.add(FirebaseFirestore.instance.collection('sessions')
            .where('studentUid', isEqualTo: user.uid)
            .where('status', isEqualTo: 'completed').get());
      }
      if (!_extraBoardsSnapshots.containsKey(partId)) {
        missing.add('boards');
        futures.add(FirebaseFirestore.instance.collection('boards')
            .where('partId', isEqualTo: partId).get());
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

  bool _canRequestExtraForPart(int partId) {
    if (_plan == null || !_allBoardIdsByPart.containsKey(partId)) {
      return false;
    }
    // Extras may be requested alongside the official assignment. This lets a
    // student work on overdue pages or continue ahead without first clearing
    // every item currently suggested for the day.
    return true;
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

  Widget _buildExtraControls(int partId) {
    final extraNewCount = _extraNewBoardIdsByPart[partId]?.length ?? 0;
    final extraReviewCount = _extraReviewBoardIdsByPart[partId]?.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 16),
        Text(
          widget.planType == 'reading'
              ? 'التلاوة الإضافية — التطبيق يقترح الصفحات التالية'
              : 'الإضافي الاختياري — التطبيق يقترح الصفحات التالية',
          style: TextStyle(
            color: AppPalette.of(context).violet,
            fontWeight: FontWeight.bold,
            fontSize: 11,
          ),
        ),
        Row(
          children: [
            Text(
              widget.planType == 'reading' ? 'قراءة' : 'جديد',
              style: const TextStyle(fontSize: 11),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: extraNewCount == 0
                  ? null
                  : () => _changeExtraCount(partId, forNew: true, delta: -1),
              icon: const Icon(Icons.remove_circle_outline, size: 18),
            ),
            Text('$extraNewCount'),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  _changeExtraCount(partId, forNew: true, delta: 1),
              icon: const Icon(Icons.add_circle_outline, size: 18),
            ),
            if (widget.planType == 'memorization') ...[
              const SizedBox(width: 12),
              const Text('مراجعة', style: TextStyle(fontSize: 11)),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: extraReviewCount == 0
                    ? null
                    : () => _changeExtraCount(partId, forNew: false, delta: -1),
                icon: const Icon(Icons.remove_circle_outline, size: 18),
              ),
              Text('$extraReviewCount'),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    _changeExtraCount(partId, forNew: false, delta: 1),
                icon: const Icon(Icons.add_circle_outline, size: 18),
              ),
            ],
          ],
        ),
        if (extraNewCount > 0 || extraReviewCount > 0)
          Text(
            widget.planType == 'reading'
                ? 'الصفحات الإضافية هتظهر منفصلة عن ورد اليوم في طلب التسميع.'
                : 'لن تُحسب كإنجاز موثق إلا بعد التسميع والتقييم واعتماد المساعد.',
            style: TextStyle(color: AppPalette.of(context).violet, fontSize: 10),
          ),
      ],
    );
  }

  Widget _buildPreparationView() {
    return SizedBox(
      height: 190,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 18),
            const Text(
              'جاري تجهيز مقرر التسميع...',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontFamily: 'Cairo',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'يتم تحميل الصفحات المقررة حسب خطتك',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreparationErrorView() {
    return SizedBox(
      height: 190,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: AppPalette.of(context).warning, size: 36),
            const SizedBox(height: 12),
            Text(
              _preparationError ?? 'تعذر تجهيز مقرر التسميع.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _loadPlan,
              icon: const Icon(Icons.refresh),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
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

  Widget _buildCollapsibleSection({
    required String id,
    required String title,
    required String summary,
    required bool hasSelections,
    required Widget Function() child,
  }) {
    final expanded = _expandedSections.contains(id);
    final indicatorColor = hasSelections
        ? AppPalette.of(context).success
        : AppPalette.of(context).mutedText;
    final borderColor = hasSelections
        ? AppPalette.of(context).success
        : AppPalette.of(context).border;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: hasSelections ? AppPalette.of(context).success.withValues(alpha: 0.08) : AppPalette.of(context).cardAlt,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(color: borderColor),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () {
              setState(() {
                if (expanded) {
                  _expandedSections.remove(id);
                } else {
                  _expandedSections.add(id);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: indicatorColor,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: hasSelections
                                ? AppPalette.of(context).success
                                : AppPalette.of(context).mutedText,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        if (summary.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppPalette.of(context).mutedText,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    color: indicatorColor,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: child(),
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionLegend() {
    Widget item(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 10)),
      ],
    );

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 4,
      children: [
        item(AppPalette.of(context).success, 'توجد اختيارات'),
        item(AppPalette.of(context).mutedText, 'لا يوجد اختيارات'),
      ],
    );
  }

  Widget _buildPartSelectorSection() {
    final parts = _selectedPartIds.toList()..sort();
    final summary = parts.isEmpty
        ? 'لا توجد أجزاء مختارة'
        : 'الأجزاء المختارة: ${parts.join('، ')}';
    final planParts = _plan?.orderedRouteParts.toSet().toList() ?? <int>[];
    planParts.sort();

    return _buildCollapsibleSection(
      id: 'parts',
      title: 'الأجزاء',
      summary: summary,
      hasSelections: parts.isNotEmpty,
      child: () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (planParts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'الأجزاء الموجودة في خطتك: ${planParts.join('، ')}',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppPalette.of(context).accent, fontSize: 11),
              ),
            ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 8,
            children: List.generate(30, (index) {
              final partId = index + 1;
              final isSelected = _selectedPartIds.contains(partId);
              final hasPlan =
                  _plan?.positions.any(
                    (position) => position.partId == partId,
                  ) ??
                  false;
              return ChoiceChip(
                label: Text(
                  '$partId',
                  style: TextStyle(
                    fontSize: hasPlan ? 14 : 12,
                    fontWeight: hasPlan ? FontWeight.bold : FontWeight.normal,
                    color: isSelected
                        ? AppPalette.of(context).onAccent
                        : (hasPlan ? AppPalette.of(context).accent : null),
                  ),
                ),
                selected: isSelected,
                selectedColor: AppPalette.of(context).accent,
                backgroundColor: hasPlan ? AppPalette.of(context).accent.withValues(alpha: 0.08) : null,
                showCheckmark: false,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                onSelected: (value) {
                  if (value) {
                    setState(() {
                      _selectionCustomized = true;
                      _selectedPartIds.add(partId);
                      _selectedNewBoardIdsByPart[partId] = {};
                      _selectedReviewBoardIdsByPart[partId] = {};
                      _selectedNearReviewBoardIdsByPart[partId] = {};
                      _selectedReinforcementBoardIdsByPart[partId] = {};
                    });
                    _loadBoardsAndSuggest(_plan, partId);
                    return;
                  }
                  setState(() {
                    _selectionCustomized = true;
                    _selectedPartIds.remove(partId);
                    _selectedNewBoardIdsByPart.remove(partId);
                    _selectedReviewBoardIdsByPart.remove(partId);
                    _selectedNearReviewBoardIdsByPart.remove(partId);
                    _selectedReinforcementBoardIdsByPart.remove(partId);
                    _scheduledNewBoardIdsByPart.remove(partId);
                    _scheduledReviewBoardIdsByPart.remove(partId);
                    _extraNewBoardIdsByPart.remove(partId);
                    _extraReviewBoardIdsByPart.remove(partId);
                    _allBoardIdsByPart.remove(partId);
                  });
                },
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildPartCategoryGroup(
    int partId,
    _RecitationBoardCategory category,
  ) {
    final allBoards = _allBoardIdsByPart[partId] ?? const <int>[];
    final selectedBoards = _selectionMap(category)[partId] ?? const <int>{};
    final accent = _categoryAccent(category);
    final isPlanControlled = _plan?.positionForPart(partId) != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '${_partName(partId)} • ${selectedBoards.length} مختار',
              style: TextStyle(
                color: AppPalette.of(context).mutedText,
                fontWeight: FontWeight.w600,
                fontSize: 11,
              ),
            ),
          ),
          if (allBoards.isEmpty && _loadingSuggestion)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (allBoards.isEmpty)
            Text(
              'لا توجد صفحات لهذا الجزء',
              style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 11),
            )
          else
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: allBoards.map((boardId) {
                final name =
                    _boardNamesByPart[partId]?[boardId] ?? 'صفحة $boardId';
                return FilterChip(
                  label: Text(name, style: const TextStyle(fontSize: 11)),
                  selected: selectedBoards.contains(boardId),
                  selectedColor: accent.withValues(alpha: 0.12),
                  checkmarkColor: accent,
                  onSelected: isPlanControlled
                      ? null
                      : (selected) => _toggleBoardSelection(
                          category,
                          partId,
                          boardId,
                          selected,
                        ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildBoardCategorySection(_RecitationBoardCategory category) {
    final selection = _selectionMap(category);
    final count = _selectionCount(selection);
    final activeParts = _partsWithSelection(selection);
    final summary = count == 0
        ? 'لا يوجد اختيارات'
        : '$count ${count == 1 ? 'صفحة' : 'صفحات'} • ${activeParts.length == 1 ? 'الجزء' : 'الأجزاء'} ${activeParts.join('، ')}';
    final selectedParts = _selectedPartIds.toList()..sort();

    return _buildCollapsibleSection(
      id: 'category_${category.name}',
      title: _categoryTitle(category),
      summary: summary,
      hasSelections: count > 0,
      child: () => selectedParts.isEmpty
          ? const Text(
              'اختر جزءًا أولًا لعرض الصفحات.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: selectedParts
                  .map((partId) => _buildPartCategoryGroup(partId, category))
                  .toList(),
            ),
    );
  }

  Widget _buildExtraSelectionSection() {
    final extraCount =
        _selectionCount(_extraNewBoardIdsByPart) +
        _selectionCount(_extraReviewBoardIdsByPart);
    final extraParts = <int>{
      ..._partsWithSelection(_extraNewBoardIdsByPart),
      ..._partsWithSelection(_extraReviewBoardIdsByPart),
    }.toList()..sort();
    final summary = extraCount == 0
        ? 'لا توجد صفحات إضافية'
        : '$extraCount ${extraCount == 1 ? 'صفحة إضافية' : 'صفحات إضافية'} • الأجزاء ${extraParts.join('، ')}';
    final selectedParts = _selectedPartIds.toList()..sort();

    return _buildCollapsibleSection(
      id: 'extra',
      title: 'الإضافي',
      summary: summary,
      hasSelections: extraCount > 0,
      child: () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'إضافة اختيارية بعد المقرر الأساسي',
              style: TextStyle(fontSize: 12),
            ),
            subtitle: Text(
              _canRequestExtraSelection
                  ? 'يمكنك إضافة صفحات بعد المقرر الأساسي.'
                  : 'اختر جزءًا من خطتك لإضافة صفحات اختيارية.',
              style: const TextStyle(fontSize: 10),
            ),
            value: _extraSelectionEnabled,
            onChanged:
                _loadingExtraSuggestion ||
                    (!_extraSelectionEnabled && !_canRequestExtraSelection)
                ? null
                : (enabled) {
                    setState(() {
                      _extraSelectionEnabled = enabled;
                      _selectionCustomized = true;
                      if (!enabled) _clearExtraSelections();
                    });
                  },
          ),
          if (_extraSelectionEnabled)
            ...selectedParts
                .where(
                  (partId) =>
                      _plan?.positionForPart(partId) != null &&
                      _canRequestExtraForPart(partId),
                )
                .map(
                  (partId) => Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _partName(partId),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                        _buildExtraControls(partId),
                      ],
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildRequestSettingsSection() {
    final summary = _isScheduled
        ? 'موعد مجدول${_selectedDate == null ? '' : ' • ${_selectedDate!.day}/${_selectedDate!.month}/${_selectedDate!.year}'}'
        : 'طلب فوري • صالح $_validityHours ساعة';
    return _buildCollapsibleSection(
      id: 'request_settings',
      title: 'موعد الطلب وخياراته',
      summary: summary,
      hasSelections: false,
      child: () => SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.settings),
          label: Text(_isScheduled ? 'تغيير الموعد' : 'تعديل خيارات الطلب'),
          onPressed: _showAdvancedSettingsDialog,
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
        ),
      ),
    );
  }

  Widget _buildRoutingSection() {
    final destinationSummary = _selectedAssistantUid == null
        ? 'نشر عام لجميع المساعدين'
        : (_selectedAssistantName ?? 'مساعد محدد');
    return _buildCollapsibleSection(
      id: 'routing',
      title: 'توجيه الطلب',
      summary: destinationSummary,
      hasSelections: false,
      child: () => DropdownButtonFormField<String?>(
        initialValue: _selectedAssistantUid,
        isExpanded: true,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('نشر عام (لجميع المساعدين)'),
          ),
          ..._assistantsProfiles.map((profile) {
            final name = (profile['fullName'] as String?)?.trim() ?? '';
            final username = (profile['username'] as String?)?.trim() ?? '';
            final label = username.isEmpty
                ? (name.isEmpty ? 'مساعد' : name)
                : (name.isEmpty ? '@$username' : '$name (@$username)');
            final isOnline =
                profile['isOnline'] == true || profile['status'] == 'online';
            return DropdownMenuItem<String?>(
              value: profile['uid'] as String?,
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isOnline ? AppPalette.of(context).success : AppPalette.of(context).mutedText,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
        onChanged: (value) {
          setState(() {
            _selectedAssistantUid = value;
            if (value != null) {
              final profile = _assistantsProfiles.firstWhere(
                (item) => item['uid'] == value,
              );
              _selectedAssistantName =
                  profile['fullName'] ?? profile['username'] ?? 'مساعد';
            } else {
              _selectedAssistantName = null;
            }
          });
        },
      ),
    );
  }

  Widget _buildDialogContent() {
    if (_isPreparing) return _buildPreparationView();
    if (_preparationError != null) return _buildPreparationErrorView();

    final categories = (_plan?.planType ?? widget.planType) == 'reading'
        ? const [_RecitationBoardCategory.newBoards]
        : _RecitationBoardCategory.values;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_preparationNotice != null)
            _buildCollapsibleSection(
              id: 'notice',
              title: 'ملاحظة على المقرر',
              summary: _preparationNotice!.length > 58
                  ? '${_preparationNotice!.substring(0, 58)}…'
                  : _preparationNotice!,
              hasSelections: false,
              child: () => Text(
                _preparationNotice!,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppPalette.of(context).warning, fontSize: 11),
              ),
            ),
          const Text(
            'اختر الأجزاء والصفحات التي تريد تسميعها',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 8),
          _buildSelectionLegend(),
          const SizedBox(height: 8),
          _buildPartSelectorSection(),
          for (final category in categories)
            _buildBoardCategorySection(category),
          if (_plan != null && _plan!.positions.isNotEmpty)
            _buildExtraSelectionSection(),
          _buildRequestSettingsSection(),
          _buildRoutingSection(),
          if (_isSubmitting)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(minHeight: 3),
            ),
        ],
      ),
    );
  }

  Widget _buildSubmitButton() {
    return ElevatedButton(
      onPressed: _isSubmitting || _isPreparing || _preparationError != null
          ? null
          : _submit,
      style: ElevatedButton.styleFrom(minimumSize: const Size(0, 46)),
      child: Text(
        _selectedAssistantUid == null
            ? 'نشر طلب تسميع'
            : 'إشعار $_selectedAssistantName',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildCompactDialog() {
    return Dialog.fullscreen(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: AppPalette.of(context).border)),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'إغلاق',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                  const Expanded(
                    child: Text(
                      'طلب تسميع جديد',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            Expanded(child: _buildDialogContent()),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(top: BorderSide(color: AppPalette.of(context).border)),
              ),
              child: Row(
                children: [
                  Expanded(child: _buildSubmitButton()),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('إلغاء'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    if (screenSize.width <= 560 || screenSize.height <= 620) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: _buildCompactDialog(),
      );
    }

    final contentHeight = (screenSize.height * 0.68)
        .clamp(320.0, 620.0)
        .toDouble();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('طلب تسميع جديد', textAlign: TextAlign.center),
        content: SizedBox(
          width: double.maxFinite,
          height: contentHeight,
          child: _buildDialogContent(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          _buildSubmitButton(),
        ],
      ),
    );
  }

  void _showAdvancedSettingsDialog() {
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              title: const Text(
                'خيارات الطلب',
                style: TextStyle(fontFamily: 'Cairo'),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: RadioListTile<bool>(
                            title: const Text(
                              'طلب فوري',
                              style: TextStyle(fontSize: 14),
                            ),
                            // ignore: deprecated_member_use
                            value: false,
                            // ignore: deprecated_member_use
                            groupValue: _isScheduled,
                            // ignore: deprecated_member_use
                            onChanged: (val) {
                              setModalState(() => _isScheduled = val!);
                              setState(() => _isScheduled = val!);
                            },
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        Expanded(
                          child: RadioListTile<bool>(
                            title: const Text(
                              'موعد مجدول',
                              style: TextStyle(fontSize: 14),
                            ),
                            // ignore: deprecated_member_use
                            value: true,
                            // ignore: deprecated_member_use
                            groupValue: _isScheduled,
                            // ignore: deprecated_member_use
                            onChanged: (val) {
                              setModalState(() => _isScheduled = val!);
                              setState(() => _isScheduled = val!);
                            },
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                    if (_isScheduled) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.calendar_today, size: 18),
                              label: Text(
                                _selectedDate == null
                                    ? 'التاريخ'
                                    : '${_selectedDate!.year}/${_selectedDate!.month}/${_selectedDate!.day}',
                              ),
                              onPressed: () async {
                                final date = await showDatePicker(
                                  context: context,
                                  initialDate: _selectedDate ?? DateTime.now(),
                                  firstDate: DateTime.now(),
                                  lastDate: DateTime.now().add(
                                    const Duration(days: 365),
                                  ),
                                );
                                if (date != null) {
                                  setModalState(() => _selectedDate = date);
                                  setState(() => _selectedDate = date);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.access_time, size: 18),
                              label: Text(
                                _selectedTime == null
                                    ? 'الوقت'
                                    : _selectedTime!.format(context),
                              ),
                              onPressed: () async {
                                final time = await showTimePicker(
                                  context: context,
                                  initialTime: _selectedTime ?? TimeOfDay.now(),
                                );
                                if (time != null) {
                                  setModalState(() => _selectedTime = time);
                                  setState(() => _selectedTime = time);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      CheckboxListTile(
                        title: const Text('تكرار أسبوعي'),
                        value: _isRecurring,
                        onChanged: (val) {
                          setModalState(() => _isRecurring = val ?? false);
                          setState(() => _isRecurring = val ?? false);
                        },
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ] else ...[
                      const SizedBox(height: 16),
                      const Text(
                        'صلاحية الطلب:',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<int>(
                        // ignore: deprecated_member_use
                        value: _validityHours,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(value: 1, child: Text('ساعة واحدة')),
                          DropdownMenuItem(value: 2, child: Text('ساعتان')),
                          DropdownMenuItem(value: 4, child: Text('4 ساعات')),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setModalState(() => _validityHours = val);
                            setState(() => _validityHours = val);
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    'موافق',
                    style: TextStyle(fontFamily: 'Cairo'),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _submit() async {
    if (_selectedPartIds.isEmpty) {
      AppNotice.show(context,
        const SnackBar(content: Text('اختر على الأقل جزءًا واحدًا')),
      );
      return;
    }
    setState(() => _isSubmitting = true);

    final authProv = context.read<app_auth.AuthProvider>();
    final sessionProv = context.read<SessionProvider>();
    final user = authProv.user;
    if (user == null) {
      setState(() => _isSubmitting = false);
      return;
    }

    try {
      if (_isScheduled && (_selectedDate == null || _selectedTime == null)) {
        AppNotice.show(context,
          const SnackBar(
            content: Text('الرجاء اختيار التاريخ والوقت للموعد المجدول'),
          ),
        );
        setState(() => _isSubmitting = false);
        return;
      }

      int totalPages = 0;
      var hasExtraSelection = false;
      var hasScheduledSelection = false;
      var selectionMatchesPlan = _plan != null;
      final segments = _selectedPartIds.map((partId) {
        final newBoardIds = _selectedNewBoardIdsByPart[partId] ?? const <int>{};
        final reviewBoardIds =
            _selectedReviewBoardIdsByPart[partId] ?? const <int>{};
        final nearReviewBoardIds =
            _selectedNearReviewBoardIdsByPart[partId] ?? const <int>{};
        final reinforcementBoardIds =
            _selectedReinforcementBoardIdsByPart[partId] ?? const <int>{};
        final extraNewBoardIds =
            _extraNewBoardIdsByPart[partId] ?? const <int>{};
        final extraReviewBoardIds =
            _extraReviewBoardIdsByPart[partId] ?? const <int>{};
        final extraReadingBoardIds = _plan?.planType == 'reading'
            ? extraNewBoardIds
            : const <int>{};
        final requestExtraNewBoardIds = _plan?.planType == 'reading'
            ? const <int>{}
            : extraNewBoardIds;
        final officialNewBoardIds = officialBoardIdsExcludingExtra(
          selected: newBoardIds,
          extra: extraNewBoardIds,
        );
        final officialReviewBoardIds = officialBoardIdsExcludingExtra(
          selected: reviewBoardIds,
          extra: extraReviewBoardIds,
        );
        final officialBoardIds = <int>{
          ...(_scheduledNewBoardIdsByPart[partId] ?? const <int>{}),
          ...(_scheduledReviewBoardIdsByPart[partId] ?? const <int>{}),
          ...nearReviewBoardIds,
          ...reinforcementBoardIds,
        };
        final officialSelectedBoardIds = <int>{
          ...officialNewBoardIds,
          ...officialReviewBoardIds,
          ...nearReviewBoardIds,
          ...reinforcementBoardIds,
        };
        final selectedBoardIds = <int>{
          ...officialSelectedBoardIds,
          ...requestExtraNewBoardIds,
          ...extraReviewBoardIds,
          ...extraReadingBoardIds,
        };
        hasExtraSelection =
            hasExtraSelection ||
            requestExtraNewBoardIds.isNotEmpty ||
            extraReviewBoardIds.isNotEmpty ||
            extraReadingBoardIds.isNotEmpty;
        hasScheduledSelection =
            hasScheduledSelection ||
            selectedBoardIds.any(officialBoardIds.contains);
        if (_plan != null &&
            selectedBoardIds.any(
              (id) =>
                  !officialBoardIds.contains(id) &&
                  !requestExtraNewBoardIds.contains(id) &&
                  !extraReviewBoardIds.contains(id) &&
                  !extraReadingBoardIds.contains(id),
            )) {
          selectionMatchesPlan = false;
        }
        totalPages +=
            officialSelectedBoardIds.length +
            requestExtraNewBoardIds.length +
            extraReviewBoardIds.length +
            extraReadingBoardIds.length;
        return RequestSegment(
          partId: partId,
          boardIds: officialNewBoardIds.toList()..sort(),
          reviewBoardIds: officialReviewBoardIds.toList()..sort(),
          nearReviewBoardIds: nearReviewBoardIds.toList()..sort(),
          reinforcementBoardIds: reinforcementBoardIds.toList()..sort(),
          extraNewBoardIds: requestExtraNewBoardIds.toList()..sort(),
          extraReviewBoardIds: extraReviewBoardIds.toList()..sort(),
          extraReadingBoardIds: extraReadingBoardIds.toList()..sort(),
        );
      }).toList();

      final planSelectionMode = _plan == null
          ? 'none'
          : _selectionCustomized && !hasExtraSelection
          ? 'manual'
          : !selectionMatchesPlan
          ? (hasExtraSelection ? 'mixed' : 'manual')
          : hasExtraSelection && hasScheduledSelection
          ? 'mixed'
          : hasExtraSelection
          ? 'extra_only'
          : 'scheduled';
      final planDerived =
          _plan != null &&
          planSelectionMode == 'scheduled' &&
          !_selectionCustomized;

      if (totalPages <= 0) {
        AppNotice.show(context,
          const SnackBar(content: Text('اختر صفحة واحدة على الأقل للتسميع')),
        );
        setState(() => _isSubmitting = false);
        return;
      }

      DateTime? scheduledAt;
      List<int>? recurringDays;
      if (_isScheduled) {
        scheduledAt = DateTime(
          _selectedDate!.year,
          _selectedDate!.month,
          _selectedDate!.day,
          _selectedTime!.hour,
          _selectedTime!.minute,
        );
        if (_isRecurring) {
          recurringDays = [_selectedDate!.weekday];
        }
      }

      final availableUntil = _isScheduled
          ? null
          : DateTime.now().add(Duration(hours: _validityHours));

      await sessionProv.createRecitationRequest(
        studentUid: user.uid,
        studentName: user.fullName,
        segments: segments,
        sessionType: 'combined',
        targetAssistantUid: _selectedAssistantUid,
        totalPages: totalPages,
        availableUntil: availableUntil,
        scheduledAt: scheduledAt,
        isRecurring: _isRecurring,
        recurringDays: recurringDays,
        competitionId: widget.competitionId,
        planDerived: planDerived,
        planId: _plan?.id,
        planType: _plan?.planType ?? widget.planType,
        planSelectionMode: planSelectionMode,
      );

      if (mounted) {
        widget.onRequestSubmitted?.call();
        Navigator.pop(context);
        AppNotice.showGlobal(
          SnackBar(
            content: Text(
              _isScheduled
                  ? 'تم إرسال طلب الموعد المجدول بنجاح'
                  : 'تم إرسال الطلب بنجاح وهو الآن نشط.',
            ),
            backgroundColor: AppPalette.of(context).success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        if (e.toString().contains('لا يوجد مساعدون مضافون')) {
          Navigator.pop(context); // Close the dialog
          AppNotice.showGlobal(
            SnackBar(
              content: Text(
                'عذراً، يجب إضافة مساعد أولاً لكي تتمكن من إرسال طلب تسميع.',
              ),
              backgroundColor: AppPalette.of(context).warning,
              duration: Duration(seconds: 4),
            ),
          );
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => const SocialScreen(initialTabIndex: 1),
            ),
          );
        } else {
          AppNotice.show(context, SnackBar(content: Text('خطأ: $e')));
        }
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }
}
