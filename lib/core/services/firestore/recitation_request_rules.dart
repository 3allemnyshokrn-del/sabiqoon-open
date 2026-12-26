part of '../firestore_service.dart';

class RecitationClaimResult {
  final bool queued;
  final bool scheduled;
  final String studentUid;
  const RecitationClaimResult({
    required this.queued,
    required this.scheduled,
    required this.studentUid,
  });
}

const appointmentEntryWindow = Duration(minutes: 5);

/// A confirmed appointment opens no session before the home banner offers
/// «دخول الغرفة» (5 minutes before its time).
DateTime? earlyAppointmentTime(Map<String, dynamic>? request, DateTime now) {
  if (request?['status'] != 'scheduled_accepted') return null;
  final at = request?['scheduledAt'];
  if (at is! Timestamp) return null;
  final time = at.toDate();
  return time.difference(now) > appointmentEntryWindow ? time : null;
}

bool recitationUnavailable(Map<String, dynamic> data, DateTime now) {
  if (const {
    'completed',
    'expired',
    'cancelled',
    'rejected',
  }.contains(data['status'])) {
    return true;
  }
  final until = data['availableUntil'];
  final at = data['scheduledAt'];
  return (until is Timestamp && !until.toDate().isAfter(now)) ||
      (at is Timestamp &&
          now.difference(at.toDate()) > const Duration(hours: 1));
}

bool currentAcceptance(
  Map<String, dynamic> data,
  String assistant,
  DateTime now,
) {
  if (recitationUnavailable(data, now)) return false;
  if (data['status'] == 'scheduled_accepted') {
    return data['claimedBy'] == assistant && data['scheduledAt'] is Timestamp;
  }
  final pending = data['pendingAcceptance'];
  if (data['status'] != 'open' ||
      pending is! Map ||
      pending['assistantUid'] != assistant) {
    return false;
  }
  final expires = pending['expiresAt'];
  return expires is Timestamp && expires.toDate().isAfter(now);
}

bool isReplaceableOpenRequest(Map<String, dynamic>? data) =>
    data?['status'] == 'open' && data?['pendingAcceptance'] == null;

void assertAppointmentOpen(Map<String, dynamic>? request, DateTime now) {
  if (request?['status'] == 'scheduled_accepted' &&
      request?['scheduledAt'] is! Timestamp) {
    throw Exception(
      'تعذر التحقق من موعد التسميع. ألغِ الطلب وأنشئ طلبًا جديدًا.',
    );
  }
  final early = earlyAppointmentTime(request, now);
  if (early != null) throw EarlyAppointmentException(early);
}

class RecitationRequestCancelledException implements Exception {
  const RecitationRequestCancelledException();

  @override
  String toString() => 'هذا الطلب لم يعد متاحاً';
}

void _checkRequestCancellation(Map<String, dynamic>? data) {
  if (data?['status'] == 'cancelled') {
    throw const RecitationRequestCancelledException();
  }
}

class SessionCancelledException implements Exception {
  const SessionCancelledException();

  @override
  String toString() => 'أُلغيت الجلسة ولا يمكن إنهاؤها.';
}

class EarlyAppointmentException implements Exception {
  final DateTime time;

  const EarlyAppointmentException(this.time);

  @override
  String toString() {
    final local = time.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return 'موعد التسميع: ${local.day}/${local.month}/${local.year} - '
        '$hour:$minute. يظهر زر «دخول الغرفة» قبل الموعد بخمس دقائق.';
  }
}
