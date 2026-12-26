import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';
import '../../providers/session_provider.dart';
import '../../core/models/session.dart';
import 'recitation_session_screen.dart';
import '../../core/ui/app_notice.dart';

class SessionStatusScreen extends StatefulWidget {
  final String sessionId;
  final int partNumber;
  final String? studentName;

  const SessionStatusScreen({
    super.key,
    required this.sessionId,
    required this.partNumber,
    this.studentName,
  });

  @override
  State<SessionStatusScreen> createState() => _SessionStatusScreenState();
}

class _SessionStatusScreenState extends State<SessionStatusScreen> {
  Timer? _loadTimer;
  bool _timedOut = false;
  bool _navigated = false;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    _listenToSession();
    _loadTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _timedOut = true);
    });
  }

  @override
  void dispose() {
    _loadTimer?.cancel();
    super.dispose();
  }

  void _listenToSession() {
    final sessionProvider = context.read<SessionProvider>();
    sessionProvider.listenToSession(widget.sessionId, '');
  }

  String _formatDateTime(DateTime dt) {
    return '${dt.day}/${dt.month}/${dt.year} - ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildAssistantActionButtons(BuildContext context, Session session) {
    final palette = AppPalette.of(context);
    debugPrint('DEBUG _buildAssistantButtons called with: status=${session.status.name}, response=${session.assistantResponse.name}');
    return Column(
      children: [
        Text(
          'لديك طلب تسميع جديد!',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: palette.accent),
        ),
        const SizedBox(height: 16),
        if (_isProcessing)
          const CircularProgressIndicator()
        else
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              ElevatedButton.icon(
                onPressed: () => _acceptSession(context),
                icon: const Icon(Icons.check),
                label: const Text('قبول'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: palette.success,
                  foregroundColor: palette.onAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _rejectSession(context),
                icon: const Icon(Icons.close),
                label: const Text('رفض'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.danger,
                  side: BorderSide(color: palette.danger),
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _acceptSession(BuildContext context) async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      await context.read<SessionProvider>().acceptSession(widget.sessionId);
      if (context.mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text('تم قبول الطلب بنجاح!')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        AppNotice.show(context,
          SnackBar(content: Text('حدث خطأ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _rejectSession(BuildContext context) async {
    if (_isProcessing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppThemed(child: Builder(builder: (themedContext) => AlertDialog(
        title: const Text('رفض الطلب'),
        content: const Text('هل أنت متأكد من رفض طلب التسميع؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(themedContext).danger),
            child: const Text('رفض'),
          ),
        ],
      ))),
    );
    if (confirmed != true) return;

    setState(() => _isProcessing = true);
    try {
      if (!context.mounted) return;
      await context.read<SessionProvider>().rejectSession(widget.sessionId);
      if (context.mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (context.mounted) {
        AppNotice.show(context,
          SnackBar(content: Text('حدث خطأ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final sessionProvider = context.watch<SessionProvider>();
    final session = sessionProvider.activeSession;

    if (session == null || session.id != widget.sessionId) {
      if (_timedOut) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text('هذه الجلسة لم تعد متاحة')),
        );
      }
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    // Auto-navigate only when session is active (accepted by assistant)
    if (session.status == SessionStatus.active && !_navigated) {
      _navigated = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => RecitationSessionScreen(
              sessionId: widget.sessionId,
              studentUid: session.studentUid,
              studentName: widget.studentName ?? 'الطالب',
              segments: session.segments,
              partNumber: widget.partNumber,
            ),
          ),
        );
      });
    }

    return PopScope(
      canPop: session.status != SessionStatus.active,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.studentName != null
                ? 'جلسة مع ${widget.studentName}'
                : 'حالة الجلسة - الجزء ${widget.partNumber}',
          ),
          automaticallyImplyLeading: session.status != SessionStatus.active,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(
                _getStatusIcon(session.status),
                size: 80,
                color: _getStatusColor(session.status),
              ),
              const SizedBox(height: 24),
              Text(
                session.statusLabel,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),

              // Auto-navigate message
              if (session.status == SessionStatus.active) ...[
                const SizedBox(height: 20),
                Text(
                  'جاري فتح الصفحة...',
                  style: TextStyle(fontSize: 16, color: palette.mutedText),
                ),
                const SizedBox(height: 20),
                const CircularProgressIndicator(),
              ],

              // عرض الموعد المقترح (old flow)
              if (session.proposedTime != null)
                Card(
                  child: ListTile(
                    leading: Icon(Icons.calendar_today, color: palette.accent),
                    title: const Text('الموعد المقترح'),
                    subtitle: Text(_formatDateTime(session.proposedTime!)),
                  ),
                ),

              // عرض رد المساعد (old flow)
              if (session.assistantResponse == AssistantResponse.rescheduled &&
                  session.assistantProposedTime != null)
                Card(
                  color: palette.warning.withValues(alpha: 0.12),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(Icons.swap_horiz, color: palette.warning),
                            SizedBox(width: 8),
                            Text(
                              'المساعد اقترح موعداً آخر:',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _formatDateTime(session.assistantProposedTime!),
                          style: TextStyle(
                            fontSize: 18,
                            color: palette.warning,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            ElevatedButton.icon(
                              onPressed: () {
                                sessionProvider.studentAcceptReschedule(
                                  widget.sessionId,
                                );
                              },
                              icon: const Icon(Icons.check),
                              label: const Text('موافق'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: palette.success,
                                foregroundColor: palette.onAccent,
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(context);
                              },
                              icon: const Icon(Icons.close),
                              label: const Text('أرسل طلباً آخر'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: palette.danger,
                                side: BorderSide(color: palette.danger),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

              if (session.message != null && session.message!.isNotEmpty)
                Card(
                  child: ListTile(
                    leading: Icon(Icons.message, color: palette.info),
                    title: const Text('رسالتك'),
                    subtitle: Text(session.message!),
                  ),
                ),

              const SizedBox(height: 30),

              // أزرار حسب الحالة (pending - مساعد لم يقبل بعد)
              if (session.status == SessionStatus.pending &&
                  session.assistantResponse == AssistantResponse.none) ...[
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                // Debug info
                Text(
                  'DEBUG: status=${session.status.name}, response=${session.assistantResponse.name}',
                  style: TextStyle(fontSize: 12, color: palette.mutedText),
                ),
                const SizedBox(height: 8),
                _buildAssistantActionButtons(context, session),
              ],

              if (session.status == SessionStatus.completed) ...[
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () {
                    sessionProvider.clearSession();
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  },
                  child: const Text('العودة للصفحات'),
                ),
              ],

              if (session.status == SessionStatus.rejected ||
                  (session.assistantResponse == AssistantResponse.rejected)) ...[
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () {
                    sessionProvider.clearSession();
                    Navigator.pop(context);
                  },
                  child: const Text('حاول مرة أخرى'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Color _getStatusColor(SessionStatus status) {
    final palette = AppPalette.of(context);
    switch (status) {
      case SessionStatus.pending:
        return palette.warning;
      case SessionStatus.active:
        return palette.success;
      case SessionStatus.completed:
        return palette.info;
      case SessionStatus.rejected:
        return palette.danger;
      case SessionStatus.cancelled:
        return palette.mutedText;
    }
  }

  IconData _getStatusIcon(SessionStatus status) {
    switch (status) {
      case SessionStatus.pending:
        return Icons.hourglass_empty;
      case SessionStatus.active:
        return Icons.play_circle;
      case SessionStatus.completed:
        return Icons.check_circle;
      case SessionStatus.rejected:
        return Icons.cancel;
      case SessionStatus.cancelled:
        return Icons.cancel_outlined;
    }
  }
}
