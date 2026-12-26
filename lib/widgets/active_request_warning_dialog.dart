import 'package:flutter/material.dart';
import '../core/theme/app_palette.dart';
import '../core/theme/app_themed.dart';
import '../../providers/session_provider.dart';
import '../core/ui/app_notice.dart';

Future<bool> showActiveRequestWarning(
  BuildContext context,
  SessionProvider sessionProv,
  String token, {
  required String actingUid,
}) async {
  bool isCancelling = false;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AppThemed(child: StatefulBuilder(
      builder: (context, setModalState) => AlertDialog(
        backgroundColor: AppPalette.of(context).card,
        title: Row(
          children: [
            Icon(Icons.info_outline, color: AppPalette.of(context).warning, size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                '⚠️ لديك طلب نشط',
                style: TextStyle(color: AppPalette.of(context).text, fontSize: 18, fontFamily: 'Cairo', fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          'لا يمكن إنشاء طلب جديد أثناء وجود طلب تسميع نشط. يمكنك إلغاء الطلب الحالي لبدء طلب جديد.',
          style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo', fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: isCancelling ? null : () => Navigator.pop(ctx, false),
            child: Text('إلغاء', style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo')),
          ),
          ElevatedButton.icon(
            icon: isCancelling
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppPalette.of(context).onAccent),
                  )
                : Icon(Icons.cancel_outlined, color: AppPalette.of(context).onAccent),
            label: Text(
              isCancelling ? 'جاري الإلغاء...' : 'إلغاء الطلب الحالي وفتح طلب جديد',
              style: TextStyle(color: AppPalette.of(context).onAccent, fontFamily: 'Cairo'),
            ),
            style: ElevatedButton.styleFrom(
            backgroundColor: AppPalette.of(context).danger,
            disabledBackgroundColor: AppPalette.of(context).danger,
          ),
            onPressed: isCancelling
                ? null
                : () async {
                    setModalState(() => isCancelling = true);
                    try {
                      await sessionProv.cancelActiveRecitationRequest(
                        token,
                        actingUid: actingUid,
                      );
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (e) {
                      if (ctx.mounted) {
                        setModalState(() => isCancelling = false);
                        AppNotice.showGlobal(
                          SnackBar(content: Text('خطأ في إلغاء الطلب: $e')),
                        );
                      }
                    }
                  },
          ),
        ],
      ),
    )),
  );
  return result ?? false;
}
