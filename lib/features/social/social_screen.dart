import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_themed.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../../providers/session_provider.dart';
import '../../core/services/services.dart';
import '../../core/models/models.dart';
import '../sessions/session_status_screen.dart';
import 'student_parts_screen.dart';
import '../profile/recitation_schedule_setup.dart';
import '../../widgets/user_avatar.dart';
import '../sessions/widgets/scheduled_session_banner.dart';
import '../sessions/widgets/session_request_banner.dart';
import '../../core/ui/app_notice.dart';

Future<List<Map<String, dynamic>>> searchPublicProfiles(
  FirebaseFirestore db,
  String target,
) async {
  final profiles = db.collection('publicProfiles');
  final results = await Future.wait([
    for (final field in ['username', 'fullName'])
      profiles.orderBy(field).startAt([target]).endAt(['$target\uf8ff']).limit(10).get(),
    profiles.where('nameWords', arrayContains: target).limit(10).get(),
  ]);
  return {
    for (final page in results)
      for (final doc in page.docs) doc.id: {...doc.data(), 'uid': doc.id},
  }.values.take(10).toList();
}

void showScheduleRequiredDialog(BuildContext context) {
  showDialog(
    context: context,
    builder: (dialogContext) => AppThemed(child: Builder(builder: (themedContext) => AlertDialog(
      title: Text("تنبيه هام", textAlign: TextAlign.center, style: TextStyle(color: AppPalette.of(themedContext).warning)),
      content: const Text(
        "يجب أولاً تحديد مواعيد التسميع المناسبة لك في البروفايل حتى تتمكن من طلب مساعد.",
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
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const RecitationScheduleSetupScreen()),
            );
          },
          style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(themedContext).accent),
          child: Text("حسناً", style: TextStyle(color: AppPalette.of(themedContext).onAccent)),
        ),
      ],
    ))),
  );
}

class SocialScreen extends StatefulWidget {
  final int initialTabIndex;
  const SocialScreen({super.key, this.initialTabIndex = 0});

  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen> {
  StreamSubscription? _activeRequestSub;
  StudentRequest? _activeRequest;
  StreamSubscription? _activeSessionSub;
  StreamSubscription? _studentsDocSub;
  StreamSubscription? _assistantsDocSub;
  List<Map<String, dynamic>> _studentsProfiles = [];
  List<Map<String, dynamic>> _assistantsProfiles = [];
  Set<String> _assistantIds = {};
  bool _navigatingToSession = false;
  bool _sessionStreamInitialized = false;
  final RelationshipService _relationshipService = RelationshipService();
  StreamSubscription? _pendingRelationshipSub;
  StreamSubscription? _outgoingRelationshipSub; // لمتابعة الطلبات الصادرة
  StreamSubscription? _acceptedRelationshipSub; // مزامنة فورية عند قبول طلب الإضافة
  List<StudentRequest> _relationshipRequests = [];
  List<StudentRequest> _outgoingRequests = []; // الطلبات الصادرة المعلقة
  StreamSubscription? _incomingOffersSub;
  List<StudentRequest> _incomingOffers = [];
  StreamSubscription? _activePublicRequestSub;
  StudentRequest? _activePublicRequest;
  
  StreamSubscription? _assistantSentOffersSub;
  List<StudentRequest> _assistantSentOffers = [];

  Map<String, double> _memorizationProgress = {};

  // One uid -> publicProfile map for every card on this screen (B1-05/B1-06).
  final Map<String, Map<String, dynamic>> _profiles = {};
  final Set<String> _profileMisses = {};
  final Set<String> _profileInflight = {};
  final Set<String> _profileQueue = {};
  bool _profileFetchScheduled = false;

  void _rememberProfiles(Iterable<Map<String, dynamic>> profiles) {
    for (final profile in profiles) {
      final uid = profile['uid'];
      if (uid is String && uid.isNotEmpty) {
        _profiles[uid] = profile;
        _profileMisses.remove(uid);
      }
    }
  }

  /// Fetches only the uids not already known, by chunked `whereIn` (the rules
  /// require `limit <= 10` on publicProfiles lists), and returns the known
  /// profiles of [uids].
  Future<List<Map<String, dynamic>>> _fetchProfiles(Iterable<String> uids) async {
    final wanted = uids.map((u) => u.trim()).where((u) => u.isNotEmpty).toSet();
    final missing = wanted
        .where((u) =>
            !_profiles.containsKey(u) &&
            !_profileMisses.contains(u) &&
            !_profileInflight.contains(u))
        .toList();
    _profileInflight.addAll(missing);
    try {
      for (var i = 0; i < missing.length; i += 10) {
        final chunk = missing.skip(i).take(10).toList();
        final snapshot = await FirebaseFirestore.instance
            .collection('publicProfiles')
            .where('uid', whereIn: chunk)
            .limit(10)
            .get();
        _rememberProfiles(snapshot.docs.map((doc) => doc.data()));
      }
    } finally {
      _profileInflight.removeAll(missing);
      _profileMisses.addAll(missing.where((u) => !_profiles.containsKey(u)));
    }
    return [
      for (final uid in wanted)
        if (_profiles[uid] != null) _profiles[uid]!,
    ];
  }

  /// The profile for a card. A missing uid is queued and fetched once, after
  /// the frame, together with the other missing uids.
  Map<String, dynamic>? _profileFor(String uid) {
    final profile = _profiles[uid];
    if (profile != null ||
        uid.isEmpty ||
        _profileMisses.contains(uid) ||
        _profileInflight.contains(uid)) {
      return profile;
    }
    _profileQueue.add(uid);
    if (!_profileFetchScheduled) {
      _profileFetchScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        _profileFetchScheduled = false;
        final batch = _profileQueue.toList();
        _profileQueue.clear();
        try {
          await _fetchProfiles(batch);
        } catch (e) {
          debugPrint('SocialScreen: profile fetch failed: $e');
        }
        if (mounted) setState(() {});
      });
    }
    return null;
  }
  Map<String, double> _readingProgress = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initStreams());
  }

  void _initStreams() {
    final authProv = context.read<app_auth.AuthProvider>();
    final sessionProv = context.read<SessionProvider>();
    final user = authProv.user;
    if (user == null) return;

    _relationshipService.cleanupOldRequests(user.uid);

    _incomingOffersSub?.cancel();
    _incomingOffersSub = _relationshipService
        .getPendingRelationshipRequestsStream(
          uid: user.uid,
          isAssistant: false,
        )
        .listen((reqs) {
      if (mounted) setState(() => _incomingOffers = reqs);
    });

    _pendingRelationshipSub?.cancel();
    _pendingRelationshipSub = _relationshipService
        .getPendingRelationshipRequestsStream(
          uid: user.uid,
          isAssistant: true,
        )
        .listen((reqs) {
      if (mounted) setState(() => _relationshipRequests = reqs);
    });

    // الطلبات الصادرة المعلقة (حيث المستخدم الحالي هو الطالب ولم تُقبل بعد)
    _outgoingRelationshipSub?.cancel();
    _outgoingRelationshipSub = FirebaseFirestore.instance
        .collection('studentRequests')
        .where('studentUid', isEqualTo: user.uid)
        .where('type', isEqualTo: 'relationship')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      final reqs = snapshot.docs
          .map((doc) => StudentRequest.fromFirestore(doc.id, doc.data()))
          .toList();
      setState(() => _outgoingRequests = reqs);
    });

    // متابعة العروض الصادرة من المساعد للطلاب
    _assistantSentOffersSub?.cancel();
    _assistantSentOffersSub = FirebaseFirestore.instance
        .collection('studentRequests')
        .where('initiatorUid', isEqualTo: user.uid)
        // قيد الطرف: القواعد لا تسمح بالقراءة إلا إذا أثبت الاستعلام أن القارئ طرف.
        .where('assistantUid', isEqualTo: user.uid)
        .where('type', isEqualTo: 'relationship')
        .where('status', whereIn: ['pending', 'rejected'])
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      final reqs = snapshot.docs
          .map((doc) => StudentRequest.fromFirestore(doc.id, doc.data()))
          .where((r) => r.assistantUid == user.uid) // تأكيد أن المستخدم هو المساعد
          .toList();
      setState(() => _assistantSentOffers = reqs);
    }, onError: (Object e) {
      debugPrint('Error listening to assistant sent offers: $e');
      if (mounted) setState(() => _assistantSentOffers = []);
    });

    // متابعة الطلب العام الخاص بالمستخدم (إن وجد) لتتيح له إلغاؤه
    _activePublicRequestSub?.cancel();
    _activePublicRequestSub = FirebaseFirestore.instance
        .collection('studentRequests')
        .where('studentUid', isEqualTo: user.uid)
        .where('type', isEqualTo: 'public_search')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      setState(() {
        if (snapshot.docs.isNotEmpty) {
          _activePublicRequest = StudentRequest.fromFirestore(
              snapshot.docs.first.id, snapshot.docs.first.data());
        } else {
          _activePublicRequest = null;
        }
      });
    });

    // مزامنة فورية: ربط الطلبات المقبولة (المستخدم الحالي = الطالب).
    // MainScreen has the same listener, but it is mounted only when opened
    // from the menu, so Social keeps its own. RelationshipService collapses
    // concurrent links of one request (B1-07); the users-doc listener below
    // reloads the assistants list after the link.
    _acceptedRelationshipSub?.cancel();
    _acceptedRelationshipSub = FirebaseFirestore.instance
        .collection('studentRequests')
        .where('studentUid', isEqualTo: user.uid)
        .where('type', isEqualTo: 'relationship')
        .where('status', isEqualTo: 'accepted')
        .snapshots()
        .listen((snapshot) async {
      for (final doc in snapshot.docs) {
        final assistantUid = (doc.data()['assistantUid'] as String?) ?? '';
        try {
          await _relationshipService.linkAssistantToStudent(
            studentUid: user.uid,
            assistantUid: assistantUid,
            requestId: doc.id,
          );
        } catch (e) {
          debugPrint('SocialScreen: خطأ في مزامنة طلب القبول: $e');
        }
      }
    });

    // TabController is now managed by DefaultTabController in build()

    _activeRequestSub?.cancel();
    _activeRequestSub =
        sessionProv.activeRequestForStudent(user.uid).listen((req) {
      if (mounted) setState(() => _activeRequest = req);
    });

    // Listen for new active sessions to auto-navigate
    // Skip the first emission to avoid navigating when the screen first opens
    _activeSessionSub?.cancel();
    _sessionStreamInitialized = false;
    _activeSessionSub =
        _activeSessionsForUser(user.uid).listen((sessions) {
      if (!_sessionStreamInitialized) {
        _sessionStreamInitialized = true;
        return; // Skip first emission
      }
      if (sessions.isEmpty || _navigatingToSession) return;
      final session = sessions.first;
      if (mounted) {
        _navigatingToSession = true;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => SessionStatusScreen(
              sessionId: session.id,
              partNumber: session.partId ?? 1,
            ),
          ),
        ).then((_) => _navigatingToSession = false);
      }
    });

    // Listen to own document for assistants list changes
    _assistantsDocSub?.cancel();
    _assistantsDocSub = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .snapshots()
        .listen((snapshot) async {
      if (!mounted) return;
      final data = snapshot.data();
      final ids = List<String>.from(data?['assistants'] ?? []);
      debugPrint('Assistants list updated for ${user.uid}: $ids');
      final cleanIds =
          ids.map((id) => id.trim()).where((id) => id.isNotEmpty).toList();
      // The account's own list decides "already linked", even when an
      // assistant's public profile has not loaded.
      _assistantIds = cleanIds.toSet();
      if (cleanIds.isEmpty) {
        if (mounted) setState(() => _assistantsProfiles = []);
        return;
      }
      final profiles = <Map<String, dynamic>>[];
      for (var i = 0; i < cleanIds.length; i += 10) {
        final chunk = cleanIds.skip(i).take(10).toList();
        final querySnapshot = await FirebaseFirestore.instance
            .collection('publicProfiles')
            .where('uid', whereIn: chunk)
            .limit(10)
            .get();
        profiles.addAll(querySnapshot.docs.map((doc) => doc.data()));
      }
      _rememberProfiles(profiles);
      if (mounted) setState(() => _assistantsProfiles = profiles);
    });

    // Discover students via arrayContains query on 'assistants' field.
    // Also merge in students from accepted/completed requests to cover the case
    // where the student hasn't opened their app yet to sync the relationship.
    _studentsDocSub?.cancel();
    _studentsDocSub = FirebaseFirestore.instance
        .collection('users')
        .where('assistants', arrayContains: user.uid)
        .snapshots()
        .listen((snapshot) async {
      if (!mounted) return;
      final profiles = snapshot.docs.map((doc) => doc.data()).toList();
      
      try {
        final requestsSnap = await FirebaseFirestore.instance
            .collection('studentRequests')
            .where('assistantUid', isEqualTo: user.uid)
            .where('type', isEqualTo: 'relationship')
            .where('status', whereIn: ['accepted', 'completed'])
            .get();
            
        final extraUids = requestsSnap.docs.map((d) => d.data()['studentUid'] as String? ?? '').toSet();
        final existingUids = profiles.map((p) => p['uid'] as String? ?? '').toSet();
        
        final extras = await _fetchProfiles(
            extraUids.where((uid) => !existingUids.contains(uid)));
        for (final profile in extras) {
          final uid = profile['uid'] as String? ?? '';
          if (existingUids.add(uid)) profiles.add(profile);
        }
      } catch (e) {
        debugPrint('Error fetching extra students: $e');
      }

      if (mounted) setState(() => _studentsProfiles = profiles);
    });
  }

  Stream<List<Session>> _activeSessionsForUser(String userUid) {
    final cutoff = DateTime.now().subtract(const Duration(hours: 2));
    return FirebaseFirestore.instance
        .collection('sessions')
        .where('status', isEqualTo: 'active')
        .where(
          Filter.or(
            Filter('studentUid', isEqualTo: userUid),
            Filter('assistantUid', isEqualTo: userUid),
          ),
        )
        .where('startedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(cutoff))
        .orderBy('startedAt', descending: true)
        .limit(5)
        .snapshots()
        .map((snapshot) {
      final now = DateTime.now();
      return snapshot.docs
          .map((doc) => Session.fromFirestore(doc.id, doc.data()))
          // Only auto-teleport if the session started recently (within the
          // last 2 hours); rows without startedAt are stale and never open.
          .where((s) {
            if (s.startedAt == null) return false;
            return now.difference(s.startedAt!).inHours < 2;
          })
          .toList();
    });
  }

  @override
  void dispose() {
    _activeRequestSub?.cancel();
    _activeSessionSub?.cancel();
    _studentsDocSub?.cancel();
    _assistantsDocSub?.cancel();
    _pendingRelationshipSub?.cancel();
    _outgoingRelationshipSub?.cancel();
    _acceptedRelationshipSub?.cancel();
    _incomingOffersSub?.cancel();
    _activePublicRequestSub?.cancel();
    _assistantSentOffersSub?.cancel();
    super.dispose();
  }

  // تحديث قوائم الطلاب والمساعدين يدوياً (سحب للتحديث)
  Future<void> _refreshLists() async {
    final authProv = context.read<app_auth.AuthProvider>();
    final user = authProv.user;
    if (user == null) return;

    // A pull-to-refresh refetches the card profiles too.
    _profiles.clear();
    _profileMisses.clear();

    try {
      // 1. مزامنة الطلبات المقبولة للمستخدم (كطالب)
      final acceptedAsStudentSnap = await FirebaseFirestore.instance
          .collection('studentRequests')
          .where('studentUid', isEqualTo: user.uid)
          .where('type', isEqualTo: 'relationship')
          .where('status', isEqualTo: 'accepted')
          .get(const GetOptions(source: Source.server));
      
      for (final doc in acceptedAsStudentSnap.docs) {
        final assistantUid = doc.data()['assistantUid'] as String;
        try {
          await _relationshipService.linkAssistantToStudent(
            studentUid: user.uid,
            assistantUid: assistantUid,
            requestId: doc.id,
          );
        } catch (e) {
          debugPrint('Error syncing request during refresh: $e');
        }
      }

      // 2. جلب المساعدين للمستخدم الحالي
      final myDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get(const GetOptions(source: Source.server));
      
      final ids = List<String>.from(myDoc.data()?['assistants'] ?? []);
      final cleanIds = ids.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet().toList();
      
      final newAssistants = <Map<String, dynamic>>[];
      for (var i = 0; i < cleanIds.length; i += 10) {
        final chunk = cleanIds.skip(i).take(10).toList();
        final querySnapshot = await FirebaseFirestore.instance
            .collection('publicProfiles')
            .where('uid', whereIn: chunk)
            .limit(10)
            .get(const GetOptions(source: Source.server));
        newAssistants.addAll(querySnapshot.docs.map((doc) => doc.data()));
      }

      // 3. جلب الطلاب (من arrayContains ومن الطلبات المكتملة/المقبولة)
      final newStudents = <Map<String, dynamic>>[];
      final studentsSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .where('assistants', arrayContains: user.uid)
          .get(const GetOptions(source: Source.server));
      newStudents.addAll(studentsSnapshot.docs.map((doc) => doc.data()));
      
      final acceptedAsAssistantSnap = await FirebaseFirestore.instance
          .collection('studentRequests')
          .where('assistantUid', isEqualTo: user.uid)
          .where('type', isEqualTo: 'relationship')
          .where('status', whereIn: ['accepted', 'completed'])
          .get(const GetOptions(source: Source.server));
          
      final extraStudentUids = acceptedAsAssistantSnap.docs
          .map((doc) => doc.data()['studentUid'] as String? ?? '')
          .toSet()
          .toList();

      final existingStudentUids = newStudents.map((s) => s['uid'] as String? ?? '').toSet();
      final missingStudentUids = extraStudentUids.where((id) => !existingStudentUids.contains(id)).toList();
      
      for (var i = 0; i < missingStudentUids.length; i += 10) {
        final chunk = missingStudentUids.skip(i).take(10).toList();
        final querySnapshot = await FirebaseFirestore.instance
            .collection('publicProfiles')
            .where('uid', whereIn: chunk)
            .limit(10)
            .get(const GetOptions(source: Source.server));
        newStudents.addAll(querySnapshot.docs.map((doc) => doc.data()));
      }

      // 4. جلب الطلبات المعلقة (الواردة)
      final pendingSnapshot = await FirebaseFirestore.instance
          .collection('studentRequests')
          .where('assistantUid', isEqualTo: user.uid)
          .where('status', isEqualTo: 'pending')
          .where('type', isEqualTo: 'relationship')
          .get(const GetOptions(source: Source.server));
      
      final newRequests = pendingSnapshot.docs
          .map((doc) => StudentRequest.fromFirestore(doc.id, doc.data()))
          .where((req) => req.studentUid != user.uid)
          .toList();

      // 5. جلب الطلبات المعلقة (الصادرة)
      final outgoingSnapshot = await FirebaseFirestore.instance
          .collection('studentRequests')
          .where('studentUid', isEqualTo: user.uid)
          .where('status', isEqualTo: 'pending')
          .where('type', isEqualTo: 'relationship')
          .get(const GetOptions(source: Source.server));
      
      final newOutgoingRequests = outgoingSnapshot.docs
          .map((doc) => StudentRequest.fromFirestore(doc.id, doc.data()))
          .toList();

      final sentOffersSnapshot = await FirebaseFirestore.instance
          .collection('studentRequests')
          .where('initiatorUid', isEqualTo: user.uid)
          .where('assistantUid', isEqualTo: user.uid)
          .where('status', whereIn: ['pending', 'rejected'])
          .where('type', isEqualTo: 'relationship')
          .get(const GetOptions(source: Source.server));
      
      final newSentOffers = sentOffersSnapshot.docs
          .map((doc) => StudentRequest.fromFirestore(doc.id, doc.data()))
          .where((r) => r.assistantUid == user.uid)
          .toList();

      // 6. حساب نسب الإنجاز للطلاب
      final memorizationMap = <String, double>{};
      final readingMap = <String, double>{};
      
      if (newStudents.isNotEmpty) {
        final studentUids = newStudents.map((s) => s['uid'] as String? ?? '').toList();
        // Since whereIn supports up to 10 items, we can batch it or query per student.
        // Querying per student is safer if the list gets large.
        for (final uid in studentUids) {
          try {
            final plansSnap = await FirebaseFirestore.instance
                .collection('studyPlans')
                .where('studentUid', isEqualTo: uid)
                .where('isActive', isEqualTo: true)
                .get(const GetOptions(source: Source.server));
            for (var doc in plansSnap.docs) {
               final plan = StudyPlan.fromFirestore(doc.id, doc.data());
               final progress = plan.getProgressPercentage();
               if (plan.planType == 'reading') {
                   readingMap[uid] = progress;
               } else {
                   memorizationMap[uid] = progress;
               }
            }
          } catch (e) {
            debugPrint('Error fetching plans for $uid: $e');
          }
        }
      }

      // تحديث الواجهة فوراً بالبيانات الجديدة المجلوبة
      if (mounted) {
        _rememberProfiles(newAssistants);
        setState(() {
          _assistantsProfiles = newAssistants;
          _studentsProfiles = newStudents;
          _relationshipRequests = newRequests;
          _outgoingRequests = newOutgoingRequests;
          _assistantSentOffers = newSentOffers;
          _memorizationProgress = memorizationMap;
          _readingProgress = readingMap;
        });
      }
    } catch (e) {
      debugPrint("Error in _refreshLists: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<app_auth.AuthProvider>().user;
    final isPublicAssistant = user?.isPublicAssistant ?? false;
    final tabLength = isPublicAssistant ? 3 : 2;

    return DefaultTabController(
      length: tabLength,
      initialIndex: widget.initialTabIndex < tabLength ? widget.initialTabIndex : 0,
      child: Scaffold(
            appBar: AppBar(
              title: const Text("المتابعة الاجتماعية"),
              bottom: TabBar(
                tabs: [
                  const Tab(icon: Icon(Icons.school), text: "طلابي"),
                  const Tab(icon: Icon(Icons.person_search), text: "المساعدون"),
                  if (isPublicAssistant)
                    const Tab(icon: Icon(Icons.public), text: "طلبات المساعدة"),
                ],
              ),
            ),
            body: Column(
              children: [
                const SessionRequestBanner(appointmentsOnly: true),
                const ScheduledSessionBanner(),
                Expanded(
                  child: TabBarView(
                    children: [
                      _buildStudentsList(),
                      _buildAssistantsList(),
                      if (isPublicAssistant)
                        _buildPublicRequestsList(),
                    ],
                  ),
                ),
              ],
            ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _showRequestOptionsDialog,
            label: const Text("طلب إضافة مساعد"),
            icon: const Icon(Icons.add),
            backgroundColor: AppPalette.of(context).accent,
            foregroundColor: AppPalette.of(context).onAccent,
          ),
        ),
  );
}

  Widget _buildStudentsList() {
    if (_studentsProfiles.isEmpty && _relationshipRequests.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refreshLists,
        color: AppPalette.of(context).accent,
        child: ListView(
          children: const [
            SizedBox(height: 120),
            Center(child: Text("لا يوجد طلاب تتابعهم حالياً\nاسحب للأسفل للتحديث", textAlign: TextAlign.center)),
          ],
        ),
      );
    }

    final requestsCount = _relationshipRequests.length;
    final profilesCount = _studentsProfiles.length;

    return RefreshIndicator(
      onRefresh: _refreshLists,
      color: AppPalette.of(context).accent,
      child: ListView.builder(
        itemCount: requestsCount + profilesCount,
        itemBuilder: (context, index) {
          if (index < requestsCount) {
            final request = _relationshipRequests[index];
            return Builder(
              builder: (context) {
                final userSnapProfile = _profileFor(request.studentUid);
                int badgesCount = 0;
                String? profilePictureUrl;
                String? gender;
                if (userSnapProfile != null) {
                  final userData = userSnapProfile;
                  badgesCount = userData['badgesCount'] ?? 0;
                  profilePictureUrl = userData['profilePictureUrl'];
                  gender = userData['gender'];
                }
                return Card(
                  color: AppPalette.of(context).accent.withValues(alpha: 0.12),
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: AppPalette.of(context).border, width: 1),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            UserAvatar(
                              imageUrl: profilePictureUrl,
                              gender: gender,
                              radius: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    "${request.studentName} ${badgesCount > 0 ? '🏆 $badgesCount' : ''}",
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    "يريد إضافتك كمساعد له",
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppPalette.of(context).accent,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _rejectRelationshipRequest(request.id),
                              icon: const Icon(Icons.close, size: 16),
                              label: const Text("رفض"),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppPalette.of(context).danger,
                                side: BorderSide(color: AppPalette.of(context).danger),
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              onPressed: () => _acceptRelationshipRequest(request),
                              icon: const Icon(Icons.check, size: 16),
                              label: const Text("قبول"),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppPalette.of(context).accent,
                                foregroundColor: AppPalette.of(context).onAccent,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          }

          final profileIndex = index - requestsCount;
          var user = _studentsProfiles[profileIndex];
          final studentUid = user['uid'] ?? '';
          final studentName = user['fullName'] ?? '';
          
          final memProgress = _memorizationProgress[studentUid];
          final readProgress = _readingProgress[studentUid];

          return Card(
            margin: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 4,
            ),
            child: ListTile(
              leading: UserAvatar(
                imageUrl: user['profilePictureUrl'],
                gender: user['gender'],
                radius: 20,
              ),
              title: Text('$studentName ${user['badgesCount'] != null && user['badgesCount'] > 0 ? '🏆 ${user['badgesCount']}' : ''}'),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("@${user['username'] ?? ''}"),
                  if (memProgress != null || readProgress != null)
                    const SizedBox(height: 4),
                  if (memProgress != null || readProgress != null)
                    Row(
                      children: [
                        if (memProgress != null)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.psychology, size: 14, color: AppPalette.of(context).accent),
                              const SizedBox(width: 2),
                              Text('${(memProgress * 100).toStringAsFixed(1)}%', style: TextStyle(fontSize: 12, color: AppPalette.of(context).accent, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        if (memProgress != null && readProgress != null)
                          const SizedBox(width: 12),
                        if (readProgress != null)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.menu_book, size: 14, color: AppPalette.of(context).info),
                              const SizedBox(width: 2),
                              Text('${(readProgress * 100).toStringAsFixed(1)}%', style: TextStyle(fontSize: 12, color: AppPalette.of(context).info, fontWeight: FontWeight.bold)),
                            ],
                          ),
                      ],
                    ),
                ],
              ),
              trailing: IconButton(
                icon: Icon(Icons.person_remove, color: AppPalette.of(context).danger),
                onPressed: () => _confirmRemoveUser(
                  uid: studentUid,
                  name: studentName,
                  isAssistant: false,
                ),
              ),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => StudentPartsScreen(
                      studentUid: studentUid,
                      studentName: studentName,
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _buildAssistantsList() {
    if (_assistantsProfiles.isEmpty && _outgoingRequests.isEmpty && _incomingOffers.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refreshLists,
        color: AppPalette.of(context).accent,
        child: ListView(
          children: const [
            SizedBox(height: 120),
            Center(child: Text("لا يوجد مساعدون مضافون\nاسحب للأسفل للتحديث", textAlign: TextAlign.center)),
          ],
        ),
      );
    }

    final outgoingCount = _outgoingRequests.length;
    final incomingCount = _incomingOffers.length;
    final profilesCount = _assistantsProfiles.length;

    return RefreshIndicator(
      onRefresh: _refreshLists,
      color: AppPalette.of(context).accent,
      child: ListView.builder(
        itemCount: outgoingCount + incomingCount + profilesCount,
        itemBuilder: (context, index) {
          if (index < outgoingCount) {
            final request = _outgoingRequests[index];
            return Builder(
              builder: (context) {
                final snapshotProfile = _profileFor(request.assistantUid);
                String? profilePictureUrl;
                String? gender;
                if (snapshotProfile != null) {
                  final data = snapshotProfile;
                  profilePictureUrl = data['profilePictureUrl'];
                  gender = data['gender'];
                }
                return Card(
                  color: AppPalette.of(context).warning.withValues(alpha: 0.12),
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: ListTile(
                    leading: UserAvatar(
                      imageUrl: profilePictureUrl,
                      gender: gender,
                      radius: 20,
                    ),
                    title: Text(request.assistantName),
                    subtitle: Text(
                      'في انتظار قبول الطلب...',
                      style: TextStyle(
                        color: AppPalette.of(context).warning,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    trailing: IconButton(
                      icon: Icon(Icons.cancel, color: AppPalette.of(context).danger),
                      onPressed: () => _cancelOutgoingRequest(request.id),
                    ),
                  ),
                );
              },
            );
          } else if (index < outgoingCount + incomingCount) {
            final request = _incomingOffers[index - outgoingCount];
            return _buildIncomingOfferCard(request);
          }

          final profileIndex = index - outgoingCount - incomingCount;
          var user = _assistantsProfiles[profileIndex];
          final assistantUid = user['uid'] ?? '';
          final isRequested = _activeRequest?.assistantUid == assistantUid;

          return Card(
            color: isRequested ? AppPalette.of(context).warning.withValues(alpha: 0.12) : null,
            margin: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 4,
            ),
            child: ListTile(
              leading: UserAvatar(
                imageUrl: user['profilePictureUrl'],
                gender: user['gender'],
                radius: 20,
              ),
              title: Text(user['fullName'] ?? ''),
              subtitle: isRequested
                  ? Text(
                      'في انتظار المساعد...',
                      style: TextStyle(
                        color: AppPalette.of(context).warning,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  : Text("@${user['username'] ?? ''}"),
              trailing: isRequested
                  ? IconButton(
                      icon: Icon(
                        Icons.cancel,
                        color: AppPalette.of(context).danger,
                      ),
                      onPressed: () {
                        if (_activeRequest != null) {
                          context
                              .read<SessionProvider>()
                              .cancelDirectRequest(_activeRequest!.id);
                        }
                      },
                    )
                  : IconButton(
                      icon: Icon(Icons.person_remove, color: AppPalette.of(context).danger),
                      onPressed: () => _confirmRemoveUser(
                        uid: assistantUid,
                        name: user['fullName'] ?? '',
                        isAssistant: true,
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }




  void _showSearchDialog() {
    final TextEditingController searchController = TextEditingController();
    List<Map<String, dynamic>> suggestions = [];
    bool isLoading = false;
    Timer? debounce;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) {
          void onSearchChanged(String val) {
            if (debounce?.isActive ?? false) debounce!.cancel();
            
            final target = val.trim().toLowerCase();
            if (target.isEmpty) {
              setStateDialog(() {
                suggestions = [];
                isLoading = false;
              });
              return;
            }

            setStateDialog(() => isLoading = true);

            debounce = Timer(const Duration(milliseconds: 250), () async {
              try {
                final docs = await searchPublicProfiles(FirebaseFirestore.instance, target);
                if (!context.mounted || searchController.text.trim().toLowerCase() != target) return;
                setStateDialog(() {
                  suggestions = docs;
                  isLoading = false;
                });
              } catch (e) {
                debugPrint('Error searching users: $e');
                if (!context.mounted || searchController.text.trim().toLowerCase() != target) return;
                setStateDialog(() => isLoading = false);
              }
            });
          }

          return AlertDialog(
            title: const Text("البحث عن مستخدم", textAlign: TextAlign.center),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text("ابحث بالاسم أو اسم المستخدم"),
                  const SizedBox(height: 15),
                  TextField(
                    controller: searchController,
                    onChanged: onSearchChanged,
                    decoration: InputDecoration(
                      labelText: "اسم المستخدم",
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.alternate_email),
                      suffixIcon: isLoading 
                          ? const SizedBox(
                              width: 20, 
                              height: 20, 
                              child: Padding(
                                padding: EdgeInsets.all(12.0),
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ) 
                          : searchController.text.isNotEmpty 
                              ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    searchController.clear();
                                    onSearchChanged('');
                                  },
                                )
                              : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: suggestions.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Text(
                              searchController.text.isEmpty
                                  ? "ابدأ الكتابة للبحث..."
                                  : "لا توجد نتائج مطابقة",
                              style: TextStyle(color: AppPalette.of(context).mutedText),
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: suggestions.length,
                            separatorBuilder: (context, index) => const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final userData = suggestions[index];
                              final fullName = userData['fullName'] ?? '';
                              final username = userData['username'] ?? '';
                              final badgesCount = userData['badgesCount'] ?? 0;
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: UserAvatar(
                                  imageUrl: userData['profilePictureUrl'],
                                  gender: userData['gender'],
                                  radius: 18,
                                ),
                                title: Text(
                                  "$fullName ${badgesCount > 0 ? '🏆 $badgesCount' : ''}",
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                                subtitle: Text("@$username", style: const TextStyle(fontSize: 12)),
                                onTap: () {
                                  if (debounce?.isActive ?? false) debounce!.cancel();
                                  Navigator.pop(context);
                                  _showUserFoundDialog(userData);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  if (debounce?.isActive ?? false) debounce!.cancel();
                  Navigator.pop(context);
                },
                child: const Text("إلغاء"),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showUserFoundDialog(Map<String, dynamic> userData) {
    final authProv = context.read<app_auth.AuthProvider>();
    final currentUser = authProv.user;
    if (currentUser == null) return;

    final foundUid = (userData['uid'] as String?) ?? '';
    final isSelf = currentUser.uid == foundUid;
    final isLinked = _assistantIds.contains(foundUid);
    final isPending = _outgoingRequests.any((r) => r.assistantUid == foundUid);
    final String? statusText = isSelf
        ? "هذا حسابك الشخصي"
        : isLinked
            ? "مضاف كمساعد لك بالفعل"
            : isPending
                ? "أرسلت له طلب إضافة، وهو في انتظار رده"
                : null;
    final canAdd = statusText == null;
    const buttonText = "إرسال طلب إضافة كمساعد لي";
    bool isSending = false;
    String? sendError;

    showDialog(
      context: context,
      barrierDismissible: true /* changed for safety */,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
        title: const Text(
          "تم العثور على المستخدم",
          textAlign: TextAlign.center,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            UserAvatar(
              imageUrl: userData['profilePictureUrl'],
              gender: userData['gender'],
              radius: 30,
            ),
            const SizedBox(height: 10),
            Text(
              "${userData['fullName'] ?? ''} ${userData['badgesCount'] != null && userData['badgesCount'] > 0 ? '🏆 ${userData['badgesCount']}' : ''}",
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text("@${userData['username']}"),
            if (statusText != null) ...[
              const SizedBox(height: 10),
              Text(
                statusText,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isSelf ? AppPalette.of(context).danger : AppPalette.of(context).accent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
            if (sendError != null) ...[
              const SizedBox(height: 10),
              Text(
                sendError!,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppPalette.of(context).danger),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: isSending ? null : () => Navigator.pop(context),
            child: const Text("إلغاء"),
          ),
          if (canAdd)
            ElevatedButton(
              onPressed: isSending
                  ? null
                  : () async {
                      setStateDialog(() {
                        isSending = true;
                        sendError = null;
                      });
                      try {
                        await _sendAddRequest(userData);

                        if (context.mounted) {
                          Navigator.pop(context);
                          AppNotice.show(context,
                            const SnackBar(content: Text("تم إرسال طلب الإضافة بنجاح")),
                          );
                        }
                      } catch (e) {
                        debugPrint('Error sending request: $e');
                        // Server rejections carry a ready Arabic message;
                        // never show the technical error code.
                        final serverMessage =
                            e is FirebaseFunctionsException ? e.message : null;
                        setStateDialog(() {
                          isSending = false;
                          sendError = (serverMessage != null &&
                                  serverMessage.trim().isNotEmpty)
                              ? serverMessage
                              : "تعذر إرسال الطلب. تحقق من الاتصال ثم أعد المحاولة.";
                        });
                      }
                    },
              child: isSending
                  ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppPalette.of(context).onAccent))
                  : Text(buttonText),
            ),
        ],
      ),
      ),
    );
  }

  Future<void> _sendAddRequest(Map<String, dynamic> userData) async {
    final authProv = context.read<app_auth.AuthProvider>();
    final currentUser = authProv.user;
    if (currentUser == null) return;

    final foundUid = userData['uid'] ?? '';
    final foundName = userData['fullName'] ?? '';

    // The user sending the request is always the student, and the target user is always the assistant.
    final studentUid = currentUser.uid;
    final studentName = currentUser.fullName;
    final assistantUid = foundUid;
    final assistantName = foundName;

    await _relationshipService.createRelationshipRequest(
      studentUid: studentUid,
      studentName: studentName,
      assistantUid: assistantUid,
      assistantName: assistantName,
      initiatorUid: currentUser.uid,
    );
  }

  Future<void> _acceptRelationshipRequest(StudentRequest request) async {
    final authProv = context.read<app_auth.AuthProvider>();
    final user = authProv.user;
    if (user == null) return;

    try {
      await _relationshipService.acceptRelationshipRequest(
        request: request,
        currentUserUid: user.uid,
      );
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text("تم قبول الطلب بنجاح")),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(content: Text("خطأ أثناء قبول الطلب: $e")),
        );
      }
    }
  }

  Future<void> _rejectRelationshipRequest(String requestId) async {
    final authProv = context.read<app_auth.AuthProvider>();
    final user = authProv.user;
    if (user == null) return;
    try {
      await _relationshipService.rejectRelationshipRequest(
        requestId,
        actingUid: user.uid,
      );
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text("تم رفض الطلب")),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(content: Text("خطأ أثناء رفض الطلب: $e")),
        );
      }
    }
  }

  Future<void> _cancelOutgoingRequest(String requestId) async {
    final authProv = context.read<app_auth.AuthProvider>();
    final user = authProv.user;
    if (user == null) return;
    try {
      await _relationshipService.rejectRelationshipRequest(
        requestId,
        actingUid: user.uid,
      );
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text("تم إلغاء الطلب")),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(content: Text("خطأ أثناء الإلغاء: $e")),
        );
      }
    }
  }

  void _confirmRemoveUser({
    required String uid,
    required String name,
    required bool isAssistant,
  }) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          isAssistant ? "إزالة المساعد" : "إزالة الطالب",
          textAlign: TextAlign.center,
        ),
        content: Text(
          isAssistant
              ? "هل أنت متأكد من إزالة المساعد $name؟ لن يتمكن من التسميع لك بعد الآن."
              : "هل أنت متأكد من إزالة الطالب $name؟ لن تتمكن من التسميع له بعد الآن.",
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("إلغاء"),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              final authProv = context.read<app_auth.AuthProvider>();
              final currentUser = authProv.user;
              if (currentUser == null) return;


              try {
                await _relationshipService.unlinkAssistantAndStudent(
                  studentUid: isAssistant ? currentUser.uid : uid,
                  assistantUid: isAssistant ? uid : currentUser.uid,
                  currentUserUid: currentUser.uid,
                );
                AppNotice.showGlobal(
                  const SnackBar(content: Text("تمت الإزالة بنجاح")),
                );
              } catch (e) {
                AppNotice.showGlobal(
                  SnackBar(content: Text("خطأ أثناء الإزالة: $e")),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(context).danger),
            child: Text("إزالة", style: TextStyle(color: AppPalette.of(context).onAccent)),
          ),
        ],
      ),
    );
  }

  Widget _buildIncomingOfferCard(StudentRequest request) {
    return Builder(
      builder: (context) {
        final snapshotProfile = _profileFor(request.assistantUid);
        String cv = '';
        String? profilePictureUrl;
        String? gender;
        if (snapshotProfile != null) {
          final data = snapshotProfile;
          cv = data['quranicCv'] ?? '';
          profilePictureUrl = data['profilePictureUrl'];
          gender = data['gender'];
        }
        return Card(
          color: AppPalette.of(context).accent.withValues(alpha: 0.12),
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: AppPalette.of(context).border, width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(
                      imageUrl: profilePictureUrl,
                      gender: gender,
                      radius: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            request.assistantName,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          Text(
                            "مستعد لمساعدتك في التسميع!",
                            style: TextStyle(fontSize: 13, color: AppPalette.of(context).accent, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (cv.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppPalette.of(context).card,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppPalette.of(context).border),
                    ),
                    child: Text(
                      "السيرة القرآنية:\n$cv",
                      style: TextStyle(fontSize: 12, color: AppPalette.of(context).text),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _rejectRelationshipRequest(request.id),
                      icon: const Icon(Icons.close, size: 16),
                      label: const Text("رفض"),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppPalette.of(context).danger,
                        side: BorderSide(color: AppPalette.of(context).danger),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: () => _acceptRelationshipRequest(request),
                      icon: const Icon(Icons.check, size: 16),
                      label: const Text("قبول كمساعد"),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppPalette.of(context).accent,
                        foregroundColor: AppPalette.of(context).onAccent,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showRequestOptionsDialog() {
    final user = context.read<app_auth.AuthProvider>().user;
    if (user != null && !user.scheduleCompleted) {
      showScheduleRequiredDialog(context);
      return;
    }

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("طلب مساعد", textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                _showSearchDialog();
              },
              icon: const Icon(Icons.person_search),
              label: const Text("طلب مساعد محدد"),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: () async {
                Navigator.pop(context);
                if (_activePublicRequest != null) {
                  await _cancelPublicRequest(_activePublicRequest!.id);
                } else {
                  await _publishPublicRequest();
                }
              },
              icon: Icon(_activePublicRequest != null ? Icons.cancel : Icons.public),
              label: Text(_activePublicRequest != null ? "إلغاء طلب المساعدة العام" : "نشر طلب مساعدة للجميع"),
              style: ElevatedButton.styleFrom(
                backgroundColor: _activePublicRequest != null ? AppPalette.of(context).danger : AppPalette.of(context).warning,
                foregroundColor: AppPalette.of(context).onAccent,
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _publishPublicRequest() async {
    final user = context.read<app_auth.AuthProvider>().user;
    if (user == null) return;

    final now = DateTime.now();
    final recentRequests = user.publicRequestDates.where((d) => now.difference(d).inDays <= 30).toList();
    final remaining = (2 - recentRequests.length).clamp(0, 2);

    if (remaining <= 0) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text("عذراً", textAlign: TextAlign.center),
            content: const Text("لقد استنفدت الحد الأقصى لطلبات المساعدة العامة (طلبان) خلال آخر 30 يوماً. يمكنك الاستمرار في تقديم طلب مساعد محدد.", textAlign: TextAlign.center),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("حسناً"),
              ),
            ],
          ),
        );
      }
      return;
    }

    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("يرجى الانتباه", textAlign: TextAlign.center),
        content: Text("الحد الأقصى للطلبات العامة في الشهر عدد 2 طلب فقط.\n\nرصيد الطلبات المسموحة لك لهذا الشهر: $remaining", textAlign: TextAlign.center),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("إلغاء"),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(context).warning, foregroundColor: AppPalette.of(context).onAccent),
            child: const Text("موافق ونشر"),
          ),
        ],
      ),
    );

    if (proceed != true) return;

    try {
      await _relationshipService.createPublicRequest(
        studentUid: user.uid,
        studentName: user.fullName.isNotEmpty ? user.fullName : user.username,
        studentGender: user.gender.isNotEmpty ? user.gender : 'ذكر',
      );
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text('تم نشر طلبك العام بنجاح! سيظهر للمساعدين المتاحين')),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(content: Text(e.toString().replaceAll('Exception: ', ''))),
        );
      }
    }
  }

  Widget _buildPublicRequestsList() {
    final userGender = context.read<app_auth.AuthProvider>().user?.gender ?? 'ذكر';
    return StreamBuilder<List<StudentRequest>>(
      stream: _relationshipService.getPublicRequestsStream(userGender),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final requests = snapshot.data ?? [];
        if (requests.isEmpty) {
          return RefreshIndicator(
            onRefresh: _refreshLists,
            color: AppPalette.of(context).accent,
            child: ListView(
              children: const [
                SizedBox(height: 120),
                Center(child: Text("لا توجد طلبات مساعدة عامة حالياً", textAlign: TextAlign.center)),
              ],
            ),
          );
        }
        return ListView.builder(
          itemCount: requests.length,
          itemBuilder: (context, index) {
            final req = requests[index];
            final isSelf = context.read<app_auth.AuthProvider>().user?.uid == req.studentUid;
            final hasOfferedHelp = _assistantSentOffers.any((offer) => offer.studentUid == req.studentUid && offer.status == 'pending');
            final hasBeenRejected = _assistantSentOffers.any((offer) => offer.studentUid == req.studentUid && offer.status == 'rejected');
            
            if (hasBeenRejected) return const SizedBox.shrink();

            return Builder(
              builder: (context) {
                final userSnapProfile = _profileFor(req.studentUid);
                int badgesCount = 0;
                String? profilePictureUrl;
                String? gender;
                if (userSnapProfile != null) {
                  final userData = userSnapProfile;
                  badgesCount = userData['badgesCount'] ?? 0;
                  profilePictureUrl = userData['profilePictureUrl'];
                  gender = userData['gender'];
                }
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: ListTile(
                    leading: UserAvatar(
                      imageUrl: profilePictureUrl,
                      gender: gender,
                      radius: 20,
                    ),
                    title: Text(
                      "${req.studentName} ${badgesCount > 0 ? '🏆 $badgesCount' : ''}",
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text("يبحث عن مساعد للتسميع", style: TextStyle(color: AppPalette.of(context).accent)),
                    trailing: isSelf
                        ? TextButton.icon(
                            onPressed: () => _cancelPublicRequest(req.id),
                            icon: Icon(Icons.delete, color: AppPalette.of(context).danger, size: 20),
                            label: Text("إلغاء", style: TextStyle(color: AppPalette.of(context).danger)),
                          )
                        : ElevatedButton(
                            onPressed: hasOfferedHelp ? null : () => _offerHelpToPublicRequest(req),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppPalette.of(context).warning,
                              foregroundColor: AppPalette.of(context).onAccent,
                              disabledBackgroundColor: AppPalette.of(context).track,
                              disabledForegroundColor: AppPalette.of(context).text,
                            ),
                            child: Text(hasOfferedHelp ? "تم إرسال العرض" : "أنا مستعد"),
                          ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _cancelPublicRequest(String requestId) async {
    try {
      await _relationshipService.cancelPublicRequest(requestId);
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text('تم إلغاء طلبك العام بنجاح')),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(content: Text('حدث خطأ أثناء الإلغاء: $e')),
        );
      }
    }
  }

  Future<void> _offerHelpToPublicRequest(StudentRequest req) async {
    final user = context.read<app_auth.AuthProvider>().user;
    if (user == null) return;
    try {
      await _relationshipService.offerAssistantHelp(
        publicRequestId: req.id,
        studentUid: req.studentUid,
        studentName: req.studentName,
        assistantUid: user.uid,
        assistantName: user.fullName.isNotEmpty ? user.fullName : user.username,
      );
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text('تم إرسال عرض مساعدتك للطالب بنجاح!')),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(content: Text(e.toString().replaceAll('Exception: ', ''))),
        );
      }
    }
  }
}
