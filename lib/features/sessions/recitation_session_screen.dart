import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_themed.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import '../../providers/competition_provider.dart';
import '../../core/models/models.dart';
import '../../core/utils/utils.dart';
import '../../providers/session_provider.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../../core/services/audio_call_service.dart';
import '../boards/board_viewer_screen.dart';
import '../boards/widgets/failed_sync_banner.dart';

import 'session_boards.dart';
import 'study_plan_view_screen.dart';



import 'session_summary_utils.dart';
import '../mushaf/mushaf_screen.dart';
import '../../core/ui/app_notice.dart';

class RecitationSessionScreen extends StatefulWidget {
  final String sessionId;
  final String studentUid;
  final String studentName;
  final List<RequestSegment> segments;
  final int? partNumber; // Optional: used when no segments provided
  final String? competitionId;

  const RecitationSessionScreen({
    super.key,
    required this.sessionId,
    required this.studentUid,
    required this.studentName,
    required this.segments,
    this.partNumber,
    this.competitionId,
  });

  @override
  State<RecitationSessionScreen> createState() =>
      _RecitationSessionScreenState();
}

class _RecitationSessionScreenState extends State<RecitationSessionScreen> {
  final Map<int, List<Board>> _boardsByPart = {};
  final Map<String, int> _boardMistakes = {};
  final Map<String, int> _boardReadCounts = {};
  bool _isLoading = true;
  bool _isEnding = false;
  int _currentBoardIndex = 0;
  List<Board> _allOrderedBoards = []; // Required boards in order
  Map<String, BoardCategory> _categoryMap = {};
  StreamSubscription<DocumentSnapshot>? _competitionSessionSub;
  String _sessionStatus = 'pending';
  late SessionProvider _sessionProvider;
  late AudioCallService _audioService;

  @override
  void initState() {
    super.initState();
    _sessionProvider = context.read<SessionProvider>();
    _audioService = context.read<AudioCallService>();
    _loadBoards();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _sessionProvider.addListener(_onSessionUpdated);

        if (widget.competitionId != null) {
          _competitionSessionSub = FirebaseFirestore.instance
              .collection('competitions')
              .doc(widget.competitionId)
              .collection('sessions')
              .doc(widget.sessionId)
              .snapshots()
              .listen((snapshot) async {
            if (snapshot.exists && mounted) {
              final data = snapshot.data() as Map<String, dynamic>;
              final status = data['status'] ?? 'pending';
              final verifierId = data['verifierId'] ?? '';
              
              if (mounted) {
                 setState(() => _sessionStatus = status);
              }
              
              if (status == 'completed' && !_isEnding) {
                _isEnding = true;
                final fakeSession = Session(
                  id: snapshot.id,
                  studentUid: widget.studentUid,
                  assistantUid: verifierId,
                  status: SessionStatus.completed,
                  partId: widget.partNumber ?? 1,
                  requestedAt: DateTime.now(),
                  segments: [],
                );
                if (mounted) {
                  _showStudentSessionSummary(fakeSession);
                }
              } else if (status == 'cancelled' && !_isEnding) {
                _isEnding = true;
                AppNotice.show(context,
                  const SnackBar(content: Text('تم إلغاء الجلسة من قبل المساعد')),
                );
                MushafScreen.navigateToMushaf(context);
              }
            }
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _competitionSessionSub?.cancel();
    _sessionProvider.removeListener(_onSessionUpdated);
    Future.microtask(() => _audioService.leaveChannel());
    super.dispose();
  }

  void _onSessionUpdated() {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    
    final authProv = context.read<app_auth.AuthProvider>();
    final isAssistant = context.read<SessionProvider>().activeSession?.assistantUid == authProv.user?.uid;
    if (isAssistant) return;

    final session = context.read<SessionProvider>().activeSession;
    if (session != null && session.status == SessionStatus.completed && !_isEnding) {
      _showStudentSessionSummary(session);
    }
  }

  Future<void> _showStudentSessionSummary(Session session) async {
    setState(() => _isEnding = true);
    
    final data = await _getSessionSummaryData();

    if (!mounted) return;

    final isCompetitionSession = widget.competitionId != null;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AppThemed(child: Builder(builder: (themedContext) => AlertDialog(
        title: Text(isCompetitionSession ? 'نتيجة جلسة تسميع المنافسة' : 'نتيجة جلسة التسميع'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(isCompetitionSession 
                  ? 'تم اعتماد تسميعك في المنافسة، وهذه نتيجتك:' 
                  : 'قام المساعد بإنهاء الجلسة، وهذه نتيجتك التفصيلية:'),
              const SizedBox(height: 16),
              Flexible(child: SessionSummaryUtils.buildSessionSummaryCard(data)),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(themedContext).success),
            child: const Text('موافق'),
          ),
        ],
      ))),
    );
    
    if (mounted) {
      MushafScreen.navigateToMushaf(context);
    }
  }

  Future<void> _navigateToBoard(int index) async {
    if (index < 0 || index >= _allOrderedBoards.length) return;
    final board = _allOrderedBoards[index];
    final partId = board.partId;
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => BoardViewerScreen(
          board: board,
          partId: partId,
          studentUid: widget.studentUid,
          sessionMode: true,
          sessionId: widget.sessionId,
          competitionId: widget.competitionId,
          requiredBoards: _allOrderedBoards, // Only required boards (for session)
          categoryMap: _categoryMap,
          reviewBoardIds: widget.segments.expand((s) => s.reviewBoardIds).toList(),
          currentBoardIndex: index,
          onBoardChanged: (newIndex) {
            setState(() => _currentBoardIndex = newIndex);
          },
          isAssistantMode: context.read<app_auth.AuthProvider>().user?.uid != widget.studentUid,
        ),
      ),
    );
    if (result == 'cancelled' && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _loadBoardMistakes() async {
    final uid = widget.studentUid;
    if (uid.isEmpty) return;
    if (widget.competitionId != null) {
      final allowed = await competitionStudyAccess(
        context.read<app_auth.AuthProvider>(),
        uid,
      );
      if (!mounted || !allowed || uid != widget.studentUid) return;
    }
    final boardDocIds = <String>[];
    for (final boards in _boardsByPart.values) {
      for (final board in boards) {
        final boardId = board.id;
        if (boardId == null) continue;
        boardDocIds.add(boardId);
      }
    }
    final evaluations = FirebaseFirestore.instance
        .collection('students')
        .doc(uid)
        .collection('evaluations');
    for (var start = 0; start < boardDocIds.length; start += 30) {
      final chunk = boardDocIds.sublist(
        start,
        math.min(start + 30, boardDocIds.length),
      );
      evaluations
          .where(FieldPath.documentId, whereIn: chunk)
          .get()
          .then((snapshot) {
        if (!mounted || uid != widget.studentUid) return;
        setState(() {
          for (final doc in snapshot.docs) {
            final data = doc.data();
            _boardMistakes[doc.id] =
                (data['totalMistakes'] as num?)?.toInt() ?? 0;
            _boardReadCounts[doc.id] =
                (data['readCount'] as num?)?.toInt() ?? 0;
          }
        });
      }).catchError((Object e) {
        debugPrint('Failed to load board mistakes chunk: $e');
      });
    }
  }

  Future<void> _loadBoards() async {
    try {
      final pages = await loadRequestedSessionBoards(widget.segments);
      if (!mounted) return;
      _categoryMap = pages.categories;
      _allOrderedBoards = pages.boards;
      for (final board in pages.boards) {
        (_boardsByPart[board.partId] ??= []).add(board);
      }
      _loadBoardMistakes();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _navigateToBoard(0);
      });
    } catch (_) {
      if (mounted) AppNotice.show(context, const SnackBar(content: Text(sessionBoardsError)));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }


  Future<SessionSummaryData> _getSessionSummaryData() async {
    final isCompetitionSession = widget.competitionId != null;
    final counts = {0: 0, 1: 0, 2: 0, 3: 0};
    final boardCount = (_allOrderedBoards.isNotEmpty ? _allOrderedBoards.length : 1).clamp(1, 999);
    
    final session = context.read<SessionProvider>().activeSession;
    int sessionSeconds = 0;
    if (session?.startedAt != null) {
      sessionSeconds = (session!.endedAt ?? DateTime.now()).difference(session.startedAt!).inSeconds;
    }

    int effectiveBoardCount = boardCount;
    if (isCompetitionSession) {
      final compSessionDoc = await FirebaseFirestore.instance
          .collection('competitions')
          .doc(widget.competitionId)
          .collection('sessions')
          .doc(widget.sessionId)
          .get();

      // The shared session provider only tracks normal sessions.
      final started = compSessionDoc.data()?['startedAt'];
      sessionSeconds = savedSessionSeconds(compSessionDoc.data()) ??
          (started is Timestamp
              ? DateTime.now().difference(started.toDate()).inSeconds
              : 0);

      final mistakesList = <dynamic>[];
      if (compSessionDoc.exists) {
        final data = compSessionDoc.data();
        if (data != null) {
          if (data.containsKey('completedPages')) {
            final completed = List<int>.from(data['completedPages'] as List? ?? []);
            effectiveBoardCount = completed.length;
          }
          final mistakesData = data['mistakes'] as Map<String, dynamic>?;
          if (mistakesData != null) {
            mistakesList.addAll(mistakesData['list'] as List<dynamic>? ?? []);
          }
        }
      }

      for (final m in mistakesList) {
        if (m is Map) {
          final sev = (m['severity'] as num?)?.toInt() ?? 0;
          counts[sev] = (counts[sev] ?? 0) + 1;
        }
      }
    } else {
      final futures = _allOrderedBoards.where((b) => b.id != null).map((board) async {
        final snap = await FirebaseFirestore.instance
            .collection('students')
            .doc(widget.studentUid)
            .collection('evaluations')
            .doc(board.id)
            .collection('mistakes')
            .where('sessionId', isEqualTo: widget.sessionId)
            .get();
        for (final doc in snap.docs) {
          final sev = (doc.data()['severity'] as num?)?.toInt() ?? 0;
          counts[sev] = (counts[sev] ?? 0) + 1;
        }
      });
      await Future.wait(futures);
    }

    return SessionSummaryUtils.computeSessionSummary(
      severityCounts: counts,
      boardCount: effectiveBoardCount,
      sessionSeconds: sessionSeconds,
    );
  }

  Future<void> _endSession() async {
    setState(() => _isEnding = true);
    final data = await _getSessionSummaryData();
    setState(() => _isEnding = false);

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppThemed(child: Builder(builder: (themedContext) => AlertDialog(
        title: const Text('إنهاء الجلسة'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('هل أنت متأكد من إنهاء جلسة التسميع؟ هذه نتيجتك التفصيلية:'),
              const SizedBox(height: 16),
              Flexible(child: SessionSummaryUtils.buildSessionSummaryCard(data)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(themedContext).danger),
            child: const Text('إنهاء'),
          ),
        ],
      ))),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isEnding = true);

    try {
      final recurringRenewed = await context.read<SessionProvider>().endSession(
        sessionId: widget.sessionId,
      );

      if (mounted) {
        AppNotice.show(context,
          SnackBar(
            content: Text(
              recurringRenewed
                  ? 'تم إنهاء الجلسة بنجاح'
                  : 'تم حفظ الجلسة. لم يتأكد إنشاء الموعد الأسبوعي التالي، راجع ارتباط المساعد إذا لم يظهر بعد قليل.',
            ),
          ),
        );
        MushafScreen.navigateToMushaf(context);
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(content: Text('خطأ: $e')),
        );
        setState(() => _isEnding = false);
      }
    }
  }

  Future<void> _cancelStudentSession() async {
    final competitionId = widget.competitionId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppThemed(child: Builder(builder: (themedContext) => AlertDialog(
        title: Text(competitionId == null ? 'إلغاء الجلسة' : 'إلغاء الجلسة المعلقة'),
        content: const Text('هل أنت متأكد من إلغاء جلسة التسميع هذه؟ لن يتم حفظ أي تقييم أو تقدم.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('تراجع'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(themedContext).danger),
            child: Text('إلغاء الجلسة', style: TextStyle(color: AppPalette.of(themedContext).onAccent)),
          ),
        ],
      ))),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isEnding = true);
    try {
      final currentUid = context.read<app_auth.AuthProvider>().user?.uid;
      if (currentUid == null || currentUid != widget.studentUid) {
        setState(() => _isEnding = false);
        return;
      }
      if (competitionId == null) {
        await _sessionProvider.cancelSession(
          sessionId: widget.sessionId,
          cancelledBy: currentUid,
        );
      } else {
        await context.read<CompetitionProvider>().cancelSession(
          competitionId: competitionId,
          sessionId: widget.sessionId,
          cancelledBy: currentUid,
        );
      }
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text('تم إلغاء الجلسة بنجاح')),
        );
        if (competitionId == null) {
          MushafScreen.navigateToMushaf(context);
        } else {
          Navigator.of(context).pop();
        }
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(
            content: Text(
              // The rules refuse a normal cancel once approval started.
              widget.competitionId == null &&
                      e is FirebaseException &&
                      e.code == 'permission-denied'
                  ? 'الجلسة قيد الاعتماد ولا يمكن إلغاؤها.'
                  : 'خطأ: $e',
            ),
          ),
        );
        setState(() => _isEnding = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final currentUserUid = context.watch<app_auth.AuthProvider>().user?.uid;
    final isAssistantMode = currentUserUid != widget.studentUid;
    final isCompetitionStudent = widget.competitionId != null && !isAssistantMode;
    final terminate = isAssistantMode ? _endSession : _cancelStudentSession;
    final actionIcon = isAssistantMode ? Icons.check_circle : Icons.cancel;
    final actionLabel = isAssistantMode ? 'إنهاء الجلسة' : 'إلغاء الجلسة';

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('جلسة التسميع', style: const TextStyle(fontSize: 14)),
            Text('${widget.studentName} مع ${context.watch<app_auth.AuthProvider>().user?.fullName ?? 'مساعد'}',
                style: const TextStyle(fontSize: 10)),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.calendar_view_day, color: palette.text),
            tooltip: 'عرض خطة الطالب',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => StudyPlanViewScreen(
                    studentUid: widget.studentUid,
                  ),
                ),
              );
            },
          ),
          if (!_isEnding && !isCompetitionStudent)
            TextButton.icon(
              onPressed: terminate,
              icon: Icon(actionIcon, color: palette.danger),
              label: Text(actionLabel, style: TextStyle(color: palette.danger)),
            ),
        ],
      ),
      body: Column(
        children: [
          if (isAssistantMode) const FailedSyncBanner(),
          Expanded(
            child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _boardsByPart.isEmpty
              ? const Center(child: Text(sessionBoardsError))
              : ListView(
                  children: _boardsByPart.entries.map((entry) {
                    return _PartBoardSection(
                      partId: entry.key,
                      boards: entry.value,
                      studentUid: widget.studentUid,
                      sessionId: widget.sessionId,
                      competitionId: widget.competitionId,
                      boardMistakes: _boardMistakes,
                      boardReadCounts: _boardReadCounts,
                      allOrderedBoards: _allOrderedBoards,
                      categoryMap: _categoryMap,
                      reviewBoardIds: widget.segments.expand((s) => s.reviewBoardIds).toList(),
                      currentBoardIndex: _currentBoardIndex,
                      onBoardChanged: (newIndex) {
                        setState(() => _currentBoardIndex = newIndex);
                      },
                      isAssistantMode: context.read<app_auth.AuthProvider>().user?.uid != widget.studentUid,
                    );
                  }).toList(),
                ),
          ),
        ],
      ),
      floatingActionButton: _isEnding
          ? null
          : (isCompetitionStudent
              ? ((widget.competitionId != null ? _sessionStatus == 'pending' : context.read<SessionProvider>().activeSession?.status == SessionStatus.pending)
                  ? FloatingActionButton.extended(
                      onPressed: _cancelStudentSession,
                      icon: const Icon(Icons.cancel),
                      label: const Text('إلغاء الجلسة المعلقة'),
                      backgroundColor: palette.danger,
                      foregroundColor: palette.onAccent,
                    )
                  : null)
              : FloatingActionButton.extended(
                  onPressed: terminate,
                  icon: Icon(actionIcon),
                  label: Text(actionLabel),
                  backgroundColor: palette.danger,
                  foregroundColor: palette.onAccent,
                )),
    );
  }
}

class _PartBoardSection extends StatelessWidget {
  final int partId;
  final List<Board> boards;
  final String? studentUid;
  final String? sessionId;
  final String? competitionId;
  final Map<String, int> boardMistakes;
  final Map<String, int> boardReadCounts;
  final List<Board> allOrderedBoards;
  final Map<String, BoardCategory> categoryMap;
  final List<int>? reviewBoardIds;
  final int currentBoardIndex;
  final Function(int) onBoardChanged;
  final bool isAssistantMode;

  const _PartBoardSection({
    required this.partId,
    required this.boards,
    this.studentUid,
    this.sessionId,
    this.competitionId,
    required this.boardMistakes,
    required this.boardReadCounts,
    required this.allOrderedBoards,
    required this.categoryMap,
    this.reviewBoardIds,
    required this.currentBoardIndex,
    required this.onBoardChanged,
    this.isAssistantMode = true,
  });

  static const partLabels = [
    'الفاتحة', 'البقرة', 'آل عمران', 'النساء', 'المائدة',
    'الأنعام', 'الأعراف', 'الأنفال', 'التوبة', 'يونس',
    'هود', 'يوسف', 'الرعد', 'إبراهيم', 'الحجر',
    'النحل', 'الإسراء', 'الكهف', 'مريم', 'طه',
    'الأنبياء', 'الحج', 'المؤمنون', 'النور', 'الفرقان',
    'الشعراء', 'النمل', 'القصص', 'العنكبوت', 'الروم',
  ];

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Card(
      margin: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'الجزء $partId - ${partLabels[partId - 1]}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
          ...boards.map((board) {
            final mistakes = board.id != null ? boardMistakes[board.id] : null;
            final level = mistakes != null ? masteryLevelFromMistakes(mistakes) : null;
            final tone = switch (level) {
                0 => palette.success,
                1 => palette.yellow,
                2 => palette.brown,
                3 => palette.danger,
                _ => palette.accent,
              };
              final readCount = board.id != null ? (boardReadCounts[board.id] ?? 0) : 0;
            return ListTile(
            leading: CircleAvatar(
              backgroundColor: tone.withValues(alpha: 0.12),
              child: Text('${board.boardId}',
                  style: TextStyle(color: palette.text, fontSize: 12)),
            ),
            title: Text(board.title),
            subtitle: Text(
              level != null
                  ? '${masteryLabel(level)} — من ${board.startSurah} إلى ${board.endSurah}'
                  : 'من ${board.startSurah} إلى ${board.endSurah}',
              style: const TextStyle(fontSize: 11),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (categoryMap.isNotEmpty) ...[
                  _CategoryChip(
                    category: categoryMap[boardCompositeKey(board.partId, board.boardId)],
                  ),
                  const SizedBox(width: 4),
                ],
                if (readCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.menu_book, size: 12, color: palette.success),
                        const SizedBox(width: 2),
                        Text('$readCount', style: TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold, color: palette.success,
                        )),
                      ],
                    ),
                  ),
                if (level != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text('$mistakes', style: TextStyle(
                      fontSize: 11, fontWeight: FontWeight.bold,
                      color: tone,
                    )),
                  ),
                Icon(Icons.arrow_forward_ios, size: 14, color: palette.accent),
              ],
            ),
            onTap: () async {
              final boardIndex = allOrderedBoards.indexOf(board);
              final result = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => BoardViewerScreen(
                    board: board,
                    partId: partId,
                    studentUid: studentUid,
                    sessionMode: true,
                    sessionId: sessionId,
                    competitionId: competitionId,
                    requiredBoards: allOrderedBoards,
                    categoryMap: categoryMap,
                    reviewBoardIds: reviewBoardIds,
                    currentBoardIndex: boardIndex >= 0 ? boardIndex : null,
                    onBoardChanged: onBoardChanged,
                    isAssistantMode: isAssistantMode,
                  ),
                ),
              );
              if (result == 'cancelled' && context.mounted) {
                Navigator.of(context).pop();
              }
            },
          );
          }),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  final BoardCategory? category;

  const _CategoryChip({this.category});

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (category == null) return const SizedBox.shrink();
    final (String label, Color color) = switch (category!) {
      BoardCategory.newMemorization => ('ج', palette.accent),
      BoardCategory.review => ('م', palette.info),
      BoardCategory.nearReview => ('ق', palette.violet),
      BoardCategory.reinforcement => ('ت', palette.warning),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
