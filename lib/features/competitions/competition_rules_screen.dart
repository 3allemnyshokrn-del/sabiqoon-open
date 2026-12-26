import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';

class CompetitionRulesScreen extends StatefulWidget {
  const CompetitionRulesScreen({super.key});

  @override
  State<CompetitionRulesScreen> createState() => _CompetitionRulesScreenState();
}

class _CompetitionRulesScreenState extends State<CompetitionRulesScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '📖 قواعد المنافسات',
          style: TextStyle(
            color: AppPalette.of(context).text,
            fontWeight: FontWeight.bold,
            fontSize: 18,
            fontFamily: 'Cairo',
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppPalette.of(context).accent,
          unselectedLabelColor: AppPalette.of(context).mutedText,
          indicatorColor: AppPalette.of(context).accent,
          labelStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
          tabs: const [
            Tab(text: '🕌 منافسة الحفظ'),
            Tab(text: '📖 منافسة التلاوة'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildHifzTab(),
          _buildRecitationTab(),
        ],
      ),
    );
  }

  Widget _buildSectionCard({
    required String icon,
    required String title,
    required Widget body,
    Color? borderColor,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppPalette.of(context).card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: borderColor ?? AppPalette.of(context).accent.withValues(alpha: 0.12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(icon, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  title,
                  style: TextStyle(
                    color: AppPalette.of(context).accent,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    fontFamily: 'Cairo',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          body,
        ],
      ),
    );
  }

  Widget _buildHifzTab() {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        _buildSectionCard(
          icon: '🤝',
          title: 'آلية التسميع',
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildBodyText(
                'يطلب المستخدم جلسة تسميع من المساعد المعتمد أو أحد المتنافسين (في المنافسات التبادلية).',
              ),
              const SizedBox(height: 8),
              _buildBodyText(
                'أثناء التسميع، يسجل المساعد الأخطاء على الصفحات حسب تكرار كل خطأ.',
              ),
              const SizedBox(height: 8),
              _buildBodyText(
                'بعد انتهاء الجلسة، يضغط المساعد على "إنهاء واعتماد" ويُحتسب التقييم تلقائياً.',
              ),
            ],
          ),
        ),
        _buildSectionCard(
          icon: '⚖️',
          title: 'أوزان الأخطاء',
          borderColor: AppPalette.of(context).yellow.withValues(alpha: 0.3),
          body: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                decoration: BoxDecoration(
                  color: AppPalette.of(context).cardAlt,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    _buildHeaderCell('التكرار', flex: 2),
                    _buildHeaderCell('الوزن', flex: 1),
                    _buildHeaderCell('اللون', flex: 2),
                  ],
                ),
              ),
              const Divider(height: 1),
              _buildSeverityRow('الأولى', 3, '🟡', 'أصفر'),
              const Divider(height: 1),
              _buildSeverityRow('الثانية', 4, '🔵', 'أزرق'),
              const Divider(height: 1),
              _buildSeverityRow('الثالثة', 6, '🟤', 'بني'),
              const Divider(height: 1),
              _buildSeverityRow('الرابعة فأكثر', 9, '🔴', 'أحمر'),
              const SizedBox(height: 8),
              _buildBodyText(
                '* كلما تكرر الخطأ في جلسات متعددة زاد وزنه.',
                fontSize: 11,
              ),
            ],
          ),
        ),
        _buildSectionCard(
          icon: '✏️',
          title: 'معادلة التقييم',
          borderColor: AppPalette.of(context).accent.withValues(alpha: 0.4),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildBodyText(
                'النسبة المئوية لكل جلسة تُحسب كالتالي:',
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppPalette.of(context).accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppPalette.of(context).border),
                ),
                child: Text(
                  'الخصم = مجموع (عدد الأخطاء × وزنها)\n         ────────────────────\n             √ عدد الصفحات\n\nالنسبة = 100 - الخصم',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppPalette.of(context).accent,
                    fontSize: 13,
                    fontFamily: 'Cairo',
                    height: 1.6,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _buildBodyText(
                'مثال: 5 أخطاء صفراء على صفحتين ← 5×3=15 ← 15÷√2=10.6 ← 89.4%',
                fontSize: 11,
              ),
            ],
          ),
        ),
        _buildSectionCard(
          icon: '🎯',
          title: 'شرط التجاوز',
          borderColor: AppPalette.of(context).success.withValues(alpha: 0.3),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppPalette.of(context).success.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Expanded(
                      child: _buildConditionBox(
                        emoji: '✅',
                        condition: '≥ 70%',
                        label: 'تُحتسب الصفحات في الرصيد',
                        color: AppPalette.of(context).success,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildConditionBox(
                        emoji: '❌',
                        condition: '< 70%',
                        label: 'لا تُحتسب — تحتاج إعادة تسميع',
                        color: AppPalette.of(context).danger,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _buildBodyText(
                'الأخطاء تُحفظ للمراجعة حتى لو لم يجتاز المستخدم.',
                fontSize: 11,
              ),
            ],
          ),
        ),
        _buildSectionCard(
          icon: '📊',
          title: 'الجودة التراكمية',
          borderColor: AppPalette.of(context).info.withValues(alpha: 0.3),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildBodyText(
                'جودة المستخدم في لوحة الصدارة = متوسط كل جلساته الناجحة:',
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppPalette.of(context).info.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppPalette.of(context).info.withValues(alpha: 0.12)),
                ),
                child: Text(
                  'جلسة 1: 95%\nجلسة 2: 60%\nجلسة 3: 97%\n────────────────\nالمعدل التراكمي: 84%',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppPalette.of(context).info,
                    fontSize: 13,
                    fontFamily: 'Cairo',
                    height: 1.6,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildBodyText(
                'الجلسات التي لم يتم اجتيازها (< 70%) لا تؤثر على المعدل التراكمي.',
                fontSize: 11,
              ),
            ],
          ),
        ),
        _buildSectionCard(
          icon: '🏆',
          title: 'طريقة الترتيب في لوحة الصدارة',
          borderColor: AppPalette.of(context).yellow.withValues(alpha: 0.4),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppPalette.of(context).yellow.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppPalette.of(context).yellow.withValues(alpha: 0.12)),
                ),
                child: Text(
                  'rankScore = الصفحات المنجزة × (الجودة / 100)',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppPalette.of(context).yellow,
                    fontSize: 13,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _buildBodyText(
                'عدد الصفحات × الجودة التراكمية — الأعلى في المقدمة.',
              ),
              const SizedBox(height: 4),
              _buildBodyText(
                'عند التساوي: الأسبق وصولاً إلى هذه النقطة يتقدم.',
              ),
            ],
          ),
        ),
        _buildSectionCard(
          icon: '💡',
          title: 'مثال توضيحي للترتيب',
          body: Column(
            children: [
              _buildExampleRow('🥇', 'أحمد', 14, '87.7%', '12.28'),
              const Divider(height: 1),
              _buildExampleRow('🥈', 'محمد', 15, '78.6%', '11.79'),
              const Divider(height: 1),
              _buildExampleRow('🥉', 'خالد', 14, '71.4%', '10.00'),
              const SizedBox(height: 8),
              _buildBodyText(
                'أحمد أقل في الصفحات من محمد لكن جودته أعلى ← يتفوق في الترتيب.',
                fontSize: 11,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildRecitationTab() {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        _buildSectionCard(
          icon: '📖',
          title: 'آلية القراءة',
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildBodyText(
                'المستخدم يقرأ الصفحات بنفسه دون الحاجة لمساعد.',
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                decoration: BoxDecoration(
                  color: AppPalette.of(context).accent.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppPalette.of(context).border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildReadTypeBox('🎙️', 'صوتي (جهري)', 'يقرأ بصوت مرتفع'),
                    Container(
                      width: 1,
                      height: 40,
                      color: AppPalette.of(context).accent.withValues(alpha: 0.12),
                    ),
                    _buildReadTypeBox('👁️', 'بصري (صامت)', 'يقرأ بصمت'),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _buildBodyText(
                'كل قراءة تُحتسب فوراً عند الانتقال للصفحة التالية.',
              ),
            ],
          ),
        ),
        _buildSectionCard(
          icon: '✅',
          title: 'لا تقييم جودة',
          borderColor: AppPalette.of(context).success.withValues(alpha: 0.3),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildBodyText(
                'منافسة التلاوة مفتوحة للجميع دون تقييم أو تسجيل أخطاء.',
              ),
              const SizedBox(height: 8),
              _buildBodyText(
                'التركيز على الاستمرارية والمواظبة على القراءة.',
              ),
              const SizedBox(height: 8),
              _buildBodyText(
                'جميع الجلسات تحتسب فوراً في رصيد المستخدم.',
              ),
            ],
          ),
        ),
        _buildSectionCard(
          icon: '🏆',
          title: 'طريقة الترتيب',
          borderColor: AppPalette.of(context).yellow.withValues(alpha: 0.4),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppPalette.of(context).yellow.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppPalette.of(context).yellow.withValues(alpha: 0.12)),
                ),
                child: Text(
                  'الترتيب = عدد الصفحات المنجزة فقط',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppPalette.of(context).yellow,
                    fontSize: 13,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _buildBodyText(
                'الأكثر قراءةً في المقدمة.',
              ),
              const SizedBox(height: 4),
              _buildBodyText(
                'عند التساوي: الأسبق وصولاً إلى هذه النقطة يتقدم.',
              ),
            ],
          ),
        ),
        _buildSectionCard(
          icon: '💡',
          title: 'مثال توضيحي للترتيب',
          body: Column(
            children: [
              _buildExampleRow('🥇', 'أحمد', 25, '—', '25'),
              const Divider(height: 1),
              _buildExampleRow('🥈', 'محمد', 20, '—', '20'),
              const Divider(height: 1),
              _buildExampleRow('🥉', 'خالد', 18, '—', '18'),
              const SizedBox(height: 8),
              _buildBodyText(
                'الترتيب يعتمد فقط على عدد الصفحات المنجزة.',
                fontSize: 11,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildBodyText(String text, {double fontSize = 13}) {
    return Text(
      text,
      style: TextStyle(
        color: AppPalette.of(context).mutedText,
        fontSize: fontSize,
        fontFamily: 'Cairo',
        height: 1.5,
      ),
    );
  }

  Widget _buildHeaderCell(String text, {int flex = 1}) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: AppPalette.of(context).mutedText,
          fontSize: 11,
          fontFamily: 'Cairo',
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildSeverityRow(String repeat, int weight, String emoji, String name) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              repeat,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppPalette.of(context).text,
                fontSize: 13,
                fontFamily: 'Cairo',
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: Text(
              '$weight',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppPalette.of(context).accent,
                fontSize: 15,
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              '$emoji $name',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppPalette.of(context).text,
                fontSize: 13,
                fontFamily: 'Cairo',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConditionBox({
    required String emoji,
    required String condition,
    required String label,
    required Color color,
  }) {
    return Column(
      children: [
        Text(emoji, style: const TextStyle(fontSize: 24)),
        const SizedBox(height: 4),
        Text(
          condition,
          style: TextStyle(
            color: color,
            fontSize: 16,
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppPalette.of(context).mutedText,
            fontSize: 11,
            fontFamily: 'Cairo',
          ),
        ),
      ],
    );
  }

  Widget _buildReadTypeBox(String emoji, String title, String desc) {
    return Expanded(
      child: Column(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 28)),
          const SizedBox(height: 4),
          Text(
            title,
            style: TextStyle(
              color: AppPalette.of(context).text,
              fontSize: 12,
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            desc,
            style: TextStyle(
              color: AppPalette.of(context).mutedText,
              fontSize: 10,
              fontFamily: 'Cairo',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExampleRow(
    String rank,
    String name,
    int pages,
    String quality,
    String score,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        children: [
          Text(rank, style: const TextStyle(fontSize: 20)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                color: AppPalette.of(context).text,
                fontSize: 13,
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Text(
            '$pagesص',
            style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 12, fontFamily: 'Cairo'),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppPalette.of(context).accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              quality,
              style: TextStyle(
                color: AppPalette.of(context).accent,
                fontSize: 11,
                fontFamily: 'Cairo',
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            score,
            style: TextStyle(
              color: AppPalette.of(context).yellow,
              fontSize: 14,
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
