import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import '../../../providers/session_provider.dart';
import '../../../core/ui/app_notice.dart';

class SessionBanner extends StatelessWidget {
  final bool isStudentView;

  const SessionBanner({super.key, this.isStudentView = true});

  @override
  Widget build(BuildContext context) {
    final sessionProvider = context.watch<SessionProvider>();

    if (!sessionProvider.isInLiveSession) {
      return const SizedBox.shrink();
    }

    final palette = Theme.of(context).extension<AppPalette>();
    final reader = palette == null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: sessionProvider.isEditMode
          ? (reader ? Colors.orange.shade700 : palette.warning.withValues(alpha: 0.12))
          : (reader ? Colors.green.shade700 : palette.success.withValues(alpha: 0.12)),
      child: Row(
        children: [
          Icon(
            sessionProvider.isEditMode ? Icons.edit : Icons.visibility,
            color: (reader ? Colors.white : palette.text),
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              sessionProvider.isEditMode
                  ? 'وضع التعديل - جلسة تسميع نشطة'
                  : 'وضع القراءة فقط - جلسة تسميع نشطة',
              style: TextStyle(
                color: (reader ? Colors.white : palette.text),
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
          if (sessionProvider.isEditMode)
            ElevatedButton(
              onPressed: () async {
                final currentSession = sessionProvider.activeSession;
                if (currentSession != null) {
                  await sessionProvider.endSession(sessionId: currentSession.id);
                  if (context.mounted) {
                    AppNotice.show(context,
                      const SnackBar(content: Text('تم إنهاء الجلسة')),
                    );
                  }
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: (reader ? Colors.white : palette.warning),
                foregroundColor: (reader ? Colors.orange : palette.onAccent),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
              ),
              child: const Text('إنهاء'),
            ),
          if (!isStudentView && !sessionProvider.isEditMode)
            ElevatedButton(
              onPressed: () {
                final sessionId = sessionProvider.activeSession?.id;
                if (sessionId != null) {
                  sessionProvider.acceptSession(sessionId);
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: (reader ? Colors.white : palette.success),
                foregroundColor: (reader ? Colors.green : palette.onAccent),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
              ),
              child: const Text('بدء التسميع'),
            ),
        ],
      ),
    );
  }
}
