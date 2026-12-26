import '../../core/theme/app_palette.dart';
import '../../widgets/mastery_row.dart';
import 'package:flutter/material.dart';
import '../../core/models/models.dart';
import '../../core/services/firestore_service.dart';
import '../boards/part_details_screen.dart';
import '../../widgets/trophy_wall_dialog.dart';

class StudentPartsScreen extends StatefulWidget {
  final String studentUid;
  final String studentName;
  final Stream<Map<int, PartInfo>> Function(String studentUid)?
  statusStreamFactory;

  const StudentPartsScreen({
    super.key,
    required this.studentUid,
    required this.studentName,
    this.statusStreamFactory,
  });

  @override
  State<StudentPartsScreen> createState() => _StudentPartsScreenState();
}

class _StudentPartsScreenState extends State<StudentPartsScreen> {
  late final Stream<Map<int, PartInfo>> _statusStream;

  @override
  void initState() {
    super.initState();
    _statusStream =
        (widget.statusStreamFactory ??
        (uid) => FirestoreService().studentPartsStatusStream(uid))(
          widget.studentUid,
        );
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
        builder: (context) {
          final p = AppPalette.of(context);
          return Scaffold(
            appBar: AppBar(
              title: Text('أجزاء الطالب: ${widget.studentName}'),
              backgroundColor: p.background,
              foregroundColor: p.text,
              actions: [
                IconButton(
                  icon: Icon(Icons.emoji_events, color: p.yellow),
                  tooltip: 'جدارية الأوسمة',
                  onPressed: () {
                    showTrophyWall(
                      context,
                      widget.studentUid,
                      widget.studentName,
                    );
                  },
                ),
              ],
            ),
            body: StreamBuilder<Map<int, PartInfo>>(
              stream: _statusStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return const Center(
                    child: Text("حدث خطأ أثناء تحميل البيانات"),
                  );
                }

                final partsData = snapshot.data ?? {};

                return ListView.builder(
                  itemCount: 30,
                  itemBuilder: (context, index) {
                    final int partNumber = index + 1;
                    final partInfo =
                        partsData[partNumber] ??
                        PartInfo(
                          partId: partNumber,
                          status: PartStatus.notReady,
                          boardCount: 0,
                        );

                    return MasteryRow(
                      part: partInfo,
                      onTap: partInfo.status == PartStatus.notReady
                          ? null
                          : () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => PartDetailsScreen(
                                    partNumber: partNumber,
                                    studentUid: widget.studentUid,
                                    studentName: widget.studentName,
                                  ),
                                ),
                              );
                            },
                    );
                  },
                );
              },
            ),
          );
        },
    );
  }
}
