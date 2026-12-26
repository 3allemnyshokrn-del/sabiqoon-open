import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'web_reload/web_reload.dart';
import '../services/firestore_service.dart';
import '../models/general_settings.dart';
import '../constants/app_info.dart';

class WebUpdateChecker extends StatelessWidget {
  final Widget child;

  const WebUpdateChecker({super.key, required this.child});

  void _forceUpdate() {
    reloadWebPage();
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) {
      return child;
    }

    return StreamBuilder<GeneralSettings>(
      stream: FirestoreService().generalSettingsStream(),
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data != null) {
          final latestVersion = snapshot.data!.latestWebVersionCode;
          if (latestVersion > AppInfo.webVersionCode) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: Stack(
                children: [
                  child,
                  Positioned.fill(
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.8),
                      child: Center(
                        child: Material(
                          color: Colors.transparent,
                          child: Container(
                            margin: const EdgeInsets.all(24),
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: AppPalette.of(context).card,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppPalette.of(context).accent, width: 1),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.system_update, size: 64, color: AppPalette.of(context).accent),
                                const SizedBox(height: 16),
                                Text('تحديث جديد! ✨', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppPalette.of(context).text)),
                                const SizedBox(height: 12),
                                Text(
                                  'تم إطلاق تحديث هام جداً لضمان عمل التطبيق بصورة صحيحة. يجب التحديث الآن.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 16, color: AppPalette.of(context).mutedText),
                                ),
                                const SizedBox(height: 24),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppPalette.of(context).accent,
                                    foregroundColor: AppPalette.of(context).onAccent,
                                    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                                  ),
                                  onPressed: _forceUpdate,
                                  child: const Text('حدث التطبيق بالضغط هنا', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }
        }
        return child;
      },
    );
  }
}
