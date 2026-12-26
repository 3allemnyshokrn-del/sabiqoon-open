import 'dart:async';

import 'package:alsheikh_app/core/models/notification.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:alsheikh_app/core/services/notification_service.dart';
import 'package:alsheikh_app/providers/notification_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/competition_ui_firestore.dart';

class _Inbox extends FirestoreService {
  _Inbox() : super(firestore: CompetitionUiFirestore());
  final data = StreamController<List<AppNotification>>.broadcast(sync: true);
  int subscriptions = 0;

  @override
  Stream<List<AppNotification>> notificationsStream(String userUid) {
    subscriptions++;
    return data.stream;
  }
}

class _Unread extends NotificationService {
  _Unread() : super.forTesting(CompetitionUiFirestore());
  final counts = StreamController<int>.broadcast(sync: true);

  @override
  Stream<int> getUnreadCountStream(String userUid) => counts.stream;
}

void main() {
  test(
    'errors retain inbox, clear both badges and allow retry to empty',
    () async {
      final inbox = _Inbox();
      final unread = _Unread();
      final provider = NotificationProvider(
        firestoreService: inbox,
        notificationService: unread,
      )..initialize('s');
      addTearDown(inbox.data.close);
      addTearDown(unread.counts.close);
      addTearDown(provider.dispose);
      expect(provider.isLoading, isTrue);
      inbox.data.add([AppNotification.fromFirestore('saved', {})]);
      unread.counts.add(4);
      expect(provider.unreadCount, 4);
      inbox.data.addError(StateError('offline'));
      expect(provider.hasError, isTrue);
      expect(provider.isLoading, isFalse);
      expect(provider.notifications.single.id, 'saved');
      unread.counts.addError(StateError('offline'));
      expect(provider.unreadCount, 0);
      expect(unread.unreadCount.value, 0);
      provider.retry();
      expect(inbox.subscriptions, 2);
      expect(provider.notifications.single.id, 'saved');
      expect(provider.isLoading, isTrue);
      inbox.data.add([]);
      unread.counts.add(1);
      expect(provider.hasError, isFalse);
      expect(provider.isLoading, isFalse);
      expect(provider.notifications, isEmpty);
      expect(unread.unreadCount.value, 1);
      await provider.reset();
    },
  );
}
