import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:audioplayers/audioplayers.dart';
import '../utils/env.dart';
import 'push_token_lifecycle.dart';
import '../../main.dart'; // To access scaffoldMessengerKey, navigatorKey, flutterLocalNotificationsPlugin, notificationChannelId
import '../../features/notifications/notifications_screen.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal() : _firestore = FirebaseFirestore.instance;

  @visibleForTesting
  NotificationService.forTesting(this._firestore);

  late final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FirebaseFirestore _firestore;
  late final AudioPlayer _webAudioPlayer = AudioPlayer();

  static const _pushStateKey = 'push.installation.v1';
  late final _preferences = SharedPreferencesAsync();
  DocumentReference<Map<String, dynamic>>? _registration;
  StreamSubscription<String>? _tokenRefresh;
  late final _push = PushTokenLifecycle(
    readState: () => _preferences.getString(_pushStateKey),
    writeState: (state) => _preferences.setString(_pushStateKey, state),
    // A timeout cannot cancel an SDK call. Keep it on the queue until it settles.
    deleteToken: () => _messaging.deleteToken(),
    getToken: () => _messaging.getToken(),
    save: (uid, token) async {
      if (FirebaseAuth.instance.currentUser?.uid != uid) return;
      final ref = _firestore
          .collection('users')
          .doc(uid)
          .collection('fcmTokens')
          .doc(token);
      final previous = _registration;
      final batch = _firestore.batch();
      if (previous != null && previous.parent.parent?.id == uid &&
          previous.id != token) {
        batch.delete(previous);
      }
      batch.set(ref, {
        'token': token,
        'platform': kIsWeb ? 'web' : 'mobile',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _registration = ref;
      await batch.commit();
    },
    onError: (error) =>
        debugPrint('Push registration deferred: ${error.runtimeType}'),
  );

  final ValueNotifier<int> unreadCount = ValueNotifier<int>(0);
  final ValueNotifier<bool> isSoundEnabled = ValueNotifier<bool>(true);

  Future<void> initialize() async {
    if (Env.useFirebaseEmulators) {
      final prefs = await SharedPreferences.getInstance();
      isSoundEnabled.value = prefs.getBool('notificationSoundEnabled') ?? true;
      debugPrint('Push notifications are disabled in local emulator mode.');
      return;
    }
    await _requestPermissions();
    _tokenRefresh ??= _messaging.onTokenRefresh.listen((token) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) unawaited(_push.refresh(uid, token));
    }, onError: (Object error) {
      debugPrint('Push refresh failed: ${error.runtimeType}');
    });
    // The auth listener may have asked for a token before permission was given.
    final signedInUid = FirebaseAuth.instance.currentUser?.uid;
    if (signedInUid != null) unawaited(changePushUser(signedInUid));

    // تحميل حالة الصوت المحفوظة
    final prefs = await SharedPreferences.getInstance();
    isSoundEnabled.value = prefs.getBool('notificationSoundEnabled') ?? true;

    FirebaseMessaging.onMessage.listen((message) {
      debugPrint('Notification received in foreground: ${message.notification?.title}');

      final title = message.notification?.title ?? 'إشعار جديد';
      final body = message.notification?.body ?? '';

      if (isSoundEnabled.value) {
        if (kIsWeb) {
          _playWebNotificationSound();
        } else {
          _showLocalNotification(title, body);
        }
      }
    }, onError: (e) {
      debugPrint('onMessage error: $e');
    });

    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      debugPrint('Notification tapped: ${message.notification?.title}');
      if (navigatorKey.currentState != null) {
        final type = message.data['type'];
        if (type == 'sessionAccepted') {
          navigatorKey.currentState!.popUntil((route) => route.isFirst);
        } else {
          navigatorKey.currentState!.push(
            MaterialPageRoute(builder: (context) => const NotificationsScreen()),
          );
        }
      }
    }, onError: (e) {
      debugPrint('onMessageOpenedApp error: $e');
    });

    try {
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    } catch (e) {
      debugPrint('onBackgroundMessage not supported: $e');
    }
  }

  Future<void> _showLocalNotification(String title, String body) async {
    try {
      const androidDetails = AndroidNotificationDetails(
        notificationChannelId,
        notificationChannelName,
        channelDescription: 'إشعارات طلبات التسميع',
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
      );
      const iosDetails = DarwinNotificationDetails(
        presentSound: true,
        presentAlert: true,
        presentBadge: true,
      );
      const details = NotificationDetails(android: androidDetails, iOS: iosDetails);

      // عرض الإشعار المحلي بصوت ثم إلغاؤه بعد 3 ثوان
      final notificationId = DateTime.now().millisecondsSinceEpoch.remainder(100000);
      await flutterLocalNotificationsPlugin.show(
        notificationId,
        title,
        body,
        details,
      );
      // إلغاء الإشعار المحلي بعد 3 ثوان حتى لا يتراكم
      Future.delayed(const Duration(seconds: 3), () {
        flutterLocalNotificationsPlugin.cancel(notificationId);
      });
    } catch (e) {
      debugPrint('Local notification error: $e');
    }
  }

  Future<void> _playWebNotificationSound() async {
    try {
      if (_webAudioPlayer.state == PlayerState.playing) {
        await _webAudioPlayer.stop();
      }
      await _webAudioPlayer.play(AssetSource('audio/notification.wav'), volume: 1.0);
    } catch (e) {
      debugPrint('Web audio notification error: $e');
    }
  }

  bool _audioUnlocked = false;

  Future<void> unlockAudioContext() async {
    if (_audioUnlocked || !kIsWeb) return;
    try {
      // Play a short silent interval to unlock the audio context for subsequent notifications
      await _webAudioPlayer.play(AssetSource('audio/notification.wav'), volume: 0.0);
      await Future.delayed(const Duration(milliseconds: 100));
      await _webAudioPlayer.stop();
      _audioUnlocked = true;
      debugPrint('Web audio context unlocked successfully.');
    } catch (e) {
      debugPrint('Error unlocking web audio context: $e');
    }
  }


  Future<void> toggleSound(bool enabled) async {
    isSoundEnabled.value = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notificationSoundEnabled', enabled);

    // تحديث قناة Android (قد لا يكون متاحاً على Web/Desktop)
    try {
      final androidChannel = AndroidNotificationChannel(
        notificationChannelId,
        notificationChannelName,
        description: 'إشعارات طلبات التسميع',
        importance: enabled ? Importance.high : Importance.low,
        playSound: enabled,
      );
      await flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>()?.createNotificationChannel(androidChannel);
    } catch (e) {
      debugPrint('Failed to update notification channel: $e');
    }
  }

  Future<void> _requestPermissions() async {
    await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  Future<void> changePushUser(String? uid) async {
    if (Env.useFirebaseEmulators) return;
    final rotation = _push.changeUser(uid);
    final previous = _registration;
    if (previous != null && previous.parent.parent?.id != uid) {
      _registration = null;
      // Only explicit logout still has permission to clean up the old row.
      // Revocation is independent of whether Firestore accepts this delete.
      if (previous.parent.parent?.id == FirebaseAuth.instance.currentUser?.uid) {
        unawaited(_removeRegistration(previous));
      }
    }
    await rotation;
  }

  Future<void> _removeRegistration(DocumentReference<Map<String, dynamic>> ref) async {
    try {
      await ref.delete();
    } catch (error) {
      debugPrint('Push cleanup failed: ${error.runtimeType}');
    }
  }

  Future<void> updateSoundEnabledInFirestore(String userUid, bool enabled) async {
    try {
      await _firestore.collection('users').doc(userUid).update({
        'notificationSoundEnabled': enabled,
      });
    } catch (e) {
      debugPrint('Failed to update notificationSoundEnabled: $e');
    }
  }

  Stream<int> getUnreadCountStream(String userUid) {
    return _firestore
        .collection('notifications')
        .where('recipientUid', isEqualTo: userUid)
        .where('status', isEqualTo: 'unread')
        .limit(100)
        .snapshots()
        .map((snapshot) => snapshot.docs.length);
  }
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint('Handling background message: ${message.messageId}');

  // عند استلام رسالة data-only في الخلفية، نعرض إشعار محلي
  try {
    final data = message.data;
    final title = data['title'] ?? (message.notification?.title ?? 'إشعار جديد');
    final body = data['body'] ?? (message.notification?.body ?? '');

    const androidDetails = AndroidNotificationDetails(
      notificationChannelId,
      notificationChannelName,
      channelDescription: 'إشعارات طلبات التسميع',
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
    );
    const details = NotificationDetails(android: androidDetails);
    await flutterLocalNotificationsPlugin.show(
      DateTime.now().millisecondsSinceEpoch.remainder(100000),
      title,
      body,
      details,
    );
  } catch (e) {
    debugPrint('Background local notification error: $e');
  }
}
