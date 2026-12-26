import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import '../../providers/session_provider.dart';
import 'session_status_screen.dart';
import '../../widgets/user_avatar.dart';
import '../../core/ui/app_notice.dart';

class SessionRequestScreen extends StatefulWidget {
  final int partNumber;

  const SessionRequestScreen({super.key, required this.partNumber});

  @override
  State<SessionRequestScreen> createState() => _SessionRequestScreenState();
}

class _SessionRequestScreenState extends State<SessionRequestScreen> {
  bool _isRequesting = false;
  String? _selectedAssistant;
  DateTime? _proposedDate;
  TimeOfDay? _proposedTime;
  final TextEditingController _messageController = TextEditingController();

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      return const Scaffold(body: Center(child: Text('يجب تسجيل الدخول')));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('طلب تسميع - الجزء ${widget.partNumber}'),
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(currentUser.uid)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('حدث خطأ: ${snapshot.error}'));
          }
          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(child: CircularProgressIndicator());
          }

          var userData = snapshot.data!.data() as Map<String, dynamic>;
          List<dynamic> rawAssistants = _parseStringList(userData['assistants']);
          final List<String> assistants = rawAssistants
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '1. اختر المساعد:',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                if (assistants.isEmpty)
                  const Center(
                    child: Text(
                      'لا يوجد مساعدون مضافون',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ...assistants.map((uid) => _AssistantTile(
                        assistantUid: uid,
                        isSelected: _selectedAssistant == uid,
                        onTap: () => setState(() => _selectedAssistant = uid),
                      )),

                const SizedBox(height: 24),
                const Text(
                  '2. اقترح موعداً مناسباً:',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _pickDate(context),
                        icon: const Icon(Icons.calendar_today),
                        label: Text(
                          _proposedDate != null
                              ? '${_proposedDate!.day}/${_proposedDate!.month}/${_proposedDate!.year}'
                              : 'اختر التاريخ',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _pickTime(context),
                        icon: const Icon(Icons.access_time),
                        label: Text(
                          _proposedTime != null
                              ? _proposedTime!.format(context)
                              : 'اختر الوقت',
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 24),
                const Text(
                  '3. رسالة (اختياري):',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _messageController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'أضف ملاحظة أو طلب خاص...',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                  textDirection: TextDirection.rtl,
                ),

                const SizedBox(height: 30),
                ElevatedButton.icon(
                  onPressed: (_selectedAssistant != null &&
                          _proposedDate != null &&
                          _proposedTime != null &&
                          !_isRequesting)
                      ? () => _requestSession(context, currentUser.uid)
                      : null,
                  icon: _isRequesting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_lesson),
                  label: Text(_isRequesting ? 'جاري الإرسال...' : 'إرسال الطلب'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.all(16),
                    minimumSize: const Size.fromHeight(50),
                  ),
                ),
                if (_proposedDate == null || _proposedTime == null)
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      '* يرجى اختيار التاريخ والوقت للمتابعة',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppPalette.of(context).warning, fontSize: 12),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickDate(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
    );
    if (picked != null) {
      setState(() => _proposedDate = picked);
    }
  }

  Future<void> _pickTime(BuildContext context) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (picked != null) {
      setState(() => _proposedTime = picked);
    }
  }

  Future<void> _requestSession(BuildContext context, String studentUid) async {
    if (_selectedAssistant == null || _proposedDate == null || _proposedTime == null) return;

    setState(() => _isRequesting = true);

    final proposedDateTime = DateTime(
      _proposedDate!.year,
      _proposedDate!.month,
      _proposedDate!.day,
      _proposedTime!.hour,
      _proposedTime!.minute,
    );

    final sessionProvider = context.read<SessionProvider>();

    try {
      final sessionId = await sessionProvider.requestSession(
        studentUid: studentUid,
        assistantUid: _selectedAssistant!,
        partId: widget.partNumber,
        proposedTime: proposedDateTime,
        message: _messageController.text.trim().isEmpty
            ? null
            : _messageController.text.trim(),
      );

      if (context.mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => SessionStatusScreen(
              sessionId: sessionId,
              partNumber: widget.partNumber,
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        AppNotice.show(context,
          SnackBar(content: Text('حدث خطأ: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRequesting = false);
      }
    }
  }

  static List<String> _parseStringList(dynamic data) {
    if (data == null) return [];
    if (data is List) return data.map((e) => e.toString()).toList();
    return [];
  }
}

class _AssistantTile extends StatelessWidget {
  final String assistantUid;
  final bool isSelected;
  final VoidCallback onTap;

  const _AssistantTile({
    required this.assistantUid,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('publicProfiles')
          .doc(assistantUid)
          .snapshots(),
      builder: (context, snapshot) {
        String displayName = 'جاري التحميل...';
        String subtitle = '';
        String? profilePictureUrl;
        String? gender;

        if (snapshot.hasData && snapshot.data!.exists) {
          var data = snapshot.data!.data() as Map<String, dynamic>;
          displayName = data['fullName'] ?? data['username'] ?? 'مساعد';
          subtitle = '@${data['username'] ?? ''}';
          profilePictureUrl = data['profilePictureUrl'];
          gender = data['gender'];
        }

        return Card(
          color: isSelected ? AppPalette.of(context).accent.withValues(alpha: 0.12) : null,
          child: ListTile(
            leading: UserAvatar(
              imageUrl: profilePictureUrl,
              gender: gender,
              radius: 20,
            ),
            title: Text(displayName),
            subtitle: subtitle.isNotEmpty ? Text(subtitle) : null,
            trailing: isSelected
                ? Icon(Icons.check_circle, color: AppPalette.of(context).accent)
                : null,
            onTap: onTap,
          ),
        );
      },
    );
  }
}
