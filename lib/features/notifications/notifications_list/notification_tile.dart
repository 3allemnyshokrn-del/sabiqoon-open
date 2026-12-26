part of '../notifications_screen.dart';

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
              _handleSessionAcceptedTap(
                context,
                notification,
              ).whenComplete(() => _openingAcceptance.remove(notification.id)),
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
          AppNotice.showGlobal(
            const SnackBar(content: Text(sessionBoardsError)),
          );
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
            style: TextStyle(
              fontSize: 12,
              color: isSelected ? palette.text : palette.mutedText,
            ),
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
