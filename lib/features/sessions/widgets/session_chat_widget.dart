import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_themed.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../core/ui/app_notice.dart';
import 'session_chat_safety.dart';

enum _SessionChatAction { manageBlock, report }

class SessionChatWidget extends StatefulWidget {
  final String sessionId;
  final String? competitionId;
  final VoidCallback? onTermsAccepted;

  const SessionChatWidget({
    super.key,
    required this.sessionId,
    this.competitionId,
    this.onTermsAccepted,
  });

  @override
  State<SessionChatWidget> createState() => _SessionChatWidgetState();
}

class _SessionChatWidgetState extends State<SessionChatWidget> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final String _currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
  bool _isSending = false;
  bool _safetyAgreementAccepted = false;
  bool _safetyAgreementLookupComplete = false;
  bool _safetyAgreementChecked = false;
  bool _chatTermsChecked = false;
  bool _chatTermsAccepted = false;
  bool _chatStreamServerConfirmed = false;
  late final Stream<QuerySnapshot> _messages = _sessionDoc
      .collection('messages')
      .orderBy('createdAt', descending: true)
      .limit(20)
      .snapshots(includeMetadataChanges: true);

  DocumentReference get _sessionDoc {
    if (widget.competitionId != null) {
      return FirebaseFirestore.instance
          .collection('competitions')
          .doc(widget.competitionId)
          .collection('sessions')
          .doc(widget.sessionId);
    }
    return FirebaseFirestore.instance
        .collection('sessions')
        .doc(widget.sessionId);
  }

  DocumentReference<Map<String, dynamic>> _blockedUserDoc(String uid) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(_currentUid)
        .collection('blockedUsers')
        .doc(uid);
  }

  DocumentReference<Map<String, dynamic>> get _safetyAgreementDoc {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(_currentUid)
        .collection('agreements')
        .doc('sessionChat');
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadChatTerms());
  }

  // Chat is open to every account that accepted the current chat terms.
  Future<void> _loadChatTerms() async {
    if (_currentUid.isEmpty) {
      if (mounted) setState(() => _chatTermsChecked = true);
      _showNotice('لا تتوفر الدردشة لهذا الحساب في الوقت الحالي.');
      return;
    }
    try {
      final snapshot = await _safetyAgreementDoc.get(
        const GetOptions(source: Source.server),
      );
      if (!mounted) return;
      setState(() {
        _chatTermsChecked = true;
        _chatTermsAccepted = hasCurrentSessionChatAgreement(snapshot.data());
        if (_chatTermsAccepted) _safetyAgreementAccepted = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _chatTermsChecked = true;
        _chatTermsAccepted = false;
      });
      _showNotice('تعذر التحقق من إتاحة الدردشة. لم يتم تحميل الرسائل.');
    }
  }

  Future<void> _acceptTermsToOpenChat() async {
    final accepted = await _ensureSafetyAgreement();
    if (!mounted || !accepted) return;
    setState(() => _chatTermsAccepted = true);
    widget.onTermsAccepted?.call();
  }

  void _closeChat(String notice) {
    if (!mounted || !_chatTermsAccepted) return;
    setState(() {
      _chatTermsAccepted = false;
      _chatStreamServerConfirmed = false;
      _safetyAgreementAccepted = false;
      _safetyAgreementLookupComplete = false;
    });
    _showNotice(notice);
  }

  void _setChatStreamServerConfirmation(bool confirmed) {
    if (_chatStreamServerConfirmed == confirmed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _chatStreamServerConfirmed == confirmed) return;
      setState(() => _chatStreamServerConfirmed = confirmed);
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _showNotice(String message) {
    if (!mounted) return;
    AppNotice.show(context, SnackBar(content: Text(message)));
  }

  Future<bool> _ensureSafetyAgreement() async {
    if (_safetyAgreementAccepted) return true;
    if (!_safetyAgreementLookupComplete) {
      try {
        final snapshot = await _safetyAgreementDoc.get(
          const GetOptions(source: Source.server),
        );
        if (!mounted) return false;
        _safetyAgreementLookupComplete = true;
        if (hasCurrentSessionChatAgreement(snapshot.data())) {
          _safetyAgreementAccepted = true;
          return true;
        }
      } catch (_) {
        _showNotice('تعذر التحقق من موافقتك على إرشادات الدردشة. حاول مجددًا.');
        return false;
      }
    }

    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AppThemed(child: StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('إرشادات الدردشة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'استخدم الدردشة للتواصل المرتبط بالجلسة. الإساءة ومشاركة المعلومات الشخصية ممنوعتان. يمكنك حظر المستخدم أو الإبلاغ عن رسالته.',
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _safetyAgreementChecked,
                onChanged: (value) => setDialogState(
                  () => _safetyAgreementChecked = value ?? false,
                ),
                title: const Text('أوافق على إرشادات الدردشة.'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('ليس الآن'),
            ),
            FilledButton(
              onPressed: _safetyAgreementChecked
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: const Text('أوافق وأتابع'),
            ),
          ],
        ),
      )),
    );
    if (accepted != true) {
      _safetyAgreementChecked = false;
      _safetyAgreementLookupComplete = false;
      return false;
    }

    try {
      await _safetyAgreementDoc.set({
        'version': sessionChatSafetyTermsVersion,
        'acceptedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      _safetyAgreementAccepted = true;
      return true;
    } catch (_) {
      _safetyAgreementChecked = false;
      _safetyAgreementLookupComplete = false;
      _showNotice('تعذر حفظ موافقتك. لم تُرسل الرسالة؛ حاول مجددًا.');
      return false;
    }
  }

  Future<void> _sendMessage() async {
    if (_isSending || _currentUid.isEmpty) return;
    final text = _messageController.text.trim();
    if (text.isEmpty) return;
    if (!_chatTermsAccepted || !_chatStreamServerConfirmed) {
      _showNotice('تعذر التحقق من إتاحة الدردشة. لم تُرسل الرسالة.');
      return;
    }

    setState(() => _isSending = true);
    try {
      if (!await _ensureSafetyAgreement() || !mounted) return;
      await _sessionDoc.collection('messages').add({
        'senderUid': _currentUid,
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (mounted && _messageController.text.trim() == text) {
        _messageController.clear();
      }
    } catch (_) {
      _safetyAgreementAccepted = false;
      _safetyAgreementLookupComplete = false;
      _showNotice(
        'تعذر إرسال الرسالة. احتفظنا بالنص لتتمكن من المحاولة مجددًا.',
      );
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AppThemed(child: AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(confirmLabel),
              ),
            ],
          )),
        ) ??
        false;
  }

  Future<void> _manageBlock(String targetUid) async {
    try {
      final blockRef = _blockedUserDoc(targetUid);
      final blocked = (await blockRef.get()).exists;
      if (!mounted) return;
      final confirmed = await _confirmAction(
        title: blocked ? 'إلغاء الحظر' : 'حظر المستخدم',
        message: blocked
            ? 'هل تريد إلغاء حظر هذا المستخدم؟'
            : 'هل تريد حظر هذا المستخدم؟ سيمنع الحظر إرسال رسائل جديدة بين الحسابين، وستبقى الرسائل السابقة مرئية.',
        confirmLabel: blocked ? 'إلغاء الحظر' : 'حظر',
      );
      if (!confirmed || !mounted) return;
      if (blocked) {
        await blockRef.delete();
        _showNotice('تم إلغاء الحظر.');
      } else {
        await blockRef.set({'blockedAt': FieldValue.serverTimestamp()});
        _showNotice('تم حظر المستخدم.');
      }
    } catch (_) {
      _showNotice('تعذر تحديث إعداد الحظر. حاول مجددًا.');
    }
  }

  Future<SessionChatReportReason?> _chooseReportReason() async {
    SessionChatReportReason? selected;
    return showDialog<SessionChatReportReason>(
      context: context,
      builder: (dialogContext) => AppThemed(child: StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          Widget reasonOption(SessionChatReportReason reason, String label) {
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                selected == reason
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              title: Text(label),
              onTap: () => setDialogState(() => selected = reason),
            );
          }

          return AlertDialog(
            title: const Text('الإبلاغ عن رسالة'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('اختر سببًا. سيصل البلاغ إلى فريق مراجعة التطبيق.'),
                reasonOption(
                  SessionChatReportReason.harassment,
                  'إساءة أو مضايقة',
                ),
                reasonOption(
                  SessionChatReportReason.personalInformation,
                  'معلومات شخصية',
                ),
                reasonOption(SessionChatReportReason.spam, 'رسائل مزعجة'),
                reasonOption(SessionChatReportReason.other, 'سبب آخر'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: selected == null
                    ? null
                    : () => Navigator.pop(dialogContext, selected),
                child: const Text('إرسال البلاغ'),
              ),
            ],
          );
        },
      )),
    );
  }

  Future<void> _reportMessage(String messageId) async {
    final reason = await _chooseReportReason();
    if (reason == null || !mounted) return;
    try {
      final response =
          await FirebaseFunctions.instanceFor(region: 'us-central1')
              .httpsCallable('reportSessionChatMessage')
              .call(
                sessionChatReportPayload(
                  sessionId: widget.sessionId,
                  competitionId: widget.competitionId,
                  messageId: messageId,
                  reason: reason,
                ),
              );
      if (response.data is! Map || response.data['status'] != 'received') {
        throw StateError('Invalid report acknowledgement');
      }
      _showNotice('تم استلام البلاغ.');
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'permission-denied' ||
          error.code == 'failed-precondition') {
        _showNotice('لا يمكن إرسال بلاغ عن هذه الرسالة من هذا الحساب.');
      } else {
        _showNotice('تعذر إرسال البلاغ. حاول مجددًا.');
      }
    } catch (_) {
      _showNotice('تعذر إرسال البلاغ. حاول مجددًا.');
    }
  }

  Future<void> _handleSafetyAction(
    _SessionChatAction action,
    String senderUid,
    String messageId,
  ) async {
    if (!canOfferSessionChatActions(
      currentUid: _currentUid,
      senderUid: senderUid,
    )) {
      return;
    }
    if (action == _SessionChatAction.manageBlock) {
      await _manageBlock(senderUid);
    } else {
      await _reportMessage(messageId);
    }
  }

  Widget _messageSafetyMenu(String senderUid, String messageId) {
    if (!canOfferSessionChatActions(
      currentUid: _currentUid,
      senderUid: senderUid,
    )) {
      return const SizedBox.shrink();
    }
    return AppThemed(child: PopupMenuButton<_SessionChatAction>(
      iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
      tooltip: 'خيارات سلامة الدردشة',
      onSelected: (action) => _handleSafetyAction(action, senderUid, messageId),
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: _SessionChatAction.manageBlock,
          child: Text('حظر / إلغاء الحظر'),
        ),
        PopupMenuItem(
          value: _SessionChatAction.report,
          child: Text('الإبلاغ عن الرسالة'),
        ),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (!_chatTermsChecked) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!_chatTermsAccepted) {
      return _buildTermsPrompt();
    }
    return _buildApprovedChat();
  }

  Widget _buildTermsPrompt() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'لفتح دردشة الجلسة يجب الاطلاع على الإرشادات والموافقة عليها.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _acceptTermsToOpenChat,
              child: const Text('عرض الإرشادات والموافقة'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildApprovedChat() {
    final palette = AppPalette.of(context);
    return Column(
      children: [
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: _messages,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _closeChat(
                    'تعذر التحقق من إتاحة الدردشة. أُغلقت المحادثة.',
                  );
                });
                return const Center(
                  child: Text('تعذر تحميل المحادثة. أُغلقت المحادثة.'),
                );
              }
              if (snapshot.hasData && snapshot.data!.metadata.isFromCache) {
                _setChatStreamServerConfirmation(false);
                return const Center(
                  child: Text('اتصل بالإنترنت للتحقق من حداثة المحادثة.'),
                );
              }
              if (snapshot.hasData) {
                _setChatStreamServerConfirmation(true);
              }
              if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                return Center(
                  child: Text(
                    'لا توجد رسائل حتى الآن.\nابدأ المحادثة لتنسيق الجلسة!',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: palette.mutedText),
                  ),
                );
              }

              final docs = snapshot.data!.docs;
              return ListView.builder(
                controller: _scrollController,
                reverse: true,
                itemCount: docs.length,
                padding: const EdgeInsets.all(8),
                itemBuilder: (context, index) {
                  final document = docs[index];
                  final data = document.data() as Map<String, dynamic>;
                  final senderUid = data['senderUid'] is String
                      ? data['senderUid'] as String
                      : '';
                  final isMe = senderUid == _currentUid;
                  final text = data['text'] is String
                      ? data['text'] as String
                      : '';
                  final rawCreatedAt = data['createdAt'];
                  final createdAt = rawCreatedAt is Timestamp
                      ? rawCreatedAt
                      : null;
                  final timeString = createdAt != null
                      ? DateFormat('hh:mm a').format(createdAt.toDate())
                      : '';

                  return Align(
                    alignment: isMe
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    child: Container(
                      margin: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 8,
                      ),
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 12,
                      ),
                      decoration: BoxDecoration(
                        color: isMe
                            ? palette.track
                            : palette.cardAlt,
                        borderRadius: BorderRadius.circular(12).copyWith(
                          bottomLeft: isMe
                              ? const Radius.circular(0)
                              : const Radius.circular(12),
                          bottomRight: isMe
                              ? const Radius.circular(12)
                              : const Radius.circular(0),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  text,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: palette.text,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  timeString,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: palette.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (canOfferSessionChatActions(
                            currentUid: _currentUid,
                            senderUid: senderUid,
                          ))
                            _messageSafetyMenu(senderUid, document.id),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: palette.card,
            border: Border(top: BorderSide(color: palette.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _messageController,
                  decoration: const InputDecoration(
                    hintText: 'اكتب رسالة...',
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(horizontal: 16),
                  ),
                  maxLength: 2000,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  enabled: _chatStreamServerConfirmed,
                  onSubmitted: (_) => _sendMessage(),
                ),
              ),
              IconButton(
                icon: _isSending
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.send, color: palette.accent),
                onPressed: _isSending || !_chatStreamServerConfirmed
                    ? null
                    : _sendMessage,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
