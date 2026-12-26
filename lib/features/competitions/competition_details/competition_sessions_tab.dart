part of '../competition_details_screen.dart';

/// The sessions tab.
extension _CompetitionSessionsTab on _CompetitionDetailsScreenState {
  Widget _buildSessionsTab(Competition comp, String currentUserId) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _sessionsStreamFor(comp.id),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          debugPrint(
            'Competition sessions failed to load: ${snapshot.error.runtimeType}',
          );
          return Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'تعذّر تحميل طلبات التسميع. تحقّق من الاتصال ثم أعد فتح الصفحة.',
                key: ValueKey('competition-sessions-error'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppPalette.of(context).warning,
                  fontSize: 13,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Text(
              'لا توجد طلبات تسميع أو جلسات نشطة حالياً في هذه المنافسة',
              style: TextStyle(
                color: AppPalette.of(context).mutedText,
                fontSize: 13,
                fontFamily: 'Cairo',
              ),
            ),
          );
        }

        final docs = snapshot.data!.docs;
        final mayHaveMore = docs.length >= _sessionsLimit;
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length + (mayHaveMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == docs.length) {
              return Center(
                child: TextButton(
                  onPressed: _showMoreSessions,
                  child: Text(
                    'عرض المزيد من الطلبات',
                    style: TextStyle(
                      color: AppPalette.of(context).accent,
                      fontFamily: 'Cairo',
                    ),
                  ),
                ),
              );
            }
            final doc = docs[index];
            final sData = doc.data();
            final studentId = sData['studentId'] ?? '';
            final verifierId = sData['verifierId'] ?? '';
            final status = sData['status'] ?? 'pending';
            final startPage = sData['startPage'] ?? 1;
            final endPage = sData['endPage'] ?? 1;
            final isSelf = studentId == currentUserId;
            final isVerifier = verifierId == currentUserId;

            // إخفاء الجلسات النشطة التي لا تخص المستخدم الحالي (لا هو طالب ولا هو المساعد)
            if (status == 'active' && !isSelf && !isVerifier) {
              return const SizedBox.shrink();
            }

            final targetAssistantUid = (sData['targetAssistantUid'] as String?)
                ?.trim();
            final targetPeerUid = (sData['targetPeerUid'] as String?)?.trim();
            final isDirectedToMe =
                status == 'pending' &&
                ((targetAssistantUid != null &&
                        targetAssistantUid == currentUserId) ||
                    (targetPeerUid != null && targetPeerUid == currentUserId));

            return FutureBuilder<Map<String, dynamic>>(
              future: _studentCardInfo(studentId),
              builder: (context, userSnapshot) {
                if (!userSnapshot.hasData) {
                  return const SizedBox.shrink();
                }
                final studentName = userSnapshot.data!['name'] as String;
                final studentAssistants = List<String>.from(
                  userSnapshot.data!['assistants'] as List,
                );

                // حجب الطلبات المعلقة التي ليس للمستخدم الحالي صلاحية قبولها
                if (status == 'pending' && !isSelf) {
                  final route = sData['verificationRoute'] as String?;
                  if (route == 'assistants') {
                    final isMyStudent = studentAssistants.contains(
                      currentUserId,
                    );
                    final isTargetedToMe =
                        targetAssistantUid != null &&
                        targetAssistantUid.isNotEmpty &&
                        targetAssistantUid == currentUserId;
                    final isBroadcastToMe =
                        (targetAssistantUid == null ||
                            targetAssistantUid.isEmpty) &&
                        isMyStudent;
                    // التحقق الصارم: يجب أن يكون المساعد مرتبطاً بالطالب حالياً حتى لو كان الطلب موجهاً له شخصياً
                    if (!isMyStudent || (!isTargetedToMe && !isBroadcastToMe)) {
                      return const SizedBox.shrink();
                    }
                  } else if (route == 'peers') {
                    final isParticipant = comp.participants.contains(
                      currentUserId,
                    );
                    final isTargetedToMe =
                        targetPeerUid != null &&
                        targetPeerUid.isNotEmpty &&
                        targetPeerUid == currentUserId;
                    final isBroadcastToMe =
                        (targetPeerUid == null || targetPeerUid.isEmpty) &&
                        isParticipant;
                    // التحقق من المتنافسين: يجب أن يكون متنافساً في التحدي وموجهاً له أو عاماً
                    if (!isParticipant ||
                        (!isTargetedToMe && !isBroadcastToMe)) {
                      return const SizedBox.shrink();
                    }
                  } else {
                    if (comp.verificationType == 'designated') {
                      if (comp.designatedAssistantId != currentUserId) {
                        return const SizedBox.shrink();
                      }
                    } else {
                      if (!comp.participants.contains(currentUserId)) {
                        return const SizedBox.shrink();
                      }
                    }
                  }
                }

                String titleText;
                if (status == 'active') {
                  titleText = isSelf
                      ? 'جلستك الآن قيد التقويم!'
                      : 'جلستك الحالية كـ مساعد';
                } else {
                  titleText = isSelf
                      ? 'طلب تسميع خاص بك (قيد الانتظار)'
                      : 'طلب من: $studentName';
                }

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: status == 'active'
                        ? AppPalette.of(context).accent.withValues(alpha: 0.1)
                        : AppPalette.of(context).card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: status == 'active'
                          ? AppPalette.of(context).accent
                          : AppPalette.of(
                              context,
                            ).accent.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              titleText,
                              style: TextStyle(
                                color: status == 'active'
                                    ? AppPalette.of(context).accent
                                    : AppPalette.of(context).text,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                fontFamily: 'Cairo',
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'من صفحة $startPage إلى صفحة $endPage',
                              style: TextStyle(
                                color: AppPalette.of(context).accent,
                                fontSize: 12,
                                fontFamily: 'Cairo',
                              ),
                            ),
                            if (isDirectedToMe) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppPalette.of(
                                    context,
                                  ).yellow.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: AppPalette.of(context).yellow,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.person_pin,
                                      color: AppPalette.of(context).yellow,
                                      size: 14,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'طلب موجه لك شخصياً',
                                      style: TextStyle(
                                        color: AppPalette.of(context).yellow,
                                        fontSize: 10,
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (status == 'active' && (isSelf || isVerifier))
                        ElevatedButton.icon(
                          onPressed: () async {
                            final navigator = Navigator.of(context);
                            final compProv = context
                                .read<CompetitionProvider>();
                            try {
                              // جلب الصفحات المطلوبة فقط للانضمام
                              final requiredBoards = await loadSessionBoards(
                                _firestore,
                                startPage: startPage,
                                endPage: endPage,
                                requiredPages: sData['requiredPages'],
                              );

                              if (requiredBoards.isEmpty) {
                                AppNotice.showGlobal(
                                  const SnackBar(
                                    content: Text(
                                      'عذراً، لم نتمكن من جلب الصفحات المطلوبة',
                                    ),
                                  ),
                                );
                                return;
                              }

                              if (isVerifier) {
                                navigator.push(
                                  MaterialPageRoute(
                                    builder: (context) => BoardViewerScreen(
                                      board: requiredBoards.first,
                                      partId: requiredBoards.first.partId,
                                      studentUid: studentId,
                                      sessionMode: true,
                                      isAssistantMode: true,
                                      sessionId: doc.id,
                                      competitionId: comp.id,
                                      defaultTilaawahMode:
                                          comp.type == 'recitation',
                                      allBoards: requiredBoards,
                                      requiredBoards: requiredBoards,
                                      currentBoardIndex: 0,
                                    ),
                                  ),
                                );
                              } else {
                                final Map<int, List<int>> boardsByPart = {};
                                for (var b in requiredBoards) {
                                  final pId = b.partId;
                                  boardsByPart
                                      .putIfAbsent(pId, () => [])
                                      .add(b.boardId);
                                }
                                final segments = boardsByPart.entries
                                    .map(
                                      (e) => RequestSegment(
                                        partId: e.key,
                                        boardIds: e.value,
                                      ),
                                    )
                                    .toList();

                                // تسجيل دخول الطالب إلى الجلسة (مصادق، آمن، لا يُبتلع الخطأ)
                                await compProv.markStudentJoined(
                                  competitionId: comp.id,
                                  sessionId: doc.id,
                                  currentUid: currentUserId,
                                );

                                navigator.push(
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        RecitationSessionScreen(
                                          sessionId: doc.id,
                                          studentUid: studentId,
                                          studentName: studentName,
                                          segments: segments,
                                          competitionId: comp.id,
                                        ),
                                  ),
                                );
                              }
                            } catch (e) {
                              AppNotice.showGlobal(
                                SnackBar(content: Text('حدث خطأ: $e')),
                              );
                            }
                          },
                          icon: Icon(
                            Icons.meeting_room,
                            color: AppPalette.of(context).onAccent,
                            size: 16,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppPalette.of(context).success,
                          ),
                          label: Text(
                            'انضمام للجلسة',
                            style: TextStyle(
                              color: AppPalette.of(context).onAccent,
                              fontSize: 11,
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        )
                      else if (status == 'pending' && !isSelf)
                        ElevatedButton(
                          onPressed: () async {
                            final navigator = Navigator.of(context);
                            final competitionProvider = context
                                .read<CompetitionProvider>();
                            try {
                              final requiredBoards = await loadSessionBoards(
                                _firestore,
                                startPage: startPage,
                                endPage: endPage,
                                requiredPages: sData['requiredPages'],
                              );

                              if (requiredBoards.isEmpty) {
                                AppNotice.showGlobal(
                                  const SnackBar(
                                    content: Text(
                                      'عذراً، لم نتمكن من جلب الصفحات المطلوبة',
                                    ),
                                  ),
                                );
                                return;
                              }

                              // قبول الجلسة ودخول وضع التسميع
                              await competitionProvider.acceptSession(
                                competitionId: comp.id,
                                sessionId: doc.id,
                                verifierId: currentUserId,
                              );

                              // فتح شاشة التسميع (BoardViewerScreen) وتمرير الصفحات المحددة
                              navigator.push(
                                MaterialPageRoute(
                                  builder: (context) => BoardViewerScreen(
                                    board: requiredBoards.first,
                                    partId: requiredBoards.first.partId,
                                    studentUid: studentId,
                                    sessionMode: true,
                                    isAssistantMode: true,
                                    sessionId: doc.id,
                                    competitionId: comp.id,
                                    defaultTilaawahMode:
                                        comp.type ==
                                        'recitation', // تمرير معرف المنافسة لتحديد مسار الجلسة وعزلها
                                    allBoards:
                                        requiredBoards, // تمرير الصفحات كـ allBoards لتجنب أخطاء النقص
                                    requiredBoards: requiredBoards,
                                    currentBoardIndex: 0,
                                  ),
                                ),
                              );
                            } catch (e) {
                              AppNotice.showGlobal(
                                SnackBar(content: Text('حدث خطأ: $e')),
                              );
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppPalette.of(context).accent,
                          ),
                          child: Text(
                            'بدء التسميع له',
                            style: TextStyle(
                              color: AppPalette.of(context).onAccent,
                              fontSize: 11,
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        )
                      else
                        Text(
                          'قيد الانتظار...',
                          style: TextStyle(
                            color: AppPalette.of(context).mutedText,
                            fontSize: 11,
                            fontFamily: 'Cairo',
                          ),
                        ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}
