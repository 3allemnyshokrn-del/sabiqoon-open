import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import '../../../providers/settings_provider.dart';
import '../../core/ui/app_notice.dart';

class AdminSettingsScreen extends StatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  
  late TextEditingController _primaryImagesBaseUrlCtrl;
  late TextEditingController _fallbackImagesBaseUrlCtrl;
  late TextEditingController _explanationBaseUrlCtrl;
  late TextEditingController _defaultAudioBaseUrlCtrl;
  late TextEditingController _youtubeExplanationUrlCtrl;
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    _primaryImagesBaseUrlCtrl = TextEditingController();
    _fallbackImagesBaseUrlCtrl = TextEditingController();
    _explanationBaseUrlCtrl = TextEditingController();
    _defaultAudioBaseUrlCtrl = TextEditingController();
    _youtubeExplanationUrlCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _primaryImagesBaseUrlCtrl.dispose();
    _fallbackImagesBaseUrlCtrl.dispose();
    _explanationBaseUrlCtrl.dispose();
    _defaultAudioBaseUrlCtrl.dispose();
    _youtubeExplanationUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveSettings() async {
    if (!_formKey.currentState!.validate()) return;

    final provider = context.read<SettingsProvider>();
    final newConfig = provider.config.copyWith(
      primaryImagesBaseUrl: _primaryImagesBaseUrlCtrl.text.trim(),
      fallbackImagesBaseUrl: _fallbackImagesBaseUrlCtrl.text.trim(),
      explanationBaseUrl: _explanationBaseUrlCtrl.text.trim(),
      defaultAudioBaseUrl: _defaultAudioBaseUrlCtrl.text.trim(),
      youtubeExplanationUrl: _youtubeExplanationUrlCtrl.text.trim(),
    );

    try {
      showDialog(
        context: context,
        barrierDismissible: true /* changed for safety */,
        builder: (_) => Center(child: CircularProgressIndicator(color: AppPalette.of(context).accent)),
      );

      await provider.updateConfig(newConfig);

      if (mounted) {
        Navigator.of(context).pop(); // close dialog
        AppNotice.show(context,
          const SnackBar(content: Text('تم حفظ الإعدادات بنجاح')),
        );
        Navigator.of(context).pop(); // close settings screen
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context).pop(); // close dialog
        AppNotice.show(context,
          SnackBar(content: Text('حدث خطأ أثناء الحفظ: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('إعدادات مصادر التطبيق (للإدارة)', style: TextStyle(fontSize: 18)),
      ),
      body: Consumer<SettingsProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading) {
            return Center(child: CircularProgressIndicator(color: palette.accent));
          }
          
          if (!_isInitialized) {
            final config = provider.config;
            _primaryImagesBaseUrlCtrl.text = config.primaryImagesBaseUrl;
            _fallbackImagesBaseUrlCtrl.text = config.fallbackImagesBaseUrl;
            _explanationBaseUrlCtrl.text = config.explanationBaseUrl;
            _defaultAudioBaseUrlCtrl.text = config.defaultAudioBaseUrl;
            _youtubeExplanationUrlCtrl.text = config.youtubeExplanationUrl;
            
            // Use Future.microtask to avoid modifying state during build
            Future.microtask(() {
              if (mounted) setState(() => _isInitialized = true);
            });
          }
          
          return Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16.0),
              children: [
                Text(
                  'روابط صور المصحف',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: palette.accent),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _primaryImagesBaseUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الرابط الأساسي لصور صفحات المصحف (Github مثلاً - أسرع)',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v!.isEmpty ? 'لا يمكن أن يكون فارغاً' : null,
                  maxLines: 2,
                  minLines: 1,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _fallbackImagesBaseUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الرابط الاحتياطي لصور المصحف (Archive.org مثلاً - أكثر استقراراً)',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v!.isEmpty ? 'لا يمكن أن يكون فارغاً' : null,
                  maxLines: 2,
                  minLines: 1,
                ),
                const Divider(height: 30),
                Text(
                  'روابط الشرح الصوتي',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: palette.accent),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _explanationBaseUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الرابط الأساسي لملفات الشرح (بدون رقم الصفحة)',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v!.isEmpty ? 'لا يمكن أن يكون فارغاً' : null,
                  maxLines: 2,
                  minLines: 1,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _youtubeExplanationUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'رابط الشرح المرئي على يوتيوب (اختياري - كقائمة تشغيل أو فيديو شامل)',
                    border: OutlineInputBorder(),
                  ),
                  // Not required, so no validation error if empty
                  maxLines: 2,
                  minLines: 1,
                ),
                const Divider(height: 30),
                Text(
                  'روابط التلاوة الافتراضية',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: palette.accent),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _defaultAudioBaseUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الرابط الأساسي لتلاوة الحصري (أو المقرئ الافتراضي)',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v!.isEmpty ? 'لا يمكن أن يكون فارغاً' : null,
                  maxLines: 2,
                  minLines: 1,
                ),
                const Divider(height: 30),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.smart_toy, color: palette.accent),
                  title: Text('مفاتيح الذكاء الاصطناعي تُدار على الخادم'),
                  subtitle: Text(
                    'هذه الشاشة لإعداد روابط المصادر فقط. تُدار مفاتيح المزودين بأمان عبر Firebase Secret Manager.',
                  ),
                ),
                const SizedBox(height: 30),
                ElevatedButton(
                  onPressed: _saveSettings,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: palette.accent,
                    foregroundColor: palette.onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: const Text('حفظ التغييرات', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 20),
                Text(
                  'تنبيه: التعديل على هذه الروابط أو المفاتيح سيؤثر على جميع المستخدمين فوراً. تأكد من صحة البيانات قبل حفظها.',
                  style: TextStyle(color: palette.danger, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
