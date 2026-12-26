import 'package:flutter/material.dart';

import '../../core/services/personal_ai_config_service.dart';
import '../../core/ui/app_notice.dart';

class PersonalAiSettingsScreen extends StatefulWidget {
  const PersonalAiSettingsScreen({super.key});

  @override
  State<PersonalAiSettingsScreen> createState() =>
      _PersonalAiSettingsScreenState();
}

class _PersonalAiSettingsScreenState extends State<PersonalAiSettingsScreen> {
  static const Map<String, String> _defaultModels = {
    'gemini': 'gemini-2.5-flash',
    'openai': 'gpt-4o-mini',
    'openrouter': 'openai/gpt-4o-mini',
  };

  final _apiKeyController = TextEditingController();
  final _modelController = TextEditingController();
  String _provider = 'gemini';
  String _priority = 'app_first';
  bool _enabled = false;
  bool _obscureKey = true;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final settings = await PersonalAiConfigService.readSettings();
      if (!mounted) return;
      if (settings != null) {
        final provider = settings['provider'];
        setState(() {
          if (_defaultModels.containsKey(provider)) {
            _provider = provider as String;
          }
          _enabled = settings['enabled'] == true;
          _priority = settings['priority'] == 'personal_first'
              ? 'personal_first'
              : 'app_first';
          _apiKeyController.text = (settings['apiKey'] ?? '').toString();
          _modelController.text = (settings['model'] ?? '').toString();
        });
      } else {
        _modelController.text = _defaultModels[_provider]!;
      }
    } catch (_) {
      if (mounted) {
        _showMessage('تعذر قراءة الإعدادات المحفوظة على هذا الجهاز.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveSettings() async {
    if (_enabled && _apiKeyController.text.trim().isEmpty) {
      _showMessage('أدخل مفتاح API قبل تفعيل استخدامه.');
      return;
    }
    if (_enabled && _modelController.text.trim().isEmpty) {
      _showMessage('أدخل اسم النموذج الذي يتيحه مزود المفتاح.');
      return;
    }

    setState(() => _saving = true);
    try {
      await PersonalAiConfigService.save(
        enabled: _enabled,
        provider: _provider,
        apiKey: _apiKeyController.text,
        model: _modelController.text,
        priority: _priority,
      );
      if (mounted) _showMessage('تم حفظ الإعدادات على هذا الجهاز.');
    } catch (_) {
      if (mounted) _showMessage('تعذر حفظ الإعدادات الآمنة على هذا الجهاز.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteKey() async {
    try {
      await PersonalAiConfigService.clear();
      if (!mounted) return;
      setState(() {
        _enabled = false;
        _provider = 'gemini';
        _priority = 'app_first';
        _apiKeyController.clear();
        _modelController.text = _defaultModels[_provider]!;
      });
      _showMessage('تم حذف المفتاح من هذا الجهاز.');
    } catch (_) {
      if (mounted) _showMessage('تعذر حذف المفتاح من هذا الجهاز.');
    }
  }

  void _showMessage(String message) {
    AppNotice.show(context,
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مفتاح الذكاء الاصطناعي الشخصي')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('استخدام مفتاح API الشخصي'),
                  subtitle: const Text(
                    'يُستخدم في النص والأسئلة والتدبر. القراءة الصوتية تظل على مزود التطبيق.',
                  ),
                  value: _enabled,
                  onChanged: (value) => setState(() => _enabled = value),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _provider,
                  decoration: const InputDecoration(
                    labelText: 'مزود المفتاح',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'gemini',
                      child: Text('Google Gemini'),
                    ),
                    DropdownMenuItem(
                      value: 'openai',
                      child: Text('OpenAI API'),
                    ),
                    DropdownMenuItem(
                      value: 'openrouter',
                      child: Text('OpenRouter'),
                    ),
                  ],
                  onChanged: _enabled
                      ? (value) {
                          if (value == null) return;
                          setState(() {
                            _provider = value;
                            _modelController.text = _defaultModels[value]!;
                          });
                        }
                      : null,
                ),
                if (_provider == 'openrouter')
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'يتيح OpenRouter استخدام نماذج من مزودين متعددين.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: _apiKeyController,
                  enabled: _enabled,
                  obscureText: _obscureKey,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'مفتاح API',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: _obscureKey ? 'إظهار المفتاح' : 'إخفاء المفتاح',
                      onPressed: () =>
                          setState(() => _obscureKey = !_obscureKey),
                      icon: Icon(
                        _obscureKey ? Icons.visibility : Icons.visibility_off,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _modelController,
                  enabled: _enabled,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'اسم النموذج لدى المزود',
                    helperText: 'يمكنك تعديل الاسم حسب النموذج المتاح لحسابك.',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'ترتيب التجربة',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                RadioGroup<String>(
                  groupValue: _priority,
                  onChanged: (selected) {
                    if (selected != null) {
                      setState(() => _priority = selected);
                    }
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _PriorityOption(
                        value: 'personal_first',
                        enabled: _enabled,
                        title: 'مفتاحي أولًا',
                        description:
                            'يجرب التطبيق مفتاحك، ثم ينتقل لمزودي التطبيق عند الإخفاق.',
                      ),
                      _PriorityOption(
                        value: 'app_first',
                        enabled: _enabled,
                        title: 'مزودو التطبيق أولًا',
                        description:
                            'يبقى ترتيب التطبيق الحالي، ويجرب مفتاحك إذا أخفقت بدائله.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'يُحفظ المفتاح في التخزين الآمن على هذا الجهاز أو المتصفح، '
                      'ولا يُحفظ في قاعدة بيانات التطبيق أو سجلات الإحصاء. عند '
                      'إرسال طلب، يمر المفتاح مؤقتًا عبر خادم التطبيق إلى المزود '
                      'المختار مع الطلب والسياق اللازم. استخدام API يخضع لحصة '
                      'المزود وفوترته المنفصلة عن اشتراك ChatGPT أو Gemini. '
                      'حفظ المفتاح في المتصفح يتطلب اتصالًا آمنًا HTTPS.',
                      style: TextStyle(height: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _saving ? null : _saveSettings,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: const Text('حفظ الإعدادات'),
                ),
                TextButton.icon(
                  onPressed: _saving ? null : _deleteKey,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('حذف المفتاح من هذا الجهاز'),
                ),
              ],
            ),
    );
  }
}

class _PriorityOption extends StatelessWidget {
  const _PriorityOption({
    required this.value,
    required this.enabled,
    required this.title,
    required this.description,
  });

  final String value;
  final bool enabled;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return RadioListTile<String>(
      value: value,
      enabled: enabled,
      title: Text(title),
      subtitle: Text(description),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
    );
  }
}
