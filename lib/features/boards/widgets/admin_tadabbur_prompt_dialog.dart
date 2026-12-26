import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import 'package:flutter/services.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../../../core/services/board_question_security_service.dart';
import '../../../core/ui/app_notice.dart';

const String kTadabburMasterPrompt = '''
بناءً على النص التدبري الذي قمت بتوليده وكتابته أعلاه لهذه الصفحة من كتاب الله الكريم، أخرج فقرة تشويقية قصيرة ثم أسئلة التدبر البعدية، وفق الضوابط التالية:

1. التشكيل التام والإلزامي:
يجب تشكيل جميع نصوص الأسئلة والخيارات تشكيلاً كاملاً وصحيحاً بنسبة 100% بالحركات الإعرابية التامة (الفتحة، الضمة، الكسرة، السكون، الشدة، التنوين).

2. الفقرة التشويقية ("preQuestions"):
- أخرج جملة أو فقرة قصيرة ومؤثرة، تُقرأ قبل المادة لتهيئة القلب وتشويق القارئ لمعاني الآيات.
- لا تصغها كسؤال، ولا تضف خيارات أو إجابة أو أي حقول أخرى؛ قيمة preQuestions نص عادي فقط.

3. أسئلة استيعاب وتدبر بعدية ("questions"):
- عدد الأسئلة: من 3 إلى 5 أسئلة.
- الهدف: تقيس مدى استيعاب القارئ للرسائل والهدايات الموضحة في النص التدبري وتتدرج في العمق من المباشر إلى العميق التربوي.
- عدد الخيارات: 3 خيارات لكل سؤال، مع توزيع الإجابة الصحيحة عشوائياً ("correctIndex": 0 أو 1 أو 2).

4. صيغة المخرجات الحصرية:
أخرج النتيجة فقط بصيغة كود JSON نقي بدون أي مقدمات أو شروحات، وضع الكود داخل علامات التنسيق ```json ... ``` بالهيكل الآتي حصراً:
```json
{
  "preQuestions": "فِقْرَةٌ تَشْوِيقِيَّةٌ قَصِيرَةٌ تُهَيِّئُ الْقَلْبَ لِتَدَبُّرِ مَعَانِي هَذِهِ الصَّفْحَةِ...",
  "questions": [
    {
      "question": "نَصُّ السُّؤَالِ الْبَعْدِيِّ مُشَكَّلًا كَامِلًا...",
      "options": [
        "الْخِيَارُ الْأَوَّلُ الْمُشَكَّلُ",
        "الْخِيَارُ الثَّانِي الْمُشَكَّلُ",
        "الْخِيَارُ الثَّالِثُ الْمُشَكَّلُ"
      ],
      "correctIndex": 1
    }
  ]
}
```
''';

class AdminTadabburPromptDialog extends StatefulWidget {
  final int? initialPageNumber;
  final BoardQuestionSecurityService? questionService;

  const AdminTadabburPromptDialog({
    super.key,
    this.initialPageNumber,
    this.questionService,
  });

  @override
  State<AdminTadabburPromptDialog> createState() =>
      _AdminTadabburPromptDialogState();
}

class _AdminTadabburPromptDialogState extends State<AdminTadabburPromptDialog> {
  late final TextEditingController _pageController;
  final TextEditingController _jsonController = TextEditingController();
  final TextEditingController _tadabburTextController = TextEditingController();

  List<Map<String, dynamic>> _preQuestions = [];
  List<Map<String, dynamic>> _postQuestions = [];
  String _teaser = '';
  bool _hasPreQuestionsInput = false;
  bool _hasPostQuestionsInput = false;
  bool _hasTeaserInput = false;

  bool _isCopied = false;
  bool _isSaving = false;
  String? _parseError;

  @override
  void initState() {
    super.initState();
    _pageController = TextEditingController(
      text: widget.initialPageNumber != null
          ? widget.initialPageNumber.toString()
          : '',
    );
    _pageController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _jsonController.dispose();
    _tadabburTextController.dispose();
    super.dispose();
  }

  void _copyMasterPrompt() {
    Clipboard.setData(const ClipboardData(text: kTadabburMasterPrompt));
    setState(() => _isCopied = true);
    AppNotice.show(
      context,
      SnackBar(
        backgroundColor: AppPalette.of(context).accent,
        content: const Text('✅ تم نسخ البرومبت بنجاح! الصقه للوكيل الخارجي الآن.'),
        duration: const Duration(seconds: 3),
      ),
    );
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) setState(() => _isCopied = false);
    });
  }

  void _parseJsonInput() {
    final rawText = _jsonController.text.trim();
    if (rawText.isEmpty) {
      setState(() => _parseError = 'الرجاء لصق كود الـ JSON أولاً.');
      return;
    }

    try {
      String jsonCleaned = rawText;
      // Strip markdown code fences if present
      if (jsonCleaned.contains('```')) {
        final matches = RegExp(
          r'```(?:json)?\s*([\s\S]*?)\s*```',
        ).firstMatch(jsonCleaned);
        if (matches != null && matches.groupCount >= 1) {
          jsonCleaned = matches.group(1)!.trim();
        }
      } else {
        // Or find first { and last }
        final firstBrace = jsonCleaned.indexOf('{');
        final lastBrace = jsonCleaned.lastIndexOf('}');
        if (firstBrace != -1 && lastBrace != -1 && lastBrace > firstBrace) {
          jsonCleaned = jsonCleaned.substring(firstBrace, lastBrace + 1);
        }
      }

      final decoded = jsonDecode(jsonCleaned);
      if (decoded is! Map<String, dynamic>) {
        setState(
          () => _parseError = 'صيغة JSON غير صحيحة، يجب أن يكون كائن (Object).',
        );
        return;
      }

      final List<Map<String, dynamic>> preList = [];
      final rawTeaser = decoded['preQuestions'];
      String teaser = '';
      if (rawTeaser is String) {
        teaser = rawTeaser.trim();
      } else if (rawTeaser is List) {
        // Legacy JSON used preQuestions as MCQs; keep it readable while new
        // content supplies a plain teaser string.
        for (var item in rawTeaser) {
          if (item is Map) {
            preList.add({
              'question': item['question']?.toString() ?? '',
              'options': (item['options'] as List? ?? [])
                  .map((e) => e.toString())
                  .toList(),
              'correctIndex': item['correctIndex'] is int
                  ? item['correctIndex']
                  : -1,
              'second': (item['second'] as num?)?.toInt() ?? 0,
              'isMandatory': false,
            });
          }
        }
      }

      final List<Map<String, dynamic>> postList = [];
      final postSource = decoded['questions'] ?? decoded['postQuestions'];
      if (postSource is List) {
        for (var item in postSource) {
          if (item is Map) {
            postList.add({
              'question': item['question']?.toString() ?? '',
              'options': (item['options'] as List? ?? [])
                  .map((e) => e.toString())
                  .toList(),
              'correctIndex': item['correctIndex'] is int
                  ? item['correctIndex']
                  : -1,
              'second': (item['second'] as num?)?.toInt() ?? 0,
              'isMandatory': true,
            });
          }
        }
      }

      // Check if Tadabbur text was optionally included in JSON
      if (decoded['tadabburText'] != null &&
          _tadabburTextController.text.trim().isEmpty) {
        _tadabburTextController.text = decoded['tadabburText'].toString();
      }

      setState(() {
        _preQuestions = preList;
        _postQuestions = postList;
        _teaser = teaser;
        _hasPreQuestionsInput = rawTeaser is List;
        _hasPostQuestionsInput = postSource is List;
        _hasTeaserInput = rawTeaser is String;
        _parseError = null;
      });

      AppNotice.show(
        context,
        SnackBar(
          backgroundColor: AppPalette.of(context).success,
          content: Text(
            '✅ تم استخراج الفقرة التشويقية و ${_postQuestions.length} أسئلة بعدية جاهزة للمراجعة والتعديل.',
          ),
        ),
      );
    } catch (e) {
      setState(() => _parseError = 'تعذر قراءة الـ JSON: $e');
    }
  }

  Future<void> _saveToBoard() async {
    final rawPage = _pageController.text.trim();
    if (rawPage.isEmpty) {
      AppNotice.show(
        context,
        SnackBar(
          backgroundColor: AppPalette.of(context).danger,
          content: const Text(
            '⚠️ حقل رقم الصفحة إجباري! الرجاء كتابة رقم الصفحة (1 - 604) قبل الحفظ.',
          ),
          duration: Duration(seconds: 4),
        ),
      );
      return;
    }
    final pageNum = int.tryParse(rawPage);
    if (pageNum == null || pageNum < 1 || pageNum > 604) {
      AppNotice.show(
        context,
        SnackBar(
          backgroundColor: AppPalette.of(context).danger,
          content: const Text('⚠️ الرجاء إدخال رقم صفحة صحيح بين 1 و 604'),
        ),
      );
      return;
    }

    final tadabburText = _tadabburTextController.text.trim();
    if (tadabburText.isEmpty &&
        _teaser.isEmpty &&
        _preQuestions.isEmpty &&
        _postQuestions.isEmpty) {
      AppNotice.show(
        context,
        const SnackBar(
          content: Text('أضف نص التدبر أو حلّل الأسئلة قبل الحفظ'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final service = widget.questionService ?? BoardQuestionSecurityService();
      await service.saveTadabburContent(
        pageNumber: pageNum,
        text: tadabburText.isEmpty ? null : tadabburText,
        teaser: _hasTeaserInput ? _teaser : null,
        postQuestions: _hasPostQuestionsInput ? _postQuestions : null,
        preQuestions: _hasPreQuestionsInput ? _preQuestions : null,
      );

      if (!mounted) return;
      AppNotice.show(
        context,
        SnackBar(
          backgroundColor: AppPalette.of(context).success,
          content: Text('🎉 تم حفظ محتوى التدبر للصفحة $pageNum بنجاح!'),
          duration: const Duration(seconds: 4),
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      final message = switch (e) {
        FirebaseFunctionsException(code: 'permission-denied') =>
          'الحفظ متاح من حساب المدير الموثّق. أعد تسجيل الدخول بحساب المدير.',
        FirebaseFunctionsException(code: 'unauthenticated') =>
          'سجّل الدخول من جديد ثم حاول الحفظ.',
        FirebaseFunctionsException(
          code: 'invalid-argument' || 'failed-precondition',
          :final message,
        ) =>
          message ?? 'راجع بيانات الصفحة والأسئلة ثم حاول الحفظ.',
        _ => 'تعذر حفظ محتوى التدبر الآن. حاول مرة أخرى.',
      };
      AppNotice.show(
        context,
        SnackBar(backgroundColor: AppPalette.of(context).danger, content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppPalette.of(context).card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        width: 720,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildDialogHeader(),
            Divider(color: AppPalette.of(context).border, height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildStep1PageAndPrompt(),
                    const SizedBox(height: 20),
                    _buildStep2JsonInput(),
                    if (_teaser.isNotEmpty ||
                        _preQuestions.isNotEmpty ||
                        _postQuestions.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      _buildStep3EditablePreview(),
                    ],
                    const SizedBox(height: 20),
                    _buildStep4OptionalTadabburText(),
                  ],
                ),
              ),
            ),
            Divider(color: AppPalette.of(context).border, height: 1),
            _buildDialogFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildDialogHeader() {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: palette.cardAlt,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.auto_awesome,
              color: palette.accent,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'إدراج محتوى التدبر (خاص بالإدارة)',
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                  ),
                ),
                Text(
                  'فقرة تشويقية وأسئلة بعدية تُحفظ في صفحة المصحف',
                  style: TextStyle(color: palette.mutedText, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: palette.mutedText),
            onPressed: () => Navigator.pop(context),
            tooltip: 'إغلاق',
          ),
        ],
      ),
    );
  }

  Widget _buildStep1PageAndPrompt() {
    final palette = AppPalette.of(context);
    final pageNumberInput = SizedBox(
      width: 90,
      child: TextField(
        controller: _pageController,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: palette.accent,
          fontWeight: FontWeight.bold,
          fontSize: 16,
        ),
        decoration: InputDecoration(
          hintText: 'إجباري',
          hintStyle: TextStyle(color: palette.mutedText, fontSize: 13),
          contentPadding: const EdgeInsets.symmetric(
            vertical: 8,
            horizontal: 8,
          ),
          filled: true,
          fillColor: palette.cardAlt,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: palette.accent),
          ),
        ),
      ),
    );

    final pageTitle = Text(
      'رقم الصفحة المستهدفة:',
      style: TextStyle(
        color: palette.text,
        fontWeight: FontWeight.bold,
        fontSize: 14,
      ),
    );
    final pageRange = Text(
      '(1 - 604)',
      style: TextStyle(color: palette.mutedText, fontSize: 12),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.cardAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.accent.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 420) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    pageTitle,
                    const SizedBox(height: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        pageNumberInput,
                        const SizedBox(width: 8),
                        pageRange,
                      ],
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  pageTitle,
                  const SizedBox(width: 10),
                  pageNumberInput,
                  const SizedBox(width: 8),
                  pageRange,
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          Text(
            'الخطوة 1: انسخ هذا البرومبت المعتمد والصقه للوكيل الخارجي (بعد أن يولد لك نص التدبر):',
            style: TextStyle(color: palette.mutedText, fontSize: 13),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _copyMasterPrompt,
            icon: Icon(
              _isCopied ? Icons.check_circle : Icons.copy,
              color: palette.onAccent,
              size: 18,
            ),
            label: Text(
              _isCopied
                  ? 'تم نسخ البرومبت بنجاح! 📋'
                  : 'نسخ برومبت توليد الأسئلة الذكي 📋',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _isCopied
                  ? palette.success
                  : palette.accent,
              foregroundColor: palette.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep2JsonInput() {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.cardAlt,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'الخطوة 2: الصق كود الـ JSON الناتج من الوكيل الخارجي هنا:',
            style: TextStyle(
              color: palette.text,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('tadabbur_json_input'),
            controller: _jsonController,
            maxLines: 6,
            style: TextStyle(
              color: palette.success,
              fontFamily: 'monospace',
              fontSize: 12,
            ),
            decoration: InputDecoration(
              hintText:
                  '{\n  "preQuestions": "فقرة تشويقية قصيرة...",\n  "questions": [...]\n}',
              hintStyle: TextStyle(color: palette.mutedText),
              filled: true,
              fillColor: palette.cardAlt,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(
                  color: palette.border,
                ),
              ),
            ),
          ),
          if (_parseError != null) ...[
            const SizedBox(height: 8),
            Text(
              _parseError!,
              style: TextStyle(color: palette.danger, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          ElevatedButton.icon(
            key: const ValueKey('parse_tadabbur_json'),
            onPressed: _parseJsonInput,
            icon: const Icon(Icons.analytics_outlined, size: 18),
            label: const Text(
              'تحليل وعرض الفقرة والأسئلة للمراجعة 🔍',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: palette.info,
              foregroundColor: palette.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3EditablePreview() {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_teaser.isNotEmpty) ...[
          _buildSectionHeader(
            title: 'الفقرة التشويقية',
            subtitle:
                'نص يُقرأ قبل الانتقال إلى مادة التدبر، بلا سؤال أو خيارات',
            color: palette.yellow,
            icon: Icons.lightbulb_outline,
          ),
          const SizedBox(height: 8),
          Container(
            key: const ValueKey('tadabbur_teaser_preview'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: palette.cardAlt,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: palette.yellow.withValues(alpha: 0.3),
              ),
            ),
            child: Text(
              _teaser,
              textDirection: TextDirection.rtl,
              style: TextStyle(color: palette.text, height: 1.7),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (_preQuestions.isNotEmpty) ...[
          _buildSectionHeader(
            title: 'أسئلة قبلية قديمة (${_preQuestions.length})',
            subtitle: 'توافق رجعي لمحتوى أُضيف قبل اعتماد الفقرة التشويقية',
            color: palette.yellow,
            icon: Icons.lightbulb_outline,
          ),
          const SizedBox(height: 8),
          ..._preQuestions.asMap().entries.map((entry) {
            return _buildQuestionCard(
              index: entry.key,
              data: entry.value,
              isPreQuestion: true,
              onDelete: () => setState(() => _preQuestions.removeAt(entry.key)),
            );
          }),
          const SizedBox(height: 16),
        ],
        if (_postQuestions.isNotEmpty) ...[
          _buildSectionHeader(
            title:
                'المرحلة 2: الأسئلة البعدية الاستيعابية (${_postQuestions.length})',
            subtitle: 'تقيس الاستيعاب والعمق في رسائل التدبر للحصول على التاج',
            color: palette.accent,
            icon: Icons.quiz_outlined,
          ),
          const SizedBox(height: 8),
          ..._postQuestions.asMap().entries.map((entry) {
            return _buildQuestionCard(
              index: entry.key,
              data: entry.value,
              isPreQuestion: false,
              onDelete: () =>
                  setState(() => _postQuestions.removeAt(entry.key)),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildSectionHeader({
    required String title,
    required String subtitle,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuestionCard({
    required int index,
    required Map<String, dynamic> data,
    required bool isPreQuestion,
    required VoidCallback onDelete,
  }) {
    final palette = AppPalette.of(context);
    final options = (data['options'] as List).cast<String>();
    final correctIndex = (data['correctIndex'] as int?) ?? 0;

    return Card.outlined(
      key: ObjectKey(data),
      color: palette.cardAlt,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isPreQuestion
              ? palette.yellow.withValues(alpha: 0.3)
              : palette.accent.withValues(alpha: 0.3),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: isPreQuestion
                      ? palette.yellow
                      : palette.accent,
                  child: Text(
                    '${index + 1}',
                    style: TextStyle(
                      color: palette.onAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  isPreQuestion ? 'سؤال تشويقي قبلي' : 'سؤال استيعابي بعدي',
                  style: TextStyle(
                    color: isPreQuestion
                        ? palette.yellow
                        : palette.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    color: palette.danger,
                    size: 20,
                  ),
                  onPressed: onDelete,
                  tooltip: 'حذف هذا السؤال',
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextFormField(
              initialValue: data['question']?.toString() ?? '',
              style: TextStyle(
                color: palette.text,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
              decoration: InputDecoration(
                labelText: 'نص السؤال (مُشكل بالكامل):',
                labelStyle: TextStyle(color: palette.mutedText, fontSize: 12),
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (val) => data['question'] = val,
            ),
            if (!isPreQuestion) ...[
              const SizedBox(height: 8),
              TextFormField(
                initialValue: (data['second'] as num? ?? 0).toInt().toString(),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText:
                      'موضع السؤال في الفيديو بالثواني (0 = بعد انتهائه)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) {
                  final seconds = int.tryParse(value.trim()) ?? 0;
                  data['second'] = seconds.clamp(0, 86400).toInt();
                },
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'الخيارات (اختر الإجابة الصحيحة بالضغط على الدائرة):',
              style: TextStyle(color: palette.mutedText, fontSize: 11),
            ),
            ...options.asMap().entries.map((optEntry) {
              final optIndex = optEntry.key;
              final optText = optEntry.value;

              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    // ignore: deprecated_member_use
                    Radio<int>(
                      value: optIndex,
                      // ignore: deprecated_member_use
                      groupValue: correctIndex,
                      activeColor: isPreQuestion
                          ? palette.yellow
                          : palette.accent,
                      // ignore: deprecated_member_use
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => data['correctIndex'] = val);
                        }
                      },
                    ),
                    Expanded(
                      child: TextFormField(
                        initialValue: optText,
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: 'خيار ${optIndex + 1}',
                          labelStyle: TextStyle(
                            color: palette.mutedText,
                            fontSize: 11,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (val) => options[optIndex] = val,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildStep4OptionalTadabburText() {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.cardAlt,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'نص القراءة للتدبر (اختياري):',
            style: TextStyle(
              color: palette.text,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'إذا رغبت في حفظ النص التدبري لهذه الصفحة في نفس الوقت، الصقه هنا:',
            style: TextStyle(color: palette.mutedText, fontSize: 11),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('tadabbur_text_input'),
            controller: _tadabburTextController,
            maxLines: 4,
            style: TextStyle(color: palette.text, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'اكتب أو الصق نص التدبر هنا (اختياري)...',
              hintStyle: TextStyle(color: palette.mutedText),
              filled: true,
              fillColor: palette.cardAlt,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(
                  color: palette.border,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDialogFooter() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppPalette.of(context).cardAlt,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 420;
          final pageNumber = _pageController.text.trim().isEmpty
              ? '...'
              : _pageController.text.trim();

          return Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'إلغاء',
                  style: TextStyle(color: AppPalette.of(context).mutedText),
                ),
              ),
              SizedBox(width: compact ? 4 : 12),
              if (compact)
                Flexible(child: _buildSaveButton(pageNumber, true))
              else
                _buildSaveButton(pageNumber, false),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSaveButton(String pageNumber, bool compact) {
    return ElevatedButton.icon(
      key: const ValueKey('save_tadabbur_content'),
      onPressed: _isSaving ? null : _saveToBoard,
      icon: _isSaving
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppPalette.of(context).mutedText,
              ),
            )
          : const Icon(Icons.cloud_upload_outlined, size: 20),
      label: Text(
        _isSaving
            ? 'جارٍ الحفظ...'
            : compact
            ? 'حفظ الصفحة $pageNumber'
            : 'حفظ واعتماد في اللوح (صفحة $pageNumber)',
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppPalette.of(context).accent,
        foregroundColor: AppPalette.of(context).onAccent,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 20,
          vertical: 12,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
