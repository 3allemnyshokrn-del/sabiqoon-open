import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/ui/app_notice.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  Future<void> _openPolicyPage(BuildContext context, String path) async {
    final uri = Uri.https('sabiqoon.web.app', path);
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The in-app policy remains available when a browser cannot open.
    }
    if (context.mounted) {
      AppNotice.show(
        context,
        const SnackBar(content: Text('تعذر فتح الصفحة. حاول مرة أخرى.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('سياسة الخصوصية وشروط الاستخدام'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...[
              Text(
                'شروط الاستخدام',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppPalette.of(context).accent,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'مرحباً بك في تطبيق "سابقون" لحفظ وتدبر القرآن الكريم. باستخدامك لهذا التطبيق، فإنك توافق على الشروط التالية:\n\n'
                '1. التطبيق مخصص للأغراض التعليمية وحفظ القرآن الكريم.\n'
                '2. يمنع استخدام التطبيق لأي أغراض تخالف تعاليم الإسلام أو الآداب العامة.\n'
                '3. يحق للإدارة تعليق أو حذف أي حساب يخالف شروط الاستخدام أو يسيء استخدام ميزة التسميع التعاوني.\n'
                '4. أنت مسؤول عن صحة البيانات التي تدخلها في سيرتك القرآنية.',
                style: TextStyle(fontSize: 16, height: 1.5),
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 24),
              Text(
                'سياسة الخصوصية',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppPalette.of(context).accent,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'نحن نقدر خصوصيتك، وهذه هي الطريقة التي نتعامل بها مع بياناتك:\n\n'
                '1. البيانات: قد يعالج التطبيق بيانات الحساب والملف الشخصي وتقدم الحفظ والقراءة والخطط والتقييمات وطلبات وجلسات التسميع والمنافسات والإشعارات والتشخيص، بحسب الميزات التي تستخدمها.\n'
                '2. الخدمات والمشاركة: يستخدم التطبيق خدمات Firebase من Google للمصادقة وقاعدة البيانات والتخزين والإشعارات وبعض أدوات التشخيص. وقد تظهر بيانات الجلسات والمنافسات للمشاركين الآخرين عند استخدام هذه الميزات.\n'
                '3. الصوت والموقع: تتبع القراءة بالصوت يستخدم خدمة التعرف المتاحة على الجهاز أو المتصفح. وقد يطلب التطبيق الموقع التقريبي لجدولة محلية؛ راجع سياسة الخصوصية لمعرفة حدود هذه الميزات.\n'
                '4. طلب حذف الحساب: يمكنك إرسال طلب من شاشة الملف الشخصي، أو عبر صفحة حذف الحساب على الموقع. يتطلب الطلب التحقق من ملكية الحساب؛ ويستهدف الدعم إتمام حذف البيانات المرتبطة خلال 30 يوماً من التحقق. رسالة الاستلام لا تعني اكتمال الحذف؛ راجع صفحة حذف الحساب للتفاصيل والتواصل مع الدعم.',
                style: TextStyle(fontSize: 16, height: 1.5),
              ),
            ],
            const SizedBox(height: 16),
            TextButton(
              onPressed: () => _openPolicyPage(context, '/privacy/'),
              child: const Text('سياسة الخصوصية على الموقع'),
            ),
            TextButton(
              onPressed: () => _openPolicyPage(context, '/account-deletion/'),
              child: const Text('تفاصيل طلب حذف الحساب'),
            ),
          ],
        ),
      ),
    );
  }
}
