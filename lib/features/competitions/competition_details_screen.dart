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

part 'competition_details/competition_overview.dart';
part 'competition_details/competition_sessions_tab.dart';
part 'competition_details/competition_actions.dart';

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
