import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import '../core/services/services.dart';
import '../core/models/models.dart';
import '../core/utils/env.dart';
import '../core/utils/password_account.dart';

class AuthProvider extends ChangeNotifier {
  final AuthService _authService;
  final FirebaseFirestore? _firestoreOverride;
  final Future<void> Function()? _initializeNotifications;
  late final NotificationService _notificationService = NotificationService();
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  final Future<void> Function()? _onAuthExit;
  final void Function(String uid, bool isAdmin)? _onAuthResume;
  final VoidCallback? _onAccountSwitch;

  final Future<dynamic> Function(Uint8List)? _uploadAvatar;

  AuthProvider({
    Future<dynamic> Function(Uint8List)? uploadAvatar,
    Future<void> Function()? onAuthExit,
    VoidCallback? onAccountSwitch,
    void Function(String uid, bool isAdmin)? onAuthResume,
    AuthService? authService,
    FirebaseFirestore? firestore,
    Future<void> Function()? initializeNotifications,
  }) : _uploadAvatar = uploadAvatar,
       _authService = authService ?? AuthService(),
       _firestoreOverride = firestore,
       _initializeNotifications = initializeNotifications,
       _onAuthExit = onAuthExit,
       _onAccountSwitch = onAccountSwitch,
       _onAuthResume = onAuthResume;

  AppUser? _user;
  bool _isAdminClaim = false;
  StreamSubscription<DocumentSnapshot>? _userSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _studentLinksSubscription;
  StreamSubscription<User?>? _authSubscription;
  Set<String> _linkedStudentIds = <String>{};

  int _authGeneration = 0;
  int _listenerGeneration = 0;
  String? _activeAuthUid;

  AppUser? get user => _user;

  bool get isLoggedIn => _user != null;
  bool get isAdmin =>
      _user != null && _isAdminClaim && _user!.role == UserRole.admin;
  bool get hasLinkedStudents => hasAnyStudentLink(
    reverseStudentIds: _linkedStudentIds,
  );
  bool get isAssistant => _user != null && hasLinkedStudents && !isAdmin;
  bool get isStudent => _user != null && !isAdmin;
  bool get canCreateCompetitions => _user != null;

  /// Relationship-backed permission predicate shared by the live getter and
  /// tests. Normal users can be students and assistants at the same time.
  @visibleForTesting
  static bool hasAnyStudentLink({
    required Iterable<String> reverseStudentIds,
  }) {
    return reverseStudentIds.any((id) => id.trim().isNotEmpty);
  }

  @override
  void dispose() {
    // Mark both lifecycles invalid before tearing down so no late callback notifies.
    _authGeneration++;
    _listenerGeneration++;
    final authSub = _authSubscription;
    _authSubscription = null;
    final userSub = _userSubscription;
    _userSubscription = null;
    final studentLinksSub = _studentLinksSubscription;
    _studentLinksSubscription = null;
    _linkedStudentIds = <String>{};
    _isAdminClaim = false;
    _activeAuthUid = null;
    if (authSub != null) {
      unawaited(_safeCancel(authSub));
    }
    if (userSub != null) {
      unawaited(_safeCancel(userSub));
    }
    if (studentLinksSub != null) {
      unawaited(_safeCancel(studentLinksSub));
    }
    _deletionTimer?.cancel();
    super.dispose();
  }

  Future<void> _safeCancel<T>(StreamSubscription<T> sub) async {
    try {
      await sub.cancel();
    } catch (_) {
      // Cancellation failure must not become an unhandled error.
    }
  }

  Future<void> init() async {
    // Sign-in must never wait for the notification permission dialog or fail
    // with it. initialize() registers the push token of a user who signed in
    // before the permission was answered.
    unawaited(
      Future.sync(
        _initializeNotifications ?? _notificationService.initialize,
      ).then<void>(
        (_) {},
        onError: (error, _) {
          debugPrint('Notification setup failed: ${error.runtimeType}');
        },
      ),
    );

    // Single authoritative auth-state path: authStateChanges also emits the
    // current user on subscription, so the manual currentUser block is removed
    // to eliminate the duplicate startup race. The async handler is not passed
    // directly as onData; a synchronous wrapper owns its returned future so no
    // exception thrown later by the handler can surface as an unhandled async error.
    _authSubscription = _authService.authStateChanges.listen(
      (User? firebaseUser) {
        unawaited(
          _handleAuthState(firebaseUser).then<void>(
            (_) {},
            onError: (error, _) {
              debugPrint('Auth state handler error: $error');
            },
          ),
        );
      },
      onError: (error, _) {
        debugPrint('Auth state stream error: $error');
      },
    );
    notifyListeners();
  }

  Future<void> _handleAuthState(User? firebaseUser) async {
    if (firebaseUser != null && _activeAuthUid == firebaseUser.uid) {
      final generation = _authGeneration;
      try {
        final hasAdminClaim = await _authService.getHasAdminClaim();
        if (generation != _authGeneration ||
            _activeAuthUid != firebaseUser.uid ||
            _authService.currentUser?.uid != firebaseUser.uid ||
            _isAdminClaim == hasAdminClaim) {
          return;
        }
        _isAdminClaim = hasAdminClaim;
        notifyListeners();
      } catch (error) {
        debugPrint('Auth token refresh handler error: $error');
      }
      return;
    }

    final generation = ++_authGeneration;
    final previousUid = _activeAuthUid;
    _activeAuthUid = firebaseUser?.uid;
    _clearDeletion();
    // A board reset can synchronously notify a newly mounted home screen.
    // Retire the old profile before that callback or any asynchronous work.
    final staleProfile = _user != null && _user!.uid != _activeAuthUid;
    if (staleProfile) _user = null;
    if (previousUid != null || staleProfile) {
      _isAdminClaim = false;
      _linkedStudentIds = <String>{};
      _onAccountSwitch?.call();
      notifyListeners();
    }
    // Start rotation immediately, even if loading the next profile fails.
    if (_initializeNotifications == null) {
      unawaited(_notificationService.changePushUser(firebaseUser?.uid));
    }

    // Stop any previous user-document listener before processing new state.
    await _stopUserSubscription();
    if (generation != _authGeneration) return;

    if (firebaseUser != null) {
      final appUser = await _authService.getCurrentUser();
      // Abandon if a newer auth event arrived or Firebase no longer reports this UID.
      if (generation != _authGeneration) return;
      if (_authService.currentUser?.uid != firebaseUser.uid) return;
      // The profile role is only a refresh hint. Admin authority still comes
      // from the trusted claim and the server-side role check.
      var hasAdminClaim = await _authService.getHasAdminClaim();
      if (appUser?.role == UserRole.admin && !hasAdminClaim) {
        hasAdminClaim = await _authService.getHasAdminClaim(forceRefresh: true);
      }
      if (generation != _authGeneration) return;
      if (_authService.currentUser?.uid != firebaseUser.uid) return;
      _user = appUser;
      _isAdminClaim = hasAdminClaim;
      notifyListeners();
      unawaited(refreshDeletionStatus());
      _startUserSubscription(firebaseUser.uid);
      _onAuthResume?.call(firebaseUser.uid, isAdmin);
    } else {
      await _onAuthExit?.call();
      if (generation != _authGeneration) return;
      if (_user != null || _isAdminClaim || _linkedStudentIds.isNotEmpty) {
        _user = null;
        _isAdminClaim = false;
        _linkedStudentIds = <String>{};
        notifyListeners();
      }
    }
  }

  void _startUserSubscription(String uid) {
    // Synchronously capture and detach any prior subscription.
    final previous = _userSubscription;
    _userSubscription = null;
    if (previous != null) {
      unawaited(_safeCancel(previous));
    }

    // Advance the listener generation so any stale callback is rejected, then
    // install the new guarded listener.
    final generation = ++_listenerGeneration;
    _userSubscription = _firestore
        .collection('users')
        .doc(uid)
        .snapshots()
        .listen(
          (snapshot) {
            // Require both a current listener generation and the same Firebase UID,
            // so stale same-UID sessions cannot publish into a newer session.
            if (generation != _listenerGeneration) return;
            final firebaseUser = _authService.currentUser;
            if (firebaseUser == null || firebaseUser.uid != uid) return;
            if (snapshot.data()?['username'] != null) {
              final previousRole = _user?.role;
              _user = AppUser.fromFirestore(
                snapshot.id,
                snapshot.data()!,
                authEmail: firebaseUser.email,
              );
              notifyListeners();
              if (previousRole != _user!.role &&
                  (previousRole == UserRole.admin ||
                      _user!.role == UserRole.admin)) {
                unawaited(_refreshAdminClaim(uid, generation));
              }
            }
          },
          onError: (error, _) {
            if (generation != _listenerGeneration) return;
            if (_authService.currentUser?.uid != uid) return;
            // Never let a Firestore rejection reach the uncaught-error handler.
            debugPrint('User document stream error: $error');
          },
        );

    _studentLinksSubscription = _firestore
        .collection('users')
        .where('assistants', arrayContains: uid)
        .snapshots()
        .listen(
          (snapshot) {
            if (generation != _listenerGeneration) return;
            if (_authService.currentUser?.uid != uid) return;
            final nextIds = snapshot.docs.map((doc) => doc.id).toSet();
            if (setEquals(_linkedStudentIds, nextIds)) return;
            _linkedStudentIds = nextIds;
            notifyListeners();
          },
          onError: (error, _) {
            if (generation != _listenerGeneration) return;
            if (_authService.currentUser?.uid != uid) return;
            // The reverse assistants query is the only source of assistant
            // capability; the legacy students field is no longer read.
            debugPrint('Student relationship stream error: $error');
          },
        );
  }

  Future<void> _refreshAdminClaim(String uid, int generation) async {
    try {
      final hasAdminClaim = await _authService.getHasAdminClaim(
        forceRefresh: true,
      );
      if (generation != _listenerGeneration ||
          _authService.currentUser?.uid != uid ||
          _isAdminClaim == hasAdminClaim) {
        return;
      }
      _isAdminClaim = hasAdminClaim;
      notifyListeners();
    } catch (error) {
      debugPrint('Failed to refresh admin claim after role change: $error');
    }
  }

  Future<void> _stopUserSubscription() async {
    // Synchronously detach and invalidate before the first await so a concurrent
    // callback cannot observe a partially torn-down subscription.
    final sub = _userSubscription;
    _userSubscription = null;
    final studentLinksSub = _studentLinksSubscription;
    _studentLinksSubscription = null;
    _listenerGeneration++;
    if (sub != null) {
      unawaited(_safeCancel(sub));
    }
    if (studentLinksSub != null) {
      await _safeCancel(studentLinksSub);
    }
  }

  Future<AppUser?> signInWithGoogle() async {
    const limit = Duration(seconds: 30);
    final user = await _authService.signInWithGoogle();
    var isAdminClaim = await _authService.getHasAdminClaim().timeout(limit);
    if (user?.role == UserRole.admin && !isAdminClaim) {
      isAdminClaim = await _authService
          .getHasAdminClaim(forceRefresh: true)
          .timeout(limit);
    }
    // Set together, so a failed step never leaves a half signed-in account.
    _user = user;
    _isAdminClaim = isAdminClaim;
    if (_user != null) notifyListeners();
    return _user;
  }

  Future<AppUser?> signInWithLocalTestAccount({
    required String email,
    required String password,
  }) async {
    if (!Env.useFirebaseEmulators) {
      throw StateError('Local test accounts require Firebase emulator mode.');
    }
    _user = await _authService.signInWithLocalTestAccount(
      email: email,
      password: password,
    );
    _isAdminClaim = _user == null
        ? false
        : await _authService.getHasAdminClaim(forceRefresh: true);
    if (_user != null) notifyListeners();
    return _user;
  }

  Future<bool> signInWithPassword(String email, String password) async {
    _user = await _authService.signInWithPassword(email, password);
    _isAdminClaim = await _authService.getHasAdminClaim();
    if (_user?.role == UserRole.admin && !_isAdminClaim) {
      _isAdminClaim = await _authService.getHasAdminClaim(forceRefresh: true);
    }
    if (_user != null) notifyListeners();
    return _user != null;
  }

  String? get passwordLoginUsername =>
      usernameFromLoginEmail(_authService.currentUser?.email);

  Future<UsernameCheck> checkUsername(String username, {bool suggest = false}) =>
      _authService.checkUsername(username, suggest: suggest);

  Future<void> sendPasswordReset(String gmail) =>
      _authService.sendPasswordReset(gmail);

  Future<void> completeRegistration({
    required String username,
    required String fullName,
    required String gender,
    bool isPublicAssistant = false,
    String quranicCv = '',
    String? password,
    String gmail = '',
  }) async {
    if (password != null) {
      await _authService.createPasswordAccount(
        username: username,
        gmail: gmail,
        password: password,
      );
    }
    final uid = _authService.currentUser?.uid;
    if (uid == null) {
      throw StateError('Registration requires an authenticated user.');
    }
    final generation = _authGeneration;

    await _authService.completeRegistration(
      username: username,
      fullName: fullName,
      gender: gender,
      isPublicAssistant: isPublicAssistant,
      quranicCv: quranicCv,
    );

    await _reloadProfile(uid, generation, registering: true);
  }

  bool _sameProfile(String uid, int generation, {bool registering = false}) =>
      generation == _authGeneration &&
      _authService.currentUser?.uid == uid &&
      (_user?.uid == uid || (registering && _user == null));

  Future<void> _reloadProfile(
    String uid,
    int generation, {
    bool registering = false,
  }) async {
    bool current() => _sameProfile(uid, generation, registering: registering);
    if (!current()) return;
    final refreshed = await _authService.getCurrentUser();
    if (!current() || refreshed?.uid != uid) return;
    _user = refreshed;
    notifyListeners();
  }

  Future<void> updateUserProfile({
    required String username,
    required bool isPublicAssistant,
    required String quranicCv,
    String? profilePictureUrl,
  }) async {
    final user = _user;
    final generation = _authGeneration;
    if (user == null || !_sameProfile(user.uid, generation)) return;

    if (normalizeUsername(username) != user.username) {
      try {
        await _authService.updateProfile(
          username: username,
          isPublicAssistant: isPublicAssistant,
          quranicCv: quranicCv,
          profilePictureUrl: profilePictureUrl,
        );
      } on FirebaseFunctionsException catch (error) {
        if (error.code == 'already-exists') {
          throw Exception('اسم المستخدم مسجل مسبقاً، يرجى اختيار اسم آخر.');
        }
        rethrow;
      }
    } else {
      await _firestore.collection('users').doc(user.uid).update({
        'isPublicAssistant': isPublicAssistant,
        'quranicCv': quranicCv,
        'profilePictureUrl': ?profilePictureUrl,
      });
    }

    await _reloadProfile(user.uid, generation);
  }

  Future<void> updateRecitationSchedule(Map<String, dynamic> schedule) async {
    final uid = _user?.uid;
    final generation = _authGeneration;
    if (uid == null || !_sameProfile(uid, generation)) return;

    await _firestore.collection('users').doc(uid).update(
      {'recitationSchedule': schedule, 'scheduleCompleted': true},
    );

    await _reloadProfile(uid, generation);
  }

  Future<dynamic> _uploadImage(Uint8List imageBytes) async {
    final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable(
          'uploadProfilePicture',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
        )
        .call({'imageBase64': base64Encode(imageBytes)});
    return result.data;
  }

  Future<void> uploadProfilePicture(Uint8List imageBytes) async {
    final uid = _user?.uid;
    final generation = _authGeneration;
    if (uid == null || !_sameProfile(uid, generation)) return;
    if (imageBytes.isEmpty || imageBytes.length > 3 * 1024 * 1024) {
      throw const FormatException('حجم الصورة يجب ألا يتجاوز 3 ميجابايت.');
    }
    try {
      final data = await (_uploadAvatar ?? _uploadImage)(imageBytes);
      if (!_sameProfile(uid, generation)) return;
      final downloadUrl = data is Map ? data['downloadUrl'] : null;
      if (downloadUrl is! String || !downloadUrl.startsWith('https://')) {
        throw StateError('تعذر التحقق من رابط الصورة المحفوظة.');
      }

      _user = _user?.copyWith(profilePictureUrl: downloadUrl);
      notifyListeners();
    } on FirebaseFunctionsException catch (error) {
      throw StateError(error.message ?? 'تعذر رفع الصورة الشخصية.');
    } catch (e) {
      debugPrint('Profile image upload failed: ${e.runtimeType}.');
      rethrow;
    }
  }

  Future<void> setBuiltInAvatar(String avatarKey) async {
    final uid = _user?.uid;
    final generation = _authGeneration;
    if (uid == null || !_sameProfile(uid, generation)) return;
    await _firestore.collection('users').doc(uid).update(
      {'profilePictureUrl': avatarKey},
    );

    if (!_sameProfile(uid, generation)) return;
    _user = _user?.copyWith(profilePictureUrl: avatarKey);
    notifyListeners();
  }

  Future<void> removeProfilePicture() async {
    final user = _user;
    final generation = _authGeneration;
    if (user == null || !_sameProfile(user.uid, generation)) return;

    // Delete from Firestore first
    await _firestore.collection('users').doc(user.uid).update(
      {'profilePictureUrl': FieldValue.delete()},
    );

    // If it was a custom network image, try deleting from Storage
    if (!_sameProfile(user.uid, generation)) return;
    final currentUrl = user.profilePictureUrl ?? '';
    if (currentUrl.startsWith('http')) {
      try {
        final ref = FirebaseStorage.instance.refFromURL(currentUrl);
        await ref.delete();
      } catch (e) {
        debugPrint('Error deleting old avatar from storage: $e');
      }
    }

    await _reloadProfile(user.uid, generation);
  }

  Future<void> signOut() async {
    final uid = _user?.uid;
    // Invalidate any older in-flight non-null auth event before teardown.
    _authGeneration++;
    _clearDeletion();
    try {
      // Start the revocation deadline before potentially slow stream cleanup.
      Future<void>? revocation;
      if (_initializeNotifications == null) {
        revocation = _notificationService.changePushUser(null).timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        );
      }
      // Stop notification streams while Firebase auth is still present.
      await _onAuthExit?.call();
      await revocation;
      // Stop the user-document listener BEFORE Firebase auth is lost.
      await _stopUserSubscription();
      await _authService.signOut();
      _user = null;
      notifyListeners();
    } catch (e) {
      // Rollback: if the same Firebase user is still authenticated, restore both
      // lifecycles — restart the user-document listener (new generation) and resume notifications.
      if (uid != null && _authService.currentUser?.uid == uid) {
        if (_initializeNotifications == null) {
          unawaited(_notificationService.changePushUser(uid));
        }
        _startUserSubscription(uid);
        unawaited(refreshDeletionStatus());
        _onAuthResume?.call(uid, isAdmin);
      }
      rethrow;
    }
  }

  void _clearDeletion() {
    _deletionTimer?.cancel();
    _deletion = null;
    _closedRequestId = null;
    _deletionBusy = false;
    _deletionMessage = null;
  }

  // Web timers cannot span the full 30-day grace period in a single delay.
  void _scheduleCutoff(DateTime deadline) {
    final remaining = deadline.difference(DateTime.now());
    const maxDelay = Duration(days: 20);
    if (remaining > maxDelay) {
      _deletionTimer = Timer(maxDelay, () => _scheduleCutoff(deadline));
    } else if (remaining > Duration.zero) {
      _deletionTimer = Timer(remaining, notifyListeners);
    } else {
      notifyListeners();
    }
  }

  DeletionStatus? _deletion;
  Timer? _deletionTimer;
  bool _deletionBusy = false;
  String? _deletionMessage;
  String? _closedRequestId;

  bool get deletionClosed =>
      (_deletion?.closedAt(DateTime.now()) ?? false) ||
      (_closedRequestId != null && _deletion?.requestId == _closedRequestId &&
          _deletion?.status == 'pending');

  DeletionStatus? get deletion => _deletion;
  bool get deletionBusy => _deletionBusy;
  String? get deletionMessage => _deletionMessage;

  Future<void> refreshDeletionStatus() => _updateDeletion();

  Future<void> requestAccountDeletion() => _updateDeletion(submit: true);

  Future<void> cancelAccountDeletion(String requestId) =>
      _updateDeletion(cancelId: requestId);

  Future<void> _updateDeletion({bool submit = false, String? cancelId}) async {
    final uid = _user?.uid;
    final generation = _authGeneration;
    if (uid == null || _deletionBusy || !_sameProfile(uid, generation)) return;
    if (submit || cancelId != null) {
      final current = _deletion;
      if (current == null || deletionClosed) return;
      if (submit && current.status == 'pending') return;
      if (cancelId != null &&
          (current.status != 'pending' || current.requestId != cancelId)) {
        return;
      }
    }

    _deletionBusy = true;
    _deletionMessage = null;
    notifyListeners();
    try {
      if (submit) {
        // The legacy acknowledgement has no ID or deadline.
        await _authService.requestAccountDeletion();
        if (!_sameProfile(uid, generation)) return;
      }
      final reply = cancelId == null
          ? await _authService.getAccountDeletionStatus()
          : await _authService.cancelAccountDeletion(cancelId);
      if (!_sameProfile(uid, generation)) return;
      if (submit && reply.status != 'pending') throw const FormatException();
      _deletion = reply;
      _deletionTimer?.cancel();
      if (reply.status == 'pending') {
        // A matching cancel that remains pending has passed server cutoff,
        // even when the device clock is behind.
        if (cancelId != null) _closedRequestId = cancelId;
        if (!deletionClosed) _scheduleCutoff(reply.deleteAfter!);
      }
      if (cancelId != null && reply.status == 'cancelled') {
        _deletionMessage = 'أُلغي طلب الحذف';
      }
    } catch (error) {
      if (!_sameProfile(uid, generation)) return;
      if (error is FirebaseAuthException && error.code == 'requires-recent-login') {
        _deletionMessage = 'سجّل الدخول مجددًا إلى الحساب نفسه';
      } else {
        _deletion = null;
        _deletionMessage = 'تعذّر تأكيد حالة الطلب. حاول مجددًا';
      }
    } finally {
      if (_sameProfile(uid, generation)) {
        _deletionBusy = false;
        notifyListeners();
      }
    }
  }
}
