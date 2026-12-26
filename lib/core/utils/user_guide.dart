import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../ui/app_notice.dart';

const userGuideUrl = 'https://www.youtube.com/playlist?list=PLRqYSaFrd6c8';
const userGuideLabel = 'دليل المستخدم';

Future<void> openUserGuide(BuildContext context) async {
  try {
    if (await launchUrl(
      Uri.parse(userGuideUrl),
      mode: LaunchMode.externalApplication,
    )) {
      return;
    }
  } catch (_) {
    // Some platforms throw instead of reporting a failed launch.
  }
  if (context.mounted) {
    AppNotice.show(
      context,
      const SnackBar(content: Text('تعذر فتح دليل المستخدم')),
    );
  }
}
