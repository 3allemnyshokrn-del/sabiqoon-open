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

part 'recitation_request/request_selection.dart';
part 'recitation_request/request_sections.dart';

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

  bool _canRequestExtraForPart(int partId) {
    if (_plan == null || !_allBoardIdsByPart.containsKey(partId)) {
      return false;
    }
    // Extras may be requested alongside the official assignment. This lets a
    // student work on overdue pages or continue ahead without first clearing
    // every item currently suggested for the day.
    return true;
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
