// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

/// Microphone, chat and timer of a live session.
extension _SessionCommunication on _BoardViewerScreenState {
  Builder _buildSessionCommunicationTools() {
    return Builder(
      builder: (context) {
        final screenSize = MediaQuery.of(context).size;
        final dx = _sessionToolsPosition?.dx ?? (screenSize.width - 50.0);
        final dy = _sessionToolsPosition?.dy ?? (screenSize.height / 2 - 80.0);
        final safeDx = dx.clamp(
          0.0,
          math.max(0.0, screenSize.width - 45.0).toDouble(),
        );
        final safeDy = dy.clamp(
          0.0,
          math.max(0.0, screenSize.height - 120.0).toDouble(),
        );

        return Positioned(
          left: safeDx,
          top: safeDy,
          child: GestureDetector(
            onPanUpdate: (details) {
              setState(() {
                _sessionToolsPosition = Offset(
                  (_sessionToolsPosition?.dx ?? (screenSize.width - 50.0)) +
                      details.delta.dx,
                  (_sessionToolsPosition?.dy ??
                          (screenSize.height / 2 - 80.0)) +
                      details.delta.dy,
                );
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Colors.tealAccent.withValues(alpha: 0.3),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black45,
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Chat Button
                  if (sessionTextChatEnabled)
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        IconButton(
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          icon: const Icon(
                            Icons.chat_bubble_outline,
                            color: Colors.white,
                            size: 22,
                          ),
                          tooltip: 'محادثة التنسيق',
                          onPressed: _openSessionChat,
                        ),
                        if (_unreadMessagesCount > 0)
                          Positioned(
                            right: 4,
                            top: 4,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: Colors.red,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '$_unreadMessagesCount',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 8),
                  Container(height: 1, width: 30, color: Colors.white24),
                  const SizedBox(height: 8),
                  // Audio Call Button
                  Visibility(
                    visible: Env.voiceCallsEnabled,
                    child: Consumer<AudioCallService>(
                      builder: (context, audioService, child) {
                        IconData iconData;
                        Color iconColor;
                        String tooltip;

                        switch (audioService.status) {
                          case AudioCallStatus.connected:
                            iconData = audioService.isMuted
                                ? Icons.mic_off
                                : Icons.mic;
                            iconColor = audioService.isMuted
                                ? Colors.orange
                                : Colors.green;
                            tooltip = audioService.isMuted
                                ? 'إلغاء كتم الصوت'
                                : 'كتم الصوت';
                            break;
                          case AudioCallStatus.connecting:
                            iconData = Icons.more_horiz;
                            iconColor = Colors.yellow;
                            tooltip = 'جاري الاتصال الصوتي...';
                            break;
                          case AudioCallStatus.error:
                            iconData = Icons.mic_external_off;
                            iconColor = Colors.red;
                            tooltip = 'خطأ في الاتصال الصوتي';
                            break;
                          case AudioCallStatus.disconnected:
                            iconData = Icons.mic_none;
                            iconColor = Colors.grey;
                            tooltip = 'غير متصل';
                            break;
                          case AudioCallStatus.webUnsupported:
                            iconData = Icons.phonelink_erase;
                            iconColor = Colors.redAccent;
                            tooltip = 'غير مدعوم على المتصفح';
                            break;
                        }

                        return IconButton(
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          icon: Icon(iconData, color: iconColor, size: 22),
                          tooltip: tooltip,
                          onPressed: () {
                            if (audioService.status ==
                                AudioCallStatus.connected) {
                              audioService.toggleMute();
                              if (!widget.isAssistantMode) {
                                _sessionDocRef
                                    .update({
                                      'isStudentMuted': audioService.isMuted,
                                    })
                                    .catchError((_) {});
                              }
                            } else if (audioService.status ==
                                    AudioCallStatus.disconnected ||
                                audioService.status == AudioCallStatus.error) {
                              if (!widget.isAssistantMode) {
                                AppNotice.show(
                                  context,
                                  const SnackBar(
                                    content: Text(
                                      'المساعد هو من يقوم ببدء الاتصال الصوتي',
                                    ),
                                  ),
                                );
                                return;
                              }
                              showDialog(
                                context: context,
                                builder: _themedReaderDialog(
                                  (ctx) => AlertDialog(
                                    title: Row(
                                      children: [
                                        Icon(
                                          Icons.mic,
                                          color: AppPalette.of(ctx).accent,
                                        ),
                                        SizedBox(width: 8),
                                        Text(
                                          'بدء التسميع الصوتي',
                                          style: TextStyle(fontSize: 16),
                                        ),
                                      ],
                                    ),
                                    content: const Text(
                                      'لأفضل جودة للتسميع الحي نوصي باستخدام برامج الاتصال المرئية مثل ماسنجر أو زووم، وفي حال عدم توفرها لأي سبب يمكنك تفعيل المايك لإجراء اتصال داخل التطبيق.',
                                      style: TextStyle(height: 1.5),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('إلغاء'),
                                      ),
                                      ElevatedButton(
                                        onPressed: () {
                                          Navigator.pop(ctx);
                                          _sessionDocRef
                                              .update({'isMicRequested': true})
                                              .catchError((_) {});
                                          final uid = context
                                              .read<app_auth.AuthProvider>()
                                              .user
                                              ?.uid;
                                          final int numericUid =
                                              uid?.hashCode ?? 0;
                                          final settings = context
                                              .read<AppConfigProvider>()
                                              .settings;
                                          final agoraAppId =
                                              settings.agoraAppId;
                                          audioService.initEngineAndJoin(
                                            widget.sessionId ?? '',
                                            numericUid,
                                            agoraAppId,
                                          );
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppPalette.of(
                                            ctx,
                                          ).accent,
                                          foregroundColor: AppPalette.of(
                                            ctx,
                                          ).onAccent,
                                        ),
                                        child: const Text('تفعيل المايك'),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            } else if (audioService.status ==
                                AudioCallStatus.webUnsupported) {
                              showDialog(
                                context: context,
                                builder: _themedReaderDialog(
                                  (ctx) => AlertDialog(
                                    title: Text(
                                      'غير مدعوم على المتصفح',
                                      style: TextStyle(
                                        color: AppPalette.of(ctx).danger,
                                      ),
                                    ),
                                    content: const Text(
                                      'عذراً، ميزة الاتصال الصوتي المباشر داخل التطبيق غير مدعومة حالياً على متصفحات الويب.\n\n'
                                      'يرجى استخدام التطبيق على الهاتف (أندرويد أو آيفون) لتجربة أفضل، أو التنسيق مع المساعد لاستخدام أداة اتصال خارجية (مثل مكالمات الهاتف العادية أو تطبيقات أخرى).',
                                      textAlign: TextAlign.center,
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('حسناً'),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ), // Column
            ), // Container
          ), // GestureDetector
        ); // Positioned
      }, // builder
    );
  }

  Positioned _buildChatBanner() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: AnimatedSlide(
          offset: _chatBannerVisible ? Offset.zero : const Offset(0, -1),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: _chatBannerVisible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 300),
            child: GestureDetector(
              onTap: _openSessionChat,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF00695C), Color(0xFF004D40)],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF00BFA5).withValues(alpha: 0.45),
                      blurRadius: 18,
                      spreadRadius: 2,
                      offset: const Offset(0, 4),
                    ),
                  ],
                  border: Border.all(
                    color: const Color(0xFF80CBC4).withValues(alpha: 0.5),
                    width: 1.2,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.chat_bubble_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.isAssistantMode
                                ? 'رسالة من القارئ'
                                : 'رسالة من المساعد',
                            style: const TextStyle(
                              color: Color(0xFF80CBC4),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _chatBannerText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.close_rounded,
                      color: Colors.white.withValues(alpha: 0.6),
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showStudentMicRequestDialog() {
    showDialog(
      context: context,
      barrierDismissible: true /* changed for safety */,
      builder: _themedReaderDialog(
        (ctx) => AlertDialog(
          title: Text(
            'طلب بدء التسميع',
            style: TextStyle(color: AppPalette.of(ctx).accent),
          ),
          content: const Text('يطلب المساعد تفعيل المايك للبدء بالتسميع.'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
              },
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                final audioService = context.read<AudioCallService>();
                final uid = context.read<app_auth.AuthProvider>().user?.uid;
                final int numericUid = uid?.hashCode ?? 0;
                final settings = context.read<AppConfigProvider>().settings;
                final agoraAppId = settings.agoraAppId;
                await audioService.initEngineAndJoin(
                  widget.sessionId ?? '',
                  numericUid,
                  agoraAppId,
                );

                if (mounted &&
                    audioService.status == AudioCallStatus.webUnsupported) {
                  showDialog(
                    context: context,
                    builder: _themedReaderDialog(
                      (ctx) => AlertDialog(
                        title: Text(
                          'غير مدعوم على المتصفح',
                          style: TextStyle(color: AppPalette.of(ctx).danger),
                        ),
                        content: const Text(
                          'عذراً، ميزة الاتصال الصوتي المباشر داخل التطبيق غير مدعومة حالياً على متصفحات الويب.\n\n'
                          'يرجى استخدام التطبيق على الهاتف (أندرويد أو آيفون) لتجربة أفضل، أو التنسيق مع المساعد عبر الرسائل النصية لاستخدام وسيلة اتصال خارجية.',
                          textAlign: TextAlign.center,
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('حسناً'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPalette.of(ctx).accent,
                foregroundColor: AppPalette.of(ctx).onAccent,
              ),
              child: const Text('تفعيل المايك'),
            ),
          ],
        ),
      ),
    );
  }

  void _openSessionChat() {
    if (_isChatOpen) return;
    _chatBannerTimer?.cancel();
    setState(() {
      _unreadMessagesCount = 0;
      _chatBannerVisible = false;
      _isChatOpen = true;
    });
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: _themedReaderDialog(
        (context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
            ),
            decoration: BoxDecoration(
              color: AppPalette.of(context).card,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppPalette.of(context).accent.withValues(alpha: .12),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.chat, color: AppPalette.of(context).accent),
                      const SizedBox(width: 8),
                      Text(
                        'محادثة التنسيق',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: AppPalette.of(context).accent,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(
                          Icons.close,
                          color: AppPalette.of(context).accent,
                        ),
                        onPressed: () {
                          FocusScope.of(context).unfocus();
                          Navigator.pop(context);
                        },
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SessionChatWidget(
                    onTermsAccepted: () => unawaited(_listenForApprovedChat()),
                    sessionId: widget.sessionId!,
                    competitionId: widget.competitionId,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      if (mounted) {
        setState(() {
          _isChatOpen = false;
        });
        unawaited(_listenForApprovedChat());
      }
    });
  }

  void _showChatAlert(String text, {bool generic = false}) {
    if (!mounted || _isChatOpen) return;
    setState(() {
      _unreadMessagesCount = generic ? 1 : _unreadMessagesCount + 1;
      _chatBannerText = text;
      _chatBannerVisible = true;
    });
    HapticFeedback.mediumImpact();
    _chatBannerTimer?.cancel();
    _chatBannerTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _chatBannerVisible = false);
    });
  }

  void _checkChatActivity() {
    if (_chatActivity.takeAlert()) {
      _showChatAlert('رسالة جديدة في محادثة الجلسة', generic: true);
    }
  }

  void _initChatListener() {
    if (widget.sessionId == null) return;

    _sessionDocSubscription = _sessionDocRef
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snapshot) {
            if (!mounted) return;
            if (!snapshot.exists) return;
            final data = snapshot.data();
            if (data == null) return;
            if (sessionTextChatEnabled && !snapshot.metadata.isFromCache) {
              _chatActivity.observe(data, _currentUid);
              _checkChatActivity();
            }
            debugPrint(
              'DEBUG_SESSION: _sessionDocSubscription snapshot status=${data['status']}',
            );

            final audioService = context.read<AudioCallService>();

            if (!widget.isAssistantMode) {
              final isMicRequested = data['isMicRequested'] as bool? ?? false;
              if (Env.voiceCallsEnabled &&
                  isMicRequested &&
                  !_lastMicRequestedState &&
                  audioService.status == AudioCallStatus.disconnected) {
                _showStudentMicRequestDialog();
              } else if (!isMicRequested &&
                  _lastMicRequestedState &&
                  audioService.status == AudioCallStatus.connected) {
                audioService.leaveChannel();
              }
              _lastMicRequestedState = isMicRequested;
            }

            if (widget.isAssistantMode) {
              // ظƒط´ظپ ط¥ظ„ط؛ط§ط، ط§ظ„ط¬ظ„ط³ط© ظ…ظ† ظ‚ط¨ظ„ ط§ظ„ط·ط§ظ„ط¨
              final status = data['status'] as String?;
              debugPrint(
                'DEBUG_SESSION: _sessionDocSubscription assistant status=$status _isEndingSession=$_isEndingSession',
              );
              if (status == 'cancelled' && !_navigatingAway) {
                _draftProvider?.discardMistakeSession(this);
                final cancelledBy = data['cancelledBy'] as String?;
                if (cancelledBy == _currentUid)
                  return; // ط£ظ†ط§ ظ…ظ† ط£ظ„ط؛ظٹطھطŒ ظ„ط§ طھط¸ظ‡ط± ط±ط³ط§ظ„ط©
                _navigatingAway = true;
                AppNotice.show(
                  context,
                  const SnackBar(
                    content: Text('تم إلغاء الجلسة من قبل الطالب'),
                  ),
                );
                MushafScreen.navigateToMushafFromNavigatorKey(
                  navigatorKey.currentState,
                );
                return;
              }

              // ط­ط§ظ„ط© ط§ظ†طھط¸ط§ط± ط¯ط®ظˆظ„ ط§ظ„ط·ط§ظ„ط¨ ظ„ط¬ظ„ط³ط§طھ ط§ظ„ظ…ظ†ط§ظپط³ط© (ظپظ‚ط· ظ„ظ„ط¬ظ„ط³ط§طھ ط§ظ„ظ…ط­ط¯ظ‘ط«ط© ط°ط§طھ ط§ظ„ط¹ظ„ط§ظ…ط©)
              if (widget.competitionId != null &&
                  !_navigatingAway &&
                  !_isEndingSession) {
                final trackingEnabled =
                    data['studentJoinTrackingEnabled'] as bool? ?? false;
                final studentJoined = data['studentJoinedAt'] != null;
                if (trackingEnabled && status == 'active' && !studentJoined) {
                  if (!_isWaitingForStudent) {
                    setState(() => _isWaitingForStudent = true);
                  }
                } else if (_isWaitingForStudent) {
                  setState(() => _isWaitingForStudent = false);
                }
              }

              final isStudentMuted = data['isStudentMuted'] as bool? ?? false;
              if (isStudentMuted && !_lastStudentMutedState) {
                AppNotice.show(
                  context,
                  const SnackBar(
                    content: Text('الطالب قام بكتم المايك مؤقتاً'),
                  ),
                );
              }
              _lastStudentMutedState = isStudentMuted;
            }
          },
          onError: (error) {
            debugPrint('DEBUG_SESSION: _sessionDocSubscription error: $error');
          },
          onDone: () {
            debugPrint('DEBUG_SESSION: _sessionDocSubscription stream done');
          },
        );

    if (sessionTextChatEnabled) {
      unawaited(_listenForApprovedChat());
    }
  }

  Future<void> _listenForApprovedChat() async {
    if (!sessionTextChatEnabled ||
        _currentUid.isEmpty ||
        _chatSubscription != null) {
      return;
    }
    final currentTimestamp = Timestamp.now();
    Map<String, dynamic>? agreement;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(_currentUid)
          .collection('agreements')
          .doc('sessionChat')
          .get(const GetOptions(source: Source.server));
      agreement = snapshot.data();
    } on FirebaseException {
      // A failed agreement lookup never permits reading messages.
    }
    if (!mounted || _chatSubscription != null) return;
    _chatActivity.approved = hasCurrentSessionChatAgreement(agreement);
    _checkChatActivity();
    if (_chatActivity.approved != true) return;
    _chatSubscription = _sessionDocRef
        .collection('messages')
        .where('createdAt', isGreaterThan: currentTimestamp)
        .snapshots()
        .listen(
          (snapshot) {
            if (!mounted ||
                snapshot.metadata.isFromCache ||
                !hasCurrentSessionChatAgreement(agreement)) {
              return;
            }
            for (var change in snapshot.docChanges) {
              if (change.type == DocumentChangeType.added) {
                final data = change.doc.data();
                if (data != null && data['senderUid'] != _currentUid) {
                  final text = data['text'];
                  _showChatAlert(text is String ? text : 'رسالة جديدة');
                }
              }
            }
          },
          onError: (Object error) {
            _chatBannerTimer?.cancel();
            if (mounted) {
              setState(() {
                _unreadMessagesCount = 0;
                _chatBannerText = '';
                _chatBannerVisible = false;
              });
            }
          },
        );
  }

  Widget _buildSessionTimer() {
    final minutes = (_sessionSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_sessionSeconds % 60).toString().padLeft(2, '0');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.timer, color: Colors.redAccent, size: 14),
          const SizedBox(width: 4),
          Text(
            "$minutes:$seconds",
            style: const TextStyle(
              color: Colors.redAccent,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
