import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../boards/part_details_screen.dart';

class StudentMonitoringScreen extends StatelessWidget {
  final String studentUid;
  final String studentName;

  const StudentMonitoringScreen({
    super.key,
    required this.studentUid,
    required this.studentName,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("متابعة: $studentName"),
      ),
      body: ListView.builder(
        itemCount: 30, // الـ 30 جزءاً
        itemBuilder: (context, index) {
          int partNumber = index + 1;
          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: AppPalette.of(context).track,
              foregroundColor: AppPalette.of(context).text,
                child: Text("$partNumber"),
              ),
              title: Text("الجزء $partNumber"),
              subtitle: const Text("اضغط لمتابعة الصفحات وتصحيح التسميع"),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    settings: const RouteSettings(name: '/part_details'),
                    builder: (context) => PartDetailsScreen(
                      partNumber: partNumber,
                      studentUid: studentUid,
                      studentName: studentName,
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
