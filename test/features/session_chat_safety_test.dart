import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/features/sessions/widgets/session_chat_safety.dart';

void main() {
  test('only unapproved recipients alert once per new peer marker', () {
    final activity = SessionChatActivity();
    void observe(
      int seconds, {
      String sender = 'peer',
      String status = 'active',
    }) {
      activity.observe({
        'status': status,
        'chatActivity': {'senderUid': sender, 'at': Timestamp(seconds, 0)},
      }, 'me');
    }

    observe(1);
    expect(activity.takeAlert(), isFalse);
    activity.approved = false;
    expect(activity.takeAlert(), isTrue);
    observe(1);
    expect(activity.takeAlert(), isFalse);
    observe(2, sender: 'me');
    expect(activity.takeAlert(), isFalse);
    observe(3);
    expect(activity.takeAlert(), isTrue);
    observe(4, status: 'completed');
    expect(activity.takeAlert(), isFalse);
    activity.approved = true;
    observe(5);
    expect(activity.takeAlert(), isFalse);
  });

  group('Session chat safety actions', () {
    test('offers actions for an existing peer message sender', () {
      expect(
        canOfferSessionChatActions(
          currentUid: 'student-1',
          senderUid: 'assistant-1',
        ),
        isTrue,
      );
    });

    test('does not offer actions for self, blank, or tombstone senders', () {
      expect(
        canOfferSessionChatActions(
          currentUid: 'student-1',
          senderUid: 'student-1',
        ),
        isFalse,
      );
      expect(
        canOfferSessionChatActions(currentUid: 'student-1', senderUid: ''),
        isFalse,
      );
      expect(
        canOfferSessionChatActions(currentUid: 'student-1', senderUid: null),
        isFalse,
      );
      expect(
        canOfferSessionChatActions(currentUid: '', senderUid: 'assistant-1'),
        isFalse,
      );
    });

    test('agreement is current only for the expected explicit version', () {
      expect(hasCurrentSessionChatAgreement({'version': 1}), isTrue);
      expect(hasCurrentSessionChatAgreement({'version': 0}), isFalse);
      expect(hasCurrentSessionChatAgreement(null), isFalse);
    });

  });

  group('Session chat report payload', () {
    test('ordinary-session reports omit competition identifiers', () {
      expect(
        sessionChatReportPayload(
          sessionId: 'session-1',
          competitionId: null,
          messageId: 'message-2',
          reason: SessionChatReportReason.harassment,
        ),
        {
          'sessionId': 'session-1',
          'messageId': 'message-2',
          'reason': 'harassment',
        },
      );
    });

    test(
      'competition reports include only the scoped competition identifier',
      () {
        expect(
          sessionChatReportPayload(
            sessionId: 'session-1',
            competitionId: 'competition-7',
            messageId: 'message-2',
            reason: SessionChatReportReason.personalInformation,
          ),
          {
            'sessionId': 'session-1',
            'competitionId': 'competition-7',
            'messageId': 'message-2',
            'reason': 'personal_information',
          },
        );
      },
    );
  });
}
