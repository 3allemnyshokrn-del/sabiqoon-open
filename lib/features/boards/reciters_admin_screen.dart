import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../../core/models/reciter.dart';
import '../../core/services/reciter_service.dart';

class RecitersAdminScreen extends StatefulWidget {
  const RecitersAdminScreen({super.key});

  @override
  State<RecitersAdminScreen> createState() => _RecitersAdminScreenState();
}

class _RecitersAdminScreenState extends State<RecitersAdminScreen> {
  final ReciterService _reciterService = ReciterService();

  void _showReciterDialog([Reciter? reciter]) {
    final nameCtrl = TextEditingController(text: reciter?.name);
    final typeCtrl = TextEditingController(text: reciter?.type);
    final baseUrlCtrl = TextEditingController(text: reciter?.baseUrl);
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(reciter == null ? 'إضافة قارئ جديد' : 'تعديل بيانات القارئ'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم القارئ'),
                  validator: (val) => val == null || val.isEmpty ? 'مطلوب' : null,
                ),
                TextFormField(
                  controller: typeCtrl,
                  decoration: const InputDecoration(labelText: 'نوع التلاوة (مثال: مصحف معلم)'),
                  validator: (val) => val == null || val.isEmpty ? 'مطلوب' : null,
                ),
                TextFormField(
                  controller: baseUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'رابط المجلد الأساسي',
                    hintText: 'مثال: https://archive.org/download/husary/',
                  ),
                  textDirection: TextDirection.ltr,
                  validator: (val) {
                    if (val == null || val.isEmpty) return 'مطلوب';
                    if (!val.startsWith('http')) return 'رابط غير صحيح';
                    if (!val.endsWith('/')) return 'الرابط يجب أن ينتهي بـ /';
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (formKey.currentState!.validate()) {
                String cleanBaseUrl = baseUrlCtrl.text.trim();
                if (cleanBaseUrl.contains('archive.org/details/')) {
                  cleanBaseUrl = cleanBaseUrl.replaceAll('archive.org/details/', 'archive.org/download/');
                }
                if (!cleanBaseUrl.endsWith('/')) {
                  cleanBaseUrl = '$cleanBaseUrl/';
                }

                final newReciter = Reciter(
                  id: reciter?.id ?? '',
                  name: nameCtrl.text.trim(),
                  type: typeCtrl.text.trim(),
                  baseUrl: cleanBaseUrl,
                );

                if (reciter == null) {
                  await _reciterService.addReciter(newReciter);
                } else {
                  await _reciterService.updateReciter(newReciter);
                }

                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  void _deleteReciter(Reciter reciter) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: Text('هل أنت متأكد من حذف القارئ ${reciter.name}؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(context).danger),
            onPressed: () async {
              await _reciterService.deleteReciter(reciter.id);
              if (context.mounted) Navigator.pop(context);
            },
            child: Text('حذف', style: TextStyle(color: AppPalette.of(context).onAccent)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة القراء'),
      ),
      body: StreamBuilder<List<Reciter>>(
        stream: _reciterService.recitersStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('حدث خطأ: ${snapshot.error}'));
          }

          final reciters = snapshot.data ?? [];

          if (reciters.isEmpty) {
            return const Center(
              child: Text('لا يوجد قراء مضافون حالياً.\nأضف قارئك الأول!'),
            );
          }

          return ListView.builder(
            itemCount: reciters.length,
            itemBuilder: (context, index) {
              final reciter = reciters[index];
              return Card.outlined(
                margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: palette.accent.withValues(alpha: .12),
                    child: Icon(Icons.person, color: palette.accent),
                  ),
                  title: Text(reciter.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(reciter.type),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(Icons.edit, color: palette.info),
                        onPressed: () => _showReciterDialog(reciter),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete, color: palette.danger),
                        onPressed: () => _deleteReciter(reciter),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showReciterDialog(),
        backgroundColor: palette.accent,
        foregroundColor: palette.onAccent,
        child: const Icon(Icons.add),
      ),
    );
  }
}
