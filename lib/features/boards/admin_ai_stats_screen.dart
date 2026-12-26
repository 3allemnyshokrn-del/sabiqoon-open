import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class AdminAiStatsScreen extends StatelessWidget {
  const AdminAiStatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('عداد نجاح توليد الأسئلة'),
        centerTitle: true,
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('settings').doc('ai_stats').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return const Center(child: Text('حدث خطأ أثناء جلب البيانات.'));
          }

          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(child: Text('لا توجد إحصائيات حتى الآن. قم بتوليد أسئلة أولاً.'));
          }

          final data = snapshot.data!.data() as Map<String, dynamic>;
          
          final int total = data['total'] ?? 0;
          final lastUsed = data['last_used'];
          
          // Filter out 'total' and 'last_used' to get only model names
          final Map<String, int> modelStats = {};
          data.forEach((key, value) {
            if (key != 'total' && key != 'last_used') {
              modelStats[key] = (value as num).toInt();
            }
          });

          // Sort by highest success count
          final sortedModels = modelStats.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card.outlined(
                color: palette.accent.withValues(alpha: .12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Text(
                        'إجمالي عمليات التوليد الناجحة',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: palette.accent,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '$total',
                        style: const TextStyle(
                          fontSize: 36,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (lastUsed is Timestamp)
                Text(
                  'آخر عملية مسجلة: ${lastUsed.toDate().toLocal().toIso8601String().substring(0, 16).replaceFirst('T', ' ')}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.mutedText, fontSize: 12),
                ),
              const SizedBox(height: 12),
              Card.outlined(
                color: palette.cardAlt,
                child: const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'هذا عدّاد تاريخي لعمليات التوليد الناجحة حسب النموذج فقط؛ لا يسجل الإخفاقات أو زمن الاستجابة. استخدم «مراقبة بوابة الذكاء الاصطناعي» للتنبيهات التشغيلية والعينة الحديثة.',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'تفاصيل النماذج المستخدمة:',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: WidgetStateProperty.resolveWith(
                    (states) => palette.cardAlt,
                  ),
                  columns: const [
                    DataColumn(
                      label: Text(
                        'اسم النموذج',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    DataColumn(
                      label: Text(
                        'عدد المرات',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      numeric: true,
                    ),
                  ],
                  rows: sortedModels.map((entry) {
                    return DataRow(
                      cells: [
                        DataCell(Text(entry.key)),
                        DataCell(Text('${entry.value}')),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
