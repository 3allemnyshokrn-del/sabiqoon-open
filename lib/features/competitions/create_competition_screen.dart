import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/competition_provider.dart';
import '../../core/services/competition_service.dart';
import '../mushaf/widgets/quick_jump_dialog.dart' show juzToPage;
import '../../core/ui/app_notice.dart';

/// طريقتان حصريتان لتحديد نطاق الصفحات. أي قيمة null تعني "لم يتم الاختيار".
enum _RangeMode { wholeJuz, wholeJuzRange, manualPages }

class CreateCompetitionScreen extends StatefulWidget {
  final String initialType;

  const CreateCompetitionScreen({super.key, this.initialType = 'hifz'});

  @override
  State<CreateCompetitionScreen> createState() =>
      _CreateCompetitionScreenState();
}

class _CreateCompetitionScreenState extends State<CreateCompetitionScreen> {
  static const _linkedStudentsRequired =
      'لإنشاء منافسة، يجب أن يكون لديك طلاب مرتبطون بحسابك في «مجتمعي».';

  final _formKey = GlobalKey<FormState>();

  final _titleCtrl = TextEditingController();
  // فارغان دائماً عند البدء؛ يُستخدمان فقط في وضع «صفحات مخصصة».
  final _startPageCtrl = TextEditingController();
  final _endPageCtrl = TextEditingController();
  final _durationCtrl = TextEditingController(text: '7');

  String _type = 'hifz'; // "hifz" | "recitation" | "tadabbur"
  String _defaultVerificationRoute = 'assistants'; // "assistants" | "peers"

  /// المصدر الوحيد لطريقة تحديد النطاق. null = لم يتم الاختيار صراحةً.
  _RangeMode? _rangeMode;

  /// اختيار الجزء في وضع «جزء كامل» فقط. null = لم يتم الاختيار.
  int? _selectedJuz;
  int? _selectedJuzEnd;

  DateTime _startDate = DateTime.now();
  bool _linkedStudentsLoadStarted = false;
  bool _studentsLoading = false;
  List<Map<String, String>> _linkedStudents = const [];
  Set<String> _selectedStudentIds = <String>{};
  String? _creationRequestFingerprint;
  String? _creationRequestId;

  String _requestIdForCreation({
    required String title,
    required int startPage,
    required int endPage,
    required DateTime startDate,
    required DateTime endDate,
    required int durationDays,
    required bool isGlobal,
    required List<String> participantIds,
  }) {
    final fingerprint = jsonEncode(<Object?>[
      _type,
      if (_type == 'hifz') _defaultVerificationRoute,
      title.trim(),
      startPage,
      endPage,
      startDate.millisecondsSinceEpoch,
      endDate.millisecondsSinceEpoch,
      durationDays,
      isGlobal,
      participantIds,
    ]);
    if (_creationRequestId == null || _creationRequestFingerprint != fingerprint) {
      final random = Random.secure();
      final bytes = List<int>.generate(24, (_) => random.nextInt(256));
      _creationRequestId = base64UrlEncode(bytes).replaceAll('=', '');
      _creationRequestFingerprint = fingerprint;
    }
    return _creationRequestId!;
  }

  @override
  void initState() {
    super.initState();
    if (const {'hifz', 'recitation', 'tadabbur'}.contains(widget.initialType)) {
      _type = widget.initialType;
    }
  }

  Future<void> _loadLinkedStudents(String? assistantUid) async {
    if (assistantUid == null || assistantUid.isEmpty) return;
    setState(() => _studentsLoading = true);
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .where('assistants', arrayContains: assistantUid)
          .get();
      if (!mounted) return;
      final students = snapshot.docs
          .map(
            (doc) => <String, String>{
              'uid': doc.id,
              'name':
                  (doc.data()['fullName'] ?? doc.data()['username'] ?? 'طالب')
                      .toString(),
            },
          )
          .toList();
      setState(() {
        _linkedStudents = students;
        _selectedStudentIds = students
            .map((student) => student['uid']!)
            .toSet();
      });
    } catch (error) {
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text('تعذر تحميل قائمة الطلاب: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _studentsLoading = false);
    }
  }

  Future<void> _showParticipantPicker() async {
    final searchController = TextEditingController();
    var pendingSelection = Set<String>.of(_selectedStudentIds);
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            final query = searchController.text.trim().toLowerCase();
            final visibleStudents = _linkedStudents.where((student) {
              return query.isEmpty ||
                  student['name']!.toLowerCase().contains(query);
            }).toList();
            final allSelected =
                _linkedStudents.isNotEmpty &&
                pendingSelection.length == _linkedStudents.length;
            return AlertDialog(
              backgroundColor: AppPalette.of(context).card,
              title: Text(
                'اختيار المشاركين',
                style: TextStyle(color: AppPalette.of(context).text, fontFamily: 'Cairo'),
              ),
              content: SizedBox(
                width: 420,
                height: 460,
                child: Column(
                  children: [
                    TextField(
                      controller: searchController,
                      onChanged: (_) => setDialogState(() {}),
                      style: TextStyle(color: AppPalette.of(context).text),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم الطالب',
                        hintStyle: TextStyle(color: AppPalette.of(context).mutedText),
                        prefixIcon: Icon(
                          Icons.search,
                          color: AppPalette.of(context).accent,
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: allSelected,
                      onChanged: (value) {
                        setDialogState(() {
                          pendingSelection = value == true
                              ? _linkedStudents
                                    .map((student) => student['uid']!)
                                    .toSet()
                              : <String>{};
                        });
                      },
                      title: Text(
                        'إضافة كل الطلاب',
                        style: TextStyle(
                          color: AppPalette.of(context).accent,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      activeColor: AppPalette.of(context).accent,
                      checkColor: AppPalette.of(context).onAccent,
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: visibleStudents.length,
                        itemBuilder: (context, index) {
                          final student = visibleStudents[index];
                          final uid = student['uid']!;
                          return CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: pendingSelection.contains(uid),
                            onChanged: (value) {
                              setDialogState(() {
                                if (value == true) {
                                  pendingSelection.add(uid);
                                } else {
                                  pendingSelection.remove(uid);
                                }
                              });
                            },
                            title: Text(
                              student['name']!,
                              style: TextStyle(
                                color: AppPalette.of(context).text,
                                fontFamily: 'Cairo',
                              ),
                            ),
                            activeColor: AppPalette.of(context).accent,
                            checkColor: AppPalette.of(context).onAccent,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    'تم',
                    style: TextStyle(color: AppPalette.of(context).accent),
                  ),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      searchController.dispose();
    }
    if (mounted) setState(() => _selectedStudentIds = pendingSelection);
  }

  Widget _buildParticipantPicker() {
    final count = _selectedStudentIds.length;
    final total = _linkedStudents.length;
    return InkWell(
      onTap: _studentsLoading || _linkedStudents.isEmpty
          ? null
          : _showParticipantPicker,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppPalette.of(context).card,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppPalette.of(context).border),
        ),
        child: Row(
          children: [
            Icon(Icons.group_outlined, color: AppPalette.of(context).accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'المشاركون من طلابي',
                style: TextStyle(
                  color: AppPalette.of(context).text,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
            Text(
              _studentsLoading
                  ? 'جارٍ التحميل...'
                  : total == 0
                  ? 'لا يوجد طلاب'
                  : '$count من $total',
              style: TextStyle(
                color: AppPalette.of(context).accent,
                fontSize: 12,
                fontFamily: 'Cairo',
              ),
            ),
            if (!_studentsLoading && total > 0) ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_left, color: AppPalette.of(context).mutedText),
            ],
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _startPageCtrl.dispose();
    _endPageCtrl.dispose();
    _durationCtrl.dispose();
    super.dispose();
  }

  Future<void> _selectStartDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );

    if (picked != null) {
      setState(() => _startDate = picked);
    }
  }

  String _formatDate(DateTime dt) {
    return "${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}";
  }

  String _toEngNum(String input) {
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    const english = '0123456789';
    String res = input;
    for (int i = 0; i < arabic.length; i++) {
      res = res.replaceAll(arabic[i], english[i]);
    }
    return res;
  }

  /// يقرأ الحقل النصي بعد تحويل الأرقام الهندية وإزالة المسافات.
  int? _parseManualPage(TextEditingController controller) {
    final text = _toEngNum(controller.text).trim();
    if (text.isEmpty) return null;
    return int.tryParse(text);
  }

  /// المصدر الوحيد المعتمد للنطاق: يُستخدم للمعاينة وحالة الزر وللإرسال.
  /// يُعيد null طالما لم يتم اختيار وضع صالح بمدخلات صالحة — دون أي قيمة احتياطية.
  ({int start, int end})? get _effectiveRange {
    if (_rangeMode == _RangeMode.wholeJuz) {
      final juz = _selectedJuz;
      if (juz == null || juz < 1 || juz > 30) return null;
      final start = juzToPage(juz);
      final end = juz >= 30 ? 604 : juzToPage(juz + 1) - 1;
      return (start: start, end: end);
    }
    if (_rangeMode == _RangeMode.wholeJuzRange) {
      final firstJuz = _selectedJuz;
      final lastJuz = _selectedJuzEnd;
      if (firstJuz == null ||
          lastJuz == null ||
          firstJuz < 1 ||
          lastJuz > 30 ||
          firstJuz > lastJuz) {
        return null;
      }
      final start = juzToPage(firstJuz);
      final end = lastJuz >= 30 ? 604 : juzToPage(lastJuz + 1) - 1;
      return (start: start, end: end);
    }
    if (_rangeMode == _RangeMode.manualPages) {
      final start = _parseManualPage(_startPageCtrl);
      final end = _parseManualPage(_endPageCtrl);
      if (start == null || end == null) return null;
      if (start < 1 || start > 604 || end < 1 || end > 604) return null;
      if (start > end) return null; // صفحة واحدة (start == end) مسموحة.
      return (start: start, end: end);
    }
    return null;
  }

  /// إشارة نصية مساعدة في وضع «صفحات مخصصة» تفرّق بين الحقل الفارغ والمدخل
  /// الصالح وبين النطاق المعكوس (يُعرض تحتها تنبيه واضح).
  String? _manualHint({required bool reversed}) {
    if (_rangeMode != _RangeMode.manualPages) return null;
    final startText = _toEngNum(_startPageCtrl.text).trim();
    final endText = _toEngNum(_endPageCtrl.text).trim();
    if (startText.isEmpty || endText.isEmpty) {
      return 'أدخل رقمي الصفحة (من 1 إلى 604) لمعرفة النطاق';
    }
    final start = int.tryParse(startText);
    final end = int.tryParse(endText);
    if (start == null || end == null) {
      return 'الرجاء إدخال أرقام صحيحة فقط';
    }
    if (start < 1 || start > 604 || end < 1 || end > 604) {
      return 'رقم الصفحة يجب أن يكون بين 1 و 604';
    }
    if (reversed) {
      return 'صفحة البداية أكبر من صفحة النهاية — يرجى تصحيح النطاق';
    }
    return null;
  }

  bool get _manualRangeReversed {
    if (_rangeMode != _RangeMode.manualPages) return false;
    final start = _parseManualPage(_startPageCtrl);
    final end = _parseManualPage(_endPageCtrl);
    if (start == null || end == null) return false;
    if (start < 1 || start > 604 || end < 1 || end > 604) return false;
    return start > end;
  }

  /// عند مغادرة أي وضع تُصفَّر مدخلاته حتى لا تنتقل قيمه إلى الوضع الآخر.
  void _changeRangeMode(_RangeMode? mode) {
    if (_rangeMode == mode) return;
    setState(() {
      _rangeMode = mode;
      _selectedJuz = null;
      _selectedJuzEnd = null;
      _startPageCtrl.clear();
      _endPageCtrl.clear();
    });
  }

  Widget _buildModeChip({
    required _RangeMode mode,
    required String label,
    required bool selected,
  }) {
    return ChoiceChip(
      key: Key('range_mode_${mode.name}'),
      label: Text(
        label,
        style: TextStyle(
          color: selected ? AppPalette.of(context).accent : AppPalette.of(context).mutedText,
          fontFamily: 'Cairo',
          fontSize: 12,
        ),
      ),
      selected: selected,
      onSelected: (_) => _changeRangeMode(selected ? null : mode),
      backgroundColor: AppPalette.of(context).card,
      selectedColor: AppPalette.of(context).accent.withValues(alpha: 0.12),
      showCheckmark: false,
      side: BorderSide(color: AppPalette.of(context).accent.withValues(alpha: 0.4)),
    );
  }

  Widget _buildRangeModeSelector() {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'مقرر المنافسة',
            style: TextStyle(
              color: AppPalette.of(context).text,
              fontWeight: FontWeight.bold,
              fontFamily: 'Cairo',
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _rangeMode == null
                ? 'لم يتم اختيار نطاق المنافسة بعد'
                : _rangeMode == _RangeMode.wholeJuz
                ? 'النطاق من جزء كامل (يُحتسب تلقائياً)'
                : 'النطاق من صفحات مخصصة',
            style: TextStyle(
              color: AppPalette.of(context).mutedText,
              fontSize: 11,
              fontFamily: 'Cairo',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              _buildModeChip(
                mode: _RangeMode.wholeJuz,
                label: 'جزء كامل',
                selected: _rangeMode == _RangeMode.wholeJuz,
              ),
              _buildModeChip(
                mode: _RangeMode.wholeJuzRange,
                label: 'من جزء إلى جزء',
                selected: _rangeMode == _RangeMode.wholeJuzRange,
              ),
              _buildModeChip(
                mode: _RangeMode.manualPages,
                label: 'صفحات مخصصة',
                selected: _rangeMode == _RangeMode.manualPages,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWholeJuzFields() {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DropdownButtonFormField<int>(
        key: const Key('juz_dropdown'),
        initialValue: _selectedJuz,
        dropdownColor: AppPalette.of(context).card,
        style: TextStyle(color: AppPalette.of(context).text, fontFamily: 'Cairo'),
        decoration: InputDecoration(
          labelText: 'الجزء (من 1 إلى 30)',
          labelStyle: TextStyle(
            color: AppPalette.of(context).mutedText,
            fontFamily: 'Cairo',
          ),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: AppPalette.of(context).accent.withValues(alpha: 0.5)),
          ),
          border: const OutlineInputBorder(),
        ),
        hint: Text(
          'اختر الجزء',
          style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
        ),
        items: [
          for (var juz = 1; juz <= 30; juz++)
            DropdownMenuItem<int>(value: juz, child: Text('الجزء $juz')),
        ],
        onChanged: (val) => setState(() => _selectedJuz = val),
      ),
    );
  }

  Widget _buildWholeJuzRangeFields() {
    Widget juzSelector({
      required Key key,
      required String label,
      required String hint,
      required int? value,
      required int firstOption,
      required ValueChanged<int?> onChanged,
    }) {
      return DropdownButtonFormField<int>(
        key: key,
        initialValue: value,
        dropdownColor: AppPalette.of(context).card,
        style: TextStyle(color: AppPalette.of(context).text, fontFamily: 'Cairo'),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
            color: AppPalette.of(context).mutedText,
            fontFamily: 'Cairo',
          ),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: AppPalette.of(context).accent.withValues(alpha: 0.5)),
          ),
          border: const OutlineInputBorder(),
        ),
        hint: Text(
          hint,
          style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
        ),
        items: [
          for (var juz = firstOption; juz <= 30; juz++)
            DropdownMenuItem<int>(value: juz, child: Text('الجزء $juz')),
        ],
        onChanged: onChanged,
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          juzSelector(
            key: const Key('juz_range_start_dropdown'),
            label: 'من الجزء',
            hint: 'اختر البداية',
            value: _selectedJuz,
            firstOption: 1,
            onChanged: (value) => setState(() {
              _selectedJuz = value;
              if (value == null || (_selectedJuzEnd ?? 0) < value) {
                _selectedJuzEnd = null;
              }
            }),
          ),
          const SizedBox(height: 12),
          juzSelector(
            key: const Key('juz_range_end_dropdown'),
            label: 'إلى الجزء',
            hint: _selectedJuz == null ? 'اختر البداية أولاً' : 'اختر النهاية',
            value: _selectedJuzEnd,
            firstOption: _selectedJuz ?? 30,
            onChanged: (value) => setState(() => _selectedJuzEnd = value),
          ),
        ],
      ),
    );
  }

  Widget _buildManualPageField({
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
  }) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      keyboardType: TextInputType.number,
      onChanged: (_) => setState(() {}),
      style: TextStyle(color: AppPalette.of(context).text, fontFamily: 'Cairo'),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
        hintText: 'مثال: 182',
        hintStyle: TextStyle(
          color: AppPalette.of(context).border,
          fontFamily: 'Cairo',
          fontSize: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: AppPalette.of(context).accent.withValues(alpha: 0.5)),
        ),
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _buildManualFields() {
    final reversed = _manualRangeReversed;
    final hint = _manualHint(reversed: reversed);
    final startField = _buildManualPageField(
      fieldKey: const Key('start_page_field'),
      controller: _startPageCtrl,
      label: 'صفحة البداية (من)',
    );
    final endField = _buildManualPageField(
      fieldKey: const Key('end_page_field'),
      controller: _endPageCtrl,
      label: 'صفحة النهاية (إلى)',
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 420) {
                return Column(
                  children: [startField, const SizedBox(height: 12), endField],
                );
              }
              return Row(
                children: [
                  Expanded(child: startField),
                  const SizedBox(width: 16),
                  Expanded(child: endField),
                ],
              );
            },
          ),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Semantics(
              label: hint,
              child: Text(
                hint,
                key: const Key('manual_range_hint'),
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: reversed ? AppPalette.of(context).warning : AppPalette.of(context).mutedText,
                  fontSize: 12,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// ملخّص النطاق قرب زر الإنشاء: البداية، النهاية، وعدد الصفحات الشامل،
  /// بنص عربي مقروء وموسوم Semantics لدعم قارئ الشاشة.
  Widget _buildRangeSummary() {
    final range = _effectiveRange;
    final count = range == null ? 0 : range.end - range.start + 1;
    final label = range == null
        ? 'لم يتم اختيار نطاق المنافسة بعد'
        : 'نطاق المنافسة من الصفحة ${range.start} إلى الصفحة ${range.end}، '
              '${count == 1 ? 'صفحة واحدة' : '$count صفحة'}';
    return Semantics(
      label: label,
      child: Container(
        key: const Key('range_summary'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppPalette.of(context).accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppPalette.of(context).border),
        ),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Text(
            label,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: AppPalette.of(context).accent,
              fontFamily: 'Cairo',
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }

  String _creationErrorMessage(Object error, {required bool isAdmin}) {
    const fallback = 'تعذر إنشاء المنافسة الآن. حاول مرة أخرى.';
    if (error is! FirebaseFunctionsException) return fallback;

    // Keep the first line of the known business message. The exception
    // itself can also contain a plugin stack trace.
    final message = error.message?.split('\n').first.trim() ?? '';
    switch (error.code) {
      case 'permission-denied':
        if (message == 'التفاعل الاجتماعي متوقف لهذا الحساب') return message;
        if (message == 'إنشاء المنافسة متاح لمن لديه طلاب مرتبطون به') {
          return _linkedStudentsRequired;
        }
        if (message == 'يمكنك إضافة طلابك المرتبطين بك فقط') {
          return 'اختر الطلاب المشاركين من طلابك المرتبطين بحسابك في «مجتمعي».';
        }
        return isAdmin
            ? 'تعذر التحقق من صلاحية المدير لإنشاء المنافسة. سجّل الخروج وادخل بحساب المدير.'
            : _linkedStudentsRequired;
      case 'unauthenticated':
        return 'سجّل الدخول من جديد ثم أعد محاولة إنشاء المنافسة.';
      case 'resource-exhausted':
        if (message == 'لا يمكنك إنشاء أكثر من 3 منافسات نشطة') {
          return message;
        }
        return 'تعذر بدء الطلب الآن. انتظر قليلًا ثم أعد المحاولة.';
      case 'failed-precondition':
        if (message == 'تعذّر اختيار المساعد للتسميع حاليًا. اختر مساعدًا آخر.') {
          return message;
        }
        if (message.startsWith('لا يمكن إنشاء منافسة تدبر على الصفحات ') ||
            message.startsWith('تعذر تجهيز صفحات التدبر لأن بعض المحتوى')) {
          return message;
        }
        return _type == 'tadabbur'
            ? 'تعذر إنشاء منافسة التدبر. راجع محتوى الصفحات والطلاب المشاركين ثم أعد المحاولة.'
            : fallback;
      case 'invalid-argument':
        return message.isNotEmpty ? message : fallback;
      default:
        return fallback;
    }
  }

  void _submit() async {
    final auth = context.read<AuthProvider>();
    final currentUserId = auth.user?.uid;
    if (currentUserId == null) return;

    final isAdmin = auth.isAdmin;
    final isAssistant = auth.isAssistant;
    if (!auth.isLoggedIn) {
      AppNotice.show(context,
        const SnackBar(
          content: Text('الرجاء تسجيل الدخول أولاً لإنشاء المنافسات'),
        ),
      );
      return;
    }

    if (!isAdmin && !isAssistant) {
      showDialog<void>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: AppPalette.of(context).card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                ExcludeSemantics(
                  child: Icon(Icons.group_outlined, color: AppPalette.of(context).accent),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'إنشاء المنافسات',
                    style: TextStyle(color: AppPalette.of(context).text, fontFamily: 'Cairo'),
                  ),
                ),
              ],
            ),
            content: Text(
              '$_linkedStudentsRequired المنافسات التي تنشئها تظهر فقط لطلابك.',
              style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(
                  'حسنًا',
                  style: TextStyle(
                    color: AppPalette.of(context).accent,
                    fontFamily: 'Cairo',
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    // لا قيم احتياطية ولا استنتاج من العنوان: النطاق يأتي من مصدره الوحيد.
    final range = _effectiveRange;
    if (range == null) return;
    final startPage = range.start;
    final endPage = range.end;
    final participantIds = isAssistant
        ? _selectedStudentIds.toList()
        : const <String>[];
    if (_type == 'tadabbur' && !isAdmin && participantIds.isEmpty) {
      AppNotice.show(context,
        const SnackBar(content: Text('اختر طالبًا واحدًا على الأقل للمنافسة')),
      );
      return;
    }

    try {
      showDialog(
        context: context,
        barrierDismissible: true /* changed for safety */,
        builder: (_) =>
            const Center(child: CircularProgressIndicator()),
      );

      final provider = context.read<CompetitionProvider>();

      final durationDays = int.tryParse(_toEngNum(_durationCtrl.text)) ?? 7;
      final effectiveStartDate = _startDate;
      // Duration is inclusive calendar time: one day starting on 4 August
      // ends on 4 August at 23:59:59, not on 5 August.
      final computedEndDate = CompetitionService.inclusiveEndDate(
        startDate: effectiveStartDate,
        durationDays: durationDays,
      );

      var excludedCount = 0;
      await provider.createCompetition(
        title: _titleCtrl.text.trim(),
        type: _type,
        verificationType: _type == 'recitation'
            ? 'none'
            : (_defaultVerificationRoute == 'peers'
                  ? 'peer'
                  : _defaultVerificationRoute),
        designatedAssistantId: null,
        defaultVerificationRoute: _type == 'hifz'
            ? _defaultVerificationRoute
            : null,
        startPage: startPage,
        endPage: endPage,
        startDate: effectiveStartDate,
        endDate: computedEndDate,
        creatorId: currentUserId,
        isAdmin: isAdmin,
        isAssistant: isAssistant,
        isGlobal: isAdmin,
        autoExtend: false,
        durationDays: durationDays,
        participantIds: isAssistant ? participantIds : null,
        recurrenceType: null,
        recurrenceTimeZone: null,
        requestId: _type == 'tadabbur' || !isAdmin
            ? _requestIdForCreation(
                title: _titleCtrl.text,
                startPage: startPage,
                endPage: endPage,
                startDate: effectiveStartDate,
                endDate: computedEndDate,
                durationDays: durationDays,
                isGlobal: isAdmin,
                participantIds: participantIds,
              )
            : null,
        onExcludedParticipants: (numberExcluded) => excludedCount = numberExcluded,
      );

      if (mounted) {
        _creationRequestFingerprint = null;
        _creationRequestId = null;
        Navigator.of(context).pop(); // Close loading dialog
        AppNotice.show(context,
          SnackBar(
            content: Text(
              excludedCount == 0
                  ? 'تم إنشاء المنافسة بنجاح وانضمامك إليها!'
                  : 'تم إنشاء المنافسة وانضمامك إليها. تعذّر ضمّ $excludedCount من الطلاب المحددين حاليًا.',
            ),
          ),
        );
        Navigator.of(context).pop(_type); // Return the created type to the list.
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context).pop(); // Close loading dialog
        final message = _creationErrorMessage(e, isAdmin: isAdmin);
        AppNotice.show(context, SnackBar(content: Text(message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final isAdmin = auth.isAdmin;
    final isAssistant = auth.isAssistant;
    if (isAssistant && !_linkedStudentsLoadStarted) {
      _linkedStudentsLoadStarted = true;
      final assistantUid = auth.user?.uid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadLinkedStudents(assistantUid);
      });
    }
    if (!auth.isLoggedIn) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'الرجاء تسجيل الدخول أولاً لتتمكن من إنشاء المنافسات.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'إنشاء منافسة جديدة',
          style: TextStyle(
            color: AppPalette.of(context).text,
            fontWeight: FontWeight.bold,
            fontSize: 18,
            fontFamily: 'Cairo',
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16.0),
          children: [
            // العنوان
            TextFormField(
              key: const Key('title_field'),
              controller: _titleCtrl,
              style: TextStyle(color: AppPalette.of(context).text, fontFamily: 'Cairo'),
              decoration: InputDecoration(
                labelText: 'عنوان المنافسة',
                labelStyle: TextStyle(
                  color: AppPalette.of(context).mutedText,
                  fontFamily: 'Cairo',
                ),
                hintText: 'مثال: منافسة حفظ 20 صفحة جديدة في 10 أيام',
                hintStyle: TextStyle(
                  color: AppPalette.of(context).border,
                  fontFamily: 'Cairo',
                  fontSize: 13,
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: AppPalette.of(context).accent.withValues(alpha: 0.5),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: AppPalette.of(context).accent),
                ),
                border: const OutlineInputBorder(),
              ),
              validator: (v) =>
                  v!.trim().isEmpty ? 'لا يمكن ترك حقل العنوان فارغاً' : null,
            ),
            const SizedBox(height: 16),

            // نوع المنافسة
            DropdownButtonFormField<String>(
              initialValue: _type,
              dropdownColor: AppPalette.of(context).card,
              style: TextStyle(color: AppPalette.of(context).text, fontFamily: 'Cairo'),
              decoration: InputDecoration(
                labelText: 'نوع المنافسة',
                labelStyle: TextStyle(
                  color: AppPalette.of(context).mutedText,
                  fontFamily: 'Cairo',
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: AppPalette.of(context).accent.withValues(alpha: 0.5),
                  ),
                ),
                border: const OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'hifz', child: Text('حفظ قرآن كريم')),
                DropdownMenuItem(
                  value: 'recitation',
                  child: Text('تلاوة وقراءة'),
                ),
                DropdownMenuItem(
                  value: 'tadabbur',
                  child: Text('تدبر القرآن الكريم'),
                ),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _type = val);
              },
            ),
            const SizedBox(height: 16),

            if (_type == 'tadabbur') ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppPalette.of(context).accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppPalette.of(context).accent.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  'تضم المنافسة الصفحات التي تحتوي على مادة تدبر وأسئلة مكتملة. يُحتسب إنجاز الصفحة بعد الإجابة عن الأسئلة الإلزامية وتحقيق 70٪ على الأقل.',
                  style: TextStyle(
                    color: AppPalette.of(context).mutedText,
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 12),
            ],

            if (isAssistant) ...[
              _buildParticipantPicker(),
              const SizedBox(height: 16),
            ],

            // مقرر المنافسة: اختيار صريح بين «جزء كامل» و«صفحات مخصصة»
            _buildRangeModeSelector(),
            const SizedBox(height: 12),
            if (_rangeMode == _RangeMode.wholeJuz) ...[
              _buildWholeJuzFields(),
              const SizedBox(height: 12),
            ],
            if (_rangeMode == _RangeMode.wholeJuzRange) ...[
              _buildWholeJuzRangeFields(),
              const SizedBox(height: 12),
            ],
            if (_rangeMode == _RangeMode.manualPages) ...[
              _buildManualFields(),
              const SizedBox(height: 12),
            ],

            // طريقة اعتماد التقدم (يظهر فقط للحفظ)
            if (_type == 'hifz') ...[
              DropdownButtonFormField<String>(
                initialValue: _defaultVerificationRoute,
                dropdownColor: AppPalette.of(context).card,
                style: TextStyle(
                  color: AppPalette.of(context).text,
                  fontFamily: 'Cairo',
                ),
                decoration: InputDecoration(
                  labelText: 'طريقة اعتماد تقدم الحفظ الافتراضية',
                  labelStyle: TextStyle(
                    color: AppPalette.of(context).mutedText,
                    fontFamily: 'Cairo',
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(
                      color: AppPalette.of(context).accent.withValues(alpha: 0.5),
                    ),
                  ),
                  border: const OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'assistants',
                    child: Text('المساعدون الشخصيون'),
                  ),
                  DropdownMenuItem(
                    value: 'peers',
                    child: Text('تسميع المتنافسين لبعضهم'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _defaultVerificationRoute = val);
                  }
                },
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppPalette.of(context).accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppPalette.of(context).border),
                ),
                child: Text(
                  'يمكن للمشارك تغيير طريقة التقديم عند كل طلب تسميع. إذا لم يكن لديك مساعدون، يمكنك التقديم إلى المتنافسين بدلاً من ذلك.',
                  style: TextStyle(
                    color: AppPalette.of(context).mutedText,
                    fontSize: 12,
                    fontFamily: 'Cairo',
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // تاريخ البدء
            ListTile(
              tileColor: AppPalette.of(context).card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: AppPalette.of(context).accent.withValues(alpha: 0.3)),
              ),
              title: Text(
                'تاريخ البدء',
                style: TextStyle(
                  color: AppPalette.of(context).mutedText,
                  fontSize: 11,
                  fontFamily: 'Cairo',
                ),
              ),
              subtitle: Text(
                _formatDate(_startDate),
                style: TextStyle(
                  color: AppPalette.of(context).text,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              trailing: Icon(
                Icons.calendar_today,
                color: AppPalette.of(context).accent,
                size: 20,
              ),
              onTap: _selectStartDate,
            ),
            const SizedBox(height: 16),

            // مدة التحدي
            TextFormField(
              controller: _durationCtrl,
              keyboardType: TextInputType.number,
              style: TextStyle(color: AppPalette.of(context).text),
              decoration: InputDecoration(
                labelText: 'مدة المنافسة (أيام)',
                labelStyle: TextStyle(
                  color: AppPalette.of(context).mutedText,
                  fontFamily: 'Cairo',
                ),
                hintText: 'مثال: 10',
                hintStyle: TextStyle(
                  color: AppPalette.of(context).border,
                  fontFamily: 'Cairo',
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: AppPalette.of(context).accent.withValues(alpha: 0.5),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: AppPalette.of(context).accent),
                ),
                border: const OutlineInputBorder(),
              ),
              validator: (v) {
                final d = int.tryParse(_toEngNum(v ?? ''));
                if (d == null || d < 1) {
                  return 'يرجى إدخال عدد أيام صحيح (1 على الأقل)';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),

            // ملخّص النطاق المعتمد قرب زر الإنشاء
            _buildRangeSummary(),
            const SizedBox(height: 12),

            // زر الحفظ: للمستخدم المخوّل يُشترط نطاق صالح صريح، أمّا غير
            // المخوّل فيبقى قابلاً للضغط لعرض تنبيه الصلاحية كما كان.
            ElevatedButton(
              key: const Key('create_button'),
              onPressed: (!isAdmin && !isAssistant) || _effectiveRange != null
                  ? _submit
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPalette.of(context).accent,
                foregroundColor: AppPalette.of(context).onAccent,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'إنشاء المنافسة والبدء فوراً',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
