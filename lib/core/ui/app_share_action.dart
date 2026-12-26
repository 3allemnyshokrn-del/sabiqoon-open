import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/app_config_provider.dart';
import '../services/app_share_service.dart';
import 'app_notice.dart';

class AppShareAction {
  AppShareAction._();

  static bool _isSharing = false;

  static Future<void> share(BuildContext context) async {
    if (_isSharing) return;
    _isSharing = true;

    try {
      final settings = context.read<AppConfigProvider>().settings;
      await AppShareService.share(
        context: context,
        message: settings.shareAppMessage,
        youtubeVideoUrl: settings.shareAppYoutubeVideoUrl,
      );
    } catch (_) {
      if (context.mounted) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('تعذر فتح مشاركة التطبيق. حاول مرة أخرى.'),
          ),
        );
      }
    } finally {
      _isSharing = false;
    }
  }
}

class AppShareIconButton extends StatelessWidget {
  const AppShareIconButton({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'مشاركة التطبيق',
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      padding: EdgeInsets.zero,
      icon: Icon(Icons.ios_share, color: color ?? Colors.tealAccent, size: 21),
      onPressed: () => unawaited(AppShareAction.share(context)),
    );
  }
}
