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

part 'social/social_lists.dart';
part 'social/social_search.dart';
part 'social/social_requests.dart';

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
}
