import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../core/models/competition.dart';
import '../../core/services/competition_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/competition_provider.dart';
import '../../providers/session_provider.dart';
import '../../core/models/board.dart';
import '../boards/board_viewer_screen.dart';
import '../sessions/recitation_session_screen.dart';
import '../../core/models/recitation_request.dart';
import '../../widgets/active_request_warning_dialog.dart';
import '../mushaf/mushaf_screen.dart';
import '../../core/enums/app_mode.dart';
import '../../providers/app_mode_provider.dart';
import '../profile/profile_screen.dart';
import 'hifz_request_dialog.dart';
import 'competitions_screen.dart';
import 'competition_standings_source.dart';
import 'widgets/competition_type_tabs.dart';
import 'widgets/competition_leaderboard.dart';
import 'widgets/competition_progress_indicators.dart';
import '../../core/ui/app_notice.dart';

class CompetitionDetailsScreen extends StatefulWidget {
  final String competitionId;
  final int initialTabIndex;
  final FirebaseFirestore? firestore;
  final Future<int?> Function(String competitionId)? rankResolver;

  /// Rows per page in the sessions tab.
  static const sessionsPageSize = 20;

  const CompetitionDetailsScreen({
    super.key,
    required this.competitionId,
    this.initialTabIndex = 0,
    this.firestore,
    this.rankResolver,
  });

  @override
  State<CompetitionDetailsScreen> createState() =>
      _CompetitionDetailsScreenState();
}

class _CompetitionDetailsScreenState extends State<CompetitionDetailsScreen> {
  FirebaseFirestore get _firestore =>
      widget.firestore ?? FirebaseFirestore.instance;

  final Map<String, String?> _userNamesCache = {};
  bool _isJoiningCompetition = false;
  bool _isRequestingRewards = false;
  (String, String)? _rankingReviewCycle;

  Future<void> _requestCompetitionRewards(Competition competition) async {
    final cycle = (competition.id, competition.cycleId);
    if (!mounted || _isRequestingRewards || _rankingReviewCycle == cycle) return;
    _isRequestingRewards = true;
    try {
      await context.read<CompetitionProvider>().rewardCompetition(competition.id);
    } on CompetitionRankingNeedsReview catch (error) {
      _rankingReviewCycle = cycle;
      if (mounted) {
        AppNotice.show(context, SnackBar(content: Text(error.toString())));
      }
    } catch (error) {
      debugPrint('Competition rewards request failed: ${error.runtimeType}');
    } finally {
      _isRequestingRewards = false;
    }
  }

  void _showDeleteConfirmation(BuildContext context, String compId) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppPalette.of(context).card,
        title: Text(
          'حذف المنافسة',
          style: TextStyle(color: AppPalette.of(context).text, fontFamily: 'Cairo'),
        ),
        content: Text(
          'هل أنت متأكد من حذف هذه المنافسة نهائياً؟ لا يمكن التراجع عن هذا الإجراء.',
          style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'إلغاء',
              style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
            ),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final auth = context.read<AuthProvider>();
              await context.read<CompetitionProvider>().deleteCompetition(
                compId,
                userId: auth.user?.uid,
                isAdmin: auth.isAdmin,
              );
              if (context.mounted) {
                Navigator.pop(context);
                AppNotice.show(context,
                  const SnackBar(content: Text('تم حذف المنافسة بنجاح')),
                );
              }
            },
            child: Text(
              'حذف',
              style: TextStyle(color: AppPalette.of(context).danger, fontFamily: 'Cairo'),
            ),
          ),
        ],
      ),
    );
  }

  CompetitionStandingsSource? _standingsSource;
  String? _standingsCycle;
  List<String>? _standingsRoster;

  CompetitionStandingsSource _standingsFor(Competition competition) {
    final key =
        '${competition.id}:${competition.cycleId}:${competition.startPage}:'
        '${competition.endPage}:${competition.type}:${competition.status}:'
        '${competition.startDate}:${competition.endDate}';
    final roster =
        competition.participantsCount == competition.participants.length &&
            competition.participantsCount < CompetitionStandingsSource.pageSize
        ? competition.participants
        : null;
    if (_standingsSource == null ||
        _standingsCycle != key ||
        !listEquals(_standingsRoster, roster)) {
      _standingsSource = FirestoreCompetitionStandings(
        competition,
        firestore: _firestore,
        rankResolver: widget.rankResolver,
      );
      _standingsCycle = key;
      _standingsRoster = roster;
    }
    return _standingsSource!;
  }

  /// Sessions tab: one listener per competition, kept across rebuilds and
  /// re-created only when the competition id or the page size changes.
  int _sessionsLimit = CompetitionDetailsScreen.sessionsPageSize;
  String? _sessionsCompetitionId;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _sessionsStream;

  /// One profile fetch per student UID for the life of this screen.
  final Map<String, Future<Map<String, dynamic>>> _studentCardInfoCache = {};

  Stream<QuerySnapshot<Map<String, dynamic>>> _sessionsStreamFor(
    String competitionId,
  ) {
    if (_sessionsCompetitionId != competitionId) {
      _sessionsCompetitionId = competitionId;
      _sessionsLimit = CompetitionDetailsScreen.sessionsPageSize;
      _sessionsStream = null;
    }
    return _sessionsStream ??= _firestore
        .collection('competitions')
        .doc(competitionId)
        .collection('sessions')
        .where('status', whereIn: ['pending', 'active'])
        .limit(_sessionsLimit)
        .snapshots();
  }

  void _showMoreSessions() {
    setState(() {
      _sessionsLimit += CompetitionDetailsScreen.sessionsPageSize;
      _sessionsStream = null;
    });
  }

  Future<Map<String, dynamic>> _studentCardInfo(String uid) =>
      _studentCardInfoCache.putIfAbsent(uid, () {
        final info = _loadStudentCardInfo(uid);
        // Let a failed fetch be retried on a later build instead of caching
        // the failure for the rest of the screen.
        info.then<void>((_) {}, onError: (Object _) {
          _studentCardInfoCache.remove(uid);
        });
        return info;
      });

  /// Name comes from publicProfiles (readable by any signed-in user). The
  /// student's assistants list lives on users/{uid}, which only the student,
  /// their assistants and admins can read; for other viewers it is empty.
  Future<Map<String, dynamic>> _loadStudentCardInfo(String uid) async {
    if (uid.isEmpty || isDeletedCompetitor(uid)) {
      return {'name': 'حساب محذوف', 'assistants': <String>[]};
    }
    final profile = await _firestore.collection('publicProfiles').doc(uid).get();
    final pData = profile.data();
    var name = (pData?['fullName'] as String? ?? '').trim();
    if (name.isEmpty) name = (pData?['username'] as String? ?? '').trim();
    if (name.isEmpty) name = 'مستخدم غير معروف';
    var assistants = <String>[];
    try {
      final userDoc = await _firestore.collection('users').doc(uid).get();
      assistants = List<String>.from(userDoc.data()?['assistants'] ?? []);
    } catch (_) {
      assistants = <String>[];
    }
    return {'name': name, 'assistants': assistants};
  }

  Future<String?> _getUserFullName(String uid) async {
    if (uid.isEmpty || isDeletedCompetitor(uid)) return 'حساب محذوف';
    if (_userNamesCache.containsKey(uid)) {
      return _userNamesCache[uid];
    }
    try {
      final doc = await _firestore.collection('publicProfiles').doc(uid).get();
      if (doc.exists) {
        final name = doc.data()?['fullName'] ?? doc.data()?['username'] ?? uid;
        _userNamesCache[uid] = name;
        return name;
      } else {
        _userNamesCache[uid] = null;
        return null;
      }
    } catch (e) {
      debugPrint('Error loading username: $e');
      return uid;
    }
  }

  String _formatDate(DateTime dt) {
    return "${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = context.watch<AuthProvider>().user?.uid ?? '';
    final compRef = _firestore
        .collection('competitions')
        .doc(widget.competitionId);

    return StreamBuilder<DocumentSnapshot>(
      stream: compRef.snapshots(),
      builder: (context, snapshot) {
        try {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            );
          }

          if (!snapshot.hasData || !snapshot.data!.exists) {
            return Scaffold(
              appBar: AppBar(),
              body: Center(
                child: Text(
                  'المنافسة غير موجودة أو تم حذفها',
                  style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
                ),
              ),
            );
          }

          final comp = Competition.fromFirestore(
            snapshot.data!.id,
            snapshot.data!.data() as Map<String, dynamic>,
          );
          final isJoined = comp.participants.contains(currentUserId);
          final now = DateTime.now();
          final isExpired = now.isAfter(comp.endDate);

          // إطلاق تشغيل توزيع الجوائز إذا انتهت المنافسة ولم تكرم بعد
          final isRewarded =
              (snapshot.data!.data() as Map<String, dynamic>?)?['isRewarded']
                  as bool? ??
              false;
          final canReward =
              comp.creatorId == currentUserId ||
              context.read<AuthProvider>().isAdmin;
          if (isExpired && !comp.isWeeklyFriday && !isRewarded && canReward) {
            Future.microtask(() => _requestCompetitionRewards(comp));
          }

          return Scaffold(
            appBar: AppBar(
              title: Text(
                comp.displayTitle,
                style: TextStyle(
                  color: AppPalette.of(context).text,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  fontFamily: 'Cairo',
                ),
              ),
              actions: [
                if (context.read<AuthProvider>().isAdmin ||
                    comp.creatorId == currentUserId)
                  IconButton(
                    icon: Icon(Icons.delete, color: AppPalette.of(context).danger),
                    onPressed: () => _showDeleteConfirmation(context, comp.id),
                  ),
              ],
              bottom: CompetitionTypeTabs(
                selectedType: comp.type,
                onSelected: (type) => Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => CompetitionsScreen(initialType: type),
                  ),
                ),
              ),
            ),
            body: Column(
              children: [
                // معلومات التحدي
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.32,
                  ),
                  child: SingleChildScrollView(
                    child: _buildChallengeHeaderCard(
                      comp,
                      isExpired,
                      myProgressUserId:
                          isJoined &&
                              !comp.isRenewing &&
                              currentUserId.isNotEmpty
                          ? currentUserId
                          : null,
                    ),
                  ),
                ),

                // تبويبات لوحة الصدارة وجلسات التسميع النشطة
                if (comp.isRenewing)
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Card(
                          color: AppPalette.of(context).accent.withValues(alpha: 0.10),
                          child: Padding(
                            padding: EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(
                                  color: AppPalette.of(context).accent,
                                ),
                                SizedBox(height: 16),
                                Text(
                                  'يجري تجديد دورة المنافسة وأرشفة نتائجها. ستظهر لوحة الترتيب بعد اكتمال العملية.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: AppPalette.of(context).text,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!comp.isRenewing)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final auth = context.watch<AuthProvider>();
                        final isAssistant = auth.isAssistant;
                        final isAdmin = auth.isAdmin;
                        final isCreator = comp.creatorId == currentUserId;
                        final canViewSessions =
                            comp.type == 'hifz' &&
                            (isJoined || isAssistant || isAdmin || isCreator);

                        return DefaultTabController(
                          initialIndex:
                              (canViewSessions && widget.initialTabIndex < 2)
                              ? widget.initialTabIndex
                              : 0,
                          length: canViewSessions ? 2 : 1,
                          child: Column(
                            children: [
                              TabBar(
                                labelColor: AppPalette.of(context).accent,
                                unselectedLabelColor: AppPalette.of(context).mutedText,
                                indicatorColor: AppPalette.of(context).accent,
                                labelStyle: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                ),
                                tabs: [
                                  const Tab(text: 'الترتيب'),
                                  if (canViewSessions)
                                    const Tab(text: 'طلبات التسميع'),
                                ],
                              ),
                              Expanded(
                                child: TabBarView(
                                  children: [
                                    _buildLeaderboardTab(comp),
                                    if (canViewSessions)
                                      _buildSessionsTab(comp, currentUserId),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),

                // شريط التحكم السفلي (الانضمام أو طلب التسميع)
                if (!comp.isRenewing)
                  _buildBottomActionArea(
                    comp,
                    currentUserId,
                    isJoined,
                    isExpired,
                  ),
              ],
            ),
          );
        } catch (e) {
          debugPrint('ERROR building CompetitionDetailsScreen: $e');
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Text(
                'حدث خطأ: $e',
                style: TextStyle(
                  color: AppPalette.of(context).danger,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          );
        }
      },
    );
  }

  Widget _competitionInfoLine(
    IconData icon,
    String text, {
    Color? color,
  }) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color ?? AppPalette.of(context).mutedText, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: color ?? AppPalette.of(context).mutedText, fontSize: 12, fontFamily: 'Cairo'),
          ),
        ),
      ],
    ),
  );

  /// [myProgressUserId] is set only when the viewer is a member whose own
  /// progress should be shown. It stays null for everyone else.
  Widget _buildChallengeHeaderCard(
    Competition comp,
    bool isExpired, {
    String? myProgressUserId,
  }) {
    final peerVerification =
        comp.defaultVerificationRoute == 'peers' ||
        comp.verificationType == 'peer' ||
        comp.verificationType == 'peers';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppPalette.of(context).card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.of(context).border),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          key: PageStorageKey('competition-info-${comp.id}'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          title: Text(
            'من صفحة ${comp.startPage} إلى ${comp.endPage}',
            style: TextStyle(
              color: AppPalette.of(context).text,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${comp.participantsCount} متنافس · '
                '${isExpired ? 'منتهٍ' : 'نشط'} · الدورة ${comp.cycleNumber}',
                style: TextStyle(color: AppPalette.of(context).accent, fontSize: 12),
              ),
              const SizedBox(height: 10),
              CompetitionTimeProgressIndicator(
                key: const ValueKey('competition-time-progress'),
                startDate: comp.startDate,
                endDate: comp.endDate,
              ),
              if (myProgressUserId != null) ...[
                const SizedBox(height: 10),
                CompetitionPagesProgressIndicator(
                  key: const ValueKey('competition-pages-progress'),
                  firestore: _firestore,
                  competition: comp,
                  userId: myProgressUserId,
                ),
              ],
            ],
          ),
          iconColor: AppPalette.of(context).accent,
          collapsedIconColor: AppPalette.of(context).mutedText,
          children: [
            _competitionInfoLine(
              Icons.emoji_events_outlined,
              switch (comp.type) {
                'hifz' => 'منافسة حفظ القرآن الكريم',
                'tadabbur' => 'منافسة تدبر القرآن الكريم',
                _ => 'منافسة تلاوة وقراءة',
              },
            ),
            if (comp.type == 'tadabbur')
              _competitionInfoLine(
                Icons.lightbulb_outline,
                'الإنجاز للصفحات ذات مادة التدبر والأسئلة المؤهلة فقط',
              ),
            _competitionInfoLine(
              Icons.person_outline,
              comp.creatorRole == 'admin'
                  ? 'من إنشاء المشرف'
                  : 'من إنشاء مساعد',
            ),
            if (comp.isWeeklyFriday)
              _competitionInfoLine(
                Icons.autorenew,
                'الدورة الحالية: ${comp.cycleNumber}',
              ),
            _competitionInfoLine(
              Icons.date_range,
              'الفترة: ${_formatDate(comp.startDate)} - ${_formatDate(comp.endDate)}',
            ),
            _competitionInfoLine(
              Icons.verified_user_outlined,
              switch (comp.type) {
                'recitation' => 'التحقق: تلاوة ذاتية',
                'tadabbur' => 'التحقق: أسئلة الدورة ومفاتيحها من الخادم',
                _ =>
                  peerVerification
                      ? 'التحقق: تسميع المتنافسين (تبادلي)'
                      : 'التحقق: مساعد معتمد فقط',
              },
            ),
            FutureBuilder<String?>(
              future: _getUserFullName(comp.creatorId),
              builder: (context, snapshot) => _competitionInfoLine(
                Icons.workspace_premium,
                'منشئ المنافسة: ${snapshot.data ?? 'جاري التحميل…'}',
                color: AppPalette.of(context).yellow,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLeaderboardTab(Competition comp) {
    final user = context.read<AuthProvider>().user;
    return CompetitionLeaderboard(
      key: ValueKey('${comp.id}:${comp.cycleId}'),
      source: _standingsFor(comp),
      currentUserId: user?.uid ?? '',
      currentUserName: user?.username.trim().isNotEmpty == true
          ? user!.username.trim()
          : 'أنت',
      isJoined: user != null && comp.participants.contains(user.uid),
      showQuality: comp.type == 'hifz',
      totalPages: comp.type == 'tadabbur'
          ? (comp.tadabburEligiblePagesCount ??
                (comp.endPage - comp.startPage + 1))
          : comp.endPage - comp.startPage + 1,
    );
  }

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
          return const Center(
            child: CircularProgressIndicator(),
          );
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
                          : AppPalette.of(context).accent.withValues(alpha: 0.3),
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
                                  color: AppPalette.of(context).yellow.withValues(alpha: 0.12),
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

  Widget _buildBottomActionArea(
    Competition comp,
    String currentUserId,
    bool isJoined,
    bool isExpired,
  ) {
    if (isExpired) {
      return Container(
        color: AppPalette.of(context).card,
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          mathMax(20, MediaQuery.of(context).padding.bottom + 12),
        ),
        child: Center(
          child: Text(
            'لقد انتهت هذه المنافسة وتم حجب المشاركات.',
            style: TextStyle(
              color: AppPalette.of(context).danger,
              fontWeight: FontWeight.bold,
              fontSize: 13,
              fontFamily: 'Cairo',
            ),
          ),
        ),
      );
    }

    if (!isJoined) {
      return Container(
        color: AppPalette.of(context).card,
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          mathMax(20, MediaQuery.of(context).padding.bottom + 12),
        ),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isJoiningCompetition
                ? null
                : () async {
                    String? outcome;
                    if (mounted) {
                      setState(() => _isJoiningCompetition = true);
                    }
                    BuildContext? joinDialogCtx;
                    showDialog(
                      context: context,
                      barrierDismissible: false,
                      builder: (ctx) {
                        joinDialogCtx = ctx;
                        return const Dialog(
                          child: Padding(
                            padding: EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(),
                                SizedBox(height: 16),
                                Text(
                                  'جارٍ الانضمام إلى المنافسة...',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                    try {
                      await context.read<CompetitionProvider>().joinCompetition(
                        competitionId: comp.id,
                        studentId: currentUserId,
                      );
                      outcome =
                          'تم الانضمام للمنافسة، استعن بالله وابدأ التقدم!';
                    } catch (e) {
                      debugPrint('JOIN_COMPETITION_FAILED: $e');
                      outcome = e is StateError
                          ? e.message
                          : 'تعذر الانضمام إلى المنافسة. حاول مرة أخرى.';
                    } finally {
                      if (joinDialogCtx != null && joinDialogCtx!.mounted) {
                        Navigator.of(joinDialogCtx!).pop();
                      }
                      if (mounted) {
                        setState(() => _isJoiningCompetition = false);
                      }
                    }
                    if (mounted) {
                      AppNotice.showGlobal(SnackBar(content: Text(outcome)));
                    }
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPalette.of(context).accent,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(
              'الانضمام للمنافسة والمشاركة',
              style: TextStyle(
                color: AppPalette.of(context).onAccent,
                fontWeight: FontWeight.bold,
                fontSize: 15,
                fontFamily: 'Cairo',
              ),
            ),
          ),
        ),
      );
    }

    // إذا كان مشتركاً
    return Container(
      color: AppPalette.of(context).card,
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        mathMax(20, MediaQuery.of(context).padding.bottom + 12),
      ),
      child: Row(
        children: [
          if (comp.type == 'tadabbur')
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final provider = context.read<CompetitionProvider>();
                  BuildContext? loadingContext;
                  showDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (dialogContext) {
                      loadingContext = dialogContext;
                      return const Center(
                        child: CircularProgressIndicator(),
                      );
                    },
                  );
                  try {
                    final launch = await provider
                        .resolveTadabburCompetitionStart(
                          competitionId: comp.id,
                          studentId: currentUserId,
                        );
                    if (loadingContext != null && loadingContext!.mounted) {
                      Navigator.of(loadingContext!).pop();
                    }
                    navigator.push(
                      MaterialPageRoute(
                        builder: (_) => BoardViewerScreen(
                          board: launch.board,
                          partId: launch.board.partId,
                          studentUid: currentUserId,
                          allBoards: [launch.board],
                          requiredBoards: [launch.board],
                          currentBoardIndex: 0,
                          tadabburCompetitionContext: launch,
                        ),
                      ),
                    );
                  } catch (error) {
                    if (loadingContext != null && loadingContext!.mounted) {
                      Navigator.of(loadingContext!).pop();
                    }
                    AppNotice.showGlobal(
                      SnackBar(
                        content: Text(
                          error is NoTadabburPagesRemaining
                              ? error.message
                              : 'تعذر بدء منافسة التدبر: $error',
                          style: const TextStyle(fontFamily: 'Cairo'),
                        ),
                      ),
                    );
                  }
                },
                icon: Icon(Icons.lightbulb_outline, color: AppPalette.of(context).onAccent),
                label: Text(
                  'متابعة التدبر',
                  style: TextStyle(
                    color: AppPalette.of(context).onAccent,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPalette.of(context).accent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          if (comp.type == 'hifz')
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () async {
                  final outerContext = context;
                  final user = outerContext.read<AuthProvider>().user;
                  if (user != null && !user.scheduleCompleted) {
                    showDialog(
                      context: outerContext,
                      builder: (dialogContext) => AlertDialog(
                        title: Text(
                          "تنبيه هام",
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppPalette.of(context).warning),
                        ),
                        content: const Text(
                          "يجب أولاً تحديد مواعيد التسميع المناسبة لك في البروفايل حتى تتمكن من طلب تسميع.",
                          textAlign: TextAlign.center,
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            child: const Text("إلغاء"),
                          ),
                          ElevatedButton(
                            onPressed: () {
                              Navigator.pop(dialogContext);
                              if (outerContext.mounted) {
                                Navigator.push(
                                  outerContext,
                                  MaterialPageRoute(
                                    builder: (_) => const ProfileScreen(),
                                  ),
                                );
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppPalette.of(context).accent,
                            ),
                            child: Text(
                              "حسناً",
                              style: TextStyle(color: AppPalette.of(context).onAccent),
                            ),
                          ),
                        ],
                      ),
                    );
                    return;
                  }

                  showDialog(
                    context: context,
                    barrierDismissible: true,
                    builder: (_) => const Center(
                      child: CircularProgressIndicator(),
                    ),
                  );
                  final navigator = Navigator.of(context);

                  int pageToStart = comp.startPage;
                  List<int> missingPages = [];
                  try {
                    final target =
                        await CompetitionService.resolveRecitationRequestTarget(
                          comp: comp,
                          studentId: currentUserId,
                          firestore: _firestore,
                        );
                    pageToStart = target.pageToStart;
                    missingPages = target.missingPages;
                  } catch (e) {
                    debugPrint('Error fetching progress: $e');
                  }

                  if (mounted) {
                    navigator.pop();

                    final sessionProv = context.read<SessionProvider>();
                    try {
                      bool hasActive = false;
                      for (int attempt = 0; attempt < 3; attempt++) {
                        final activeToken = await sessionProv
                            .findActiveRecitationRequest(currentUserId);
                        if (activeToken == null) {
                          hasActive = false;
                          break;
                        }
                        hasActive = true;
                        if (!mounted) return;
                        final proceed = await showActiveRequestWarning(
                          context,
                          sessionProv,
                          activeToken,
                          actingUid: currentUserId,
                        );
                        if (!proceed || !mounted) return;
                      }
                      if (hasActive) {
                        final stillActive = await sessionProv
                            .findActiveRecitationRequest(currentUserId);
                        if (stillActive != null) {
                          if (mounted) {
                            AppNotice.show(context,
                              const SnackBar(
                                content: Text(
                                  'تعذر إلغاء الطلب النشط حالياً، يرجى المحاولة مرة أخرى لاحقاً.',
                                ),
                              ),
                            );
                          }
                          return;
                        }
                      }

                      if (!mounted) return;
                      showHifzRequestDialog(
                        context: context,
                        competition: comp,
                        studentId: currentUserId,
                        suggestedStartPage: pageToStart,
                        missingPages: missingPages,
                        firestore: _firestore,
                      );
                    } catch (e) {
                      if (mounted) {
                        AppNotice.show(context,
                          SnackBar(
                            content: Text(
                              'حدث خطأ أثناء فحص الطلبات النشطة: $e',
                            ),
                          ),
                        );
                      }
                    }
                  }
                },
                icon: Icon(
                  Icons.record_voice_over,
                  color: AppPalette.of(context).onAccent,
                  size: 20,
                ),
                label: Text(
                  'طلب تسميع',
                  style: TextStyle(
                    color: AppPalette.of(context).onAccent,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPalette.of(context).accent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          if (comp.type == 'recitation')
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final compProv = context.read<CompetitionProvider>();
                  final appModeProvider = context.read<AppModeProvider>();

                  BuildContext? dialogContext;
                  showDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (dContext) {
                      dialogContext = dContext;
                      return const Center(
                        child: CircularProgressIndicator(),
                      );
                    },
                  );

                  try {
                    final resolvedContext = await compProv
                        .resolveRecitationCompetitionStart(
                          competitionId: comp.id,
                          studentId: currentUserId,
                        );

                    if (dialogContext != null && dialogContext!.mounted) {
                      Navigator.of(dialogContext!).pop();
                    }

                    await appModeProvider.saveLastPosition(
                      mode: AppMode.compReading,
                      compId: comp.id,
                    );

                    navigator.push(
                      MaterialPageRoute(
                        builder: (_) => MushafScreen(
                          initialMode: AppMode.compReading,
                          initialCompetitionContext: resolvedContext,
                        ),
                      ),
                    );
                  } catch (e) {
                    if (dialogContext != null && dialogContext!.mounted) {
                      Navigator.of(dialogContext!).pop();
                    }
                    AppNotice.showGlobal(
                      SnackBar(
                        content: Text(
                          'تعذر إطلاق منافسة التلاوة: $e',
                          style: const TextStyle(fontFamily: 'Cairo'),
                        ),
                      ),
                    );
                  }
                },
                icon: Icon(
                  Icons.play_circle_fill,
                  color: AppPalette.of(context).onAccent,
                  size: 20,
                ),
                label: Text(
                  'بدء القراءة والتلاوة',
                  style: TextStyle(
                    color: AppPalette.of(context).onAccent,
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPalette.of(context).accent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
        ],
      ),
    );
  }

  double mathMax(double a, double b) => a > b ? a : b;
}

/// Boards for a recitation session, sorted by page.
///
/// When the session lists [requiredPages], only those pages (inside
/// [startPage]..[endPage]) are read, in `whereIn` chunks of 10; otherwise the
/// whole session range is read. The result matches the old "read the range,
/// keep the requested pages" list. Also used by the competition request
/// screen, so both accept paths open the same pages.
Future<List<Board>> loadSessionBoards(
  FirebaseFirestore firestore, {
  required int startPage,
  required int endPage,
  Object? requiredPages,
}) async {
  final boards = firestore.collection('boards');
  final docs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
  if (requiredPages is List) {
    final pages =
        requiredPages
            .whereType<num>()
            .map((page) => page.toInt())
            .where((page) => page >= startPage && page <= endPage)
            .toSet()
            .toList()
          ..sort();
    for (var i = 0; i < pages.length; i += 10) {
      final chunk = pages.sublist(i, (i + 10).clamp(0, pages.length));
      final snapshot = await boards.where('pageNumber', whereIn: chunk).get();
      docs.addAll(snapshot.docs);
    }
  } else {
    final snapshot = await boards
        .where('pageNumber', isGreaterThanOrEqualTo: startPage)
        .where('pageNumber', isLessThanOrEqualTo: endPage)
        .get();
    docs.addAll(snapshot.docs);
  }
  final result = docs.map((d) => Board.fromFirestore(d.id, d.data())).toList()
    ..sort((a, b) {
      final byPage = (a.pageNumber ?? 0).compareTo(b.pageNumber ?? 0);
      return byPage != 0 ? byPage : (a.id ?? '').compareTo(b.id ?? '');
    });
  return result;
}
