import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart' as intl;
import '../../core/models/appeal.dart';
import '../../core/services/firestore_service.dart';
import '../../providers/auth_provider.dart';
import '../../core/ui/app_notice.dart';

class AdminAppealsScreen extends StatefulWidget {
  const AdminAppealsScreen({super.key});

  @override
  State<AdminAppealsScreen> createState() => _AdminAppealsScreenState();
}

class _AdminAppealsScreenState extends State<AdminAppealsScreen> {
  final _service = FirestoreService();
  late final _pending = _service.pendingAppealsStream();

  void _resolveAppeal(BuildContext context, Appeal appeal, bool approve) async {
    final authProvider = context.read<AuthProvider>();
    final adminUid = authProvider.user?.uid;
    if (adminUid == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(approve ? 'قبول الاستئناف' : 'رفض الاستئناف'),
        content: Text(approve
            ? 'هل أنت متأكد من قبول استئناف الطالب ${appeal.studentName}؟ سيتم رفع الإيقاف عنه وتصفير إنذاراته.'
            : 'هل أنت متأكد من رفض استئناف الطالب ${appeal.studentName}؟ سيظل الحساب موقوفاً.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: approve ? AppPalette.of(context).success : AppPalette.of(context).danger,
              foregroundColor: AppPalette.of(context).onAccent,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        final resolved = await _service.resolveAppeal(
          appealId: appeal.id,
          approve: approve,
          adminUid: adminUid,
        );
        if (!resolved) {
          if (context.mounted) {
            AppNotice.show(context,
              const SnackBar(content: Text('تم البت في هذا التظلم من قبل')),
            );
          }
          return;
        }
        if (context.mounted) {
          AppNotice.show(context,
            SnackBar(
              backgroundColor: approve ? AppPalette.of(context).success : AppPalette.of(context).mutedText,
              content: Text(approve ? 'تم قبول الاستئناف ورفع الإيقاف بنجاح' : 'تم رفض الاستئناف'),
            ),
          );
        }
      } catch (e) {
        debugPrint('Error resolving appeal: $e');
        if (context.mounted) {
          AppNotice.show(context,
            const SnackBar(content: Text('حدث خطأ أثناء معالجة الطلب')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة طلبات الاستئناف'),
      ),
      body: StreamBuilder<List<Appeal>>(
        stream: _pending,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('حدث خطأ: ${snapshot.error}'));
          }

          final appeals = snapshot.data ?? [];

          if (appeals.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle_outline, size: 64, color: palette.mutedText),
                  SizedBox(height: 16),
                  Text('لا توجد طلبات استئناف معلقة حالياً', style: TextStyle(fontSize: 18, color: palette.mutedText)),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: appeals.length,
            itemBuilder: (context, index) {
              final appeal = appeals[index];
              final dateFormatted = intl.DateFormat('yyyy/MM/dd HH:mm').format(appeal.createdAt);

              return Card.outlined(
                margin: const EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              appeal.studentName,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                            ),
                          ),
                          Text(
                            dateFormatted,
                            style: TextStyle(color: palette.mutedText, fontSize: 12),
                          ),
                        ],
                      ),
                      const Divider(),
                      Text(
                        'سبب الاستئناف والاعتذار:',
                        style: TextStyle(fontWeight: FontWeight.w600, color: palette.accent),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: palette.cardAlt,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: palette.border),
                        ),
                        child: Text(
                          appeal.reason.isEmpty ? 'لم يكتب سبباً' : appeal.reason,
                          style: const TextStyle(fontSize: 15, height: 1.4),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _resolveAppeal(context, appeal, false),
                            icon: Icon(Icons.close, color: palette.danger),
                            label: Text('رفض', style: TextStyle(color: palette.danger)),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: palette.danger),
                            ),
                          ),
                          const SizedBox(width: 16),
                          ElevatedButton.icon(
                            onPressed: () => _resolveAppeal(context, appeal, true),
                            icon: Icon(Icons.check, color: palette.onAccent),
                            label: const Text('قبول ورفع الإيقاف'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: palette.success,
                              foregroundColor: palette.onAccent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
