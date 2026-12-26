import 'package:flutter_test/flutter_test.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:alsheikh_app/features/notifications/notifications_screen.dart';

void main() {
  test('claim cancellation is distinct from permission and network errors', () {
    expect(
      directRequestErrorMessage(const RecitationRequestCancelledException()),
      'هذا الطلب لم يعد متاحاً',
    );
    for (final code in ['permission-denied', 'unavailable']) {
      expect(
        directRequestErrorMessage(
          FirebaseException(plugin: 'cloud_firestore', code: code),
        ),
        'حدث خطأ أثناء معالجة الطلب، يرجى المحاولة مرة أخرى.',
      );
    }
  });

  const me = 'assistant-a';
  const other = 'assistant-c';
  const segments = [
    {
      'partId': 30,
      'boardIds': [1],
    },
  ];

  Map<String, dynamic> request({
    String status = 'open',
    Object? pendingUid,
    String? claimedBy,
    bool withSegments = true,
  }) => {
    'status': status,
    'pendingAcceptance': pendingUid == null
        ? null
        : {'assistantUid': pendingUid, 'assistantName': 'x'},
    'claimedBy': claimedBy,
    if (withSegments) 'segments': segments,
  };

  group('directRequestTapAction', () {
    test('open request nobody accepted: accept it', () {
      expect(
        directRequestTapAction(request(), me),
        DirectRequestTapAction.proceed,
      );
    });

    test('the assistant who accepted taps again: waiting screen', () {
      expect(
        directRequestTapAction(request(pendingUid: me), me),
        DirectRequestTapAction.openWaitingScreen,
      );
    });

    test('another assistant accepted first: taken message', () {
      expect(
        directRequestTapAction(request(pendingUid: other), me),
        DirectRequestTapAction.alreadyTaken,
      );
    });

    test('claimed by this assistant: waiting screen only if live', () {
      expect(
        directRequestTapAction(
          request(status: 'claimed', claimedBy: me),
          me,
        ),
        DirectRequestTapAction.openWaitingScreenIfSessionLive,
      );
    });

    test('claimed by another assistant: taken message', () {
      expect(
        directRequestTapAction(
          request(status: 'claimed', claimedBy: other),
          me,
        ),
        DirectRequestTapAction.alreadyTaken,
      );
    });

    test('cancellation wins even with a stale acceptance', () {
      for (final pending in [null, me, other]) {
        expect(
          directRequestTapAction(
            request(status: 'cancelled', pendingUid: pending),
            me,
          ),
          DirectRequestTapAction.unavailable,
        );
      }
    });

    test('booking assistant returns to the scheduled screen', () {
      expect(
        directRequestTapAction(
          request(status: 'scheduled_accepted', claimedBy: me),
          me,
        ),
        DirectRequestTapAction.appointment,
      );
    });

    test('legacy request without segments keeps the old checks', () {
      expect(
        directRequestTapAction(
          request(pendingUid: me, withSegments: false),
          me,
        ),
        DirectRequestTapAction.alreadyTaken,
      );
      expect(
        directRequestTapAction(request(withSegments: false), me),
        DirectRequestTapAction.proceed,
      );
    });
  });
}
