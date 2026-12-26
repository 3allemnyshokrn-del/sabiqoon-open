import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';


import '../../core/services/services.dart';
import '../../core/models/models.dart';
import '../../providers/app_config_provider.dart';
import '../../core/services/app_share_service.dart';
import '../../core/ui/app_notice.dart';

class AdminGeneralSettingsScreen extends StatefulWidget {
  final FirestoreService? service;
  const AdminGeneralSettingsScreen({super.key, this.service});

  @override
  State<AdminGeneralSettingsScreen> createState() => _AdminGeneralSettingsScreenState();
}

class _AdminGeneralSettingsScreenState extends State<AdminGeneralSettingsScreen> {
  late final FirestoreService _firestoreService = widget.service ?? FirestoreService();
  GeneralSettings? _loaded;
  bool _isLoading = true;

  // Evaluation & General
  final TextEditingController _warningThresholdController = TextEditingController();
  final TextEditingController _redemptionRequiredController = TextEditingController();
  final TextEditingController _recurringMistakeThresholdController = TextEditingController();

  // Sessions
  final TextEditingController _minRecitationTimeController = TextEditingController();
  final TextEditingController _studentAutoEndTimeoutController = TextEditingController();
  final TextEditingController _speedViolationMaxCountController = TextEditingController();
  final TextEditingController _speedBaseGraceSecondsController = TextEditingController();
  final TextEditingController _speedSafeZonePercentController = TextEditingController();

  // Study Plan
  final TextEditingController _newBoardsCountController = TextEditingController();
  final TextEditingController _reviewBoardsCountController = TextEditingController();

  // App URLs
  final TextEditingController _feedbackFormUrlController = TextEditingController();
  final TextEditingController _agoraAppIdController = TextEditingController();
  final TextEditingController _shareAppMessageController = TextEditingController();
  final TextEditingController _shareAppYoutubeVideoUrlController = TextEditingController();
  final TextEditingController _latestWebVersionCodeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _warningThresholdController.dispose();
    _redemptionRequiredController.dispose();
    _recurringMistakeThresholdController.dispose();
    _minRecitationTimeController.dispose();
    _studentAutoEndTimeoutController.dispose();
    _speedViolationMaxCountController.dispose();
    _speedBaseGraceSecondsController.dispose();
    _speedSafeZonePercentController.dispose();
    _newBoardsCountController.dispose();
    _reviewBoardsCountController.dispose();
    _feedbackFormUrlController.dispose();
    _agoraAppIdController.dispose();
    _shareAppMessageController.dispose();
    _shareAppYoutubeVideoUrlController.dispose();
    _latestWebVersionCodeController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    setState(() => _isLoading = true);
    try {
      final settings = await _firestoreService.getGeneralSettings();
      _warningThresholdController.text = settings.rushedSessionsWarningThreshold.toString();
      _redemptionRequiredController.text = settings.redemptionPerfectSessionsRequired.toString();
      _recurringMistakeThresholdController.text = settings.recurringMistakeThreshold.toString();
      
      _minRecitationTimeController.text = settings.minRecitationTimePerBoard.toString();
      _studentAutoEndTimeoutController.text = settings.studentAutoEndSessionTimeoutPerBoard.toString();
      _speedViolationMaxCountController.text = settings.speedViolationMaxCount.toString();
      _speedBaseGraceSecondsController.text = settings.speedBaseGraceSeconds.toString();
      _speedSafeZonePercentController.text = settings.speedSafeZonePercent.toString();

      _newBoardsCountController.text = settings.newBoardsCountPerDay.toString();
      _reviewBoardsCountController.text = settings.reviewBoardsCountPerDay.toString();
      
      _feedbackFormUrlController.text = settings.feedbackFormUrl;
      _agoraAppIdController.text = settings.agoraAppId;
      _shareAppMessageController.text = settings.shareAppMessage;
      _shareAppYoutubeVideoUrlController.text =
          settings.shareAppYoutubeVideoUrl;
      _latestWebVersionCodeController.text = settings.latestWebVersionCode.toString();

      _loaded = settings;
    } catch (e) {
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text('خطأ في جلب الإعدادات: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _saveSettings() async {
    final warningThreshold = int.tryParse(_warningThresholdController.text);
    final redemptionRequired = int.tryParse(_redemptionRequiredController.text);
    final recurringMistakeThreshold = int.tryParse(_recurringMistakeThresholdController.text);
    final minRecitationTime = int.tryParse(_minRecitationTimeController.text);
    final studentAutoEndTimeout = int.tryParse(_studentAutoEndTimeoutController.text);
    final speedViolationMaxCount = int.tryParse(_speedViolationMaxCountController.text);
    final speedBaseGraceSeconds = double.tryParse(_speedBaseGraceSecondsController.text);
    final speedSafeZonePercent = int.tryParse(_speedSafeZonePercentController.text);
    final newBoardsCount = int.tryParse(_newBoardsCountController.text);
    final reviewBoardsCount = int.tryParse(_reviewBoardsCountController.text);
    final latestWebVersionCode = int.tryParse(_latestWebVersionCodeController.text);
    final shareVideoUrl = _shareAppYoutubeVideoUrlController.text.trim();

    if (shareVideoUrl.isNotEmpty &&
        !AppShareService.isValidYoutubeVideoUrl(shareVideoUrl)) {
      AppNotice.show(
        context,
        const SnackBar(
          content: Text('أدخل رابط فيديو صحيحًا من يوتيوب أو اترك الحقل فارغًا.'),
        ),
      );
      return;
    }

    if ([warningThreshold, redemptionRequired, recurringMistakeThreshold, minRecitationTime, studentAutoEndTimeout, speedViolationMaxCount, newBoardsCount, reviewBoardsCount, speedBaseGraceSeconds, speedSafeZonePercent, latestWebVersionCode].any((v) => v == null || v < 0)) {
      AppNotice.show(
        context,
        const SnackBar(content: Text('الرجاء التأكد من إدخال أرقام صحيحة أكبر من 0 في جميع الحقول')),
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final newSettings = context.read<AppConfigProvider>().settings.copyWith(
        screenGuides: _loaded!.screenGuides,
        appYoutubeChannelUrl: _loaded!.appYoutubeChannelUrl,
        rushedSessionsWarningThreshold: warningThreshold!,
        redemptionPerfectSessionsRequired: redemptionRequired!,
        recurringMistakeThreshold: recurringMistakeThreshold!,
        minRecitationTimePerBoard: minRecitationTime!,
        studentAutoEndSessionTimeoutPerBoard: studentAutoEndTimeout!,
        speedViolationMaxCount: speedViolationMaxCount!,
        speedBaseGraceSeconds: speedBaseGraceSeconds!,
        speedSafeZonePercent: speedSafeZonePercent!,
        newBoardsCountPerDay: newBoardsCount!,
        reviewBoardsCountPerDay: reviewBoardsCount!,
        feedbackFormUrl: _feedbackFormUrlController.text.trim(),
        agoraAppId: _agoraAppIdController.text.trim(),
        shareAppMessage: _shareAppMessageController.text.trim(),
        shareAppYoutubeVideoUrl: shareVideoUrl,
        latestWebVersionCode: latestWebVersionCode!,
      );
      
      await _firestoreService.updateGeneralSettings(newSettings);
      if (mounted) {
        context.read<AppConfigProvider>().updateSettings(newSettings);
      }
      
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(
            backgroundColor: AppPalette.of(context).success,
            content: const Text('تم حفظ الإعدادات العامة بنجاح'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(backgroundColor: AppPalette.of(context).danger, content: Text('خطأ في الحفظ: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Widget _buildTextField(TextEditingController controller, String label, String hint, IconData icon, {bool isNumber = true}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppPalette.of(context).accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            keyboardType: isNumber ? TextInputType.number : TextInputType.url,
            textDirection: isNumber ? null : TextDirection.ltr,
            decoration: InputDecoration(
              hintText: hint,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('إعدادات التطبيق'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(icon: Icon(Icons.timer), text: 'إعدادات الجلسات'),
              Tab(icon: Icon(Icons.menu_book), text: 'خطة الحفظ'),
              Tab(icon: Icon(Icons.rule), text: 'التقييم والجودة'),
            ],
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Expanded(
                    child: TabBarView(
                children: [
                  // Tab 1: Sessions
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card.outlined(
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildTextField(
                                _minRecitationTimeController,
                                'الحد الأدنى لوقت الوجه (ثواني)',
                                'الوقت المستغرق لتسميع الوجه الواحد، إذا كان أقل تعتبر الجلسة متعجلة مسلوقة.',
                                Icons.timer_outlined,
                              ),
                              _buildTextField(
                                _studentAutoEndTimeoutController,
                                'وقت إغلاق الطالب التلقائي للوجه (ثواني)',
                                'الوقت الأقصى قبل أن يظهر للطالب زر الإغلاق التلقائي في حال تعطل المساعد.',
                                Icons.timer_off_outlined,
                              ),
                              _buildTextField(
                                _speedViolationMaxCountController,
                                'الحد الأقصى لتجاوز السرعة',
                                'عدد المرات المسموح بها لتجاوز سرعة التلاوة قبل اتخاذ إجراء (تنبيه أو إيقاف).',
                                Icons.speed,
                              ),
                              _buildTextField(
                                _speedBaseGraceSecondsController,
                                'مرونة نظام السرعة (فترة السماح بالثواني)',
                                'فترة السماح التي يتجاهلها الرادار قبل إطلاق التنبيه (الافتراضي 2.5 ثانية). كلما زادت، أصبح التطبيق أكثر تسامحاً.',
                                Icons.hourglass_empty,
                              ),
                              _buildTextField(
                                _speedSafeZonePercentController,
                                'نسبة منطقة الأمان في بداية الصفحة (%)',
                                'النسبة المئوية من بداية الصفحة التي يتم فيها تجاهل سرعة السحب تماماً (الافتراضي 5%).',
                                Icons.security,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  
                  // Tab 2: Study Plan
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card.outlined(
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildTextField(
                                _newBoardsCountController,
                                'أوجه الحفظ الجديد (يومياً)',
                                'عدد الأوجه الجديدة المجدولة يومياً للطالب.',
                                Icons.note_add,
                              ),
                              _buildTextField(
                                _reviewBoardsCountController,
                                'أوجه المراجعة (يومياً)',
                                'عدد أوجه المراجعة المجدولة يومياً للطالب.',
                                Icons.history,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Tab 3: Evaluation & Quality
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card.outlined(
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildTextField(
                                _warningThresholdController,
                                'الحد الأقصى للمخالفات',
                                'متى يظهر شريط التحذير البرتقالي أعلى الشاشة الرئيسية للطالب؟ (عدد الجلسات المبتسرة)',
                                Icons.warning,
                              ),
                              _buildTextField(
                                _redemptionRequiredController,
                                'جلسات الكفارة المطلوبة',
                                'كم عدد الجلسات المثالية المطلوبة لمسح مخالفة واحدة من سجل الطالب؟',
                                Icons.star,
                              ),
                              _buildTextField(
                                _recurringMistakeThresholdController,
                                'عتبة الخطأ المتكرر',
                                'عدد مرات التكرار حتى يعتبر الخطأ "متكرر" أو شائع للطالب.',
                                Icons.repeat,
                              ),
                              const Divider(height: 32, thickness: 1),
                              Text(
                                'روابط التطبيق',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: palette.accent),
                              ),
                              const SizedBox(height: 16),
                                _buildTextField(
                                  _feedbackFormUrlController,
                                  'رابط نموذج ملاحظات جوجل (Google Form)',
                                  'أدخل الرابط ليظهر للمستخدمين عند إضافة ملاحظة بصورة.',
                                  Icons.link,
                                  isNumber: false,
                                ),
                                const Divider(height: 24),
                                Text(
                                  'رسالة مشاركة التطبيق',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: palette.accent,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'يُضاف رابط التطبيق تلقائيًا، ويظهر رابط الفيديو إذا أُدخل.',
                                  style: TextStyle(fontSize: 12),
                                ),
                                const SizedBox(height: 10),
                                TextFormField(
                                  controller: _shareAppMessageController,
                                  minLines: 3,
                                  maxLines: 5,
                                  maxLength: 500,
                                  decoration: InputDecoration(
                                    labelText: 'النص التعريفي والتسويقي',
                                    hintText:
                                        GeneralSettings.defaultShareAppMessage,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    alignLabelWithHint: true,
                                  ),
                                ),
                                _buildTextField(
                                  _shareAppYoutubeVideoUrlController,
                                  'رابط فيديو تعريفي على يوتيوب',
                                  'اختياري، مثل https://youtu.be/…',
                                  Icons.play_circle_outline,
                                  isNumber: false,
                                ),
                                _buildTextField(
                                  _latestWebVersionCodeController,
                                  'رقم إصدار الويب الحالي',
                                  'لإجبار المستخدمين على التحديث، قم بزيادة هذا الرقم.',
                                  Icons.update,
                                ),
                              const Divider(height: 32, thickness: 1),
                              Text(
                                'إعدادات الاتصال الصوتي',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: palette.accent),
                              ),
                              const SizedBox(height: 16),
                              _buildTextField(
                                _agoraAppIdController,
                                'مفتاح تطبيق Agora (App ID)',
                                'أدخل المفتاح لتفعيل الاتصال الصوتي الداخلي.',
                                Icons.vpn_key,
                                isNumber: false,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                ],
              ),
                  ),
                ],
              ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _isLoading || _loaded == null ? null : _saveSettings,
          icon: const Icon(Icons.save),
          label: const Text('حفظ'),
          backgroundColor: palette.accent,
          foregroundColor: palette.onAccent,
        ),
      ),
    );
  }
}
