import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../../core/services/firestore_service.dart';
import '../../core/ui/app_notice.dart';

bool appointmentEntryAllowed(Map<String, dynamic> data, DateTime now) =>
    data['status'] == 'scheduled_accepted' &&
    data['scheduledAt'] is Timestamp &&
    !recitationUnavailable(data, now) &&
    earlyAppointmentTime(data, now) == null;

class AppointmentScreen extends StatefulWidget {
  const AppointmentScreen({
    super.key,
    required this.requestId,
    required this.studentUid,
    required this.assistantUid,
    required this.isStudent,
    required this.onEnter,
  });

  final String requestId;
  final String studentUid;
  final String assistantUid;
  final bool isStudent;
  final Future<void> Function(BuildContext) onEnter;

  @override
  State<AppointmentScreen> createState() => _AppointmentScreenState();
}

class _AppointmentScreenState extends State<AppointmentScreen> {
  late final _request = FirebaseFirestore.instance
      .collection('recitationRequests')
      .doc(widget.requestId)
      .snapshots();
  late final Timer _timer;
  bool _busy = false;
  bool _timedOut = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => setState(() => _timedOut = true),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _change(
    String action,
    Timestamp original, [
    Timestamp? at,
  ]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (action == 'propose') {
        final now = DateTime.now();
        final date = await showDatePicker(
          context: context,
          firstDate: now,
          lastDate: now.add(const Duration(days: 365)),
        );
        if (!mounted || date == null) return;
        final time = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.now(),
        );
        if (!mounted || time == null) return;
        at = Timestamp.fromDate(
          DateTime(date.year, date.month, date.day, time.hour, time.minute),
        );
        if (!at.toDate().isAfter(DateTime.now())) {
          AppNotice.showGlobal(
            const SnackBar(content: Text('اختر موعداً في المستقبل')),
          );
          return;
        }
      }
      await FirebaseFunctions.instance.httpsCallable('changeAppointment').call({
        'requestId': widget.requestId,
        'action': action,
        'original': original.millisecondsSinceEpoch,
        'at': at?.millisecondsSinceEpoch,
      });
    } catch (_) {
      if (mounted) {
        AppNotice.showGlobal(
          const SnackBar(content: Text('تعذر تعديل الموعد')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _label(Timestamp timestamp) {
    final date = timestamp.toDate();
    return '${date.day}/${date.month}/${date.year}  ${TimeOfDay.fromDateTime(date).format(context)}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('موعد التسميع')),
    body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _request,
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        final now = DateTime.now();
        if (!snapshot.hasData && !snapshot.hasError && !_timedOut) {
          return const Center(child: Text('جارٍ التحقق من الموعد…'));
        }
        if (snapshot.hasError ||
            data == null ||
            data['studentUid'] != widget.studentUid ||
            data['claimedBy'] != widget.assistantUid ||
            (data['status'] != 'scheduled_accepted' &&
                (widget.isStudent || data['status'] != 'claimed')) ||
            data['scheduledAt'] is! Timestamp ||
            recitationUnavailable(data, now)) {
          return const Center(child: Text('هذا الموعد لم يعد متاحاً'));
        }
        final scheduled = data['scheduledAt'] as Timestamp;
        final proposal = data['assistantProposedTime'];
        final started = data['status'] == 'claimed';
        final enabled = started || appointmentEntryAllowed(data, now);
        return Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('موعد مؤكد: ${_label(scheduled)}'),
                if (!enabled) const Text('يتاح الدخول قبل الموعد بخمس دقائق'),
                FilledButton(
                  onPressed: !enabled || _busy
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          try {
                            await widget.onEnter(context);
                          } finally {
                            if (mounted) setState(() => _busy = false);
                          }
                        },
                  child: const Text('دخول الغرفة'),
                ),
                if (proposal is Timestamp &&
                    proposal.toDate().isAfter(now)) ...[
                  Text('الموعد المقترح: ${_label(proposal)}'),
                  if (widget.isStudent)
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => _change('accept', scheduled, proposal),
                      child: const Text('قبول الموعد الجديد'),
                    ),
                ],
                if (!widget.isStudent && !started) ...[
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _change('propose', scheduled),
                    child: const Text('اقتراح موعد آخر'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _change('cancel', scheduled),
                    child: const Text('إلغاء الموعد'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}
