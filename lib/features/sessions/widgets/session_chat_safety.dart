import 'package:cloud_firestore/cloud_firestore.dart';

enum SessionChatReportReason { harassment, personalInformation, spam, other }

const int sessionChatSafetyTermsVersion = 1;
const bool sessionTextChatEnabled = true;

bool canOfferSessionChatActions({
  required String currentUid,
  required String? senderUid,
}) {
  final sender = senderUid?.trim() ?? '';
  return currentUid.isNotEmpty && sender.isNotEmpty && sender != currentUid;
}

bool hasCurrentSessionChatAgreement(Map<String, dynamic>? data) {
  return data?['version'] == sessionChatSafetyTermsVersion;
}

Map<String, Object> sessionChatReportPayload({
  required String sessionId,
  required String? competitionId,
  required String messageId,
  required SessionChatReportReason reason,
}) {
  final payload = <String, Object>{
    'sessionId': sessionId,
    'messageId': messageId,
    'reason': switch (reason) {
      SessionChatReportReason.harassment => 'harassment',
      SessionChatReportReason.personalInformation => 'personal_information',
      SessionChatReportReason.spam => 'spam',
      SessionChatReportReason.other => 'other',
    },
  };
  if (competitionId != null) payload['competitionId'] = competitionId;
  return payload;
}

// Hold the latest event until the server agreement lookup finishes. Once
// approved, the messages stream alone owns the counter and preview.
class SessionChatActivity {
  bool? approved;
  Timestamp? _last;
  bool _pending = false;

  void observe(Map<String, dynamic> session, String uid) {
    if (session['status'] != 'active') {
      _pending = false;
      return;
    }
    final marker = session['chatActivity'];
    if (marker is! Map || uid.isEmpty) return;
    final at = marker['at'];
    if (at is! Timestamp || (_last != null && at.compareTo(_last!) <= 0)) {
      return;
    }
    _last = at;
    final sender = marker['senderUid'];
    _pending = sender is String &&
        canOfferSessionChatActions(currentUid: uid, senderUid: sender);
  }

  bool takeAlert() {
    if (approved == null || !_pending) return false;
    _pending = false;
    return approved == false;
  }
}
