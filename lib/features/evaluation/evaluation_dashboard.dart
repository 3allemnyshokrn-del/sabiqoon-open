import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import '../../core/models/models.dart';
import '../../core/utils/utils.dart';
import '../../providers/evaluation_provider.dart';
import '../../providers/study_plan_provider.dart';
import '../../providers/app_config_provider.dart';
import 'widgets/board_evaluation_card.dart';
import 'widgets/pattern_summary_widget.dart';
import 'widgets/mastery_progress_ring.dart';
import 'widgets/evaluation_summary.dart';

class EvaluationDashboard extends StatefulWidget {
  final String studentUid;

  const EvaluationDashboard({super.key, required this.studentUid});

  @override
  State<EvaluationDashboard> createState() => _EvaluationDashboardState();
}

class _EvaluationDashboardState extends State<EvaluationDashboard>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<EvaluationSummary> _evaluations = [];
  List<Mistake> _allMistakes = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);

    var evalProvider = context.read<EvaluationProvider>();
    final uid = widget.studentUid;
    var snapshot = context.read<StudyPlanProvider?>()?.liveEvaluationsFor(uid);
    final evaluations = await evalProvider.loadAllEvaluations(
      uid,
      live: snapshot,
      onSnapshot: (value) => snapshot = value,
    );
    final mistakes = await evalProvider.loadAllMistakes(uid, evaluations: snapshot);
    if (!mounted) return;
    setState(() {
      _evaluations = evaluations;
      _allMistakes = mistakes;
      _isLoading = false;
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    double overallMastery = _calculateOverallMastery();
    final threshold = context.read<AppConfigProvider>().settings.recurringMistakeThreshold;
    var report = PatternMatcher.generateReport(_allMistakes, recurringThreshold: threshold);
    int totalBoards = _evaluations.length;
    int boardsMastered = _evaluations.where((e) => e.masteryPercent >= 80).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('لوحة التقييم'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.dashboard), text: 'نظرة عامة'),
            Tab(icon: Icon(Icons.map), text: 'الخريطة الحرارية'),
            Tab(icon: Icon(Icons.trending_up), text: 'الأنماط'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildOverviewTab(overallMastery, report, totalBoards, boardsMastered),
          _buildHeatmapTab(),
          _buildPatternsTab(report),
        ],
      ),
    );
  }

  Widget _buildOverviewTab(
    double overallMastery,
    PatternReport report,
    int totalBoards,
    int boardsMastered,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildMasteryHeader(overallMastery, totalBoards, boardsMastered),
          const SizedBox(height: 20),
          const Text(
            'الصفحات',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          if (_evaluations.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('لا توجد تقييمات بعد'),
              ),
            )
          else
            ..._evaluations.map(
              (e) => BoardEvaluationCard(
                evaluation: e,
                onTap: () => _showBoardDetails(e),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMasteryHeader(
    double mastery,
    int totalBoards,
    int boardsMastered,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppPalette.of(context).card,
        border: Border.all(color: AppPalette.of(context).border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              MasteryProgressRing(masteryPercent: mastery),
              Flexible(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildStatItem('إجمالي الصفحات', '$totalBoards'),
                  const SizedBox(height: 8),
                  _buildStatItem('صفحات متقنة', '$boardsMastered'),
                ],
              )),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: AppPalette.of(context).text,
          ),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: AppPalette.of(context).mutedText),
        ),
      ],
    );
  }

  Widget _buildHeatmapTab() {
    if (_evaluations.isEmpty) {
      return const Center(child: Text('لا توجد بيانات خريطة حرارية'));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _evaluations.length,
      itemBuilder: (context, index) {
        var eval_ = _evaluations[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: Text(
                      eval_.boardTitle,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    )),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: MasteryCalculator.getColor(eval_.masteryPercent).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${eval_.masteryPercent.toStringAsFixed(0)}%',
                        style: TextStyle(color: AppPalette.of(context).text),
                      ),
                    ),
                  ],
                ),
                if (eval_.nextReviewAt != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'المراجعة القادمة: ${_formatDate(eval_.nextReviewAt!)}',
                      style: TextStyle(fontSize: 12, color: AppPalette.of(context).mutedText),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPatternsTab(PatternReport report) {
    final palette = AppPalette.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PatternSummaryWidget(report: report),
          const SizedBox(height: 20),
          if (report.recommendations.isNotEmpty) ...[
            const Text(
              'التوصيات',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            ...report.recommendations.map(
              (rec) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.accent.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.lightbulb_outline, color: palette.accent),
                    const SizedBox(width: 8),
                    Expanded(child: Text(rec)),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  double _calculateOverallMastery() {
    if (_evaluations.isEmpty) return 0;
    double sum = _evaluations.map((e) => e.masteryPercent).reduce((a, b) => a + b);
    return sum / _evaluations.length;
  }

  String _formatDate(DateTime date) {
    return '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
  }

  void _showBoardDetails(EvaluationSummary evaluation) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        maxChildSize: 0.9,
        builder: (context, scrollController) => _BoardDetailsSheet(
          evaluation: evaluation,
          scrollController: scrollController,
        ),
      ),
    );
  }
}

class _BoardDetailsSheet extends StatelessWidget {
  final EvaluationSummary evaluation;
  final ScrollController scrollController;

  const _BoardDetailsSheet({
    required this.evaluation,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      child: ListView(
        controller: scrollController,
        children: [
          const Text(
            'تفاصيل الصفحة',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.book),
            title: const Text('اسم الصفحة'),
            trailing: Text(evaluation.boardTitle),
          ),
          ListTile(
            leading: const Icon(Icons.error_outline),
            title: const Text('إجمالي الأخطاء'),
            trailing: Text('${evaluation.totalMistakes}'),
          ),
          ListTile(
            leading: const Icon(Icons.healing),
            title: const Text('أخطاء تم علاجها'),
            trailing: Text('${evaluation.healedMistakes}'),
          ),
          ListTile(
            leading: const Icon(Icons.emoji_events),
            title: const Text('نسبة الإتقان'),
            trailing: Text('${evaluation.masteryPercent.toStringAsFixed(1)}%'),
          ),
          if (evaluation.nextReviewAt != null)
            ListTile(
              leading: const Icon(Icons.calendar_today),
              title: const Text('المراجعة القادمة'),
              trailing: Text(_formatDate(evaluation.nextReviewAt!)),
            ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
  }
}
