import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../../core/services/firestore_service.dart';
import '../../core/ui/app_notice.dart';

class AdminStatisticsScreen extends StatefulWidget {
  const AdminStatisticsScreen({super.key});

  @override
  State<AdminStatisticsScreen> createState() => _AdminStatisticsScreenState();
}

class _AdminStatisticsScreenState extends State<AdminStatisticsScreen> {
  final FirestoreService _firestoreService = FirestoreService();
  bool _isLoading = true;
  Map<String, dynamic>? _stats;
  DateTime? _lastRefreshedAt;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    setState(() => _isLoading = true);
    try {
      final stats = await _firestoreService.getAdminStatistics();
      if (mounted) {
        setState(() {
          _stats = stats;
          _lastRefreshedAt = DateTime.now();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        AppNotice.show(context,
          SnackBar(content: Text('حدث خطأ أثناء جلب الإحصائيات: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('إحصائيات التطبيق'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'تحديث',
            onPressed: _isLoading ? null : _loadStats,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _stats == null
          ? const Center(child: Text('لا توجد إحصائيات متاحة'))
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    final palette = AppPalette.of(context);
    return RefreshIndicator(
      onRefresh: _loadStats,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildStatisticsNotice(),
          if (_lastRefreshedAt != null) ...[
            Text(
              'آخر تحديث: ${_lastRefreshedAt!.toLocal().toIso8601String().substring(0, 16).replaceFirst('T', ' ')}',
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.mutedText, fontSize: 12),
            ),
            const SizedBox(height: 12),
          ],
          _buildSectionTitle('المستخدمون والمجتمع'),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  title: 'إجمالي المستخدمين',
                  value: _stats!['totalUsers'].toString(),
                  icon: Icons.people,
                  color: palette.info,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildStatCard(
                  title: 'المتطوعون للمساعدة',
                  value: _stats!['helpersCount'].toString(),
                  icon: Icons.volunteer_activism,
                  color: palette.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('إنجازات التدبر'),
          _buildTadaburStatsCard(),
          const SizedBox(height: 24),
          _buildSectionTitle('التلاوة والحفظ'),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  title: 'الصفحات المتقنة (حافظ)',
                  value: _stats!['totalPerfectBoards'].toString(),
                  icon: Icons.verified,
                  color: palette.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('نشاط القراءة'),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  title: 'سجلات التقييم',
                  value: _stats!['totalEvaluations'].toString(),
                  icon: Icons.assignment_turned_in,
                  color: palette.violet,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildStatCard(
                  title: 'مرات القراءة',
                  value: _stats!['totalReadCount'].toString(),
                  icon: Icons.menu_book,
                  color: palette.info,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  title: 'القراءة الصوتية',
                  value: _stats!['totalVocalReadCount'].toString(),
                  icon: Icons.mic,
                  color: palette.mutedText,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildStatCard(
                  title: 'القراءة الصامتة',
                  value: _stats!['totalSilentReadCount'].toString(),
                  icon: Icons.visibility,
                  color: palette.brown,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('جلسات التسميع التعاونية'),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  title: 'الجلسات المكتملة',
                  value: _stats!['completedSessions'].toString(),
                  icon: Icons.done_all,
                  color: palette.violet,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildStatCard(
                  title: 'الطلبات المعلقة',
                  value: _stats!['pendingRequests'].toString(),
                  icon: Icons.pending_actions,
                  color: palette.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  title: 'الجلسات غير المكتملة (مبتسرة)',
                  value: _stats!['totalRushedSessions']?.toString() ?? '0',
                  icon: Icons.timer_off,
                  color: palette.danger,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatisticsNotice() {
    final palette = AppPalette.of(context);
    final errors =
        (_stats?['_errors'] as List?)?.cast<String>() ?? const <String>[];
    final failedSources = errors.map(_statSourceLabel).toSet().join('، ');
    if (errors.isEmpty) {
      return Card.outlined(
        color: palette.cardAlt,
        child: const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'هذه مجاميع نشاط تاريخية تُحسب عند فتح الشاشة؛ لا تعرض إحصاءات أجهزة المستخدمين أو الأعطال الحية. بعض المؤشرات تقرأ سجلات النشاط كاملة، لذلك لا تمثل قياسًا لأداء المنصة تحت الحمل.',
          ),
        ),
      );
    }

    return Card.outlined(
      color: palette.warning.withValues(alpha: .12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded, color: palette.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'تعذر تحميل: $failedSources. الأرقام الأخرى تخص البيانات التي تم تحميلها بنجاح؛ اضغط تحديث للمحاولة مرة أخرى. هذه الشاشة لا ترسل تقارير أعطال الأجهزة.',
                style: TextStyle(color: palette.text),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _statSourceLabel(String source) {
    if (source.startsWith('evaluations')) return 'سجلات التقييم';
    switch (source) {
      case 'users':
        return 'حسابات المستخدمين';
      case 'pendingRequests':
        return 'الطلبات المعلقة';
      case 'completedSessions':
        return 'الجلسات المكتملة';
      default:
        return 'بعض السجلات';
    }
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: AppPalette.of(context).text,
        ),
      ),
    );
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Card.outlined(
      shape: RoundedRectangleBorder(
        side: BorderSide(color: AppPalette.of(context).border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 28),
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppPalette.of(context).mutedText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTadaburStatsCard() {
    final palette = AppPalette.of(context);
    int audio = _stats!['totalAudioCrowns'] ?? 0;
    int text = _stats!['totalTextCrowns'] ?? 0;
    int total = audio + text;

    // Fallback if zero
    double audioPercent = total > 0 ? audio / total : 0.5;
    double textPercent = total > 0 ? text / total : 0.5;

    return Card.outlined(
      shape: RoundedRectangleBorder(
        side: BorderSide(color: palette.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'إجمالي تيجان التدبر',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                Text(
                  '$total',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: palette.yellow,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              'مصادر التدبر (سمعي مقابل مقروء)',
              style: TextStyle(fontSize: 13, color: palette.mutedText),
            ),
            const SizedBox(height: 12),
            // Custom Bar Chart
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Row(
                children: [
                  Expanded(
                    flex: (audioPercent * 100).toInt(),
                    child: Container(
                      height: 24,
                      color: palette.info,
                      alignment: Alignment.center,
                      child: audio > 0
                          ? Text(
                              '${(audioPercent * 100).toInt()}%',
                              style: TextStyle(
                                color: palette.onAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            )
                          : null,
                    ),
                  ),
                  Expanded(
                    flex: (textPercent * 100).toInt(),
                    child: Container(
                      height: 24,
                      color: palette.warning,
                      alignment: Alignment.center,
                      child: text > 0
                          ? Text(
                              '${(textPercent * 100).toInt()}%',
                              style: TextStyle(
                                color: palette.onAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            )
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // Legend
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Row(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: palette.info,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'استماع الشرح ($audio)',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: palette.warning,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'قراءة النص ($text)',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
