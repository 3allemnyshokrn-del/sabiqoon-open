import 'package:flutter/material.dart';
import '../../core/theme/app_themed.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/models/general_settings.dart';

String qualityMessage(int requiredSessions) {
  final improvement = switch (requiredSessions) {
    1 => 'وكل جلسة متقنة تحسّن سجلك',
    2 => 'وكل جلستين متقنتين تحسّنان سجلك',
    <= 10 => 'وكل $requiredSessions جلسات متقنة تحسّن سجلك',
    _ => 'وكل $requiredSessions جلسة متقنة تحسّن سجلك',
  };
  return 'لاحظنا أن بعض جلساتك كانت أسرع من المعتاد. خذ وقتك في التسميع، $improvement.';
}

Future<void> checkQualityNotice({
  required String uid,
  required int count,
  required int threshold,
  required Future<bool> Function() acknowledge,
  Future<SharedPreferences> Function() preferences =
      SharedPreferences.getInstance,
}) async {
  final key = 'rushedSessionsAcknowledged.$uid';
  final SharedPreferences prefs;
  final int last;
  try {
    prefs = await preferences();
    last = prefs.getInt(key) ?? 0;
    if (count < last) await prefs.setInt(key, count);
  } catch (_) {
    return;
  }
  if (count <= threshold || count <= last || !await acknowledge()) return;
  try {
    await prefs.setInt(key, count);
  } catch (_) {
    // A local reminder must never prevent a recitation request.
  }
}

Future<void> showQualityNotice(
  BuildContext context,
  String uid,
  int count,
  GeneralSettings settings,
) => checkQualityNotice(
  uid: uid,
  count: count,
  threshold: settings.rushedSessionsWarningThreshold,
  acknowledge: () async {
    if (!context.mounted) return false;
    // Closing it with Back or a tap outside also counts as read, so the
    // reminder never holds up the request.
    await showDialog<void>(
      context: context,
      builder: (ctx) => AppThemed(child: AlertDialog(
        title: const Text('جودة التسميع'),
        content: Text(
          qualityMessage(settings.redemptionPerfectSessionsRequired),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('فهمت'),
          ),
        ],
      )),
    );
    return true;
  },
);
