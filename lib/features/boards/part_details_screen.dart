import '../../core/theme/app_palette.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../../providers/settings_provider.dart';
import '../../core/models/board.dart';
import '../../core/utils/utils.dart';
import '../../core/utils/quran_library.dart';
import '../../core/services/firestore_service.dart';
import 'admin_screen.dart';
import '../../widgets/showcase_overlay.dart';
import '../../widgets/pulsing_wrapper.dart';
import '../mushaf/mushaf_screen.dart';
import '../../core/enums/app_mode.dart';
import '../../core/ui/app_notice.dart';

class PartDetailsScreen extends StatefulWidget {
  final int partNumber;
  final String? studentUid;
  final String? studentName;

  const PartDetailsScreen({
    super.key,
    required this.partNumber,
    this.studentUid,
    this.studentName,
  });

  @override
  State<PartDetailsScreen> createState() => _PartDetailsScreenState();
}

/// Holds all evaluation data for a single board
class _BoardEvalData {
  final int totalMistakes;
  final int readCount;
  final int recitationCount; // Formal recitation sessions only
  final int vocalReadCount;
  final int silentReadCount;
  final int tilaawahReadCount;
  final int tilaawahVoiceCount;
  final BoardStatus status;
  final Map<String, int> severityCounts;
  final DateTime? lastReadAt;
  final double masteryPercent;
  final bool hasTadaburCrown;

  const _BoardEvalData({
    this.totalMistakes = 0,
    this.readCount = 0,
    this.recitationCount = 0,
    this.vocalReadCount = 0,
    this.silentReadCount = 0,
    this.tilaawahReadCount = 0,
    this.tilaawahVoiceCount = 0,
    this.status = BoardStatus.unread,
    this.severityCounts = const {'yellow': 0, 'blue': 0, 'brown': 0, 'red': 0},
    this.lastReadAt,
    this.masteryPercent = 100.0,
    this.hasTadaburCrown = false,
  });
}

class _PartDetailsScreenState extends State<PartDetailsScreen> {
  final Map<String, _BoardEvalData> _boardEvalData = {};
  final Map<String, Future<bool?>> _tadabburAudioAvailability = {};
  bool _showShowcase = false;

  // Color map for BoardStatus
  static Color statusColor(BoardStatus status, AppPalette p) {
    switch (status) {
      case BoardStatus.unread:
        return p.mutedText;
      case BoardStatus.perfect:
        return p.success;
      case BoardStatus.yellow:
        return p.yellow;
      case BoardStatus.blue:
        return p.info;
      case BoardStatus.brown:
        return p.brown;
      case BoardStatus.red:
        return p.danger;
    }
  }

  final List<StreamSubscription<QuerySnapshot>> _evaluationsSubscriptions = [];
  String? _boardEvalKey;
  late Stream<QuerySnapshot> _boardsStream;

  @override
  void initState() {
    super.initState();
    _boardsStream = _boardsQuery(widget.partNumber).snapshots();
  }

  Query<Map<String, dynamic>> _boardsQuery(int partNumber) =>
      FirebaseFirestore.instance.collection('boards').where('partId', isEqualTo: partNumber);

  @override
  void didUpdateWidget(covariant PartDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.partNumber != widget.partNumber) {
      _boardsStream = _boardsQuery(widget.partNumber).snapshots();
      _boardEvalKey = null;
    }
  }

  void _rebindBoardEvalData(String uid, List<String> boardIds, String key) {
    for (final subscription in _evaluationsSubscriptions) {
      subscription.cancel();
    }
    _evaluationsSubscriptions.clear();
    _boardEvalData.clear();
    _boardEvalKey = key;
    for (var i = 0; i < boardIds.length; i += 30) {
      final chunk = boardIds.skip(i).take(30).toList();
      final query = FirebaseFirestore.instance
          .collection('students').doc(uid).collection('evaluations')
          .where(FieldPath.documentId, whereIn: chunk);
      _evaluationsSubscriptions.add(query.snapshots().listen((snapshot) {
        if (!mounted) return;
        final presentIds = snapshot.docs.map((doc) => doc.id).toSet();
        setState(() {
          _boardEvalData.removeWhere((id, _) => chunk.contains(id) && !presentIds.contains(id));
          for (final doc in snapshot.docs) {
            final boardId = doc.id;
            final data = doc.data();
            final readCount = (data['readCount'] as num?)?.toInt() ?? 0;
            final recitationCount = (data['recitationCount'] as num?)?.toInt() ?? 0;
            final vocalReadCount = (data['vocalReadCount'] as num?)?.toInt() ?? 0;
            final silentReadCount = (data['silentReadCount'] as num?)?.toInt() ?? 0;
            final tilaawahReadCount = (data['tilaawahReadCount'] as num?)?.toInt() ?? 0;
            final tilaawahVoiceCount = (data['tilaawahVoiceCount'] as num?)?.toInt() ?? 0;
            final totalMistakes = (data['totalMistakes'] as num?)?.toInt() ?? 0;
            final masteryPercent = (data['masteryPercent'] as num?)?.toDouble() ?? 100.0;
            final hasTadaburCrown = data['hasTadaburCrown'] as bool? ?? false;
            final lastReadAtRaw = data['lastReadAt'] ?? data['lastSessionAt'];
            DateTime? lastReadAt;
            if (lastReadAtRaw is Timestamp) {
              lastReadAt = lastReadAtRaw.toDate();
            } else if (lastReadAtRaw != null) {
              lastReadAt = DateTime.tryParse(lastReadAtRaw.toString());
            }
            BoardStatus status;
            Map<String, int> severityCounts;
            final storedStatus = data['status'] as String?;
            final storedCounts = data['severityCounts'];
            if (storedStatus != null) {
              status = BoardStatusCalculator.fromString(storedStatus);
              severityCounts = storedCounts != null
                  ? Map<String, int>.from(storedCounts.map(
                      (k, v) => MapEntry(k.toString(), (v as num).toInt()),
                    ))
                  : const {'yellow': 0, 'blue': 0, 'brown': 0, 'red': 0};
            } else {
              final lvl = masteryLevelFromMistakes(totalMistakes);
              if (recitationCount == 0) {
                status = BoardStatus.unread;
              } else if (lvl == 0) {
                status = BoardStatus.perfect;
              } else if (lvl == 1) {
                status = BoardStatus.yellow;
              } else if (lvl == 2) {
                status = BoardStatus.brown;
              } else {
                status = BoardStatus.red;
              }
              severityCounts = const {'yellow': 0, 'blue': 0, 'brown': 0, 'red': 0};
            }
            _boardEvalData[boardId] = _BoardEvalData(
              totalMistakes: totalMistakes,
              readCount: readCount,
              recitationCount: recitationCount,
              vocalReadCount: vocalReadCount,
              silentReadCount: silentReadCount,
              tilaawahReadCount: tilaawahReadCount,
              tilaawahVoiceCount: tilaawahVoiceCount,
              status: status,
              severityCounts: severityCounts,
              lastReadAt: lastReadAt,
              masteryPercent: masteryPercent,
              hasTadaburCrown: hasTadaburCrown,
            );
          }
        });
      }));
    }
  }

  void _cancelBoardEvalSubscriptions() {
    for (final subscription in _evaluationsSubscriptions) {
      subscription.cancel();
    }
    _evaluationsSubscriptions.clear();
  }

  @override
  void dispose() {
    _cancelBoardEvalSubscriptions();
    super.dispose();
  }

  Widget _buildTadabburIndicator(AppPalette p, {
    required IconData icon,
    required bool isReady,
    required String tooltip,
  }) {
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: (isReady ? p.success : p.danger).withValues(alpha: 0.12),
          shape: BoxShape.circle,
          border: Border.all(
            color: isReady ? p.success : p.danger,
            width: 1,
          ),
        ),
        child: Icon(icon, size: 10, color: isReady ? p.success : p.danger),
      ),
    );
  }

  Future<bool?> _probeTadabburAudio(Board board) {
    final page = board.pageNumber ?? board.boardId;
    final url = QuranLibrary.getExplanationUrl(page).trim();
    if (url.isEmpty) return Future.value(false);
    return _tadabburAudioAvailability.putIfAbsent(
      url,
      () => _probeAudioUrl(url),
    );
  }

  Future<bool?> _probeAudioUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) return false;

    Future<bool?> tryRangeRequest() async {
      final client = http.Client();
      try {
        final request = http.Request('GET', uri)
          ..headers['Range'] = 'bytes=0-0';
        final response = await client
            .send(request)
            .timeout(const Duration(seconds: 5));
        final status = response.statusCode;
        // Cancel immediately if the host ignores Range and returns the full file.
        await response.stream.listen((_) {}).cancel();
        if (status >= 200 && status < 400) return true;
        if (status == 404 || status == 410) return false;
        return null;
      } catch (_) {
        return null;
      } finally {
        client.close();
      }
    }

    final client = http.Client();
    try {
      final response = await client
          .head(uri)
          .timeout(const Duration(seconds: 5));
      if (response.statusCode == 405 || response.statusCode == 501) {
        return await tryRangeRequest();
      }
      if (response.statusCode >= 200 && response.statusCode < 400) return true;
      if (response.statusCode == 404 || response.statusCode == 410) {
        return false;
      }
      return null;
    } catch (_) {
      // A CORS/network error is unknown, not proof that the file is missing.
      return await tryRangeRequest();
    } finally {
      client.close();
    }
  }

  Widget _buildTadabburAudioIndicator(Board board) {
    return FutureBuilder<bool?>(
      future: _probeTadabburAudio(board),
      builder: (context, snapshot) {
        final p = AppPalette.of(context);
        final available = snapshot.data;
        final isChecking = snapshot.connectionState != ConnectionState.done;
        final Color color;
        final String tooltip;
        if (isChecking) {
          color = p.yellow;
          tooltip = 'جارٍ التحقق من توفر الشرح الصوتي';
        } else if (available == true) {
          color = p.success;
          tooltip = 'الشرح الصوتي متاح';
        } else if (available == false) {
          color = p.danger;
          tooltip = 'الشرح الصوتي غير متاح';
        } else {
          color = p.mutedText;
          tooltip = 'تعذر التحقق من توفر الشرح الصوتي';
        }
        return Tooltip(
          message: tooltip,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              shape: BoxShape.circle,
              border: Border.all(
                color: color.withValues(alpha: 0.45),
                width: 1,
              ),
            ),
            child: Icon(
              isChecking ? Icons.more_horiz : Icons.mic,
              size: 10,
              color: color,
            ),
          ),
        );
      },
    );
  }

  void _confirmDelete(BuildContext context, Board board) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("حذف الصفحة"),
        content: const Text("هل أنت متأكد من حذف هذه الصفحة نهائياً؟"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("إلغاء"),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              if (board.id != null) {
                await FirestoreService().deleteBoard(board.id!);
              }
              if (context.mounted) {
                AppNotice.show(context,
                  const SnackBar(content: Text("تم حذف الصفحة بنجاح")),
                );
              }
            },
            child: Text("حذف", style: TextStyle(color: AppPalette.of(context).danger)),
          ),
        ],
      ),
    );
  }

  /// Human-readable "last read" label
  String _lastReadLabel(DateTime? lastReadAt) {
    if (lastReadAt == null) return '';
    final now = DateTime.now();
    final diff = now.difference(lastReadAt);

    if (diff.inSeconds < 60) return 'منذ لحظات';

    if (diff.inMinutes < 60) {
      return 'منذ ${diff.inMinutes} دقيقة';
    }

    if (diff.inHours < 24) {
      final hours = diff.inHours;
      final minutes = diff.inMinutes % 60;
      if (minutes == 0) return 'منذ $hours ساعة';
      return 'منذ $hours ساعة و$minutes دقيقة';
    }

    if (diff.inDays < 30) {
      final days = diff.inDays;
      final hours = diff.inHours % 24;
      if (hours == 0) return 'منذ $days يوم';
      return 'منذ $days يوم و$hours ساعة';
    }

    final months = [
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ];
    int hour = lastReadAt.hour > 12
        ? lastReadAt.hour - 12
        : (lastReadAt.hour == 0 ? 12 : lastReadAt.hour);
    String amPm = lastReadAt.hour >= 12 ? 'م' : 'ص';
    String minStr = lastReadAt.minute.toString().padLeft(2, '0');
    return 'منذ ${lastReadAt.day} ${months[lastReadAt.month - 1]} - $hour:$minStr $amPm';
  }

  void _showEditAdviceDialog(BuildContext context) async {
    final firestoreService = FirestoreService();
    String? currentAdvice = await firestoreService.getAppAdvice();

    // Default text if null
    currentAdvice ??= '''💎 خطوات الحفظ المتقن:
🔹 الفهم والتدبر: استمع أولاً لشرح الآيات وأجب عن التدريبات المصاحبة لضمان فهم المعنى.
🔹 الاستماع والتصحيح: استمع لتلاوة الصفحة بالسرعة العادية، وكرر خلف القارئ أكثر من مرة.
🔹 تسريع التكرار: قم بزيادة سرعة التلاوة واختر نمط (الحدر)، ثم استمع وكرر خلف القارئ.
🔹 التسميع الذاتي: جرب التسميع غيباً لنفسك، ثم اقرأ من المصحف مرات عديدة حتى تتقن.

💡 تنويه تقني هام:
استخدم دائماً المؤشر الأخضر التفاعلي. اضغط واسحب ببطء للأسفل متزامناً مع قراءتك. استخدام المؤشر هو الطريقة الوحيدة لتسجيل عدد مرات التكرار في التطبيق!

❤️ الوصية الأهم:
القرآن كلام الله المحفوظ، ﴿لَا تُحَرِّكْ بِهِ لِسَانَكَ لِتَعْجَلَ بِهِ﴾. لا تجعل همك مجرد إنهاء الحفظ، بل اجعل غايتك أن يرى الله صدقك وحبك لتلاوة كلامه. ثابر واقرأ بحب ويقين.''';

    final textController = TextEditingController(text: currentAdvice);

    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          'تعديل نصيحة الحفظ الموحدة',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: textController,
            maxLines: 15,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: 'اكتب نصيحة الحفظ هنا...',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () async {
              await firestoreService.updateAppAdvice(textController.text);
              if (context.mounted) {
                Navigator.pop(context);
                AppNotice.show(context,
                  const SnackBar(content: Text('تم تحديث نصيحة الحفظ بنجاح')),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPalette.of(context).accent,
              foregroundColor: AppPalette.of(context).onAccent,
            ),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  String _statusTooltip(BoardStatus status, _BoardEvalData eval) {
    switch (status) {
      case BoardStatus.unread:
        return 'لم يتم تسميع هذه الصفحة بعد';
      case BoardStatus.perfect:
        return 'ممتاز! لا أخطاء — ${eval.silentReadCount} 👁️ | ${eval.vocalReadCount} 🎤';
      case BoardStatus.yellow:
        return 'أخطاء خفيفة: ${eval.severityCounts['yellow']} صفراء\n${eval.silentReadCount} 👁️ | ${eval.vocalReadCount} 🎤';
      case BoardStatus.blue:
        return 'أخطاء متوسطة: ${eval.severityCounts['blue']} زرقاء\n${eval.silentReadCount} 👁️ | ${eval.vocalReadCount} 🎤';
      case BoardStatus.brown:
        return 'أخطاء جسيمة: ${eval.severityCounts['brown']} بنية\n${eval.silentReadCount} 👁️ | ${eval.vocalReadCount} 🎤';
      case BoardStatus.red:
        return 'يحتاج إعادة! ${eval.severityCounts['red']} أحمر\nإجمالي أخطاء: ${eval.totalMistakes}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final authUid = context.select((app_auth.AuthProvider p) => p.user?.uid);
    final isAdmin = context.select((app_auth.AuthProvider p) => p.isAdmin);

    return _buildDetails(context, authUid, isAdmin);
  }

  Widget _buildDetails(BuildContext context, String? authUid, bool isAdmin) {
    final p = AppPalette.of(context);
    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                widget.studentName != null
                    ? 'الجزء ${widget.partNumber} - الطالب: ${widget.studentName}'
                    : 'الجزء ${widget.partNumber} - الصفحات',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Tajawal',
                ),
              ),
            ),
            backgroundColor: p.background, foregroundColor: p.text,
            actions: [
              if (isAdmin)
                IconButton(
                  icon: const Icon(Icons.edit_document),
                  tooltip: 'تعديل نصيحة الحفظ',
                  onPressed: () => _showEditAdviceDialog(context),
                ),
              // Showcase button
              IconButton(
                icon: const Icon(Icons.info_outline),
                tooltip: 'شرح الشاشة',
                onPressed: () => setState(() => _showShowcase = true),
              ),
            ],
          ),
          body: StreamBuilder<QuerySnapshot>(
            stream: _boardsStream,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              if (snapshot.hasError) {
                return const Center(
                  child: Text("حدث خطأ أثناء تحميل البيانات"),
                );
              }

              if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                _cancelBoardEvalSubscriptions();
                _boardEvalData.clear();
                _boardEvalKey = null;
                return const Center(
                  child: Text('لا توجد صفحات مضافة لهذا الجزء بعد'),
                );
              }

              final List<Board> sortedBoards = snapshot.data!.docs.map((doc) {
                return Board.fromFirestore(
                  doc.id,
                  doc.data() as Map<String, dynamic>,
                );
              }).toList();

              sortedBoards.sort((a, b) => a.boardId.compareTo(b.boardId));

              final uid = widget.studentUid ?? authUid;
              final boardIds = sortedBoards
                  .map((board) => board.id)
                  .whereType<String>()
                  .toList()..sort();
              final evalKey = '${uid ?? ''}|${boardIds.join(',')}';
              if (evalKey != _boardEvalKey) {
                _boardEvalKey = evalKey;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  _cancelBoardEvalSubscriptions();
                  _boardEvalData.clear();
                  if (uid != null && boardIds.isNotEmpty) {
                    _rebindBoardEvalData(uid, boardIds, evalKey);
                  }
                });
              }

              Board? nextNewBoard;
              Board? criticalReviewBoard;

              if (_boardEvalData.isNotEmpty || sortedBoards.isNotEmpty) {
                for (final board in sortedBoards) {
                  final eval = board.id != null
                      ? (_boardEvalData[board.id] ??
                            const _BoardEvalData(status: BoardStatus.unread))
                      : const _BoardEvalData(status: BoardStatus.unread);

                  if (eval.status == BoardStatus.unread &&
                      eval.readCount == 0) {
                    nextNewBoard = board;
                    break;
                  }
                }

                int highestSeverityScore = -1;
                DateTime? oldestReadAt;
                final now = DateTime.now();

                for (final board in sortedBoards) {
                  final eval = board.id != null
                      ? (_boardEvalData[board.id] ??
                            const _BoardEvalData(status: BoardStatus.unread))
                      : const _BoardEvalData(status: BoardStatus.unread);

                  if (eval.status != BoardStatus.unread &&
                      eval.status != BoardStatus.perfect) {
                    int severityScore = 0;
                    int requiredDays = 999;
                    switch (eval.status) {
                      case BoardStatus.red:
                        severityScore = 4;
                        requiredDays = 1;
                        break;
                      case BoardStatus.brown:
                        severityScore = 3;
                        requiredDays = 2;
                        break;
                      case BoardStatus.blue:
                        severityScore = 2;
                        requiredDays = 3;
                        break;
                      case BoardStatus.yellow:
                        severityScore = 1;
                        requiredDays = 4;
                        break;
                      default:
                        break;
                    }

                    if (eval.lastReadAt != null) {
                      final daysSince = now.difference(eval.lastReadAt!).inDays;
                      if (daysSince >= requiredDays) {
                        if (severityScore > highestSeverityScore ||
                            (severityScore == highestSeverityScore &&
                                (oldestReadAt == null ||
                                    eval.lastReadAt!.isBefore(oldestReadAt)))) {
                          highestSeverityScore = severityScore;
                          oldestReadAt = eval.lastReadAt;
                          criticalReviewBoard = board;
                        }
                      }
                    } else if (severityScore > 0) {
                      if (severityScore >= highestSeverityScore) {
                        highestSeverityScore = severityScore;
                        oldestReadAt = DateTime(2000);
                        criticalReviewBoard = board;
                      }
                    }
                  }
                }
              }

              return ListView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                itemCount: sortedBoards.length,
                itemBuilder: (context, index) {
                  final board = sortedBoards[index];
                  final eval = board.id != null
                      ? (_boardEvalData[board.id] ??
                            const _BoardEvalData(status: BoardStatus.unread))
                      : const _BoardEvalData(status: BoardStatus.unread);

                  final color = statusColor(eval.status, p);
                  final mastery = eval.masteryPercent / 100.0;
                  final lastReadLabel = _lastReadLabel(eval.lastReadAt);
                  final isStale =
                      eval.lastReadAt != null &&
                      DateTime.now().difference(eval.lastReadAt!).inDays > 7;

                  final isNextNewBoard = board == nextNewBoard;
                  final isCriticalReview = board == criticalReviewBoard;

                  return PulsingWrapper(
                    isPulsing: isNextNewBoard,
                    scaleEnd: 1.015,
                    opacityBegin: 0.75,
                    duration: const Duration(milliseconds: 1200),
                    child: Card(
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      elevation: eval.status == BoardStatus.unread
                          ? (isNextNewBoard ? 2 : 1)
                          : 3,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isNextNewBoard
                              ? p.accent
                              : (eval.status == BoardStatus.unread
                                    ? p.border
                                    : color.withValues(alpha: 0.6)),
                          width: isNextNewBoard
                              ? 1.5
                              : (eval.status == BoardStatus.unread ? 0.5 : 1.5),
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          final authProv = context
                              .read<app_auth.AuthProvider>();
                          final currentUserUid = authProv.user?.uid;
                          final isReadOnly =
                              widget.studentUid != null &&
                              widget.studentUid != currentUserUid;

                          if (isReadOnly) {
                            AppNotice.show(context,
                              const SnackBar(
                                content: Text(
                                  'وضع المتابعة: لا يمكنك فتح المصحف في حساب الطالب',
                                ),
                              ),
                            );
                            return;
                          }

                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => MushafScreen(
                                initialBoard: board,
                                initialMode: AppMode.freeReading,
                              ),
                            ),
                          );
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                              child: Row(
                                children: [
                                  // ─── Status Circle with progress ring ───────────────
                                  PulsingWrapper(
                                    isPulsing: isCriticalReview,
                                    scaleEnd: 1.15,
                                    opacityBegin: 0.6,
                                    duration: const Duration(
                                      milliseconds: 1000,
                                    ),
                                    child: Tooltip(
                                      message: _statusTooltip(
                                        eval.status,
                                        eval,
                                      ),
                                      child: SizedBox(
                                        width: 52,
                                        height: 52,
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            // Progress ring
                                            CircularProgressIndicator(
                                              value:
                                                  eval.status ==
                                                      BoardStatus.unread
                                                  ? 0
                                                  : mastery,
                                              strokeWidth: 3.5,
                                              backgroundColor:
                                                  p.track,
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                    color,
                                                  ),
                                            ),
                                            // Inner circle
                                            Container(
                                              width: 38,
                                              height: 38,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color:
                                                    eval.status ==
                                                        BoardStatus.unread
                                                    ? p.track
                                                    : color.withValues(
                                                        alpha: 0.15,
                                                      ),
                                                border: Border.all(
                                                  color:
                                                      eval.status ==
                                                          BoardStatus.unread
                                                      ? p.border
                                                      : color.withValues(
                                                          alpha: 0.6,
                                                        ),
                                                  width: 1.5,
                                                ),
                                              ),
                                              child: Center(
                                                child: Text(
                                                  '${board.boardId}',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.bold,
                                                    color:
                                                        eval.status ==
                                                            BoardStatus.unread
                                                        ? p.mutedText
                                                        : color,
                                                  ),
                                                ),
                                              ),
                                            ),

                                            // Status icon badge (top-right)
                                            if (eval.status ==
                                                BoardStatus.perfect)
                                              Positioned(
                                                top: 0,
                                                right: 0,
                                                child: Container(
                                                  width: 16,
                                                  height: 16,
                                                  decoration:
                                                      BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color: p.success,
                                                      ),
                                                  child: Icon(
                                                    Icons.check,
                                                    size: 10,
                                                    color: p.background,
                                                  ),
                                                ),
                                              ),
                                            if (eval.status == BoardStatus.red)
                                              Positioned(
                                                top: 0,
                                                right: 0,
                                                child: Container(
                                                  width: 16,
                                                  height: 16,
                                                  decoration:
                                                      BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color: p.danger,
                                                      ),
                                                  child: Icon(
                                                    Icons.warning_amber_rounded,
                                                    size: 10,
                                                    color: p.background,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),

                                  // ─── Board info ──────────────────────────────────────
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 4,
                                          children: [
                                            Text(
                                              board.title,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14,
                                              ),
                                            ),
                                            if (isAdmin) ...[
                                              const SizedBox(width: 8),
                                              _buildTadabburIndicator(p,
                                                icon: Icons.text_snippet,
                                                isReady:
                                                    (board.tadabburText ?? '')
                                                        .trim()
                                                        .isNotEmpty,
                                                tooltip: "نص التدبر",
                                              ),
                                              const SizedBox(width: 4),
                                              _buildTadabburAudioIndicator(
                                                board,
                                              ),
                                              const SizedBox(width: 4),
                                              _buildTadabburIndicator(p,
                                                icon: Icons.help_outline,
                                                isReady: board
                                                    .effectiveTadabburQuestions
                                                    .isNotEmpty,
                                                tooltip: "الأسئلة",
                                              ),
                                            ],
                                            const SizedBox(width: 8),
                                            if (eval.hasTadaburCrown)
                                              Container(
                                                margin: const EdgeInsets.only(
                                                  left: 4,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: p.yellow
                                                      .withValues(alpha: 0.15),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  border: Border.all(
                                                    color:
                                                        p.yellow,
                                                    width: 0.5,
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.workspace_premium,
                                                      color: p.yellow,
                                                      size: 14,
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      "متدبر",
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color: p.warning,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            if (eval.status ==
                                                BoardStatus.perfect)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: p.info.withValues(
                                                    alpha: 0.1,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  border: Border.all(
                                                    color: p.info,
                                                    width: 0.5,
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.menu_book,
                                                      color: p.info,
                                                      size: 14,
                                                    ),
                                                    const SizedBox(width: 3),
                                            Text(
                                                      "حافظ",
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color:
                                                            p.info,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                          ],
                                        ),
                                        if (lastReadLabel.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Wrap(
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            spacing: 4,
                                            runSpacing: 4,
                                            children: [
                                              Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    isStale
                                                        ? Icons
                                                              .access_time_outlined
                                                        : Icons.history,
                                                    size: 11,
                                                    color: isStale
                                                        ? p.warning
                                                        : p.mutedText,
                                                  ),
                                                  const SizedBox(width: 3),
                                                  Flexible(
                                                    child: Text(
                                                      lastReadLabel,
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color: isStale
                                                        ? p.warning : p.mutedText,
                                                        fontWeight: isStale
                                                            ? FontWeight.bold
                                                            : FontWeight.normal,
                                                      ),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              if (isStale)
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 1,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        p.track,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    'يحتاج مراجعة',
                                                    style: TextStyle(
                                                      fontSize: 9,
                                                          color: p.warning,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                            if (board.startVerse.trim().isNotEmpty && board.endVerse.trim().isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          'من: ${board.startSurah} (آية ${board.startVerse}) إلى: ${board.endSurah} (آية ${board.endVerse})',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: p.mutedText,
                                          ),
                                        ),
                                            ],
                                        // Severity chips if applicable
                                        if (eval.status != BoardStatus.unread &&
                                            eval.status !=
                                                BoardStatus.perfect) ...[
                                          const SizedBox(height: 4),
                                          _SeverityChipsRow(
                                            counts: eval.severityCounts,
                                            totalMistakes: eval.totalMistakes,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),

                                  // ─── Trailing actions ────────────────────────────────
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (isAdmin) ...[
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                          icon: Icon(
                                                Icons.sync,
                                                color: p.warning,
                                                size: 20,
                                              ),
                                              tooltip: "تحديث ملف الشرح",
                                              constraints: const BoxConstraints(
                                                minWidth: 30,
                                                minHeight: 30,
                                              ),
                                              padding: EdgeInsets.zero,
                                              onPressed: () async {
                                                if (board.pageNumber != null) {
                                                  AppNotice.show(context,
                                                    const SnackBar(
                                                      content: Text(
                                                        'جاري تحديث نسخة الشرح...',
                                                      ),
                                                    ),
                                                  );
                                                  await context
                                                      .read<SettingsProvider>()
                                                      .updateExplanationVersion(
                                                        board.pageNumber!,
                                                      );
                                                  if (context.mounted) {
                                                    AppNotice.show(context,
                                                      const SnackBar(
                                                        content: Text(
                                                          'تم تحديث مسار الشرح بنجاح',
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                }
                                              },
                                            ),
                                            IconButton(
                                              icon: Icon(
                                                Icons.delete_outline,
                                                color: p.danger,
                                                size: 20,
                                              ),
                                              constraints: const BoxConstraints(
                                                minWidth: 30,
                                                minHeight: 30,
                                              ),
                                              padding: EdgeInsets.zero,
                                              onPressed: () => _confirmDelete(
                                                context,
                                                board,
                                              ),
                                            ),
                                            IconButton(
                                              icon: Icon(
                                                Icons.edit,
                                                color: p.info,
                                                size: 20,
                                              ),
                                              constraints: const BoxConstraints(
                                                minWidth: 30,
                                                minHeight: 30,
                                              ),
                                              padding: EdgeInsets.zero,
                                              onPressed: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (context) =>
                                                      AdminScreen(
                                                        boardToEdit: board,
                                                        boardId: board.id!,
                                                      ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                      Icon(
                                        Icons.arrow_forward_ios,
                                        size: 14,
                                        color: p.accent,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (eval.vocalReadCount > 0 ||
                                eval.silentReadCount > 0 ||
                                eval.tilaawahReadCount > 0 ||
                                eval.tilaawahVoiceCount > 0)
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: p.background,
                                  border: Border(
                                    top: BorderSide(
                                      color: p.track,
                                      width: 1,
                                    ),
                                  ),
                                  borderRadius: const BorderRadius.vertical(
                                    bottom: Radius.circular(12),
                                  ),
                                ),
                                child: Wrap(
                                  spacing: 16,
                                  runSpacing: 4,
                                  alignment: WrapAlignment.start,
                                  children: [
                                    if (eval.silentReadCount > 0)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.visibility,
                                            color: p.info,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'تثبيت بصري: ${eval.silentReadCount}',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: p.info,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (eval.vocalReadCount > 0)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.mic,
                                            color: p.success,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'تثبيت جهري: ${eval.vocalReadCount}',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: p.success,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (eval.tilaawahReadCount > 0)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.menu_book,
                                            color: p.warning,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'تلاوة بصري: ${eval.tilaawahReadCount}',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: p.warning,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (eval.tilaawahVoiceCount > 0)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.mic,
                                            color: p.violet,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'تلاوة جهري: ${eval.tilaawahVoiceCount}',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: p.violet,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        if (_showShowcase)
          ShowcaseOverlay(
            title: 'دليل شاشة الصفحات',
            onClose: () => setState(() => _showShowcase = false),
            items: [
              ShowcaseItem(
                icon: Icons.circle,
                title: 'حلقات إتقان الصفحات (Mastery Rings)',
                description:
                    'تُظهِر نسبة اتقان كل صفحة بناءً على الأخطاء. اللون الأخضر ✔️ يعني متقن بلا أخطاء، بينما الأصفر والزرق والبني والأحمر تشير لدرجات التكرار والأخطاء.',
                color: p.success,
              ),
              ShowcaseItem(
                icon: Icons.menu_book,
                title: 'عداد القراءة والتكرار',
                description:
                    'يعرض عدد مرات قراءتك للصفحة باستخدام المؤشر الأخضر التفاعلي داخل شاشة عرض الصفحة.',
                color: p.accent,
              ),
              ShowcaseItem(
                icon: Icons.access_time,
                title: 'تنبيه الصفحات المتروكة',
                description:
                    'تتحول أيقونة الساعة للون البرتقالي مع وسم "يحتاج مراجعة" إذا مضى أكثر من 7 أيام على آخر تسميع للصفحة لتنبيهك بتكرارها.',
                color: p.warning,
              ),
              ShowcaseItem(
                icon: Icons.info_outline,
                title: 'تفاصيل الأخطاء السابقة',
                description:
                    'تظهر رقاقات صغيرة ملونة أسفل اسم الصفحة لتفصيل أخطائك السابقة (صفراء، زرقاء، بنية، حمراء) لمساعدتك في التركيز عليها عند التسميع.',
                color: p.info,
              ),
            ],
          ),
      ],
    );
  }
}

/// Small colored chips showing mistake breakdown
class _SeverityChipsRow extends StatelessWidget {
  final Map<String, int> counts;
  final int totalMistakes;
  const _SeverityChipsRow({required this.counts, required this.totalMistakes});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final items = <Widget>[];
    void addChip(String key, Color color) {
      final count = counts[key] ?? 0;
      if (count > 0) {
        items.add(
          Container(
            margin: const EdgeInsets.only(left: 3),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withValues(alpha: 0.5), width: 1),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 10,
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        );
      }
    }

    addChip('red', p.danger);
    addChip('brown', p.brown);
    addChip('blue', p.info);
    addChip('yellow', p.yellow);

    if (items.isEmpty && totalMistakes > 0) {
      // Fallback for old data where severityCounts wasn't saved
      items.add(
        Container(
          margin: const EdgeInsets.only(left: 3),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: p.track,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border, width: 1),
          ),
          child: Text(
            '$totalMistakes أخطاء سابقة',
            style: TextStyle(
              fontSize: 10,
              color: p.mutedText,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
    }

    if (items.isEmpty) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: items);
  }
}
