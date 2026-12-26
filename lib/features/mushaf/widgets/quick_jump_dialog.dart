import 'package:flutter/material.dart';
import '../../../core/theme/app_themed.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/utils/quran_metadata.dart';

/// مصفوفة أرقام صفحات بداية الأحزاب الستين في مصحف المدينة النبوية
const List<int> kHizbStartPages = [
  1,   // الحزب 1
  11,  // الحزب 2
  22,  // الحزب 3
  32,  // الحزب 4
  42,  // الحزب 5
  51,  // الحزب 6
  62,  // الحزب 7
  72,  // الحزب 8
  82,  // الحزب 9
  92,  // الحزب 10
  102, // الحزب 11
  111, // الحزب 12
  121, // الحزب 13
  132, // الحزب 14
  142, // الحزب 15
  151, // الحزب 16
  162, // الحزب 17
  172, // الحزب 18
  182, // الحزب 19
  192, // الحزب 20
  201, // الحزب 21
  212, // الحزب 22
  222, // الحزب 23
  231, // الحزب 24
  242, // الحزب 25
  252, // الحزب 26
  262, // الحزب 27
  272, // الحزب 28
  282, // الحزب 29
  292, // الحزب 30
  302, // الحزب 31
  312, // الحزب 32
  322, // الحزب 33
  332, // الحزب 34
  342, // الحزب 35
  352, // الحزب 36
  362, // الحزب 37
  371, // الحزب 38
  382, // الحزب 39
  392, // الحزب 40
  402, // الحزب 41
  413, // الحزب 42
  422, // الحزب 43
  431, // الحزب 44
  442, // الحزب 45
  451, // الحزب 46
  462, // الحزب 47
  472, // الحزب 48
  482, // الحزب 49
  492, // الحزب 50
  502, // الحزب 51
  513, // الحزب 52
  522, // الحزب 53
  531, // الحزب 54
  542, // الحزب 55
  553, // الحزب 56
  562, // الحزب 57
  572, // الحزب 58
  582, // الحزب 59
  591, // الحزب 60
];

/// حساب صفحة بداية الجزء في مصحف المدينة
int juzToPage(int juz) {
  if (juz <= 1) return 1;
  if (juz >= 30) return 582;
  return (juz - 1) * 20 + 2;
}

/// حساب صفحة بداية الحزب في مصحف المدينة
int hizbToPage(int hizb) {
  if (hizb <= 1) return 1;
  if (hizb >= 60) return 591;
  return kHizbStartPages[hizb - 1];
}

/// نافذة منبثقة للانتقال السريع إلى (صفحة / سورة / جزء / حزب)
class QuickJumpDialog extends StatefulWidget {
  final ValueChanged<int> onJumpToPage;

  const QuickJumpDialog({super.key, required this.onJumpToPage});

  static Future<void> show(
    BuildContext context, {
    required ValueChanged<int> onJumpToPage,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AppThemed(child: Directionality(
        textDirection: TextDirection.rtl,
        child: QuickJumpDialog(onJumpToPage: onJumpToPage),
      )),
    );
  }

  @override
  State<QuickJumpDialog> createState() => _QuickJumpDialogState();
}

class _QuickJumpDialogState extends State<QuickJumpDialog> {
  int _selectedTabIndex = 0; // 0: صفحة, 1: سورة, 2: جزء, 3: حزب

  // متحكمات الإدخال
  final TextEditingController _pageController = TextEditingController();
  final TextEditingController _surahSearchController = TextEditingController();
  final TextEditingController _juzController = TextEditingController();
  final TextEditingController _hizbController = TextEditingController();

  List<SurahMetadata> _filteredSurahs = List.from(QuranMetadata.surahs);
  String? _errorMessage;

  void _filterSurahs(String query) {
    setState(() {
      _filteredSurahs = QuranMetadata.surahs.where((surah) {
        final nameNormalized = surah.name
            .replaceAll('أ', 'ا')
            .replaceAll('إ', 'ا')
            .replaceAll('آ', 'ا');
        final queryNormalized = query
            .replaceAll('أ', 'ا')
            .replaceAll('إ', 'ا')
            .replaceAll('آ', 'ا');
        return nameNormalized.contains(queryNormalized) ||
            surah.number.toString().contains(query);
      }).toList();
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _surahSearchController.dispose();
    _juzController.dispose();
    _hizbController.dispose();
    super.dispose();
  }

  void _executeJump(int targetPage) {
    if (targetPage < 1 || targetPage > 604) {
      setState(() => _errorMessage = 'رقم الصفحة خارج النطاق (1-604)');
      return;
    }
    Navigator.of(context).pop();
    widget.onJumpToPage(targetPage);
  }

  void _onJumpPagePressed() {
    final text = _pageController.text.trim();
    final page = int.tryParse(text);
    if (page == null || page < 1 || page > 604) {
      setState(() => _errorMessage = 'الرجاء إدخال رقم صفحة صحيح بين 1 و 604');
      return;
    }
    _executeJump(page);
  }

  void _onJumpJuzPressed() {
    final text = _juzController.text.trim();
    final juz = int.tryParse(text);
    if (juz == null || juz < 1 || juz > 30) {
      setState(() => _errorMessage = 'الرجاء إدخال رقم جزء صحيح بين 1 و 30');
      return;
    }
    _executeJump(juzToPage(juz));
  }

  void _onJumpHizbPressed() {
    final text = _hizbController.text.trim();
    final hizb = int.tryParse(text);
    if (hizb == null || hizb < 1 || hizb > 60) {
      setState(() => _errorMessage = 'الرجاء إدخال رقم حزب صحيح بين 1 و 60');
      return;
    }
    _executeJump(hizbToPage(hizb));
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Dialog(
      backgroundColor: palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: palette.accent.withValues(alpha: 0.4),
          width: 1.2,
        ),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // العنوان وزر الإغلاق
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: palette.accent.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.explore_outlined,
                      color: palette.accent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'انتقال سريع في المصحف',
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, color: palette.mutedText, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // شريط التبويبات الأربعة
              Container(
                decoration: BoxDecoration(
                  color: palette.cardAlt,
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.all(3),
                child: Row(
                  children: [
                    _buildTabButton('صفحة', 0),
                    _buildTabButton('سورة', 1),
                    _buildTabButton('جزء', 2),
                    _buildTabButton('حزب', 3),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // محتوى التبويب المختار
              if (_selectedTabIndex == 0) _buildPageTab(),
              if (_selectedTabIndex == 1) _buildSurahTab(),
              if (_selectedTabIndex == 2) _buildJuzTab(),
              if (_selectedTabIndex == 3) _buildHizbTab(),

              // رسالة الخطأ إن وجدت
              if (_errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorMessage!,
                  style: TextStyle(
                    color: palette.warning,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabButton(String label, int index) {
    final isSelected = _selectedTabIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedTabIndex = index;
            _errorMessage = null;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppPalette.of(context).accent : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? AppPalette.of(context).onAccent : AppPalette.of(context).mutedText,
              fontSize: 13,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }

  // تبويب: إلى صفحة
  Widget _buildPageTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'أدخل رقم الصفحة (1 - 604):',
          style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 13),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _pageController,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _onJumpPagePressed(),
          autofocus: true,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppPalette.of(context).text, fontSize: 18, fontWeight: FontWeight.bold),
          decoration: _inputDecoration('مثال: 293'),
        ),
        const SizedBox(height: 16),
        _buildConfirmButton('انتقال إلى الصفحة', _onJumpPagePressed),
      ],
    );
  }

  // تبويب: إلى سورة
  Widget _buildSurahTab() {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _surahSearchController,
          onChanged: _filterSurahs,
          style: TextStyle(color: palette.text, fontSize: 13),
          decoration: InputDecoration(
            hintText: 'ابحث باسم السورة أو رقمها...',
            hintStyle: TextStyle(color: palette.mutedText, fontSize: 12),
            prefixIcon: Icon(Icons.search, color: palette.accent, size: 18),
            suffixIcon: _surahSearchController.text.isNotEmpty
                ? IconButton(
                    icon: Icon(Icons.clear, color: palette.mutedText, size: 16),
                    onPressed: () {
                      _surahSearchController.clear();
                      _filterSurahs('');
                    },
                  )
                : null,
            filled: true,
            fillColor: palette.cardAlt,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.accent.withValues(alpha: 0.3)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.accent.withValues(alpha: 0.3)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.accent, width: 1.2),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          height: 220,
          decoration: BoxDecoration(
            color: palette.cardAlt,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: palette.border),
          ),
          child: _filteredSurahs.isEmpty
              ? Center(
                  child: Text(
                    'لا توجد سورة تطابق البحث',
                    style: TextStyle(color: palette.mutedText, fontSize: 12),
                  ),
                )
              : ListView.separated(
                  itemCount: _filteredSurahs.length,
                  separatorBuilder: (_, _) => Divider(color: palette.border, height: 1),
                  itemBuilder: (context, index) {
                    final surah = _filteredSurahs[index];
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => _executeJump(surah.startPage),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: palette.accent.withValues(alpha: .12),
                                radius: 13,
                                child: Text(
                                  '${surah.number}',
                                  style: TextStyle(
                                    color: palette.accent,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'سورة ${surah.name}',
                                  style: TextStyle(
                                    color: palette.text,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: palette.accent.withValues(alpha: .12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'صفحة ${surah.startPage}',
                                  style: TextStyle(
                                    color: palette.accent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // تبويب: إلى جزء
  Widget _buildJuzTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'أدخل رقم الجزء (1 - 30):',
          style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 13),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _juzController,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _onJumpJuzPressed(),
          autofocus: true,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppPalette.of(context).text, fontSize: 18, fontWeight: FontWeight.bold),
          decoration: _inputDecoration('مثال: 15'),
          onChanged: (val) => setState(() => _errorMessage = null),
        ),
        const SizedBox(height: 6),
        if (int.tryParse(_juzController.text) != null &&
            int.parse(_juzController.text) >= 1 &&
            int.parse(_juzController.text) <= 30) ...[
          Text(
            'يبدأ الجزء ${_juzController.text} من صفحة ${juzToPage(int.parse(_juzController.text))}',
            style: TextStyle(color: AppPalette.of(context).accent, fontSize: 12),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
        ],
        const SizedBox(height: 12),
        _buildConfirmButton('انتقال إلى الجزء', _onJumpJuzPressed),
      ],
    );
  }

  // تبويب: إلى حزب
  Widget _buildHizbTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'أدخل رقم الحزب (1 - 60):',
          style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 13),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _hizbController,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _onJumpHizbPressed(),
          autofocus: true,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppPalette.of(context).text, fontSize: 18, fontWeight: FontWeight.bold),
          decoration: _inputDecoration('مثال: 30'),
          onChanged: (val) => setState(() => _errorMessage = null),
        ),
        const SizedBox(height: 6),
        if (int.tryParse(_hizbController.text) != null &&
            int.parse(_hizbController.text) >= 1 &&
            int.parse(_hizbController.text) <= 60) ...[
          Text(
            'يبدأ الحزب ${_hizbController.text} من صفحة ${hizbToPage(int.parse(_hizbController.text))}',
            style: TextStyle(color: AppPalette.of(context).accent, fontSize: 12),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
        ],
        const SizedBox(height: 12),
        _buildConfirmButton('انتقال إلى الحزب', _onJumpHizbPressed),
      ],
    );
  }

  InputDecoration _inputDecoration(String hint) {
    final palette = AppPalette.of(context);
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: palette.mutedText, fontSize: 14),
      filled: true,
      fillColor: palette.cardAlt,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.accent.withValues(alpha: 0.4)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.accent.withValues(alpha: 0.4)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.accent, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      isDense: true,
    );
  }

  Widget _buildConfirmButton(String text, VoidCallback onPressed) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppPalette.of(context).accent,
        foregroundColor: AppPalette.of(context).onAccent,
        padding: const EdgeInsets.symmetric(vertical: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        elevation: 0,
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
      ),
    );
  }
}
