import 'dart:async';
import 'package:flutter/foundation.dart';
import '../core/services/services.dart';
import '../core/models/models.dart';

class NotificationProvider extends ChangeNotifier {
  NotificationProvider({
    FirestoreService? firestoreService,
    NotificationService? notificationService,
  }) : _firestoreService = firestoreService ?? FirestoreService(),
       _notificationService = notificationService ?? NotificationService();

  final FirestoreService _firestoreService;
  final NotificationService _notificationService;

  List<AppNotification> _notifications = [];
  List<AppNotification> get notifications => _notifications;

  int _unreadCount = 0;
  int get unreadCount => _unreadCount;

  String? _currentUserId;
  int _generation = 0;
  StreamSubscription? _notificationsSubscription;
  StreamSubscription? _unreadCountSubscription;
  int? _cleanupGeneration;
  bool _cleanupPending = false;
  bool _receivedInbox = false;
  bool _inboxFailed = false;
  bool _unreadFailed = false;
  bool get hasError => _inboxFailed || _unreadFailed;
  bool get isLoading => !_receivedInbox && !hasError;
  final Set<Future<void>> _pendingTasks = {};

  bool _isCurrent(String? uid, int generation) =>
      _currentUserId == uid && _generation == generation;

  void _track(Future<void> task) {
    _pendingTasks.add(task);
    task.then(
      (_) {
        _pendingTasks.remove(task);
      },
      onError: (_) {
        _pendingTasks.remove(task);
      },
    );
  }

  static Future<void> _safeWaitAll(Iterable<Future<void>> tasks) async {
    for (final task in tasks) {
      try {
        await task;
      } catch (_) {
        // Absorbed; the generation guard already prevents stale provider publication.
      }
    }
  }

  void initialize(String userUid) {
    // Same-UID active initialization guard (current behavior preserved).
    if (_currentUserId == userUid && _notificationsSubscription != null) {
      return;
    }

    if (_currentUserId != null) _cleanupPending = false;
    _notifications = [];
    _unreadCount = 0;
    _notificationService.unreadCount.value = 0;
    _currentUserId = userUid;
    _subscribe(userUid);
  }

  void retry() {
    final uid = _currentUserId;
    if (uid == null || !hasError) return;
    _subscribe(uid);
    notifyListeners();
  }

  void _subscribe(String userUid) {
    // New accepted initialization: bump the epoch so any in-flight callbacks
    // from a previous identity are rejected by the generation guard.
    final generation = ++_generation;

    // Detach/cancel previous subscriptions without letting late callbacks publish.
    _notificationsSubscription?.cancel();
    _unreadCountSubscription?.cancel();
    _notificationsSubscription = null;
    _unreadCountSubscription = null;

    _inboxFailed = _unreadFailed = false;
    _receivedInbox = false;

    _notificationsSubscription = _firestoreService
        .notificationsStream(userUid)
        .listen(
          (notifications) {
            if (!_isCurrent(userUid, generation)) return;
            _notifications = notifications;
            _inboxFailed = false;
            _receivedInbox = true;
            if (_cleanupPending) onInboxOpened();
            notifyListeners();
          },
          onError: (error, stackTrace) {
            if (!_isCurrent(userUid, generation)) return;
            debugPrint('Notification stream error: $error');
            _inboxFailed = true;
            notifyListeners();
          },
        );

    _unreadCountSubscription = _notificationService
        .getUnreadCountStream(userUid)
        .listen(
          (count) {
            if (!_isCurrent(userUid, generation)) return;
            _unreadCount = count;
            _unreadFailed = false;
            _notificationService.unreadCount.value = count;
            notifyListeners();
          },
          onError: (error, stackTrace) {
            if (!_isCurrent(userUid, generation)) return;
            debugPrint('Unread count stream error: $error');
            _unreadFailed = true;
            _unreadCount = 0;
            _notificationService.unreadCount.value = 0;
            notifyListeners();
          },
        );
  }

  Future<void> markAsRead(String notificationId) async {
    await _firestoreService.markNotificationRead(notificationId);
  }

  Future<void> markAllAsRead() async {
    if (_currentUserId == null) return;
    await _firestoreService.markAllNotificationsRead(_currentUserId!);
  }

  Future<void> deleteNotification(String notificationId) async {
    await _firestoreService.deleteNotification(notificationId);
  }

  Future<void> deleteMultipleNotifications(List<String> notificationIds) async {
    await _firestoreService.deleteMultipleNotifications(notificationIds);
  }

  Future<void> deleteAllNotifications() async {
    if (_currentUserId == null) return;
    await _firestoreService.deleteAllNotifications(_currentUserId!);
  }

  void onInboxOpened() {
    final generation = _generation;
    _cleanupPending = !_receivedInbox || _cleanupGeneration == generation;
    if (_cleanupPending) return;
    _cleanupGeneration = generation;
    _track(
      _cleanUpStaleNotifications().whenComplete(() {
        if (_generation != generation) return;
        _cleanupGeneration = null;
        if (_cleanupPending) onInboxOpened();
      }),
    );
  }

  Future<void> _cleanUpStaleNotifications() async {
    final uid = _currentUserId;
    final generation = _generation;
    if (uid == null) return;

    for (final notification in _notifications.take(50)) {
      if (!_isCurrent(uid, generation)) return;
      final refId = notification.referenceId;
      if (refId == null) continue;

      bool isStale = false;
      try {
        switch (notification.type) {
          case NotificationType.directSessionRequest:
            isStale = await _firestoreService.isRequestStale(refId, recipient: uid);
            break;
          case NotificationType.relationshipRequest:
          case NotificationType.publicRequest:
            isStale = await _firestoreService.isNotificationReferenceStale(
              notification.type,
              refId,
            );
            break;
          case NotificationType.competitionSessionRequest:
            isStale = await _firestoreService.isNotificationReferenceStale(
              notification.type,
              refId,
            );
            break;
          case NotificationType.sessionAccepted:
            isStale = await _firestoreService.isAcceptanceStale(refId, notification.senderUid);
            break;
          case NotificationType.sessionRequest:
          case NotificationType.sessionRejected:
          case NotificationType.sessionRescheduled:
          case NotificationType.rescheduleAccepted:
          case NotificationType.sessionEnded:
            isStale = await _firestoreService.isSessionStale(refId);
            break;
          case NotificationType.relationshipAccepted:
          case NotificationType.system:
            break;
        }
      } catch (e) {
        debugPrint('Handled error: $e');
      }

      // Re-check currentness after the async reads and immediately before any write.
      if (!_isCurrent(uid, generation)) return;
      if (isStale) {
        try {
          await deleteNotification(notification.id);
        } catch (e) {
          debugPrint('Notification cleanup failed: $e');
        }
      }
    }
  }

  /// Idempotent, re-entrant-safe teardown of all authenticated-session state.
  ///
  /// All identity invalidation, field detachment, public-state
  /// clearing, and conditional notification happen synchronously BEFORE the first
  /// await, so a rapid re-initialization for the same or a new UID cannot be erased
  /// by an older reset completing late. Only the captured cancellation futures are
  /// awaited afterwards, swallowed by [_safeCancel].
  Future<void> reset() async {
    final oldNotifications = _notificationsSubscription;
    final oldUnread = _unreadCountSubscription;
    final oldTasks = {..._pendingTasks};
    _pendingTasks.clear();

    // Synchronous identity invalidation, task detachment, and state clearing.
    _generation++;
    _currentUserId = null;
    _receivedInbox = false;
    _cleanupPending = false;
    _notificationsSubscription = null;
    _unreadCountSubscription = null;

    final bool changed = _notifications.isNotEmpty || _unreadCount != 0 || hasError;
    _inboxFailed = _unreadFailed = false;
    _notifications = [];
    _unreadCount = 0;
    _notificationService.unreadCount.value = 0;
    if (changed) {
      notifyListeners();
    }

    // Await captured authenticated work (token save / cleanup) while auth is still
    // present, then cancel captured subscriptions. No further state write or notify.
    await _safeWaitAll(oldTasks);
    await _safeCancel(oldNotifications);
    await _safeCancel(oldUnread);
  }

  static Future<void> _safeCancel(StreamSubscription? sub) async {
    if (sub == null) return;
    try {
      await sub.cancel();
    } catch (_) {
      // Cancellation errors are absorbed; the generation guard already prevents
      // any stale publish, so surfacing them is unnecessary.
    }
  }

  @override
  void dispose() {
    // Teardown without a notifying async reset.
    _generation++;
    _currentUserId = null;
    _receivedInbox = false;
    _cleanupPending = false;
    final notifSub = _notificationsSubscription;
    final unreadSub = _unreadCountSubscription;
    final tasks = {..._pendingTasks};
    _notificationsSubscription = null;
    _unreadCountSubscription = null;
    _pendingTasks.clear();
    unawaited(_safeCancel(notifSub));
    unawaited(_safeCancel(unreadSub));
    unawaited(_safeWaitAll(tasks));
    super.dispose();
  }
}
