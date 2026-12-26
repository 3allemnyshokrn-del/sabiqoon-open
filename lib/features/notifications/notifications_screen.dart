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

part 'notifications_list/direct_request_action.dart';
part 'notifications_list/notification_tile.dart';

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
