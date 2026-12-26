// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import '../../core/services/pdf_converter_service.dart';
import '../../providers/board_provider.dart';
import '../../core/ui/app_notice.dart';

class AdminPdfUploadScreen extends StatefulWidget {
  const AdminPdfUploadScreen({super.key});

  @override
  State<AdminPdfUploadScreen> createState() => _AdminPdfUploadScreenState();
}

class _AdminPdfUploadScreenState extends State<AdminPdfUploadScreen> {
  String _mushafType = 'madina'; // 'madina' or 'shamrali'
  final TextEditingController _folderController = TextEditingController(text: 'quran_pages');
  
  PlatformFile? _selectedFile;
  bool _isProcessing = false;
  
  // Progress tracking
  String _statusMessage = 'يرجى اختيار ملف PDF لبدء المعالجة.';
  double _overallProgress = 0.0;
  int _currentPage = 0;
  int _totalPages = 0;
  String _statusType = 'idle'; // idle, starting, processing, saving, completed, error
  
  StreamSubscription? _uploadSubscription;

  @override
  void dispose() {
    _folderController.dispose();
    _uploadSubscription?.cancel();
    super.dispose();
  }

  Future<void> _pickPdfFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (result != null && result.files.isNotEmpty) {
        setState(() {
          _selectedFile = result.files.first;
          _statusType = 'idle';
          _statusMessage = 'تم اختيار الملف: ${_selectedFile!.name}';
        });
      }
    } catch (e) {
      setState(() {
        _statusMessage = 'خطأ أثناء اختيار الملف: $e';
        _statusType = 'error';
      });
    }
  }

  void _startProcessing() {
    if (_selectedFile == null) return;
    
    final filePath = _selectedFile!.path ?? '';
    final fileBytes = _selectedFile!.bytes;
    final folderName = _folderController.text.trim();

    if (filePath.isEmpty && fileBytes == null) {
      AppNotice.show(context,
        const SnackBar(content: Text('فشل في الوصول إلى بيانات الملف المختار.')),
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _overallProgress = 0.0;
      _currentPage = 0;
      _totalPages = 0;
    });

    _uploadSubscription?.cancel();
    _uploadSubscription = PdfConverterService.convertAndUploadPdf(
      filePath: filePath,
      fileBytes: fileBytes,
      folderName: folderName,
      mushafType: _mushafType,
    ).listen(
      (update) {
        if (!mounted) return;
        setState(() {
          _statusType = update['status'] ?? 'processing';
          _statusMessage = update['message'] ?? '';
          _overallProgress = update['progress'] ?? 0.0;
          _currentPage = update['current'] ?? 0;
          _totalPages = update['total'] ?? 0;
        });

        if (_statusType == 'completed') {
          setState(() {
            _isProcessing = false;
          });
          // إعادة تحميل الروابط في الـ BoardProvider لتنشيط النمط الهجين فوراً
          context.read<BoardProvider>().loadCustomPdfPageMappings();
        } else if (_statusType == 'error') {
          setState(() {
            _isProcessing = false;
          });
        }
      },
      onError: (err) {
        if (!mounted) return;
        setState(() {
          _statusType = 'error';
          _statusMessage = 'خطأ غير متوقع: $err';
          _isProcessing = false;
        });
      },
      onDone: () {
        if (!mounted) return;
        setState(() {
          _isProcessing = false;
        });
      },
    );
  }

  void _cancelProcessing() {
    _uploadSubscription?.cancel();
    setState(() {
      _isProcessing = false;
      _statusType = 'idle';
      _statusMessage = 'تم إلغاء عملية المعالجة بواسطة الأدمن.';
      _overallProgress = 0.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final sizeStr = _selectedFile == null
        ? ''
        : (_selectedFile!.size / (1024 * 1024)).toStringAsFixed(2);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          "معالج رفع المصحف PDF الهجين",
          style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 16),
        ),
        centerTitle: true,
        elevation: 0,
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // كارت التوجيهات
              Card.outlined(
                color: palette.cardAlt,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: palette.accent, width: 1),
                ),
                child: Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.info_outline, color: palette.accent, size: 22),
                          SizedBox(width: 10),
                          Text(
                            "آلية التشغيل الهجين",
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: palette.text,
                              fontFamily: 'Cairo',
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 8),
                      Text(
                        "تتيح لك هذه الأداة رفع ملف PDF لكامل المصحف دفعة واحدة. سيقوم التطبيق محلياً وبشكل آمن بتقسيم الملف إلى صور صفحات مستقلة فائقة الجودة ورفعها إلى Firebase Storage، مع ربطها تلقائياً بالصفحات دون تأثر الصور القديمة للطلاب (نمط هجين آمن).",
                        style: TextStyle(fontSize: 12, color: palette.mutedText, height: 1.6, fontFamily: 'Cairo'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // خيارات الإعداد
              Text(
                "1. خيارات الإعداد والتصنيف",
                style: TextStyle(color: palette.accent, fontWeight: FontWeight.bold, fontSize: 14, fontFamily: 'Cairo'),
              ),
              const SizedBox(height: 10),

              // منتقي نوع المصحف
              Container(
                decoration: BoxDecoration(
                  color: palette.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.border),
                ),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "نوع المصحف المستهدف:",
                      style: TextStyle(color: palette.mutedText, fontSize: 12, fontFamily: 'Cairo'),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: RadioListTile<String>(
                            title: Text(
                              "مصحف المدينة",
                              style: TextStyle(color: palette.text, fontSize: 13, fontFamily: 'Cairo'),
                            ),
                            value: 'madina',
                            groupValue: _mushafType,
                            activeColor: palette.accent,
                            onChanged: _isProcessing
                                ? null
                                : (val) => setState(() => _mushafType = val!),
                          ),
                        ),
                        Expanded(
                          child: RadioListTile<String>(
                            title: Text(
                              "مصحف الشمرلي",
                              style: TextStyle(color: palette.text, fontSize: 13, fontFamily: 'Cairo'),
                            ),
                            value: 'shamrali',
                            groupValue: _mushafType,
                            activeColor: palette.accent,
                            onChanged: _isProcessing
                                ? null
                                : (val) => setState(() => _mushafType = val!),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 15),

              // اسم المجلد الرئيسي في Firebase Storage
              TextField(
                controller: _folderController,
                enabled: !_isProcessing,
                readOnly: true,
                style: TextStyle(color: palette.text),
                decoration: InputDecoration(
                  labelText: "مجلد الحفظ في Firebase Storage",
                  labelStyle: TextStyle(color: palette.accent, fontSize: 13, fontFamily: 'Cairo'),
                  hintText: "مثال: quran_pages",
                  hintStyle: TextStyle(color: palette.mutedText),
                  fillColor: palette.card,
                  filled: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.accent),
                  ),
                ),
              ),
              const SizedBox(height: 25),

              // اختيار الملف
              Text(
                "2. اختيار الملف والرفع",
                style: TextStyle(color: palette.accent, fontWeight: FontWeight.bold, fontSize: 14, fontFamily: 'Cairo'),
              ),
              const SizedBox(height: 10),

              InkWell(
                onTap: _isProcessing ? null : _pickPdfFile,
                borderRadius: BorderRadius.circular(15),
                child: Container(
                  height: 150,
                  decoration: BoxDecoration(
                    color: palette.card,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: _selectedFile != null ? palette.accent : palette.border,
                      width: 1.5,
                      style: _selectedFile != null ? BorderStyle.solid : BorderStyle.solid,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _selectedFile != null ? Icons.check_circle : Icons.picture_as_pdf,
                        color: _selectedFile != null ? palette.accent : palette.accent,
                        size: 48,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _selectedFile != null
                            ? "تم اختيار الملف بنجاح"
                            : "اضغط هنا لاختيار ملف المصحف PDF",
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      if (_selectedFile != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          "${_selectedFile!.name} ($sizeStr ميجابايت)",
                          style: TextStyle(color: palette.mutedText, fontSize: 11, fontFamily: 'Cairo'),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 25),

              // حالة المعالجة ومؤشر التقدم
              if (_isProcessing || _statusType != 'idle') ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: palette.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            "حالة المعالجة الحاليّة",
                            style: TextStyle(
                              color: _statusType == 'error' ? palette.danger : palette.accent,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              fontFamily: 'Cairo',
                            ),
                          ),
                          if (_isProcessing)
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(palette.accent),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _statusMessage,
                        style: TextStyle(color: palette.text, fontSize: 12, height: 1.5, fontFamily: 'Cairo'),
                      ),
                      const SizedBox(height: 15),
                      // شريط التقدم التفاعلي
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: LinearProgressIndicator(
                          value: _overallProgress,
                          minHeight: 12,
                          backgroundColor: palette.border,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            _statusType == 'error'
                                ? palette.danger
                                : _statusType == 'completed'
                                    ? palette.accent
                                    : palette.accent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            "التقدم الإجمالي: ${(_overallProgress * 100).toStringAsFixed(1)}%",
                            style: TextStyle(color: palette.mutedText, fontSize: 11, fontFamily: 'Cairo'),
                          ),
                          if (_totalPages > 0)
                            Text(
                              "صفحة $_currentPage من $_totalPages",
                              style: TextStyle(color: palette.mutedText, fontSize: 11, fontFamily: 'Cairo'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 25),
              ],

              // أزرار التحكم والبدء
              if (!_isProcessing)
                ElevatedButton(
                  onPressed: _selectedFile == null ? null : _startProcessing,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: palette.accent,
                    foregroundColor: palette.onAccent,
                    disabledBackgroundColor: palette.track,
                    disabledForegroundColor: palette.text,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  child: const Text(
                    "بدء التقسيم والرفع لقاعدة البيانات",
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                    ),
                  ),
                )
              else
                ElevatedButton.icon(
                  onPressed: _cancelProcessing,
                  icon: const Icon(Icons.cancel_outlined, size: 18),
                  label: const Text(
                    "إلغاء المعالجة والرفع",
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: palette.danger,
                    foregroundColor: palette.onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              const SizedBox(height: 15),
            ],
          ),
        ),
      ),
    );
  }
}
