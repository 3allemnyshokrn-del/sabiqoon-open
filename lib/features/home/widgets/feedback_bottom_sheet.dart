import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_themed.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:provider/provider.dart';
import '../../../core/services/feedback_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/app_config_provider.dart';
import '../../../core/ui/app_notice.dart';

class FeedbackBottomSheet extends StatefulWidget {
  const FeedbackBottomSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const AppThemed(child: FeedbackBottomSheet()),
    );
  }

  @override
  State<FeedbackBottomSheet> createState() => _FeedbackBottomSheetState();
}

class _FeedbackBottomSheetState extends State<FeedbackBottomSheet> {
  final _textController = TextEditingController();
  final _feedbackService = FeedbackService();
  
  bool _isSubmitting = false;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }



  Future<void> _openGoogleForm() async {
    final config = context.read<AppConfigProvider>().settings;
    final url = config.feedbackFormUrl;
    
    if (url.isEmpty || !url.startsWith('http')) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(
            content: Text('الرابط غير صالح أو غير مكتمل. يرجى التأكد من الإعدادات.\nالرابط الحالي: $url'),
            duration: const Duration(seconds: 5),
          ),
        );
      }
      return;
    }

    try {
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        if (mounted) {
          AppNotice.show(context,
            SnackBar(
              content: Text('نظام التشغيل يرفض فتح هذا الرابط (قد يكون المتصفح الافتراضي غير محدد).\nالرابط هو:\n$url'),
              duration: const Duration(seconds: 5),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(
            content: Text('حدث خطأ أثناء الفتح:\n$e\nالرابط:\n$url'),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

  Future<void> _submit() async {
    final text = _textController.text.trim();
    if (text.isEmpty) {
      AppNotice.show(context,
        const SnackBar(content: Text('الرجاء كتابة ملاحظتك أولاً')),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    final authProv = context.read<AuthProvider>();
    final user = authProv.user;
    
    if (user == null) {
      setState(() => _isSubmitting = false);
      return;
    }

    try {
      await _feedbackService.submitFeedback(text: text);

      if (mounted) {
        Navigator.pop(context); // Close bottom sheet
        AppNotice.show(context,
          const SnackBar(content: Text('تم إرسال مشاركتك بنجاح. شكراً لك! 🌸')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        AppNotice.show(context,
          SnackBar(content: Text('حدث خطأ أثناء الإرسال: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppPalette.of(context).card,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'شاركنا رأيك أو مشكلتك 💡',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppPalette.of(context).accent),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppPalette.of(context).info.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppPalette.of(context).info),
              ),
              child: const Text(
                'شاركنا تطوير التطبيق بعرض ملاحظاتك ومقترحاتك التحسينية و رصد المشاكل التي واجهتك اثناء استخدام التطبيق.',
                style: TextStyle(fontSize: 13, height: 1.5),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _openGoogleForm,
              icon: Icon(Icons.photo_camera, color: AppPalette.of(context).info),
              label: const Text('إذا كان لديك صورة للمشكلة، اضغط هنا لرفعها عبر استبيان جوجل', style: TextStyle(fontSize: 12)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                side: BorderSide(color: AppPalette.of(context).info),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _textController,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: 'اكتب ملاحظتك، مقترحك، أو المشكلة هنا...',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _isSubmitting ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPalette.of(context).accent,
                foregroundColor: AppPalette.of(context).onAccent,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _isSubmitting
                  ? SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppPalette.of(context).onAccent),
                    )
                  : const Text(
                      'إرسال المشاركة',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
