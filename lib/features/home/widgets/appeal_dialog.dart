import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import '../../../core/models/appeal.dart';
import '../../../core/services/firestore_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../core/ui/app_notice.dart';

class AppealDialog extends StatefulWidget {
  const AppealDialog({super.key});

  @override
  State<AppealDialog> createState() => _AppealDialogState();
}

class _AppealDialogState extends State<AppealDialog> {
  final TextEditingController _reasonController = TextEditingController();
  final FirestoreService _firestoreService = FirestoreService();
  bool _isLoading = true;
  bool _isSubmitting = false;
  Appeal? _pendingAppeal;

  @override
  void initState() {
    super.initState();
    _checkPendingAppeal();
  }

  Future<void> _checkPendingAppeal() async {
    final user = context.read<AuthProvider>().user;
    try {
      if (user != null) {
        _pendingAppeal = await _firestoreService.getPendingAppealForUser(user.uid);
      }
    } on FirebaseException catch (error) {
      debugPrint('Error checking pending appeal: ${error.code}');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _submitAppeal() async {
    if (_reasonController.text.trim().isEmpty) return;

    setState(() {
      _isSubmitting = true;
    });

    final user = context.read<AuthProvider>().user;
    if (user != null) {
      try {
        final appeal = Appeal(
          id: '',
          studentUid: user.uid,
          studentName: user.fullName,
          reason: _reasonController.text.trim(),
          status: 'pending',
          createdAt: DateTime.now(),
        );
        final pending = await _firestoreService.submitAppeal(appeal);
        if (mounted) {
          setState(() {
            _pendingAppeal = pending;
            _isSubmitting = false;
          });
        }
      } catch (e) {
        debugPrint('Error submitting appeal: $e');
        if (mounted) {
          setState(() {
            _isSubmitting = false;
          });
          AppNotice.show(context,
            const SnackBar(content: Text('حدث خطأ أثناء إرسال الطلب')),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const AlertDialog(
        content: SizedBox(
          height: 100,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    if (_pendingAppeal != null) {
      return AlertDialog(
        title: const Text('طلب الاستئناف'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.access_time_filled, size: 64, color: AppPalette.of(context).warning),
            const SizedBox(height: 16),
            const Text(
              'لقد قمت بتقديم طلب استئناف مسبقاً، وهو الآن قيد المراجعة من قبل الإدارة.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppPalette.of(context).cardAlt,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'رسالتك: "${_pendingAppeal!.reason}"',
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('حسناً'),
          ),
        ],
      );
    }

    return AlertDialog(
      title: const Text('عذراً، حسابك مقيد'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'تم إيقاف خدمة طلبات التسميع مؤقتاً لتكرار غيابك أو تخلفك عن الجلسات المحجوزة بعد موافقة المساعد.',
              style: TextStyle(color: AppPalette.of(context).danger, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            const Text('يمكنك تقديم طلب استئناف لرفع التقييد:'),
            const SizedBox(height: 8),
            TextField(
              controller: _reasonController,
              maxLength: 1000,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: 'اكتب سبب تغيبك أو اعتذارك هنا...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _isSubmitting ? null : _submitAppeal,
          child: _isSubmitting
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('إرسال الطلب'),
        ),
      ],
    );
  }
}
