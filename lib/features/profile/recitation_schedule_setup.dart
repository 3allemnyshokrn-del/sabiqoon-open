import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../../core/ui/app_notice.dart';

class RecitationScheduleSetupScreen extends StatefulWidget {
  const RecitationScheduleSetupScreen({super.key});

  @override
  State<RecitationScheduleSetupScreen> createState() => _RecitationScheduleSetupScreenState();
}

class _RecitationScheduleSetupScreenState extends State<RecitationScheduleSetupScreen> {
  bool _isLoading = false;
  
  final List<String> _days = [
    'sunday',
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday'
  ];
  
  final Map<String, String> _dayNames = {
    'sunday': 'الأحد',
    'monday': 'الإثنين',
    'tuesday': 'الثلاثاء',
    'wednesday': 'الأربعاء',
    'thursday': 'الخميس',
    'friday': 'الجمعة',
    'saturday': 'السبت',
  };

  late Map<String, Map<String, dynamic>> _schedule;

  @override
  void initState() {
    super.initState();
    final user = context.read<app_auth.AuthProvider>().user;
    
    // Initialize schedule from user data or defaults
    _schedule = {};
    for (var day in _days) {
      if (user != null && user.recitationSchedule.containsKey(day)) {
        final dayData = user.recitationSchedule[day];
        _schedule[day] = {
          'available': dayData['available'] ?? false,
          'from': dayData['from'] ?? '17:00',
          'to': dayData['to'] ?? '19:00',
        };
      } else {
        _schedule[day] = {
          'available': false,
          'from': '17:00',
          'to': '19:00',
        };
      }
    }
  }

  Future<void> _selectTime(BuildContext context, String day, String field) async {
    final currentTimeStr = _schedule[day]?[field] as String;
    final parts = currentTimeStr.split(':');
    final initialTime = TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));

    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: initialTime,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
        );
      },
    );

    if (picked != null) {
      // Round to nearest 15 minutes if desired, but for now just take the picked time
      final hour = picked.hour.toString().padLeft(2, '0');
      final minute = picked.minute.toString().padLeft(2, '0');
      setState(() {
        _schedule[day]?[field] = "$hour:$minute";
      });
    }
  }

  Future<void> _saveSchedule() async {
    setState(() => _isLoading = true);
    try {
      final authProvider = context.read<app_auth.AuthProvider>();
      await authProvider.updateRecitationSchedule(_schedule);
      
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text('تم حفظ مواعيد التسميع بنجاح')),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(content: Text('حدث خطأ أثناء الحفظ: \${e.toString()}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  String _formatTime(String timeStr) {
    final parts = timeStr.split(':');
    final hour = int.parse(parts[0]);
    final minute = parts[1];
    final period = hour >= 12 ? 'م' : 'ص';
    final hour12 = hour > 12 ? hour - 12 : (hour == 0 ? 12 : hour);
    return "$hour12:$minute $period";
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('مواعيد التسميع'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  color: palette.accent.withValues(alpha: 0.12),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, color: palette.accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'حدد الأيام والأوقات التي تكون فيها متاحاً للتسميع. سيتم عرض هذه الأوقات للمساعدين.',
                          style: TextStyle(color: palette.accent, fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: _days.length,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemBuilder: (context, index) {
                      final day = _days[index];
                      final isAvailable = _schedule[day]?['available'] as bool;
                      
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        elevation: 1,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        child: Column(
                          children: [
                            CheckboxListTile(
                              title: Text((_dayNames[day] ?? ''), style: const TextStyle(fontWeight: FontWeight.bold)),
                              value: isAvailable,
                              activeColor: palette.accent,
                              onChanged: (val) {
                                setState(() {
                                  _schedule[day]?['available'] = val ?? false;
                                });
                              },
                            ),
                            if (isAvailable)
                              Padding(
                                padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: _buildTimeSelector(
                                        label: 'من',
                                        timeStr: _schedule[day]?['from'] as String,
                                        onTap: () => _selectTime(context, day, 'from'),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: _buildTimeSelector(
                                        label: 'إلى',
                                        timeStr: _schedule[day]?['to'] as String,
                                        onTap: () => _selectTime(context, day, 'to'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: ElevatedButton(
                    onPressed: _saveSchedule,
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 50),
                      backgroundColor: palette.accent,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text('حفظ المواعيد', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: palette.onAccent)),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
    );
  }

  Widget _buildTimeSelector({required String label, required String timeStr, required VoidCallback onTap}) {
    final palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: palette.border),
          borderRadius: BorderRadius.circular(8),
          color: palette.accent.withValues(alpha: 0.12),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(color: palette.text, fontSize: 13)),
            Text(
              _formatTime(timeStr),
              style: TextStyle(fontWeight: FontWeight.bold, color: palette.accent, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}
