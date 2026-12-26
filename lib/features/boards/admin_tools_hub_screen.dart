import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';

import '../../core/ui/app_notice.dart';
import '../../providers/competition_provider.dart';
import 'admin_advanced_ai_settings_screen.dart';
import 'admin_advanced_ai_stats_screen.dart';
import 'admin_ai_stats_screen.dart';
import 'admin_appeals_screen.dart';
import 'admin_feedbacks_screen.dart';
import 'admin_general_settings_screen.dart';
import 'admin_observability_screen.dart';
import 'admin_screen.dart';
import 'admin_settings_screen.dart';
import 'admin_statistics_screen.dart';
import 'admin_users_screen.dart';
import '../profile/diagnostic_speech_screen.dart';
import 'widgets/admin_tadabbur_prompt_dialog.dart';
import 'widgets/admin_tadabbur_video_dialog.dart';

class AdminToolsHubScreen extends StatelessWidget {
  const AdminToolsHubScreen({super.key});

  void _push(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  Widget _section(BuildContext context, {
    required String title,
    required String description,
    required IconData icon,
    required List<Widget> children,
    bool archived = false,
  }) {
    final palette = AppPalette.of(context);
    final accent = archived ? palette.mutedText : palette.accent;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0,
      color: archived ? palette.cardAlt : palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: palette.border,
        ),
      ),
      child: Column(
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: accent.withValues(alpha: 0.12),
              child: Icon(icon, color: accent),
            ),
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(description),
            ),
          ),
          const Divider(height: 1),
          ..._withSeparators(children),
        ],
      ),
    );
  }

  List<Widget> _withSeparators(List<Widget> children) {
    final result = <Widget>[];
    for (var index = 0; index < children.length; index++) {
      if (index > 0) result.add(const Divider(height: 1, indent: 68));
      result.add(children[index]);
    }
    return result;
  }

  Widget _entry(BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
    bool archived = false,
    bool caution = false,
  }) {
    final palette = AppPalette.of(context);
    final color = caution
        ? palette.warning
        : archived
        ? palette.mutedText
        : palette.accent;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Row(
        children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 14))),
          if (archived)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: caution
                    ? palette.warning.withValues(alpha: .12)
                    : palette.cardAlt,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                caution ? 'يتطلب انتباهًا' : 'أرشيف',
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 11, height: 1.4),
      ),
      trailing: const Icon(Icons.chevron_left, size: 22),
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
    );
  }

  Future<void> _openTadabburPrompt(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => const AdminTadabburPromptDialog(),
    );
  }

  Future<void> _openTadabburVideoDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => const AdminTadabburVideoDialog(),
    );
  }

  Future<void> _confirmDuplicateCleanup(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('أداة تنظيف قديمة للمنافسات'),
        content: const Text(
          'هذه العملية تفحص كل المنافسات وتحدد التكرار حسب نوع المنافسة ونطاق الصفحات فقط، ثم تحذف المنافسات الأخرى وسجلات تقدمها وجلساتها. قد تتطابق منافستان مستقلتان بهذا المعيار. لا تشغّلها إلا بعد مراجعة البيانات التي ستتأثر.',
          textDirection: TextDirection.rtl,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('رجوع'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: AppPalette.of(context).warning),
            icon: const Icon(Icons.delete_sweep),
            label: const Text('متابعة الحذف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final provider = context.read<CompetitionProvider>();
    final navigator = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          Center(child: CircularProgressIndicator(color: AppPalette.of(context).accent)),
    );

    try {
      await provider.removeDuplicateCompetitions();
      if (navigator.mounted && navigator.canPop()) navigator.pop();
      AppNotice.showGlobal(
        const SnackBar(content: Text('انتهت عملية تنظيف المنافسات.')),
      );
    } catch (error) {
      if (navigator.mounted && navigator.canPop()) navigator.pop();
      AppNotice.showGlobal(
        SnackBar(content: Text('تعذر تنظيف المنافسات: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('مركز الإدارة'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: palette.card,
              border: Border.all(color: palette.border),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'إدارة التطبيق',
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'اختر المجال المطلوب. الأدوات المؤرشفة ما زالت متاحة للمراجعة أو الصيانة.',
                  style: TextStyle(color: palette.mutedText, height: 1.5),
                ),
              ],
            ),
          ),
          _section(context,
            title: 'المصحف والمحتوى',
            description: 'إدارة صفحات المصحف ومحتوى التدبر ومصادر القراءة.',
            icon: Icons.menu_book_outlined,
            children: [
              _entry(context,
                title: 'لوحة إدارة المحتوى',
                subtitle: 'صفحات المصحف والبيانات والأسئلة.',
                icon: Icons.dashboard_customize_outlined,
                onTap: () => _push(context, const AdminScreen()),
              ),
              _entry(context,
                title: 'إضافة النص والأسئلة التدبرية',
                subtitle: 'الفقرة التشويقية ونص التدبر والأسئلة البعدية.',
                icon: Icons.auto_awesome,
                onTap: () => _openTadabburPrompt(context),
              ),
              _entry(context,
                title: 'إضافة رابط فيديو التدبر',
                subtitle: 'ربط رابط YouTube برقم صفحة محدد.',
                icon: Icons.video_library_outlined,
                onTap: () => _openTadabburVideoDialog(context),
              ),
              _entry(context,
                title: 'مصادر الصور والتلاوات',
                subtitle: 'روابط صور الصفحات والتلاوة والشرح.',
                icon: Icons.perm_media_outlined,
                onTap: () => _push(context, const AdminSettingsScreen()),
              ),
            ],
          ),
          _section(context,
            title: 'المستخدمون والدعم',
            description: 'الأدوار والقيود والطلبات الواردة من المستخدمين.',
            icon: Icons.support_agent,
            children: [
              _entry(context,
                title: 'المستخدمون والصلاحيات',
                subtitle: 'إدارة أدوار الحسابات والقيود.',
                icon: Icons.manage_accounts_outlined,
                onTap: () => _push(context, const AdminUsersScreen()),
              ),
              const _PublicProfileBackfillEntry(),
              _entry(context,
                title: 'طلبات الاستئناف',
                subtitle: 'مراجعة طلبات رفع الإيقاف عن الحسابات.',
                icon: Icons.gavel_outlined,
                onTap: () => _push(context, const AdminAppealsScreen()),
              ),
              _entry(context,
                title: 'ملاحظات ومقترحات المستخدمين',
                subtitle: 'متابعة الرسائل المرسلة إلى الإدارة.',
                icon: Icons.feedback_outlined,
                onTap: () => _push(context, const AdminFeedbacksScreen()),
              ),
            ],
          ),
          _section(context,
            title: 'إعدادات التطبيق',
            description: 'ضبط الجلسات والخطط والمشاركة.',
            icon: Icons.tune,
            children: [
              _entry(context,
                title: 'إعدادات التطبيق والتسميع',
                subtitle: 'إعدادات الجلسات وخطة الحفظ وجودة التسميع.',
                icon: Icons.settings_applications_outlined,
                onTap: () => _push(context, const AdminGeneralSettingsScreen()),
              ),
            ],
          ),
          _section(context,
            title: 'الذكاء الاصطناعي',
            description: 'إدارة صلاحيات الاستخدام ومراقبة أداء البوابة.',
            icon: Icons.smart_toy_outlined,
            children: [
              _entry(context,
                title: 'صلاحيات الذكاء واختباره',
                subtitle: 'السماح العام والاستثناءات واختبار توليد فعلي.',
                icon: Icons.key_outlined,
                onTap: () =>
                    _push(context, const AdminAdvancedAiSettingsScreen()),
              ),
              _entry(context,
                title: 'مراقبة بوابة الذكاء',
                subtitle: 'الإخفاقات والبدائل وأزمنة الاستجابة.',
                icon: Icons.analytics_outlined,
                onTap: () => _push(context, const AdminAdvancedAiStatsScreen()),
              ),
            ],
          ),
          _section(context,
            title: 'صحة التطبيق والأمان',
            description: 'تقارير الأعطال الآمنة من الويب والجوال.',
            icon: Icons.monitor_heart_outlined,
            children: [
              _entry(context,
                title: 'مراقبة صحة التطبيق',
                subtitle: 'الأعطال والإصدارات والمنصات خلال آخر 30 يومًا.',
                icon: Icons.health_and_safety_outlined,
                onTap: () => _push(context, const AdminObservabilityScreen()),
              ),
            ],
          ),
          _section(context,
            title: 'عناصر مؤرشفة',
            description:
                'عناصر قديمة أو محدودة الاستخدام؛ ما زالت قابلة للفتح.',
            icon: Icons.archive_outlined,
            archived: true,
            children: [
              _entry(context,
                title: 'إحصائيات التطبيق التاريخية',
                subtitle: 'مجاميع قديمة؛ تحميلها يقرأ سجلات واسعة.',
                icon: Icons.query_stats,
                archived: true,
                onTap: () => _push(context, const AdminStatisticsScreen()),
              ),
              _entry(context,
                title: 'عداد نجاح توليد الأسئلة القديم',
                subtitle: 'عداد تاريخي لا يتابع مسار التوليد الحالي.',
                icon: Icons.countertops_outlined,
                archived: true,
                onTap: () => _push(context, const AdminAiStatsScreen()),
              ),
              _entry(context,
                title: 'تشخيص الميكروفون',
                subtitle: 'اختبار محلي لسماع الميكروفون وحالته.',
                icon: Icons.mic_none_outlined,
                archived: true,
                onTap: () => _push(context, const DiagnosticSpeechScreen()),
              ),
              _entry(context,
                title: 'تنظيف المنافسات المكررة',
                subtitle: 'أداة حذف قديمة؛ راجع التحذير قبل تشغيلها.',
                icon: Icons.delete_sweep_outlined,
                archived: true,
                caution: true,
                onTap: () => _confirmDuplicateCleanup(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PublicProfileBackfillEntry extends StatefulWidget {
  const _PublicProfileBackfillEntry();

  @override
  State<_PublicProfileBackfillEntry> createState() =>
      _PublicProfileBackfillEntryState();
}

class _PublicProfileBackfillEntryState
    extends State<_PublicProfileBackfillEntry> {
  bool _isRunning = false;
  int _processedCount = 0;

  Future<void> _runBackfill() async {
    setState(() {
      _isRunning = true;
      _processedCount = 0;
    });

    final callable = FirebaseFunctions.instanceFor(
      region: 'us-central1',
    ).httpsCallable('backfillPublicProfiles');
    String? lastUid;
    final seenCursors = <String>{};
    var totalProcessed = 0;

    try {
      while (true) {
        final response = await callable.call({
          'limit': 200,
          'startAfterUid': lastUid,
        });
        if (!mounted) return;

        final data = response.data;
        if (data is! Map) {
          throw const FormatException('Invalid backfill response.');
        }

        final processed = data['processed'];
        final done = data['done'];
        if (processed is! int || processed < 0 || done is! bool) {
          throw const FormatException('Invalid backfill response.');
        }

        totalProcessed += processed;
        setState(() => _processedCount = totalProcessed);

        if (done) {
          AppNotice.show(
            context,
            SnackBar(
              content: Text(
                'اكتمل ترحيل الملف العام لـ $totalProcessed وثيقة.',
              ),
            ),
          );
          return;
        }

        if (processed == 0) {
          throw StateError('Backfill made no progress.');
        }

        final nextCursor = data['nextStartAfterUid'];
        if (nextCursor is! String ||
            nextCursor.isEmpty ||
            nextCursor == lastUid ||
            !seenCursors.add(nextCursor)) {
          throw StateError('Backfill returned an invalid cursor.');
        }
        lastUid = nextCursor;
      }
    } catch (error) {
      if (!mounted) return;
      AppNotice.show(
        context,
        SnackBar(content: Text(_safeErrorMessage(error))),
      );
    } finally {
      if (mounted) {
        setState(() => _isRunning = false);
      }
    }
  }

  String _safeErrorMessage(Object error) {
    if (error is FirebaseFunctionsException) {
      switch (error.code) {
        case 'permission-denied':
        case 'unauthenticated':
          return 'لا تملك الصلاحية اللازمة لتنفيذ الترحيل.';
        case 'unavailable':
        case 'deadline-exceeded':
        case 'network-request-failed':
          return 'تعذر الاتصال بالخادم. تحقق من الاتصال ثم أعد المحاولة.';
        case 'resource-exhausted':
          return 'الخادم مشغول حاليًا. أعد المحاولة لاحقًا.';
      }
    }
    return 'تعذر إكمال الترحيل. أعد المحاولة لاحقًا.';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: Icon(Icons.public, color: AppPalette.of(context).accent),
          title: const Text('ترحيل الملفات العامة'),
          subtitle: Text(
            _isRunning
                ? 'تمت معالجة $_processedCount وثيقة حتى الآن.'
                : 'إنشاء الملفات العامة للمستخدمين القدامى على دفعات.',
            style: const TextStyle(fontSize: 11, height: 1.4),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 3,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _isRunning ? null : _runBackfill,
              icon: _isRunning
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync),
              label: const Text('ترحيل الملف العام للمستخدمين'),
            ),
          ),
        ),
      ],
    );
  }
}
