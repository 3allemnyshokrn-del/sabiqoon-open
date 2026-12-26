import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/models/feedback_model.dart';
import '../../../core/services/feedback_service.dart';
import '../../core/ui/app_notice.dart';

class AdminFeedbacksScreen extends StatefulWidget {
  const AdminFeedbacksScreen({super.key});

  @override
  State<AdminFeedbacksScreen> createState() => _AdminFeedbacksScreenState();
}

class _AdminFeedbacksScreenState extends State<AdminFeedbacksScreen> {
  final FeedbackService _feedbackService = FeedbackService();

  Future<void> _deleteFeedback(FeedbackModel feedback) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: const Text('هل أنت متأكد من حذف هذه المشاركة؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(context).danger),
            onPressed: () => Navigator.pop(context, true),
            child: Text('حذف', style: TextStyle(color: AppPalette.of(context).onAccent)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _feedbackService.deleteFeedback(feedback.id, feedback.imageUrl);
        if (mounted) {
          AppNotice.show(context,
            const SnackBar(content: Text('تم حذف المشاركة بنجاح')),
          );
        }
      } catch (e) {
        if (mounted) {
          AppNotice.show(context,
            SnackBar(content: Text('حدث خطأ أثناء الحذف: $e')),
          );
        }
      }
    }
  }

  void _openImage(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('صندوق المقترحات والملاحظات'),
      ),
      body: StreamBuilder<List<FeedbackModel>>(
        stream: _feedbackService.feedbacksStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(child: Text('حدث خطأ: ${snapshot.error}'));
          }

          final feedbacks = snapshot.data ?? [];

          if (feedbacks.isEmpty) {
            return const Center(child: Text('لا توجد أي ملاحظات أو مقترحات حالياً.'));
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: feedbacks.length,
            itemBuilder: (context, index) {
              final feedback = feedbacks[index];
              return Card.outlined(
                margin: const EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'من: ${feedback.username}',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          Text(
                            '${feedback.createdAt.day}/${feedback.createdAt.month}/${feedback.createdAt.year}',
                            style: TextStyle(color: palette.mutedText, fontSize: 12),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        feedback.text,
                        style: const TextStyle(fontSize: 15, height: 1.5),
                      ),
                      if (feedback.imageUrl != null && feedback.imageUrl!.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        GestureDetector(
                          onTap: () => _openImage(feedback.imageUrl!),
                          child: Container(
                            height: 150,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: palette.cardAlt,
                              borderRadius: BorderRadius.circular(8),
                              image: DecorationImage(
                                image: NetworkImage(feedback.imageUrl!),
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'اضغط على الصورة لعرضها بحجمها الكامل',
                          style: TextStyle(fontSize: 11, color: palette.info),
                        ),
                      ],
                      const Divider(height: 30),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () => _deleteFeedback(feedback),
                          icon: Icon(Icons.check_circle_outline, color: palette.success),
                          label: Text('تم الانتهاء / حذف', style: TextStyle(color: palette.success)),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: palette.success),
                          ),
                        ),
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
