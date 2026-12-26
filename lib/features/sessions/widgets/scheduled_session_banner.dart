import 'dart:async';

import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import '../../../providers/auth_provider.dart' as app_auth;
import '../../../providers/session_provider.dart';
import '../../../core/models/recitation_request.dart';
import '../session_boards.dart';
import '../../boards/board_viewer_screen.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/ui/app_notice.dart';

class ScheduledSessionBanner extends StatefulWidget {
  const ScheduledSessionBanner({super.key});

  @override
  State<ScheduledSessionBanner> createState() => _ScheduledSessionBannerState();
}

class _ScheduledSessionBannerState extends State<ScheduledSessionBanner> {
  String? _uid;
  StreamSubscription<List<RecitationRequest>>? _sub;
  List<RecitationRequest> _items = const [];
  DateTime _windowFrom = DateTime.now();
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      final now = DateTime.now();
      if (_uid != null &&
          now.difference(_windowFrom) >= const Duration(minutes: 90)) {
        _windowFrom = now.subtract(const Duration(minutes: 60));
        _subscribe(_uid!);
      }
      setState(() {});
    });
  }

  void _subscribe(String uid) {
    _sub?.cancel();
    _sub = context
        .read<SessionProvider>()
        .upcomingScheduledSessionsForUser(uid, from: _windowFrom)
        .listen(
          (items) {
            if (!mounted) return;
            setState(() => _items = items);
          },
          onError: (_) {
            if (mounted) setState(() => _items = const []);
          },
        );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final uid = context.watch<app_auth.AuthProvider>().user?.uid;
    if (uid == _uid) return;
    _sub?.cancel();
    _uid = uid;
    _items = const [];
    _windowFrom = DateTime.now().subtract(const Duration(minutes: 60));
    if (uid != null) _subscribe(uid);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nextSession = FirestoreService.selectNextScheduledSession(
      _items,
      DateTime.now(),
    );
    if (nextSession == null) return const SizedBox.shrink();
    final user = context.watch<app_auth.AuthProvider>().user;
    if (user == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final minutesLeft = nextSession.scheduledAt!.difference(now).inMinutes;
    if (nextSession.scheduledAt!.difference(now) > appointmentEntryWindow ||
        minutesLeft < -60) {
      return const SizedBox.shrink();
    }
    final isStudent = nextSession.studentUid == user.uid;

    final palette = Theme.of(context).extension<AppPalette>();
    final reader = palette == null;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: (reader ? Colors.blue.shade800 : palette.info.withValues(alpha: 0.12)),
        borderRadius: BorderRadius.circular(12),
        boxShadow: reader ? [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ] : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.schedule, color: (reader ? Colors.white : palette.info)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'جلسة تسميع مجدولة تبدأ ${minutesLeft <= 0 ? "الآن" : "بعد $minutesLeft دقيقة"}',
                  style: TextStyle(
                    color: (reader ? Colors.white : palette.text),
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    fontFamily: 'Cairo',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isStudent
                ? 'المساعد: ${(nextSession.claimedBy != null ? (nextSession.pendingAcceptance?['assistantName'] ?? "مساعدك") : "بانتظار التأكيد")}'
                : 'الطالب: ${nextSession.studentName}',
            style: TextStyle(
              color: (reader ? Colors.white70 : palette.text),
              fontSize: 13,
              fontFamily: 'Cairo',
            ),
          ),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: () =>
                _startScheduledSession(context, nextSession, isStudent),
            style: ElevatedButton.styleFrom(
              backgroundColor: (reader ? Colors.white : palette.info),
              foregroundColor: (reader ? Colors.blue.shade800 : palette.onAccent),
              padding: const EdgeInsets.symmetric(vertical: 8),
            ),
            child: const Text(
              'دخول الغرفة',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontFamily: 'Cairo',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _startScheduledSession(
    BuildContext context,
    RecitationRequest req,
    bool isStudent,
  ) async {
    final sessionProv = context.read<SessionProvider>();
    final navigator = Navigator.of(context);

    try {
      String sessionId;
      if (isStudent) {
        sessionId = await sessionProv.studentAcceptsHelper(
          requestId: req.id,
          studentUid: req.studentUid,
          assistantUid: req.claimedBy!,
        );
      } else {
        // If assistant clicks first, we should just navigate to the session if it exists, or tell them to wait.
        // But for scheduled sessions, either party can create the session if it doesn't exist, OR the student creates it.
        // Actually, let's keep it simple: Student must create it.
        // Or better yet, whoever clicks first creates it. Let's make the Assistant also able to create it by bypassing studentAcceptsHelper, OR just wait.
        // To be safe without changing backend logic, tell assistant to wait for student.
        AppNotice.showGlobal(
          const SnackBar(
            content: Text('في انتظار دخول الطالب لتهيئة الجلسة...'),
          ),
        );
        return;
      }

      final SessionBoards pages;
      try {
        final session = sessionProv.activeSession;
        if (session == null || session.id != sessionId) {
          throw StateError(sessionBoardsError);
        }
        pages = await loadRequestedSessionBoards(session.segments);
      } catch (_) {
        AppNotice.showGlobal(const SnackBar(content: Text(sessionBoardsError)));
        return;
      }
      if (!navigator.mounted) return;
      navigator.push(
        MaterialPageRoute(
          builder: (context) => BoardViewerScreen(
            studentUid: req.studentUid,
            sessionMode: true,
            sessionId: sessionId,
            partId: pages.boards.first.partId,
            categoryMap: pages.categories,
            requiredBoards: pages.boards,
          ),
        ),
      );
    } catch (e) {
      AppNotice.showGlobal(SnackBar(content: Text('خطأ: $e')));
    }
  }
}
