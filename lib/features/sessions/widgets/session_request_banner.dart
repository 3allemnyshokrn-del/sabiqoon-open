import 'dart:async';

import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';
import '../session_boards.dart';
import '../../../providers/session_provider.dart';
import '../../../providers/auth_provider.dart' as app_auth;
import '../../../core/models/models.dart';
import '../../../core/services/firestore_service.dart';
import '../../boards/board_viewer_screen.dart';
import '../../../core/ui/app_notice.dart';

class SessionRequestBanner extends StatefulWidget {
  final bool hideWaiting;

  /// Shows only unaccepted appointments that are still ahead. The reader shows
  /// everything else, so a booking made days before never sits over the page.
  final bool appointmentsOnly;
  const SessionRequestBanner({
    super.key,
    this.hideWaiting = false,
    this.appointmentsOnly = false,
  });

  @override
  State<SessionRequestBanner> createState() => _SessionRequestBannerState();
}

class _SessionRequestBannerState extends State<SessionRequestBanner> {
  String? _uid;
  StreamSubscription<List<RecitationRequest>>? _sub;
  List<RecitationRequest> _requests = const [];
  bool _loaded = false;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final uid = context.watch<app_auth.AuthProvider>().user?.uid;
    if (uid == _uid) return;
    _sub?.cancel();
    _uid = uid;
    _requests = const [];
    _loaded = false;
    if (uid != null) {
      _sub = context
          .read<SessionProvider>()
          .openRecitationRequestsForStudent(uid)
          .listen(
            (list) {
              if (!mounted) return;
              setState(() {
                _requests = list;
                _loaded = true;
              });
            },
            onError: (_) {
              if (mounted) {
                setState(() {
                  _requests = const [];
                  _loaded = true;
                });
              }
            },
          );
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_uid == null || !_loaded) return const SizedBox.shrink();
    final now = DateTime.now();
    bool isFutureAppointment(RecitationRequest request) =>
        request.pendingAcceptance == null &&
        request.scheduledAt != null &&
        request.scheduledAt!.difference(now) > appointmentEntryWindow;
    final request = FirestoreService.selectStudentRecitationRequest(
      _requests
          .where((r) => isFutureAppointment(r) == widget.appointmentsOnly)
          .toList(),
      now,
    );
    if (request == null || request.status == 'claimed') {
      return const SizedBox.shrink();
    }

    if (request.pendingAcceptance != null) {
      final pending = request.pendingAcceptance!;
      final expiresAt = FirestoreService.parseAcceptanceExpiry(
        pending['expiresAt'],
      );
      final assistantName = pending['assistantName'] ?? 'مساعد';
      final assistantUid = pending['assistantUid'] as String;
      if (expiresAt != null && expiresAt.isAfter(DateTime.now())) {
        return ReaderAlertFrame(
          child: _PendingAcceptanceBanner(
            key: ValueKey('${request.id}:$assistantUid'),
            requestId: request.id,
            assistantUid: assistantUid,
            assistantName: assistantName,
            expiresAt: expiresAt,
            studentUid: _uid!,
          ),
        );
      }
    }

    if (widget.hideWaiting) return const SizedBox.shrink();
    if (!widget.appointmentsOnly) {
      return _WaitingPill(onTap: () => _cancelRequest(context, request.id));
    }
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 44),
        backgroundColor: Colors.teal.shade800,
        foregroundColor: Colors.white,
      ),
      onPressed: () => _cancelRequest(context, request.id),
      icon: const SizedBox.square(dimension: 16, child: CircularProgressIndicator(
        strokeWidth: 2, color: Colors.white,
      )),
      label: const Text('موعدك بانتظار القبول'),
    );
  }

  Future<void> _cancelRequest(BuildContext context, String requestId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppThemed(child: Builder(builder: (themedContext) => AlertDialog(
        title: const Text(
          'تأكيد الإلغاء',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Cairo'),
        ),
        content: const Text(
          'هل أنت متأكد من رغبتك في إلغاء طلب التسميع الحالي؟',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Cairo'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('تراجع', style: TextStyle(fontFamily: 'Cairo')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(themedContext).danger),
            child: Text(
              'نعم، إلغاء',
              style: TextStyle(color: AppPalette.of(themedContext).onAccent, fontFamily: 'Cairo'),
            ),
          ),
        ],
      ))),
    );

    if (confirmed == true) {
      if (!context.mounted) return;
      await context.read<SessionProvider>().cancelRecitationRequest(requestId);
    }
  }
}

/// Centres an alert over the reader without stretching it on wide screens.
class ReaderAlertFrame extends StatelessWidget {
  const ReaderAlertFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: child,
      ),
    ),
  );
}

/// Takes the place of the request button in the row under the page, so a long
/// wait never hides a line. A new request would replace this one anyway.
class _WaitingPill extends StatelessWidget {
  const _WaitingPill({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: Semantics(
      button: true,
      label: 'طلبك قيد الانتظار، اضغط للإلغاء',
      excludeSemantics: true,
      child: Material(
        color: Colors.teal.shade800,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: const SizedBox(
            width: 170,
            height: 40,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox.square(
                  dimension: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
                SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'طلبك قيد الانتظار',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        height: 1.4,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _PendingAcceptanceBanner extends StatefulWidget {
  final String requestId;
  final String assistantUid;
  final String assistantName;
  final DateTime expiresAt;
  final String studentUid;

  const _PendingAcceptanceBanner({
    super.key,
    required this.requestId,
    required this.assistantUid,
    required this.assistantName,
    required this.expiresAt,
    required this.studentUid,
  });

  @override
  State<_PendingAcceptanceBanner> createState() =>
      _PendingAcceptanceBannerState();
}

class _PendingAcceptanceBannerState extends State<_PendingAcceptanceBanner> {
  bool _isProcessing = false;

  // Created once per banner state (not in build), so parent rebuilds do not
  // restart the countdown.
  late final Stream<int> _countdown = Stream<int>.periodic(
    const Duration(seconds: 1),
    (_) => widget.expiresAt.difference(DateTime.now()).inSeconds,
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Colors.teal.shade700,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'لقد قبِل المساعد ${widget.assistantName} طلبك!',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 14,
              fontFamily: 'Cairo',
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'هل تود بدء الجلسة الآن؟',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 8),
          StreamBuilder<int>(
            stream: _countdown,
            builder: (context, snapshot) {
              final secondsLeft =
                  snapshot.data ??
                  widget.expiresAt.difference(DateTime.now()).inSeconds;
              if (secondsLeft <= 0) {
                return const Text(
                  'انتهى الوقت...',
                  style: TextStyle(color: Colors.white70),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(
                    value: secondsLeft / 300.0,
                    backgroundColor: Colors.white24,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Colors.greenAccent,
                    ),
                  ),
                  const SizedBox(height: 8),
                Column(
                    children: [
                      Text(
                        'متبقي $secondsLeft ثانية',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton(
                            onPressed: _isProcessing ? null : _reject,
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white70,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                            ),
                            child: const Text(
                              'اعتذار',
                              style: TextStyle(fontFamily: 'Cairo'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: _isProcessing ? null : _accept,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.teal.shade700,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 4,
                              ),
                            ),
                            child: _isProcessing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text(
                                    'بدء الجلسة',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontFamily: 'Cairo',
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _reject() async {
    setState(() => _isProcessing = true);
    try {
      await context.read<SessionProvider>().studentRejectsHelper(
        requestId: widget.requestId,
        rejectedAssistantUid: widget.assistantUid,
      );
    } catch (e) {
      if (mounted) {
        AppNotice.show(context, SnackBar(content: Text('خطأ: $e')));
      }
    }
    if (mounted) setState(() => _isProcessing = false);
  }

  Future<void> _accept() async {
    setState(() => _isProcessing = true);
    final navigator = Navigator.of(context);
    final sessionProv = context.read<SessionProvider>();
    try {
      final sessionId = await sessionProv.studentAcceptsHelper(
        requestId: widget.requestId,
        studentUid: widget.studentUid,
        assistantUid: widget.assistantUid,
      );
      if (sessionId.isNotEmpty) {
        final SessionBoards pages;
        try {
          final session = sessionProv.activeSession;
          if (session == null || session.id != sessionId) {
            throw StateError(sessionBoardsError);
          }
          pages = await loadRequestedSessionBoards(session.segments);
        } catch (_) {
          AppNotice.showGlobal(const SnackBar(content: Text(sessionBoardsError)));
          if (mounted) setState(() => _isProcessing = false);
          return;
        }
        if (!navigator.mounted) return;
        navigator.push(
          MaterialPageRoute(
            builder: (context) => BoardViewerScreen(
              sessionId: sessionId,
              sessionMode: true,
              partId: pages.boards.first.partId,
              categoryMap: pages.categories,
              requiredBoards: pages.boards,
              studentUid: widget.studentUid,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context, SnackBar(content: Text('خطأ: $e')));
      }
    }
    if (mounted) setState(() => _isProcessing = false);
  }
}
