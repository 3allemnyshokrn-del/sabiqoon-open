import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import '../../providers/providers.dart';
import '../../core/models/models.dart';
import '../../core/services/firestore_service.dart';
import '../../core/services/notification_service.dart';
import '../sessions/session_status_screen.dart';
import '../sessions/appointment_screen.dart';
import '../sessions/widgets/assistant_waiting_screen.dart';
import '../sessions/recitation_session_screen.dart';
import '../social/social_screen.dart';
import '../competitions/competition_details_screen.dart';
import '../competitions/competition_request_screen.dart';
import '../sessions/session_boards.dart';
import '../boards/board_viewer_screen.dart';
import '../../core/ui/app_notice.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    context.read<NotificationProvider>().onInboxOpened();
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _selectAll(List<AppNotification> notifications) {
    setState(() {
      if (_selectedIds.length == notifications.length) {
        _selectedIds.clear();
      } else {
        _selectedIds.clear();
        for (final n in notifications) {
          _selectedIds.add(n.id);
        }
      }
    });
  }

  Future<void> _deleteSelected(NotificationProvider provider) async {
    if (_selectedIds.isEmpty) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text(
            'حذف الإشعارات المحددة',
            style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
          ),
          content: Text(
            'هل أنت متأكد من رغبتك في حذف ${_selectedIds.length} إشعار؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(context).danger),
              child: Text(
                'حذف',
                style: TextStyle(color: AppPalette.of(context).onAccent, fontFamily: 'Cairo'),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirm == true) {
      final ids = _selectedIds.toList();
      setState(() {
        _isSelectionMode = false;
        _selectedIds.clear();
      });
      await provider.deleteMultipleNotifications(ids);
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('تم حذف الإشعارات المحددة بنجاح')),
        );
      }
    }
  }

  Future<void> _deleteAll(NotificationProvider provider) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            'حذف جميع الإشعارات',
            style: TextStyle(
              fontFamily: 'Cairo',
              color: AppPalette.of(context).danger,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: const Text(
            'هل أنت متأكد من رغبتك في حذف كافة الإشعارات نهائياً؟ لا يمكن التراجع عن هذا الإجراء.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(context).danger),
              child: Text(
                'حذف الكل',
                style: TextStyle(color: AppPalette.of(context).onAccent, fontFamily: 'Cairo'),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirm == true) {
      setState(() {
        _isSelectionMode = false;
        _selectedIds.clear();
      });
      await provider.deleteAllNotifications();
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('تم مسح جميع الإشعارات بنجاح')),
        );
      }
    }
  }

  void _toggleSound(
    NotificationProvider notifProvider,
    AuthProvider authProvider,
  ) {
    final newState = !NotificationService().isSoundEnabled.value;
    NotificationService().toggleSound(newState);
    final user = authProvider.user;
    if (user != null) {
      NotificationService().updateSoundEnabledInFirestore(user.uid, newState);
    }
    AppNotice.show(
      context,
      SnackBar(
        content: Text(
          newState ? 'تم تفعيل صوت الإشعارات' : 'تم كتم صوت الإشعارات',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final notificationProvider = context.watch<NotificationProvider>();
    final authProvider = context.watch<AuthProvider>();

    final notifications = notificationProvider.notifications;
    final hasUnread = notificationProvider.unreadCount > 0;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _isSelectionMode
                ? 'تم تحديد ${_selectedIds.length} إشعار'
                : 'الإشعارات',
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
            ),
          ),
          leading: _isSelectionMode
              ? IconButton(
                  icon: Icon(Icons.close, color: palette.text),
                  onPressed: () => setState(() {
                    _isSelectionMode = false;
                    _selectedIds.clear();
                  }),
                )
              : null, // Keep back button default in standard mode
          actions: _isSelectionMode
              ? [
                  IconButton(
                    icon: Icon(
                      _selectedIds.length == notifications.length
                          ? Icons.deselect
                          : Icons.select_all,
                    ),
                    tooltip: 'تحديد الكل',
                    onPressed: () => _selectAll(notifications),
                  ),
                  IconButton(
                    icon: Icon(Icons.delete, color: palette.danger),
                    tooltip: 'حذف المحدد',
                    onPressed: _selectedIds.isEmpty
                        ? null
                        : () => _deleteSelected(notificationProvider),
                  ),
                ]
              : [
                  if (notifications.isNotEmpty) ...[
                    IconButton(
                      icon: ValueListenableBuilder<bool>(
                        valueListenable: NotificationService().isSoundEnabled,
                        builder: (context, soundOn, _) => Icon(
                          soundOn
                              ? Icons.notifications_active
                              : Icons.notifications_off,
                          color: soundOn ? palette.text : palette.mutedText,
                        ),
                      ),
                      tooltip: 'صوت الإشعارات',
                      onPressed: () =>
                          _toggleSound(notificationProvider, authProvider),
                    ),
                    IconButton(
                      icon: const Icon(Icons.checklist),
                      tooltip: 'إدارة الإشعارات',
                      onPressed: () => setState(() => _isSelectionMode = true),
                    ),
                    PopupMenuButton<String>(
                      onSelected: (val) {
                        if (val == 'mark_all_read') {
                          notificationProvider.markAllAsRead();
                        } else if (val == 'delete_all') {
                          _deleteAll(notificationProvider);
                        }
                      },
                      itemBuilder: (ctx) => [
                        if (hasUnread)
                          PopupMenuItem(
                            value: 'mark_all_read',
                            child: Row(
                              children: [
                                Icon(Icons.done_all, color: palette.accent),
                                SizedBox(width: 8),
                                Text('تحديد الكل كمقروء'),
                              ],
                            ),
                          ),
                        PopupMenuItem(
                          value: 'delete_all',
                          child: Row(
                            children: [
                              Icon(Icons.delete_forever, color: palette.danger),
                              SizedBox(width: 8),
                              Text(
                                'حذف جميع الإشعارات',
                                style: TextStyle(color: palette.danger),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
        ),
        bottomNavigationBar:
            authProvider.user != null && notificationProvider.hasError
            ? SafeArea(
                child: MaterialBanner(
                  content: const Text('تعذّر تحديث الإشعارات'),
                  actions: [
                    TextButton(
                      onPressed: notificationProvider.retry,
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              )
            : null,
        body:
            authProvider.user == null ||
                (notifications.isEmpty && notificationProvider.isLoading)
            ? const Center(child: CircularProgressIndicator())
            : notifications.isEmpty && notificationProvider.hasError
            ? const SizedBox.shrink()
            : notifications.isEmpty
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.notifications_off, size: 64, color: palette.mutedText),
                    SizedBox(height: 16),
                    Text(
                      'لا توجد إشعارات',
                      style: TextStyle(fontSize: 18, fontFamily: 'Cairo'),
                    ),
                  ],
                ),
              )
            : ListView.builder(
                itemCount: notifications.length,
                itemBuilder: (context, index) {
                  final notification = notifications[index];
                  return _NotificationTile(
                    notification: notification,
                    isSelectionMode: _isSelectionMode,
                    isSelected: _selectedIds.contains(notification.id),
                    onToggleSelection: () => _toggleSelection(notification.id),
                    onLongPress: () {
                      if (!_isSelectionMode) {
                        setState(() {
                          _isSelectionMode = true;
                        });
                      }
                      _toggleSelection(notification.id);
                    },
                  );
                },
              ),
      ),
    );
  }
}

const _requestUnavailable = 'هذا الطلب لم يعد متاحاً';

@visibleForTesting
String directRequestErrorMessage(Object error) {
  if (error is RecitationRequestCancelledException ||
      error.toString().contains('الطلب غير موجود') ||
      error.toString().contains('تم بدء الجلسة')) {
    return _requestUnavailable;
  }
  return 'حدث خطأ أثناء معالجة الطلب، يرجى المحاولة مرة أخرى.';
}

/// What tapping a direct recitation request notification should do.
enum DirectRequestTapAction {
  appointment,
  unavailable,

  /// This assistant accepted and the student has not confirmed yet.
  openWaitingScreen,

  /// This assistant holds the request; enter only if its session is live.
  openWaitingScreenIfSessionLive,

  /// Another assistant accepted or booked it.
  alreadyTaken,

  /// Not taken yet: try to accept it (or follow the legacy path).
  proceed,
}

@visibleForTesting
DirectRequestTapAction directRequestTapAction(
  Map<String, dynamic> data,
  String currentUid,
) {
  final status = data['status'] as String?;
  if (recitationUnavailable(data, DateTime.now())) {
    return DirectRequestTapAction.unavailable;
  }
  if (status == 'scheduled_accepted' && data['claimedBy'] == currentUid) {
    return DirectRequestTapAction.appointment;
  }
  final pending = data['pendingAcceptance'];
  final hasSegments = data.containsKey('segments');
  if (pending is Map &&
      pending['expiresAt'] is Timestamp &&
      !(pending['expiresAt'] as Timestamp).toDate().isAfter(DateTime.now())) {
    return DirectRequestTapAction.unavailable;
  }
  if (hasSegments &&
      status == 'open' &&
      pending is Map &&
      pending['assistantUid'] == currentUid) {
    return DirectRequestTapAction.openWaitingScreen;
  }
  if (hasSegments && status == 'claimed' && data['claimedBy'] == currentUid) {
    return DirectRequestTapAction.openWaitingScreenIfSessionLive;
  }
  if (status == 'claimed' ||
      status == 'accepted' ||
      status == 'scheduled_accepted' ||
      pending != null) {
    return DirectRequestTapAction.alreadyTaken;
  }
  return DirectRequestTapAction.proceed;
}

/// Where a competition request notification opens.
///
/// Every recipient (the student's assistants, or the competitors on the peers
/// route) lands on that one request. A "my assistants" request reaches
/// assistants who may not see a private competition, so the request screen
/// works from the session document alone; it offers the competition when the
/// user can see it. A malformed reference (no session id; no sender writes
/// one) returns null and the tap says the request is no longer available,
/// rather than risking the private competition's "not found" screen.
@visibleForTesting
Widget? competitionSessionRequestDestination(String? referenceId) {
  final reference = parseCompetitionRequestReference(referenceId);
  if (reference == null) return null;
  return CompetitionRequestScreen(
    competitionId: reference.competitionId,
    sessionId: reference.sessionId,
  );
}

class _NotificationTile extends StatelessWidget {
  final AppNotification notification;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback onToggleSelection;
  final VoidCallback onLongPress;

  const _NotificationTile({
    required this.notification,
    required this.isSelectionMode,
    required this.isSelected,
    required this.onToggleSelection,
    required this.onLongPress,
  });

  IconData _getIcon() {
    switch (notification.type) {
      case NotificationType.sessionRequest:
      case NotificationType.directSessionRequest:
      case NotificationType.competitionSessionRequest:
        return Icons.play_lesson;
      case NotificationType.sessionAccepted:
        return Icons.check_circle;
      case NotificationType.sessionRejected:
        return Icons.cancel;
      case NotificationType.sessionRescheduled:
        return Icons.schedule;
      case NotificationType.rescheduleAccepted:
        return Icons.event_available;
      case NotificationType.sessionEnded:
        return Icons.event_busy;
      case NotificationType.relationshipRequest:
      case NotificationType.publicRequest:
      case NotificationType.relationshipAccepted:
        return Icons.person_add;
      case NotificationType.system:
        return Icons.info;
    }
  }

  Color _getColor(BuildContext context) {
    final palette = AppPalette.of(context);
    switch (notification.type) {
      case NotificationType.sessionRequest:
      case NotificationType.directSessionRequest:
        return palette.info;
      case NotificationType.competitionSessionRequest:
        return palette.warning;
      case NotificationType.sessionAccepted:
      case NotificationType.rescheduleAccepted:
        return palette.success;
      case NotificationType.sessionRejected:
        return palette.danger;
      case NotificationType.sessionRescheduled:
        return palette.warning;
      case NotificationType.sessionEnded:
        return palette.mutedText;
      case NotificationType.relationshipRequest:
      case NotificationType.publicRequest:
      case NotificationType.relationshipAccepted:
        return palette.accent;
      case NotificationType.system:
        return palette.mutedText;
    }
  }

  static final _openingAcceptance = <String>{};

  Future<void> _onTap(BuildContext context) async {
    if (isSelectionMode) {
      onToggleSelection();
      return;
    }

    final notificationProvider = context.read<NotificationProvider>();

    if (notification.status == NotificationStatus.unread) {
      notificationProvider.markAsRead(notification.id);
    }

    if (notification.referenceId != null) {
      if (notification.type == NotificationType.relationshipRequest ||
          notification.type == NotificationType.publicRequest ||
          notification.type == NotificationType.relationshipAccepted) {
        final isPublicReq = notification.type == NotificationType.publicRequest;
        if (notification.type != NotificationType.relationshipAccepted &&
            await FirestoreService().isNotificationReferenceStale(
              notification.type,
              notification.referenceId!,
            )) {
          _withdraw(notificationProvider);
          return;
        }
        if (!context.mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) =>
                SocialScreen(initialTabIndex: isPublicReq ? 2 : 0),
          ),
        );
        if (context.mounted) notificationProvider.onInboxOpened();
      } else if (notification.type == NotificationType.directSessionRequest) {
        debugPrint('DEBUG: directSessionRequest -> _handleDirectRequestTap');
        unawaited(_handleDirectRequestTap(context));
      } else if (notification.type ==
          NotificationType.competitionSessionRequest) {
        if (await FirestoreService().isNotificationReferenceStale(
          notification.type,
          notification.referenceId!,
        )) {
          _withdraw(notificationProvider);
          return;
        }
        if (!context.mounted) return;
        final destination = competitionSessionRequestDestination(
          notification.referenceId,
        );
        if (destination != null) {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => destination),
          );
        } else {
          AppNotice.show(
            context,
            const SnackBar(content: Text('هذا الطلب لم يعد متاحًا')),
          );
        }
      } else if (notification.type == NotificationType.sessionAccepted) {
        final refId = notification.referenceId ?? '';
        if (refId.startsWith('compSession:')) {
          unawaited(_handleCompetitionSessionAccepted(context, notification));
        } else {
          debugPrint('DEBUG: sessionAccepted -> _handleSessionAcceptedTap');
          // A second tap while the room is opening must not accept twice.
          if (_openingAcceptance.add(notification.id)) {
            unawaited(
              _handleSessionAcceptedTap(context, notification).whenComplete(
                () => _openingAcceptance.remove(notification.id),
              ),
            );
          }
        }
      } else if (notification.type != NotificationType.system) {
        try {
          final doc = await FirebaseFirestore.instance
              .collection('sessions')
              .doc(notification.referenceId)
              .get()
              .timeout(const Duration(seconds: 10));
          final status = doc.data()?['status'];
          if (notification.type == NotificationType.sessionEnded) {
            // An end notice is information: a finished session still opens.
            if (status != 'completed') {
              AppNotice.showGlobal(
                const SnackBar(content: Text('تم إلغاء هذه الجلسة')),
              );
              return;
            }
          } else if (!const {'pending', 'active'}.contains(status)) {
            _withdraw(notificationProvider);
            return;
          }
        } catch (_) {
          AppNotice.showGlobal(
            const SnackBar(content: Text(_requestUnavailable)),
          );
          return;
        }
        if (!context.mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => SessionStatusScreen(
              sessionId: notification.referenceId!,
              partNumber: 1,
            ),
          ),
        );
      }
    }
  }

  void _withdraw(NotificationProvider provider) {
    AppNotice.showGlobal(const SnackBar(content: Text(_requestUnavailable)));
    unawaited(
      provider.deleteNotification(notification.id).catchError((Object _) {}),
    );
  }

  Future<void> _handleSessionAcceptedTap(
    BuildContext context,
    AppNotification notification, {
    bool entering = false,
  }) async {
    final navigator = Navigator.of(context);
    final notificationProv = context.read<NotificationProvider>();
    final sessionProv = context.read<SessionProvider>();

    final origin = ModalRoute.of(context);
    final requestId = notification.referenceId;
    final studentUid = notification.recipientUid;
    final assistantUid = notification.senderUid;

    if (requestId == null || studentUid.isEmpty || assistantUid.isEmpty) {
      AppNotice.showGlobal(
        const SnackBar(content: Text('بيانات الجلسة غير مكتملة')),
      );
      return;
    }

    try {
      final request = await FirestoreService.notificationRequest(
        FirebaseFirestore.instance,
        requestId,
      ).timeout(const Duration(seconds: 10));
      if (!context.mounted) return;
      final data = request?.data();
      if (data == null) {
        final legacy = await FirebaseFirestore.instance
            .collection('sessions')
            .doc(requestId)
            .get()
            .timeout(const Duration(seconds: 10));
        if (legacy.data()?['status'] == 'active' && context.mounted) {
          navigator.push(
            MaterialPageRoute(
              builder: (_) => SessionStatusScreen(
                sessionId: requestId,
                partNumber: legacy.data()?['partId'] ?? 1,
              ),
            ),
          );
          return;
        }
      }
      if (data == null ||
          !currentAcceptance(data, assistantUid, DateTime.now())) {
        _withdraw(notificationProv);
        return;
      }
      if (!entering && data['status'] == 'scheduled_accepted') {
        await navigator.push(
          MaterialPageRoute(
            builder: (_) => AppointmentScreen(
              requestId: requestId,
              studentUid: studentUid,
              assistantUid: assistantUid,
              isStudent: true,
              onEnter: (screen) => _handleSessionAcceptedTap(
                screen,
                notification,
                entering: true,
              ),
            ),
          ),
        );
        if (context.mounted) notificationProv.onInboxOpened();
        return;
      }
      final sessionId = await sessionProv.studentAcceptsHelper(
        requestId: requestId,
        studentUid: studentUid,
        assistantUid: assistantUid,
      );

      unawaited(
        notificationProv
            .deleteNotification(notification.id)
            .catchError((Object _) {}),
      );
      if (sessionId.isNotEmpty) {
        // التحقق من أن الجلسة لم تنتهِ أو تُلغَ
        final sessionDoc = await FirebaseFirestore.instance
            .collection('sessions')
            .doc(sessionId)
            .get();
        if (sessionDoc.data()?['status'] != 'active') {
          AppNotice.showGlobal(
            const SnackBar(content: Text(_requestUnavailable)),
          );
          return;
        }

        final SessionBoards pages;
        try {
          final session = Session.fromFirestore(sessionId, sessionDoc.data()!);
          pages = await loadRequestedSessionBoards(session.segments);
        } catch (_) {
          AppNotice.showGlobal(const SnackBar(content: Text(sessionBoardsError)));
          return;
        }

        // 4. تصفية جميع الشاشات والذهاب فوراً لغرفة المصحف في وضع التسميع
        if (!navigator.mounted || origin?.isCurrent != true) return;
        navigator.popUntil((route) => route.isFirst);
        navigator.push(
          MaterialPageRoute(
            builder: (context) => BoardViewerScreen(
              sessionId: sessionId,
              sessionMode: true,
              partId: pages.boards.first.partId,
              categoryMap: pages.categories,
              requiredBoards: pages.boards,
              studentUid: studentUid,
            ),
          ),
        );
      }
    } catch (e) {
      if (e is RecitationRequestCancelledException) {
        _withdraw(notificationProv);
      } else {
        AppNotice.showGlobal(
          const SnackBar(content: Text(_requestUnavailable)),
        );
      }
    }
  }

  /// Requests whose accept is being saved from this device.
  static final Set<String> _claimsInFlight = <String>{};

  Future<void> _handleDirectRequestTap(BuildContext context) async {
    final navigator = Navigator.of(context);
    final authProv = context.read<AuthProvider>();
    final sessionProv = context.read<SessionProvider>();
    final notificationProv = context.read<NotificationProvider>();

    try {
      final currentUser = authProv.user;
      debugPrint('DEBUG: currentUser = ${currentUser?.uid ?? "NULL"}');
      if (currentUser == null) {
        debugPrint('DEBUG: currentUser is NULL - returning');
        return;
      }

      final refId = notification.referenceId;
      if (refId == null) return;
      // A repeated tap while this device is still saving the accept for the
      // same request is ignored; the first tap opens the waiting screen.
      if (_claimsInFlight.contains(refId)) return;

      final requestDoc = await FirestoreService.notificationRequest(
        FirebaseFirestore.instance,
        refId,
      ).timeout(const Duration(seconds: 10));
      if (requestDoc == null || !requestDoc.exists) {
        debugPrint('DEBUG: Request NOT found in either collection!');
        AppNotice.showGlobal(
          const SnackBar(content: Text(_requestUnavailable)),
        );
        notificationProv.deleteNotification(notification.id);
        return;
      }

      final data = requestDoc.data();
      if (data == null) {
        AppNotice.showGlobal(
          const SnackBar(content: Text('بيانات الطلب غير صالحة')),
        );
        notificationProv.deleteNotification(notification.id);
        return;
      }

      final action = directRequestTapAction(data, currentUser.uid);
      Future<void> showAppointment() async {
        if (!navigator.mounted) return;
        await navigator.push(
          MaterialPageRoute(
            builder: (_) => AppointmentScreen(
              requestId: requestDoc.id,
              studentUid: data['studentUid'] as String,
              assistantUid: currentUser.uid,
              isStudent: false,
              onEnter: (screen) async {
                await Navigator.of(screen).push(
                  MaterialPageRoute(
                    builder: (_) => AssistantWaitingScreen(
                      requestId: requestDoc.id,
                      assistantUid: currentUser.uid,
                      assistantName: currentUser.fullName,
                      studentName: data['studentName'] ?? '',
                      scheduled: true,
                    ),
                  ),
                );
              },
            ),
          ),
        );
        if (context.mounted) notificationProv.onInboxOpened();
      }

      if (action == DirectRequestTapAction.appointment) {
        await showAppointment();
        return;
      }
      if (action == DirectRequestTapAction.unavailable) {
        _withdraw(notificationProv);
        return;
      }
      if (action == DirectRequestTapAction.openWaitingScreen ||
          action == DirectRequestTapAction.openWaitingScreenIfSessionLive) {
        // The assistant who already accepted this request (for example a
        // second tap, or a first tap whose navigation was lost) goes back to
        // the waiting screen, which enters the room once the student confirms.
        var live = action == DirectRequestTapAction.openWaitingScreen;
        if (!live) {
          final sessionId = data['sessionId'] as String?;
          if (sessionId != null) {
            final sessionDoc = await FirebaseFirestore.instance
                .collection('sessions')
                .doc(sessionId)
                .get();
            live = sessionDoc.data()?['status'] == 'active';
          }
        }
        if (!live) {
          AppNotice.showGlobal(
            const SnackBar(content: Text(_requestUnavailable)),
          );
          notificationProv.deleteNotification(notification.id);
          return;
        }
        if (navigator.mounted) {
          navigator.push(
            MaterialPageRoute(
              builder: (context) => AssistantWaitingScreen(
                requestId: requestDoc.id,
                assistantUid: currentUser.uid,
                assistantName: currentUser.fullName,
                studentName: (data['studentName'] as String?) ?? '',
              ),
            ),
          );
        }
        return;
      }
      if (action == DirectRequestTapAction.alreadyTaken) {
        AppNotice.showGlobal(
          const SnackBar(content: Text('تم قبول أو حجز هذا الطلب من قبل')),
        );
        notificationProv.deleteNotification(notification.id);
        return;
      }

      if (data.containsKey('segments')) {
        debugPrint('DEBUG: Has segments - trying to claim recitation request');
        final req = RecitationRequest.fromFirestore(requestDoc.id, data);
        debugPrint('DEBUG: Request segments: ${req.segments.length}');

        // A repeated tap while this accept is still saving must not race it:
        // it would see the accept as "taken" and remove the tile.
        if (!_claimsInFlight.add(req.id)) return;
        try {
          await sessionProv.claimRecitationRequest(
            requestId: req.id,
            assistantUid: currentUser.uid,
            assistantName: currentUser.fullName,
          );
        } finally {
          _claimsInFlight.remove(req.id);
        }

        if (req.scheduledAt != null) {
          await showAppointment();
          return;
        }
        // Navigate with the navigator captured before the await: the tapped
        // tile can be rebuilt or removed while the accept is saved. The
        // notification is kept so the assistant can return to the waiting
        // screen after leaving it; it is cleared once the request ends.
        if (navigator.mounted) {
          navigator.pushReplacement(
            MaterialPageRoute(
              builder: (context) => AssistantWaitingScreen(
                requestId: req.id,
                assistantUid: currentUser.uid,
                assistantName: currentUser.fullName,
                studentName: req.studentName,
              ),
            ),
          );
        }
      } else {
        debugPrint('DEBUG: No segments - checking for old-style request');
        final studentUid = data['studentUid'] as String?;
        debugPrint('DEBUG: studentUid from request: $studentUid');
        if (studentUid != null && currentUser.uid.isNotEmpty) {
          final activeSessions = await FirebaseFirestore.instance
              .collection('sessions')
              .where('studentUid', isEqualTo: studentUid)
              .where('assistantUid', isEqualTo: currentUser.uid)
              .where('status', isEqualTo: 'active')
              .limit(1)
              .get();

          if (activeSessions.docs.isNotEmpty) {
            final sessionDoc = activeSessions.docs.first;
            final sessionData = sessionDoc.data();

            // Only auto-teleport if the session started recently (e.g. within the last 2 hours) to avoid stuck old sessions
            final startedAt = sessionData['startedAt'] as Timestamp?;
            final now = DateTime.now();
            final isRecent =
                startedAt == null ||
                now.difference(startedAt.toDate()).inHours < 2;

            if (isRecent) {
              navigator.push(
                MaterialPageRoute(
                  builder: (context) => SessionStatusScreen(
                    sessionId: sessionDoc.id,
                    partNumber: sessionData['partId'] ?? 1,
                  ),
                ),
              );
              return;
            }
          }
        }

        debugPrint('DEBUG: No active session found, going to SocialScreen');
        if (context.mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => const SocialScreen()),
          );
        }
      }
    } catch (e, stack) {
      debugPrint('_handleDirectRequestTap error: $e\n$stack');
      if (context.mounted) {
        final errorMsg = directRequestErrorMessage(e);
        AppNotice.showGlobal(SnackBar(content: Text(errorMsg)));
      }
    }
  }

  Future<void> _handleCompetitionSessionAccepted(
    BuildContext context,
    AppNotification notification,
  ) async {
    final navigator = Navigator.of(context);
    final refId = notification.referenceId ?? '';
    final parts = refId.split(':');
    final ids = parts.length == 2 ? parts.last.split('_') : <String>[];
    if (ids.length < 2 || ids.first.isEmpty || ids.last.isEmpty) {
      _withdraw(context.read<NotificationProvider>());
      return;
    }
    final compId = ids[0];
    final sessId = ids.skip(1).join('_');
    final studentId = notification.recipientUid;

    final provider = context.read<NotificationProvider>();
    try {
      final sessDoc = await FirebaseFirestore.instance
          .collection('competitions')
          .doc(compId)
          .collection('sessions')
          .doc(sessId)
          .get()
          .timeout(const Duration(seconds: 10));
      if (!context.mounted) return;
      if (!const {'pending', 'active'}.contains(sessDoc.data()?['status'])) {
        _withdraw(provider);
        return;
      }

      final sData = sessDoc.data()!;
      final startPage = (sData['startPage'] as num?)?.toInt() ?? 1;
      final endPage = (sData['endPage'] as num?)?.toInt() ?? 1;
      final studentName = notification.senderName;

      final requiredBoards = await competitionSessionBoards(
        FirebaseFirestore.instance,
        startPage,
        endPage,
        sData.containsKey('requiredPages')
            ? List<int>.from(sData['requiredPages'])
            : null,
      );

      if (requiredBoards.isEmpty || !context.mounted) {
        if (context.mounted) {
          navigator.push(
            MaterialPageRoute(
              builder: (_) => CompetitionDetailsScreen(
                competitionId: compId,
                initialTabIndex: 1,
              ),
            ),
          );
        }
        return;
      }

      final Map<int, List<int>> boardsByPart = {};
      for (var b in requiredBoards) {
        boardsByPart.putIfAbsent(b.partId, () => []).add(b.boardId);
      }
      final segments = boardsByPart.entries
          .map((e) => RequestSegment(partId: e.key, boardIds: e.value))
          .toList();

      // تسجيل دخول الطالب إلى الجلسة (مصادق، آمن، لا يُبتلع الخطأ)
      await context.read<CompetitionProvider>().markStudentJoined(
        competitionId: compId,
        sessionId: sessId,
        currentUid: studentId,
      );

      if (!context.mounted) return;

      // Best-effort cleanup: remove this notification after successful join
      unawaited(
        FirebaseFirestore.instance
            .collection('notifications')
            .doc(notification.id)
            .delete()
            .catchError(
              (e) => debugPrint('Failed to delete accepted notification: $e'),
            ),
      );

      navigator.push(
        MaterialPageRoute(
          builder: (_) => RecitationSessionScreen(
            sessionId: sessId,
            studentUid: studentId,
            studentName: studentName,
            segments: segments,
            competitionId: compId,
          ),
        ),
      );
    } catch (_) {
      AppNotice.showGlobal(const SnackBar(content: Text(_requestUnavailable)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isUnread = notification.status == NotificationStatus.unread;
    final notificationProvider = context.read<NotificationProvider>();

    final tile = ListTile(
      leading: isSelectionMode
          ? Checkbox(
              value: isSelected,
              activeColor: palette.accent,
              onChanged: (_) => onToggleSelection(),
            )
          : CircleAvatar(
              backgroundColor: _getColor(context).withValues(alpha: 0.12),
              child: Icon(_getIcon(), color: _getColor(context)),
            ),
      title: Text(
        notification.title,
        style: TextStyle(
          fontWeight: isUnread ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(notification.body),
          const SizedBox(height: 4),
          Text(
            _formatTime(notification.createdAt),
            style: TextStyle(fontSize: 12, color: isSelected ? palette.text : palette.mutedText),
          ),
        ],
      ),
      trailing: isSelectionMode
          ? null
          : (notification.referenceId != null
                ? const Icon(Icons.arrow_forward_ios, size: 14)
                : (isUnread
                      ? Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: palette.accent,
                            shape: BoxShape.circle,
                          ),
                        )
                      : null)),
      selected: isSelectionMode && isSelected,
      selectedTileColor: palette.accent.withValues(alpha: 0.12),
      onTap: () => _onTap(context),
      onLongPress: onLongPress,
    );

    if (isSelectionMode) {
      return tile;
    }

    return Dismissible(
      key: Key(notification.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: palette.danger,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        child: Icon(Icons.delete, color: palette.onAccent),
      ),
      onDismissed: (_) =>
          notificationProvider.deleteNotification(notification.id),
      child: tile,
    );
  }

  String _formatTime(DateTime time) {
    final now = DateTime.now();
    final difference = now.difference(time);

    if (difference.inMinutes < 1) return 'الآن';
    if (difference.inMinutes < 60) return 'منذ ${difference.inMinutes} دقيقة';
    if (difference.inHours < 24) return 'منذ ${difference.inHours} ساعة';
    if (difference.inDays < 7) return 'منذ ${difference.inDays} يوم';
    return '${time.day}/${time.month}/${time.year}';
  }
}

Future<List<Board>> competitionSessionBoards(
  FirebaseFirestore db,
  int startPage,
  int endPage,
  List<int>? requiredPages,
) async {
  final boards = db.collection('boards');
  final pages = requiredPages
      ?.where((page) => page >= startPage && page <= endPage)
      .toSet()
      .toList();
  final result = <Board>[];
  Future<void> append(Query<Map<String, dynamic>> query) async {
    final snapshot = await query.get();
    result.addAll(
      snapshot.docs.map((d) => Board.fromFirestore(d.id, d.data())),
    );
  }

  if (pages == null) {
    await append(
      boards
          .where('pageNumber', isGreaterThanOrEqualTo: startPage)
          .where('pageNumber', isLessThanOrEqualTo: endPage),
    );
  } else {
    for (var i = 0; i < pages.length; i += 10) {
      await append(
        boards.where('pageNumber', whereIn: pages.skip(i).take(10).toList()),
      );
    }
  }
  result.sort((a, b) => (a.pageNumber ?? 0).compareTo(b.pageNumber ?? 0));
  return result;
}
