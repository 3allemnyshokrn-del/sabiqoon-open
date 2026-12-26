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

part 'create_competition/participant_picker.dart';
part 'create_competition/competition_range.dart';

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
