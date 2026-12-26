// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../part_details_screen.dart';

/// The list of pages in the part.
extension _PartDetailsLayout on _PartDetailsScreenState {
  Widget _buildDetails(BuildContext context, String? authUid, bool isAdmin) {
    final p = AppPalette.of(context);
    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                widget.studentName != null
                    ? 'الجزء ${widget.partNumber} - الطالب: ${widget.studentName}'
                    : 'الجزء ${widget.partNumber} - الصفحات',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Tajawal',
                ),
              ),
            ),
            backgroundColor: p.background,
            foregroundColor: p.text,
            actions: [
              if (isAdmin)
                IconButton(
                  icon: const Icon(Icons.edit_document),
                  tooltip: 'تعديل نصيحة الحفظ',
                  onPressed: () => _showEditAdviceDialog(context),
                ),
              // Showcase button
              IconButton(
                icon: const Icon(Icons.info_outline),
                tooltip: 'شرح الشاشة',
                onPressed: () => setState(() => _showShowcase = true),
              ),
            ],
          ),
          body: StreamBuilder<QuerySnapshot>(
            stream: _boardsStream,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              if (snapshot.hasError) {
                return const Center(
                  child: Text("حدث خطأ أثناء تحميل البيانات"),
                );
              }

              if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                _cancelBoardEvalSubscriptions();
                _boardEvalData.clear();
                _boardEvalKey = null;
                return const Center(
                  child: Text('لا توجد صفحات مضافة لهذا الجزء بعد'),
                );
              }

              final List<Board> sortedBoards = snapshot.data!.docs.map((doc) {
                return Board.fromFirestore(
                  doc.id,
                  doc.data() as Map<String, dynamic>,
                );
              }).toList();

              sortedBoards.sort((a, b) => a.boardId.compareTo(b.boardId));

              final uid = widget.studentUid ?? authUid;
              final boardIds =
                  sortedBoards
                      .map((board) => board.id)
                      .whereType<String>()
                      .toList()
                    ..sort();
              final evalKey = '${uid ?? ''}|${boardIds.join(',')}';
              if (evalKey != _boardEvalKey) {
                _boardEvalKey = evalKey;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  _cancelBoardEvalSubscriptions();
                  _boardEvalData.clear();
                  if (uid != null && boardIds.isNotEmpty) {
                    _rebindBoardEvalData(uid, boardIds, evalKey);
                  }
                });
              }

              Board? nextNewBoard;
              Board? criticalReviewBoard;

              if (_boardEvalData.isNotEmpty || sortedBoards.isNotEmpty) {
                for (final board in sortedBoards) {
                  final eval = board.id != null
                      ? (_boardEvalData[board.id] ??
                            const _BoardEvalData(status: BoardStatus.unread))
                      : const _BoardEvalData(status: BoardStatus.unread);

                  if (eval.status == BoardStatus.unread &&
                      eval.readCount == 0) {
                    nextNewBoard = board;
                    break;
                  }
                }

                int highestSeverityScore = -1;
                DateTime? oldestReadAt;
                final now = DateTime.now();

                for (final board in sortedBoards) {
                  final eval = board.id != null
                      ? (_boardEvalData[board.id] ??
                            const _BoardEvalData(status: BoardStatus.unread))
                      : const _BoardEvalData(status: BoardStatus.unread);

                  if (eval.status != BoardStatus.unread &&
                      eval.status != BoardStatus.perfect) {
                    int severityScore = 0;
                    int requiredDays = 999;
                    switch (eval.status) {
                      case BoardStatus.red:
                        severityScore = 4;
                        requiredDays = 1;
                        break;
                      case BoardStatus.brown:
                        severityScore = 3;
                        requiredDays = 2;
                        break;
                      case BoardStatus.blue:
                        severityScore = 2;
                        requiredDays = 3;
                        break;
                      case BoardStatus.yellow:
                        severityScore = 1;
                        requiredDays = 4;
                        break;
                      default:
                        break;
                    }

                    if (eval.lastReadAt != null) {
                      final daysSince = now.difference(eval.lastReadAt!).inDays;
                      if (daysSince >= requiredDays) {
                        if (severityScore > highestSeverityScore ||
                            (severityScore == highestSeverityScore &&
                                (oldestReadAt == null ||
                                    eval.lastReadAt!.isBefore(oldestReadAt)))) {
                          highestSeverityScore = severityScore;
                          oldestReadAt = eval.lastReadAt;
                          criticalReviewBoard = board;
                        }
                      }
                    } else if (severityScore > 0) {
                      if (severityScore >= highestSeverityScore) {
                        highestSeverityScore = severityScore;
                        oldestReadAt = DateTime(2000);
                        criticalReviewBoard = board;
                      }
                    }
                  }
                }
              }

              return ListView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                itemCount: sortedBoards.length,
                itemBuilder: (context, index) {
                  final board = sortedBoards[index];
                  final eval = board.id != null
                      ? (_boardEvalData[board.id] ??
                            const _BoardEvalData(status: BoardStatus.unread))
                      : const _BoardEvalData(status: BoardStatus.unread);

                  final color = _PartDetailsScreenState.statusColor(
                    eval.status,
                    p,
                  );
                  final mastery = eval.masteryPercent / 100.0;
                  final lastReadLabel = _lastReadLabel(eval.lastReadAt);
                  final isStale =
                      eval.lastReadAt != null &&
                      DateTime.now().difference(eval.lastReadAt!).inDays > 7;

                  final isNextNewBoard = board == nextNewBoard;
                  final isCriticalReview = board == criticalReviewBoard;

                  return PulsingWrapper(
                    isPulsing: isNextNewBoard,
                    scaleEnd: 1.015,
                    opacityBegin: 0.75,
                    duration: const Duration(milliseconds: 1200),
                    child: Card(
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      elevation: eval.status == BoardStatus.unread
                          ? (isNextNewBoard ? 2 : 1)
                          : 3,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isNextNewBoard
                              ? p.accent
                              : (eval.status == BoardStatus.unread
                                    ? p.border
                                    : color.withValues(alpha: 0.6)),
                          width: isNextNewBoard
                              ? 1.5
                              : (eval.status == BoardStatus.unread ? 0.5 : 1.5),
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          final authProv = context
                              .read<app_auth.AuthProvider>();
                          final currentUserUid = authProv.user?.uid;
                          final isReadOnly =
                              widget.studentUid != null &&
                              widget.studentUid != currentUserUid;

                          if (isReadOnly) {
                            AppNotice.show(
                              context,
                              const SnackBar(
                                content: Text(
                                  'وضع المتابعة: لا يمكنك فتح المصحف في حساب الطالب',
                                ),
                              ),
                            );
                            return;
                          }

                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => MushafScreen(
                                initialBoard: board,
                                initialMode: AppMode.freeReading,
                              ),
                            ),
                          );
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                              child: Row(
                                children: [
                                  // ─── Status Circle with progress ring ───────────────
                                  PulsingWrapper(
                                    isPulsing: isCriticalReview,
                                    scaleEnd: 1.15,
                                    opacityBegin: 0.6,
                                    duration: const Duration(
                                      milliseconds: 1000,
                                    ),
                                    child: Tooltip(
                                      message: _statusTooltip(
                                        eval.status,
                                        eval,
                                      ),
                                      child: SizedBox(
                                        width: 52,
                                        height: 52,
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            // Progress ring
                                            CircularProgressIndicator(
                                              value:
                                                  eval.status ==
                                                      BoardStatus.unread
                                                  ? 0
                                                  : mastery,
                                              strokeWidth: 3.5,
                                              backgroundColor: p.track,
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                    color,
                                                  ),
                                            ),
                                            // Inner circle
                                            Container(
                                              width: 38,
                                              height: 38,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color:
                                                    eval.status ==
                                                        BoardStatus.unread
                                                    ? p.track
                                                    : color.withValues(
                                                        alpha: 0.15,
                                                      ),
                                                border: Border.all(
                                                  color:
                                                      eval.status ==
                                                          BoardStatus.unread
                                                      ? p.border
                                                      : color.withValues(
                                                          alpha: 0.6,
                                                        ),
                                                  width: 1.5,
                                                ),
                                              ),
                                              child: Center(
                                                child: Text(
                                                  '${board.boardId}',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.bold,
                                                    color:
                                                        eval.status ==
                                                            BoardStatus.unread
                                                        ? p.mutedText
                                                        : color,
                                                  ),
                                                ),
                                              ),
                                            ),

                                            // Status icon badge (top-right)
                                            if (eval.status ==
                                                BoardStatus.perfect)
                                              Positioned(
                                                top: 0,
                                                right: 0,
                                                child: Container(
                                                  width: 16,
                                                  height: 16,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: p.success,
                                                  ),
                                                  child: Icon(
                                                    Icons.check,
                                                    size: 10,
                                                    color: p.background,
                                                  ),
                                                ),
                                              ),
                                            if (eval.status == BoardStatus.red)
                                              Positioned(
                                                top: 0,
                                                right: 0,
                                                child: Container(
                                                  width: 16,
                                                  height: 16,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: p.danger,
                                                  ),
                                                  child: Icon(
                                                    Icons.warning_amber_rounded,
                                                    size: 10,
                                                    color: p.background,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),

                                  // ─── Board info ──────────────────────────────────────
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          runSpacing: 4,
                                          children: [
                                            Text(
                                              board.title,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14,
                                              ),
                                            ),
                                            if (isAdmin) ...[
                                              const SizedBox(width: 8),
                                              _buildTadabburIndicator(
                                                p,
                                                icon: Icons.text_snippet,
                                                isReady:
                                                    (board.tadabburText ?? '')
                                                        .trim()
                                                        .isNotEmpty,
                                                tooltip: "نص التدبر",
                                              ),
                                              const SizedBox(width: 4),
                                              _buildTadabburAudioIndicator(
                                                board,
                                              ),
                                              const SizedBox(width: 4),
                                              _buildTadabburIndicator(
                                                p,
                                                icon: Icons.help_outline,
                                                isReady: board
                                                    .effectiveTadabburQuestions
                                                    .isNotEmpty,
                                                tooltip: "الأسئلة",
                                              ),
                                            ],
                                            const SizedBox(width: 8),
                                            if (eval.hasTadaburCrown)
                                              Container(
                                                margin: const EdgeInsets.only(
                                                  left: 4,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: p.yellow.withValues(
                                                    alpha: 0.15,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  border: Border.all(
                                                    color: p.yellow,
                                                    width: 0.5,
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.workspace_premium,
                                                      color: p.yellow,
                                                      size: 14,
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      "متدبر",
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color: p.warning,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            if (eval.status ==
                                                BoardStatus.perfect)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: p.info.withValues(
                                                    alpha: 0.1,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  border: Border.all(
                                                    color: p.info,
                                                    width: 0.5,
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.menu_book,
                                                      color: p.info,
                                                      size: 14,
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      "حافظ",
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color: p.info,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                          ],
                                        ),
                                        if (lastReadLabel.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Wrap(
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            spacing: 4,
                                            runSpacing: 4,
                                            children: [
                                              Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    isStale
                                                        ? Icons
                                                              .access_time_outlined
                                                        : Icons.history,
                                                    size: 11,
                                                    color: isStale
                                                        ? p.warning
                                                        : p.mutedText,
                                                  ),
                                                  const SizedBox(width: 3),
                                                  Flexible(
                                                    child: Text(
                                                      lastReadLabel,
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color: isStale
                                                            ? p.warning
                                                            : p.mutedText,
                                                        fontWeight: isStale
                                                            ? FontWeight.bold
                                                            : FontWeight.normal,
                                                      ),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              if (isStale)
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 1,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: p.track,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    'يحتاج مراجعة',
                                                    style: TextStyle(
                                                      fontSize: 9,
                                                      color: p.warning,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                        if (board.startVerse
                                                .trim()
                                                .isNotEmpty &&
                                            board.endVerse
                                                .trim()
                                                .isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            'من: ${board.startSurah} (آية ${board.startVerse}) إلى: ${board.endSurah} (آية ${board.endVerse})',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: p.mutedText,
                                            ),
                                          ),
                                        ],
                                        // Severity chips if applicable
                                        if (eval.status != BoardStatus.unread &&
                                            eval.status !=
                                                BoardStatus.perfect) ...[
                                          const SizedBox(height: 4),
                                          _SeverityChipsRow(
                                            counts: eval.severityCounts,
                                            totalMistakes: eval.totalMistakes,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),

                                  // ─── Trailing actions ────────────────────────────────
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (isAdmin) ...[
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              icon: Icon(
                                                Icons.sync,
                                                color: p.warning,
                                                size: 20,
                                              ),
                                              tooltip: "تحديث ملف الشرح",
                                              constraints: const BoxConstraints(
                                                minWidth: 30,
                                                minHeight: 30,
                                              ),
                                              padding: EdgeInsets.zero,
                                              onPressed: () async {
                                                if (board.pageNumber != null) {
                                                  AppNotice.show(
                                                    context,
                                                    const SnackBar(
                                                      content: Text(
                                                        'جاري تحديث نسخة الشرح...',
                                                      ),
                                                    ),
                                                  );
                                                  await context
                                                      .read<SettingsProvider>()
                                                      .updateExplanationVersion(
                                                        board.pageNumber!,
                                                      );
                                                  if (context.mounted) {
                                                    AppNotice.show(
                                                      context,
                                                      const SnackBar(
                                                        content: Text(
                                                          'تم تحديث مسار الشرح بنجاح',
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                }
                                              },
                                            ),
                                            IconButton(
                                              icon: Icon(
                                                Icons.delete_outline,
                                                color: p.danger,
                                                size: 20,
                                              ),
                                              constraints: const BoxConstraints(
                                                minWidth: 30,
                                                minHeight: 30,
                                              ),
                                              padding: EdgeInsets.zero,
                                              onPressed: () => _confirmDelete(
                                                context,
                                                board,
                                              ),
                                            ),
                                            IconButton(
                                              icon: Icon(
                                                Icons.edit,
                                                color: p.info,
                                                size: 20,
                                              ),
                                              constraints: const BoxConstraints(
                                                minWidth: 30,
                                                minHeight: 30,
                                              ),
                                              padding: EdgeInsets.zero,
                                              onPressed: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (context) =>
                                                      AdminScreen(
                                                        boardToEdit: board,
                                                        boardId: board.id!,
                                                      ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                      Icon(
                                        Icons.arrow_forward_ios,
                                        size: 14,
                                        color: p.accent,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (eval.vocalReadCount > 0 ||
                                eval.silentReadCount > 0 ||
                                eval.tilaawahReadCount > 0 ||
                                eval.tilaawahVoiceCount > 0)
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: p.background,
                                  border: Border(
                                    top: BorderSide(color: p.track, width: 1),
                                  ),
                                  borderRadius: const BorderRadius.vertical(
                                    bottom: Radius.circular(12),
                                  ),
                                ),
                                child: Wrap(
                                  spacing: 16,
                                  runSpacing: 4,
                                  alignment: WrapAlignment.start,
                                  children: [
                                    if (eval.silentReadCount > 0)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.visibility,
                                            color: p.info,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'تثبيت بصري: ${eval.silentReadCount}',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: p.info,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (eval.vocalReadCount > 0)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.mic,
                                            color: p.success,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'تثبيت جهري: ${eval.vocalReadCount}',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: p.success,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (eval.tilaawahReadCount > 0)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.menu_book,
                                            color: p.warning,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'تلاوة بصري: ${eval.tilaawahReadCount}',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: p.warning,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (eval.tilaawahVoiceCount > 0)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.mic,
                                            color: p.violet,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'تلاوة جهري: ${eval.tilaawahVoiceCount}',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: p.violet,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        if (_showShowcase)
          ShowcaseOverlay(
            title: 'دليل شاشة الصفحات',
            onClose: () => setState(() => _showShowcase = false),
            items: [
              ShowcaseItem(
                icon: Icons.circle,
                title: 'حلقات إتقان الصفحات (Mastery Rings)',
                description:
                    'تُظهِر نسبة اتقان كل صفحة بناءً على الأخطاء. اللون الأخضر ✔️ يعني متقن بلا أخطاء، بينما الأصفر والزرق والبني والأحمر تشير لدرجات التكرار والأخطاء.',
                color: p.success,
              ),
              ShowcaseItem(
                icon: Icons.menu_book,
                title: 'عداد القراءة والتكرار',
                description:
                    'يعرض عدد مرات قراءتك للصفحة باستخدام المؤشر الأخضر التفاعلي داخل شاشة عرض الصفحة.',
                color: p.accent,
              ),
              ShowcaseItem(
                icon: Icons.access_time,
                title: 'تنبيه الصفحات المتروكة',
                description:
                    'تتحول أيقونة الساعة للون البرتقالي مع وسم "يحتاج مراجعة" إذا مضى أكثر من 7 أيام على آخر تسميع للصفحة لتنبيهك بتكرارها.',
                color: p.warning,
              ),
              ShowcaseItem(
                icon: Icons.info_outline,
                title: 'تفاصيل الأخطاء السابقة',
                description:
                    'تظهر رقاقات صغيرة ملونة أسفل اسم الصفحة لتفصيل أخطائك السابقة (صفراء، زرقاء، بنية، حمراء) لمساعدتك في التركيز عليها عند التسميع.',
                color: p.info,
              ),
            ],
          ),
      ],
    );
  }
}
