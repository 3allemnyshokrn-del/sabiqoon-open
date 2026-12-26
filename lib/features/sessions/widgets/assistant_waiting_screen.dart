import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../providers/session_provider.dart';
import '../../boards/board_viewer_screen.dart';
import '../../../core/models/models.dart';
import '../../../core/services/firestore_service.dart' show appointmentEntryWindow;
import '../session_boards.dart';
import '../../../core/ui/app_notice.dart';

/// One state of the request document as the listener delivers it.
typedef RequestState = ({Map<String, dynamic>? data, bool fromCache});

class AssistantWaitingScreen extends StatefulWidget {
  final bool scheduled;
  final String requestId;
  final String assistantUid;
  final String assistantName;
  final String studentName;

  @visibleForTesting
  final Stream<RequestState>? requestStates;

  const AssistantWaitingScreen({
    super.key,
    this.scheduled = false,
    required this.requestId,
    required this.assistantUid,
    required this.assistantName,
    required this.studentName,
    this.requestStates,
  });

  @override
  State<AssistantWaitingScreen> createState() => _AssistantWaitingScreenState();
}

class _AssistantWaitingScreenState extends State<AssistantWaitingScreen> {
  StreamSubscription<RequestState>? _subscription;
  Timer? _expiry;
  bool _isCancelling = false;
  bool _isDone = false;
  bool _hasSeenPending = false;

  @override
  void initState() {
    super.initState();
    _listenToRequest();
  }

  void _unavailable([String message = 'هذا الطلب لم يعد متاحاً']) {
    if (!mounted || _isDone) return;
    _isDone = true;
    AppNotice.showGlobal(SnackBar(content: Text(message)));
    if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
  }

  void _listenToRequest() {
    _subscription?.cancel();
    final states =
        widget.requestStates ??
        FirebaseFirestore.instance
            .collection('recitationRequests')
            .doc(widget.requestId)
            .snapshots(includeMetadataChanges: true)
            .map(
              (snapshot) => (
                data: snapshot.data(),
                fromCache: snapshot.metadata.isFromCache,
              ),
            );
    _subscription = states.listen((state) async {
      // A cached copy can predate the accept that opened this screen, so
      // only what the server confirms may move or dismiss it.
      // Once this screen has decided (room, exit or cancel), later
      // snapshots must not pop another route.
      if (_isDone || state.fromCache) return;
      final data = state.data;
      if (data == null) {
        _unavailable();
        return;
      }

      final status = data['status'] as String?;
      final pending = data['pendingAcceptance'];
      final ourAssistantUid = widget.assistantUid;

      _expiry?.cancel();
      if (status == 'scheduled_accepted') {
        final at = data['scheduledAt'];
        if (at is! Timestamp ||
            data['claimedBy'] != ourAssistantUid ||
            at.toDate().difference(DateTime.now()) > appointmentEntryWindow) {
          _unavailable();
          return;
        }
        _expiry = Timer(
          at.toDate().add(const Duration(hours: 1)).difference(DateTime.now()),
          _unavailable,
        );
        return;
      }
      if (status == 'expired' ||
          status == 'completed' ||
          status == 'rejected') {
        _unavailable();
        return;
      }
      if (status == 'claimed') {
        if (data['claimedBy'] != widget.assistantUid) {
          _isDone = true;
          if (mounted) {
            AppNotice.show(
              context,
              const SnackBar(
                content: Text('بدأ مساعد آخر هذه الجلسة'),
              ),
            );
            Navigator.pop(context);
          }
          return;
        }
        final sessionId = data['sessionId'] as String?;
        if (sessionId == null || sessionId.isEmpty) {
          _unavailable();
          return;
        }
        if (mounted && !_isDone) {
          late final Map<String, dynamic> sessionData;
          try {
            final session = await FirebaseFirestore.instance
                .collection('sessions')
                .doc(sessionId)
                .get()
                .timeout(const Duration(seconds: 10));
            if (session.data()?['status'] != 'active') {
              _unavailable();
              return;
            }
            sessionData = session.data()!;
          } catch (_) {
            _unavailable();
            return;
          }
          if (!mounted || _isDone) return;
          _isDone = true;
          try {
            final pages = await loadRequestedSessionBoards(
              Session.fromFirestore(sessionId, sessionData).segments,
            ).timeout(const Duration(seconds: 10));
            if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
              return;
            }
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (context) => BoardViewerScreen(
                  sessionId: sessionId,
                  sessionMode: true,
                  partId: pages.boards.first.partId,
                  categoryMap: pages.categories,
                  requiredBoards: pages.boards,
                  isAssistantMode: true,
                  studentUid: data['studentUid'] as String?,
                ),
              ),
            );
          } catch (_) {
            _isDone = false;
            _unavailable(sessionBoardsError);
          }
        }
        return;
      }

      if (status == 'cancelled') {
        if (mounted && !_isDone) {
          _isDone = true;
          AppNotice.show(
            context,
            const SnackBar(
              content: Text('تم إلغاء الطلب من قبل الطالب'),
            ),
          );
          Navigator.pop(context);
        }
        return;
      }

      // Track when we first see our pendingAcceptance confirmed
      if (pending != null && pending['assistantUid'] == ourAssistantUid) {
        final expires = pending['expiresAt'];
        if (expires is Timestamp) {
          _expiry = Timer(
            expires.toDate().difference(DateTime.now()),
            _unavailable,
          );
        }
        _hasSeenPending = true;
        return;
      }

      if (!_hasSeenPending && !_isCancelling) {
        final queue = data['queuedAcceptances'];
        if (queue is! List ||
            !queue.any(
              (row) => row is Map && row['assistantUid'] == ourAssistantUid,
            )) {
          _unavailable();
          return;
        }
      }

      // Only treat missing pendingAcceptance as cancellation
      // if we already confirmed it was set (transition: set → unset)
      if (_hasSeenPending &&
          (pending == null || pending['assistantUid'] != ourAssistantUid)) {
        if (_isCancelling) return; // Prevent double-pop when WE cancel it
        if (mounted && !_isDone) {
          _isDone = true;
          AppNotice.show(
            context,
            const SnackBar(
              content: Text('تم إلغاء الطلب من قبل الطالب'),
            ),
          );
          Navigator.pop(context);
        }
        return;
      }
    }, onError: (Object _) => _unavailable());
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _cancelAcceptance() async {
    if (widget.scheduled) {
      Navigator.pop(context);
      return;
    }
    setState(() => _isCancelling = true);
    try {
      await context.read<SessionProvider>().assistantRejectsHelper(
        requestId: widget.requestId,
        assistantUid: widget.assistantUid,
      );
      // A terminal snapshot may already have closed this screen.
      if (mounted && !_isDone) {
        _isDone = true;
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context, SnackBar(content: Text('خطأ: $e')));
      }
    }
    if (mounted) setState(() => _isCancelling = false);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'انتظار الطالب',
          style: TextStyle(fontFamily: 'Cairo'),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            _isDone = true;
            Navigator.pop(context);
          },
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(
                width: 80,
                height: 80,
                child: CircularProgressIndicator(strokeWidth: 4),
              ),
              const SizedBox(height: 24),
              Text(
                'الطالب لم يدخل الغرفة بعد',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Cairo',
                  color: palette.text,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'في انتظار دخول ${widget.studentName} إلى الغرفة...',
                style: TextStyle(
                  fontSize: 14,
                  fontFamily: 'Cairo',
                  color: palette.mutedText,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 40),
              ElevatedButton.icon(
                onPressed: _isCancelling ? null : _cancelAcceptance,
                icon: _isCancelling
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: palette.onAccent,
                        ),
                      )
                    : const Icon(Icons.cancel_outlined),
                label: Text(
                  widget.scheduled ? 'العودة إلى الموعد' : 'إلغاء القبول',
                  style: const TextStyle(
                    fontSize: 16,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: palette.danger,
                  foregroundColor: palette.onAccent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
