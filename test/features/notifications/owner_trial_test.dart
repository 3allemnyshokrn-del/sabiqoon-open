import 'package:alsheikh_app/features/profile/recitation_schedule_setup.dart';
import 'package:alsheikh_app/features/social/social_screen.dart';
import 'package:alsheikh_app/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:alsheikh_app/core/models/notification.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:alsheikh_app/features/home/recitation_request_dialog.dart';
import 'package:alsheikh_app/features/mushaf/mushaf_screen.dart';
import 'package:alsheikh_app/features/notifications/notifications_screen.dart';
import 'package:alsheikh_app/features/sessions/appointment_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/competition_ui_firestore.dart';

class _Auth extends ChangeNotifier implements AuthProvider {
  @override
  Null get user => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('confirming required times opens schedule setup', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>(
        create: (_) => _Auth(),
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showScheduleRequiredDialog(context),
                child: const Text('طلب مساعد'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('طلب مساعد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حسناً'));
    await tester.pumpAndSettle();
    expect(find.byType(RecitationScheduleSetupScreen), findsOneWidget);
  });

  final now = DateTime(2026, 12, 13);
  Timestamp at(int minutes) =>
      Timestamp.fromDate(now.add(Duration(minutes: minutes)));

  test('both parties use the same confirmed appointment window', () {
    for (final minutes in [120, 6, 5, 0, -60, -61]) {
      final data = {'status': 'scheduled_accepted', 'scheduledAt': at(minutes)};
      expect(
        appointmentEntryAllowed(data, now),
        minutes <= 5 && minutes >= -60,
      );
    }
    expect(
      appointmentEntryAllowed({
        'status': 'cancelled',
        'scheduledAt': at(5),
      }, now),
      isFalse,
    );
  });

  test('withdraw expired and replaced acceptances, keep the current one', () {
    final data = <String, dynamic>{
      'status': 'open',
      'pendingAcceptance': {'assistantUid': 'a', 'expiresAt': at(1)},
    };
    expect(currentAcceptance(data, 'a', now), isTrue);
    expect(currentAcceptance(data, 'b', now), isFalse);
    expect(currentAcceptance(data, 'a', at(1).toDate()), isFalse);
    data['status'] = 'cancelled';
    expect(currentAcceptance(data, 'a', now), isFalse);
    for (final status in ['expired', 'rejected', 'completed', 'cancelled']) {
      data['status'] = status;
      expect(
        directRequestTapAction(data, 'a'),
        DirectRequestTapAction.unavailable,
      );
    }
  });

  test(
    'direct notices stay only for the booked assistant until cancellation',
    () async {
      final db = CompetitionUiFirestore();
      final service = FirestoreService(firestore: db);
      db.documents['recitationRequests/r'] = {
        'status': 'scheduled_accepted',
        'claimedBy': 'a',
        'scheduledAt': Timestamp.fromDate(
          DateTime.now().add(const Duration(hours: 2)),
        ),
      };
      expect(await service.isRequestStale('r', recipient: 'a'), isFalse);
      expect(await service.isRequestStale('r', recipient: 'b'), isTrue);
      expect(await service.isAcceptanceStale('r', 'a'), isFalse);
      db.documents['recitationRequests/r']!['status'] = 'cancelled';
      expect(await service.isAcceptanceStale('r', 'a'), isTrue);
      expect(await service.isRequestStale('r', recipient: 'a'), isTrue);
    },
  );

  test('handled and day-old public requests leave the inbox', () async {
    final db = CompetitionUiFirestore();
    final service = FirestoreService(firestore: db);
    for (final status in ['accepted', 'cancelled', 'pending']) {
      db.documents['studentRequests/r'] = {
        'status': status,
        'createdAt': Timestamp.fromDate(
          DateTime.now().subtract(const Duration(days: 2)),
        ),
      };
      expect(
        await service.isNotificationReferenceStale(
          NotificationType.publicRequest,
          'r',
        ),
        isTrue,
      );
    }
  });

  test('juz labels are not surah indices', () {
    const names = RecitationRequestDialog.partLabels;
    expect(names, hasLength(30));
    expect(names[1], 'سيقول');
    expect(names.skip(27), ['قد سمع', 'تبارك', 'عمّ']);
  });

  test('thousands preserve significant digits', () {
    expect(formatVerifiedPageCount(999), '999');
    expect(formatVerifiedPageCount(1000), '1 ألف');
    expect(formatVerifiedPageCount(1001), '1.001 ألف');
    expect(formatVerifiedPageCount(1100), '1.1 ألف');
    expect(formatVerifiedPageCount(12340), '12.34 ألف');
  });
}
