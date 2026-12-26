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

part 'part_details/board_eval_data.dart';
part 'part_details/part_tadabbur_audio.dart';
part 'part_details/part_details_layout.dart';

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
}
