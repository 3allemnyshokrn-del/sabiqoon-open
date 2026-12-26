import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../../core/models/models.dart';
import '../../core/utils/quran_library.dart';
import '../../core/services/firestore_service.dart';
import '../../core/services/board_question_security_service.dart';
import '../../core/services/secure_ai_service.dart';
import '../../providers/providers.dart';
import 'admin_pdf_upload_screen.dart';
import 'reciters_admin_screen.dart';
import '../../core/constants/app_info.dart';
import '../../core/ui/app_notice.dart';

part 'admin/admin_question_tools.dart';
part 'admin/admin_page_layout.dart';

class AdminScreen extends StatefulWidget {
  final Board? boardToEdit;
  final String? boardId;

  const AdminScreen({super.key, this.boardToEdit, this.boardId});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  int _selectedPart = 1;
  late TextEditingController _boardIdController;
  late TextEditingController _pageNumberController;
  late TextEditingController _titleController;
  late TextEditingController _startSurahController;
  late TextEditingController _startVerseController;
  late TextEditingController _endSurahController;
  late TextEditingController _endVerseController;
  late TextEditingController _imageMadinaController;
  late TextEditingController _imageShamraliController;
  late TextEditingController _videoUrlController;
  late TextEditingController _audioUrlController;
  late TextEditingController _topController;
  late TextEditingController _leftController;
  late TextEditingController _widthController;
  late TextEditingController _heightController;
  late TextEditingController _topShamController;
  late TextEditingController _leftShamController;
  late TextEditingController _widthShamController;
  late TextEditingController _heightShamController;
  late TextEditingController _minRecitationTimeController;
  late TextEditingController _tadabburTextController;

  List<Map<String, dynamic>> _questions = [];
  bool _isLoadingPrivateQuestionKeys = false;
  bool _privateQuestionKeysLoadFailed = false;
  bool _isCheckingTadabburAudio = false;
  Map<String, dynamic>? _tadabburAudioAvailability;

  @override
  void initState() {
    super.initState();
    var board = widget.boardToEdit;
    _selectedPart = board?.partId ?? 1;
    _titleController = TextEditingController(text: board?.title ?? '');
    _boardIdController = TextEditingController(
      text: board?.boardId.toString() ?? '',
    );

    _pageNumberController = TextEditingController(
      text: board?.pageNumber?.toString() ?? '',
    );
    _startSurahController = TextEditingController(
      text: board?.startSurah ?? '',
    );
    _startVerseController = TextEditingController(
      text: board?.startVerse ?? '',
    );
    _endSurahController = TextEditingController(text: board?.endSurah ?? '');
    _endVerseController = TextEditingController(text: board?.endVerse ?? '');
    _imageMadinaController = TextEditingController(
      text: board?.imageMadina ?? '',
    );
    _imageShamraliController = TextEditingController(
      text: board?.imageShamrali ?? '',
    );
    _videoUrlController = TextEditingController(text: board?.videoUrl ?? '');
    _audioUrlController = TextEditingController(text: board?.audioUrl ?? '');
    _topController = TextEditingController(text: board?.hTop.toString() ?? '0');
    _leftController = TextEditingController(
      text: board?.hLeft.toString() ?? '0',
    );
    _widthController = TextEditingController(
      text: board?.hWidth.toString() ?? '100',
    );
    _heightController = TextEditingController(
      text: board?.hHeight.toString() ?? '100',
    );
    _topShamController = TextEditingController(
      text: board?.hTopSham?.toString() ?? '0',
    );
    _leftShamController = TextEditingController(
      text: board?.hLeftSham?.toString() ?? '0',
    );
    _widthShamController = TextEditingController(
      text: board?.hWidthSham?.toString() ?? '100',
    );
    _heightShamController = TextEditingController(
      text: board?.hHeightSham?.toString() ?? '100',
    );
    _minRecitationTimeController = TextEditingController(
      text: board?.minRecitationTimeSeconds.toString() ?? '5',
    );
    _tadabburTextController = TextEditingController(
      text: board?.tadabburText ?? '',
    );

    if (board != null && board.questions.isNotEmpty) {
      _questions = board.questions.map((q) {
        return <String, dynamic>{
          'second': q.second,
          'question': q.questionText,
          'options': List<String>.from(q.options),
          'correctIndex': q.correctIndex,
          'isMandatory': q.isMandatory,
        };
      }).toList();
    } else {
      _questions = <Map<String, dynamic>>[];
    }

    if (board?.id != null && board!.questions.isNotEmpty) {
      _isLoadingPrivateQuestionKeys = true;
      unawaited(_loadPrivateQuestionKeys(board.id!));
    }
  }

  Future<void> _saveBoard({bool closeOnSave = true}) async {
    if (_isLoadingPrivateQuestionKeys || _privateQuestionKeysLoadFailed) {
      AppNotice.show(context,
        const SnackBar(
          content: Text(
            'تعذر تحميل مفاتيح الأسئلة؛ أعد فتح الصفحة أو تحقق من الاتصال قبل الحفظ.',
          ),
        ),
      );
      return;
    }
    if (_titleController.text.isEmpty) {
      AppNotice.show(context, const SnackBar(content: Text("يرجى إدخال عنوان الصفحة")));
      return;
    }

    // تجهيز البيانات للحفظ مع التأكد من صيغة الأسئلة
    final boardData = {
      'partId': _selectedPart,
      'boardId': int.tryParse(_boardIdController.text) ?? 0,
      'pageNumber': int.tryParse(_pageNumberController.text),
      'title': _titleController.text,
      'startSurah': _startSurahController.text,
      'startVerse': _startVerseController.text,
      'endSurah': _endSurahController.text,
      'endVerse': _endVerseController.text,
      'imageMadina': _imageMadinaController.text,
      'imageShamrali': _imageShamraliController.text,
      'videoUrl': _videoUrlController.text,
      'audioUrl': _audioUrlController.text,
      'tadabburText': _tadabburTextController.text.trim().isEmpty
          ? null
          : _tadabburTextController.text.trim(),
      'hTop': double.tryParse(_topController.text) ?? 0.0,
      'hLeft': double.tryParse(_leftController.text) ?? 0.0,
      'hWidth': double.tryParse(_widthController.text) ?? 100.0,
      'hHeight': double.tryParse(_heightController.text) ?? 100.0,
      'hTopSham': double.tryParse(_topShamController.text) ?? 0.0,
      'hLeftSham': double.tryParse(_leftShamController.text) ?? 0.0,
      'hWidthSham': double.tryParse(_widthShamController.text) ?? 100.0,
      'hHeightSham': double.tryParse(_heightShamController.text) ?? 100.0,
      'questions': _questions.map((q) {
        return {
          'second': q['second'],
          'question': q['question'],
          'options': List<String>.from(q['options']),
          'correctIndex': q['correctIndex'],
          'isMandatory': q['isMandatory'],
        };
      }).toList(), // تحويل آمن للأسئلة
      'minRecitationTimeSeconds':
          int.tryParse(_minRecitationTimeController.text) ?? 5,
      'hasTadabbur': _tadabburTextController.text.trim().isNotEmpty,
      if (_tadabburAudioAvailability != null)
        'tadabburAudioAvailability': _tadabburAudioAvailability,
      'updatedAt': Timestamp.now(),
    };

    try {
      if (widget.boardId == null) boardData['createdAt'] = Timestamp.now();
      await BoardQuestionSecurityService().saveBoardData(
        boardDocId: widget.boardId,
        data: Map<String, dynamic>.from(boardData),
        merge: widget.boardId != null,
      );
      if (!mounted) return;
      if (closeOnSave) {
        Navigator.pop(context);
      }
      AppNotice.show(context, const SnackBar(content: Text("✅ تم الحفظ بنجاح")));
    } catch (e) {
      if (!mounted) return;
      AppNotice.show(context, SnackBar(content: Text("❌ خطأ في الحفظ: $e")));
    }
  }

  bool _isGeneratingQuestions = false;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    bool isEdit = widget.boardId != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? "تعديل الصفحة" : "إضافة صفحة جديدة"),
        actions: [
          IconButton(
            tooltip: "إدارة القراء",
            icon: const Icon(Icons.mic),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const RecitersAdminScreen(),
                ),
              );
            },
          ),
          IconButton(
            tooltip: "معالجة ورفع مصحف PDF كامل",
            icon: const Icon(Icons.picture_as_pdf),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const AdminPdfUploadScreen(),
                ),
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: palette.cardAlt,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.cardAlt),
            ),
            child: Text(
              "تاريخ النسخة الحالية للمطور: ${AppInfo.lastUpdate}",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: palette.mutedText,
              ),
            ),
          ),
          const Text(
            "1. تصنيف الصفحة",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          DropdownButtonFormField<int>(
            initialValue: _selectedPart,
            items: List.generate(
              30,
              (i) =>
                  DropdownMenuItem(value: i + 1, child: Text("الجزء ${i + 1}")),
            ),
            onChanged: (val) => setState(() => _selectedPart = val!),
          ),
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(labelText: "عنوان الصفحة"),
          ),

          TextField(
            controller: _boardIdController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: "رقم الصفحة (للترتيب: 1، 2، 3...)",
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.format_list_numbered),
            ),
          ),

          const SizedBox(height: 10),
          TextField(
            controller: _pageNumberController,
            keyboardType: TextInputType.number,
            onChanged: (val) {
              // هذه هي الجزئية التي تستخدم المكتبة وتزيل التنبيه
              int? page = int.tryParse(val);
              if (page != null && page > 0 && page <= 604) {
                setState(() {
                  final currentExplanationUrl = QuranLibrary.getExplanationUrl(
                    page,
                  );
                  if (_tadabburAudioAvailability?['url'] !=
                      currentExplanationUrl) {
                    _tadabburAudioAvailability = {
                      'status': 'unknown',
                      'url': currentExplanationUrl,
                      'contentVersion': currentExplanationUrl,
                    };
                  }
                  _imageMadinaController.text = QuranLibrary.getPageUrl(
                    page,
                    true,
                  );
                  _imageShamraliController.text = QuranLibrary.getPageUrl(
                    page,
                    false,
                  );
                  _audioUrlController.text = QuranLibrary.getAudioUrl(page);
                  _videoUrlController.text = QuranLibrary.getExplanationUrl(
                    page,
                  );
                });
              }
            },
            decoration: const InputDecoration(
              labelText: "رقم الصفحة في المصحف (1 - 604)",
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.menu_book),
              helperText: "كتابة رقم الصفحة سيقوم بملء روابط الصور تلقائياً",
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            "2. النطاق",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _startSurahController,
                  decoration: const InputDecoration(labelText: "من سورة"),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _startVerseController,
                  decoration: const InputDecoration(labelText: "من آية"),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _endSurahController,
                  decoration: const InputDecoration(labelText: "إلى سورة"),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _endVerseController,
                  decoration: const InputDecoration(labelText: "إلى آية"),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          const Text(
            "3. الروابط والرفع",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _imageMadinaController,
                  decoration: const InputDecoration(labelText: "صورة المدينة"),
                ),
              ),
              IconButton(icon: const Icon(Icons.upload_file), onPressed: () {}),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _imageShamraliController,
                  decoration: const InputDecoration(labelText: "صورة الشمرلي"),
                ),
              ),
              IconButton(icon: const Icon(Icons.image), onPressed: () {}),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _audioUrlController,
                  decoration: const InputDecoration(labelText: "رابط الصوت"),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.library_music),
                onPressed: () {},
              ),
            ],
          ),
          TextField(
            controller: _videoUrlController,
            decoration: const InputDecoration(
              labelText: "رابط الشرح (يوتيوب أو m4a/mp3)",
              helperText: "يتم توليده تلقائياً كملف صوتي عند كتابة رقم الصفحة",
            ),
          ),
          const SizedBox(height: 15),
          TextField(
            controller: _tadabburTextController,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              labelText:
                  "نص القراءة للتدبر (اختياري - يدعم تلوين الآيات بين { })",
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
              prefixIcon: Icon(Icons.menu_book),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  switch (_tadabburAudioAvailability?['status']) {
                    'verified' => 'صوت الشرح متاح ومثبت لهذا الرابط',
                    'unavailable' => 'صوت الشرح غير متاح لهذا الرابط',
                    'unknown' => 'لم يكتمل التحقق من صوت الشرح',
                    _ => 'يمكن التحقق من الصوت عند غياب نص التدبر',
                  },
                  style: TextStyle(fontSize: 12, color: palette.mutedText),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _isCheckingTadabburAudio
                    ? null
                    : _checkTadabburAudioAvailability,
                icon: _isCheckingTadabburAudio
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.graphic_eq),
                label: const Text('تحقق من الصوت'),
              ),
            ],
          ),

          const SizedBox(height: 20),
          Text(
            "4. إحداثيات التظليل (%)",
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: palette.warning,
            ),
          ),

          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _openCoordinateSelector,
            icon: const Icon(Icons.ads_click),
            label: const Text("تحديد الإحداثيات من الصورة"),
            style: ElevatedButton.styleFrom(
              backgroundColor: palette.warning,
              foregroundColor: palette.onAccent,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            "إحداثيات مصحف المدينة (%)",
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: palette.brown,
            ),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _topController,
                  decoration: const InputDecoration(labelText: "أعلى (Top)"),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _leftController,
                  decoration: const InputDecoration(labelText: "يسار (Left)"),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _widthController,
                  decoration: const InputDecoration(labelText: "عرض (Width)"),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _heightController,
                  decoration: const InputDecoration(
                    labelText: "ارتفاع (Height)",
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          Text(
            "إحداثيات مصحف الشمرلي (%)",
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: palette.mutedText,
            ),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _topShamController,
                  decoration: const InputDecoration(labelText: "أعلى (Top)"),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _leftShamController,
                  decoration: const InputDecoration(labelText: "يسار (Left)"),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _widthShamController,
                  decoration: const InputDecoration(labelText: "عرض (Width)"),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _heightShamController,
                  decoration: const InputDecoration(
                    labelText: "ارتفاع (Height)",
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
            ],
          ),

          const Divider(height: 30),
          Text(
            "5. تتبع التلاوة وضبط السرعة",
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: palette.success,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _minRecitationTimeController,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: "الحد الأدنى لوقت التلاوة (ثواني)",
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.timer, color: palette.success),
              helperText:
                  "الحد الأدنى بالثواني المطلوب للمرور على الصفحة كاملة ليتم احتساب قراءة صحيحة (يمنع السحب السريع العشوائي بدون تلاوة)",
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                final double hHeight =
                    double.tryParse(_heightController.text) ?? 0;
                final double hHeightSham =
                    double.tryParse(_heightShamController.text) ?? 0;
                // نختار الارتفاع الأكبر كقيمة مرجعية للاحتساب التلقائي
                final double activeHeight = hHeight > hHeightSham
                    ? hHeight
                    : hHeightSham;
                if (activeHeight > 0) {
                  // 1.5 ثانية لكل 1% من الارتفاع (مثلاً: ارتفاع 30% يحتاج 45 ثانية)
                  final int estimated = (activeHeight * 1.5).round().clamp(
                    3,
                    180,
                  );
                  setState(() {
                    _minRecitationTimeController.text = estimated.toString();
                  });
                  AppNotice.show(context,
                    SnackBar(
                      backgroundColor: palette.success,
                      content: Text(
                        'تم احتساب وقت التلاوة التلقائي بنجاح ($estimated ثانية) بناءً على أبعاد الكانفاس!',
                      ),
                    ),
                  );
                } else {
                  AppNotice.show(context,
                    SnackBar(
                      backgroundColor: palette.warning,
                      content: const Text(
                        'يرجى تحديد ارتفاع الكانفاس أولاً للاحتساب التلقائي!',
                      ),
                    ),
                  );
                }
              },
              icon: Icon(
                Icons.auto_awesome,
                size: 16,
                color: palette.success,
              ),
              label: Text(
                "احتساب الوقت تلقائياً بناءً على حجم الكانفاس",
                style: TextStyle(
                  color: palette.success,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ),

          const Divider(height: 40),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                "6. الأسئلة التفاعلية",
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: palette.info,
                ),
              ),
              if (_isGeneratingQuestions)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                ElevatedButton.icon(
                  onPressed: _showAiPromptDialog,
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text("🤖 توليد بالذكاء الاصطناعي"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: palette.violet,
                    foregroundColor: palette.onAccent,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 15),

          ..._questions.asMap().entries.map((qEntry) {
            int qIndex = qEntry.key;
            var qData = qEntry.value;
            return Card.outlined(
              key: ObjectKey(qData),
              color: palette.info.withValues(alpha: .12),
              margin: const EdgeInsets.only(bottom: 15),
              child: Padding(
                padding: const EdgeInsets.all(10.0),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            decoration: const InputDecoration(
                              labelText: "التوقيت (ثانية)",
                            ),
                            keyboardType: TextInputType.number,
                            initialValue: qData['second'].toString(),
                            onChanged: (val) =>
                                qData['second'] = int.tryParse(val) ?? 0,
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.check_circle,
                            color: palette.success,
                          ),
                          tooltip: "حفظ السؤال والتوقيت (بدون إغلاق الصفحة)",
                          onPressed: () {
                            FocusScope.of(context).unfocus();
                            _saveBoard(closeOnSave: false);
                          },
                        ),
                        IconButton(
                          icon: Icon(Icons.delete, color: palette.danger),
                          tooltip: "حذف السؤال",
                          onPressed: () =>
                              setState(() => _questions.removeAt(qIndex)),
                        ),
                      ],
                    ),
                    TextFormField(
                      decoration: const InputDecoration(labelText: "نص السؤال"),
                      initialValue: qData['question'],
                      onChanged: (val) => qData['question'] = val,
                    ),
                    ...(qData['options'] as List).asMap().entries.map((oEntry) {
                      int oIndex = oEntry.key;
                      return Row(
                        key: UniqueKey(),
                        children: [
                          Radio<int>(
                            value: oIndex,
                            // ignore: deprecated_member_use
                            groupValue: qData['correctIndex'] as int?,
                            // ignore: deprecated_member_use
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => qData['correctIndex'] = val);
                              }
                            },
                          ),
                          Expanded(
                            child: TextFormField(
                              decoration: InputDecoration(
                                labelText: "خيار ${oIndex + 1}",
                              ),
                              initialValue: oEntry.value,
                              onChanged: (val) =>
                                  qData['options'][oIndex] = val,
                            ),
                          ),
                          if (qData['options'].length > 2)
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: () => setState(
                                () => qData['options'].removeAt(oIndex),
                              ),
                            ),
                        ],
                      );
                    }),
                    TextButton(
                      onPressed: () => setState(() => qData['options'].add('')),
                      child: const Text("إضافة خيار +"),
                    ),
                    SwitchListTile(
                      title: const Text("إلزامي؟"),
                      value: qData['isMandatory'],
                      onChanged: (val) =>
                          setState(() => qData['isMandatory'] = val),
                    ),
                  ],
                ),
              ),
            );
          }),

          ElevatedButton.icon(
            onPressed: _addNewQuestion,
            icon: const Icon(Icons.add),
            label: const Text("إضافة سؤال جديد"),
          ),
          const SizedBox(height: 40),
          ElevatedButton(
            onPressed: _saveBoard,
            style: ElevatedButton.styleFrom(
              backgroundColor: isEdit ? palette.info : palette.brown,
              foregroundColor: palette.onAccent,
              padding: const EdgeInsets.all(20),
            ),
            child: Text(isEdit ? "تحديث الصفحة" : "نشر الصفحة الآن"),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _startSurahController.dispose();
    _startVerseController.dispose();
    _endSurahController.dispose();
    _endVerseController.dispose();
    _imageMadinaController.dispose();
    _imageShamraliController.dispose();
    _videoUrlController.dispose();
    _audioUrlController.dispose();
    _topController.dispose();
    _leftController.dispose();
    _widthController.dispose();
    _heightController.dispose();
    _topShamController.dispose();
    _leftShamController.dispose();
    _widthShamController.dispose();
    _heightShamController.dispose();
    _tadabburTextController.dispose();
    super.dispose();
  }
}
