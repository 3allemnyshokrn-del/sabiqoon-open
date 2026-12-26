import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'app_telemetry_service.dart';
import '../models/app_user.dart';
import '../utils/password_account.dart';

class AuthService {
  AuthService({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  String? _pendingPasswordUid;
  FirebaseFunctions get _functions =>
      FirebaseFunctions.instanceFor(region: 'us-central1');

  User? get currentUser => _auth.currentUser;
  // Re-emit when Firebase refreshes the ID token so trusted custom claims are
  // reflected without relying on user-editable profile fields.
  Stream<User?> get authStateChanges => _auth.idTokenChanges();

  Future<bool> getHasAdminClaim({bool forceRefresh = false}) async {
    final user = _auth.currentUser;
    if (user == null) return false;
    final token = await user.getIdTokenResult(forceRefresh);
    return token.claims?['admin'] == true;
  }

  Future<AppUser?> signInWithGoogle() =>
      AppTelemetryService.trace('auth_google_sign_in', _signInWithGoogle);

  /// Limit for each network step of a Google sign-in. Choosing the account is
  /// not limited, because the person may take their time.
  static const _googleStepTimeout = Duration(seconds: 30);

  Future<AppUser?> _signInWithGoogle() async {
    try {
      UserCredential userCredential;

      if (kIsWeb) {
        GoogleAuthProvider googleProvider = GoogleAuthProvider();
        googleProvider.setCustomParameters({'prompt': 'select_account'});
        userCredential = await _auth.signInWithPopup(googleProvider);
      } else {
        await GoogleSignIn.instance.initialize(
          serverClientId:
              'YOUR_GOOGLE_CLIENT_ID.apps.googleusercontent.com',
        );
        final googleUser = await GoogleSignIn.instance.authenticate();
        final googleAuth = googleUser.authentication;
        final credential = GoogleAuthProvider.credential(
          idToken: googleAuth.idToken,
        );
        userCredential = await _auth
            .signInWithCredential(credential)
            .timeout(_googleStepTimeout);
      }

      User? user = userCredential.user;
      if (user == null) return null;

      DocumentSnapshot userDoc = await _firestore
          .collection('users')
          .doc(user.uid)
          // An old cached copy could make a member look unregistered.
          .get(const GetOptions(source: Source.server))
          .timeout(_googleStepTimeout);

      if (!userDoc.exists || (userDoc.data() as Map?)?['username'] == null) {
        return null; // Needs registration
      }

      return AppUser.fromFirestore(
        user.uid,
        userDoc.data() as Map<String, dynamic>,
        authEmail: user.email,
      );
    } catch (e, stack) {
      // Null means only that the account needs registration. A failure is
      // thrown, so nobody who has an account is offered a new one.
      if (isConnectionFailure(e)) rethrow;
      const expectedAuthFailures = {
        'account-exists-with-different-credential',
        'cancelled-popup-request',
        'credential-already-in-use',
        'invalid-credential',
        'operation-not-allowed',
        'popup-closed-by-user',
        'user-disabled',
        'user-not-found',
        'wrong-password',
      };
      if (e is! FirebaseAuthException ||
          !expectedAuthFailures.contains(e.code)) {
        AppTelemetryService.recordNonFatal(e, stack, featureCode: 'auth');
      }
      debugPrint('Error signing in with Google: ${e.runtimeType}');
      rethrow;
    }
  }

  /// Whether [error] means the server could not be reached in time.
  static bool isConnectionFailure(Object error) =>
      error is TimeoutException ||
      (error is FirebaseException &&
          const {
            'unavailable',
            'deadline-exceeded',
            'network-request-failed',
          }.contains(error.code));

  Future<AppUser?> signInWithLocalTestAccount({
    required String email,
    required String password,
  }) async {
    await _auth.signInWithEmailAndPassword(email: email, password: password);
    return getCurrentUser();
  }

  Future<AppUser?> signInWithPassword(String email, String password) async {
    await _auth.signInWithEmailAndPassword(email: email, password: password);
    return getCurrentUser();
  }

  Future<void> createPasswordAccount({
    required String username,
    required String gmail,
    required String password,
  }) async {
    final email = gmail.isEmpty
        ? passwordLoginEmail(username)
        : gmail.toLowerCase();
    final current = _auth.currentUser;
    if (current != null &&
        current.uid == _pendingPasswordUid &&
        current.email == email) {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
    } else {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      _pendingPasswordUid = credential.user!.uid;
    }
  }

  Future<void> sendPasswordReset(String gmail) async {
    if (!isGmailAddress(gmail)) {
      throw ArgumentError('A Gmail address is required.');
    }
    await _auth.sendPasswordResetEmail(email: gmail.trim().toLowerCase());
  }

  /// One request answers both whether [username] is free and, if [suggest]
  /// is set and it is taken, which alternatives are free.
  Future<UsernameCheck> checkUsername(
    String username, {
    bool suggest = false,
  }) async {
    final result = await _functions.httpsCallable('checkProfileUsername').call({
      'username': username,
      if (suggest) 'suggest': true,
    });
    final data = result.data as Map;
    return (
      available: data['available'] == true,
      suggestions: [
        for (final name in (data['suggestions'] as List?) ?? const [])
          if (name is String) name,
      ],
    );
  }

  Future<void> completeRegistration({
    required String username,
    required String fullName,
    required String gender,
    bool isPublicAssistant = false,
    String quranicCv = '',
  }) async {
    await _functions.httpsCallable('saveAccountProfile').call({
      'operation': 'register',
      'fullName': fullName,
      'username': username,
      'gender': gender,
      'isPublicAssistant': isPublicAssistant,
      'quranicCv': quranicCv,
    });
    _pendingPasswordUid = null;
  }

  Future<void> updateProfile({
    required String username,
    required bool isPublicAssistant,
    required String quranicCv,
    String? profilePictureUrl,
  }) async {
    await _functions.httpsCallable('saveAccountProfile').call({
      'operation': 'edit',
      'username': username,
      'isPublicAssistant': isPublicAssistant,
      'quranicCv': quranicCv,
      'profilePictureUrl': ?profilePictureUrl,
    });
  }

  Future<AppUser?> getCurrentUser() async {
    User? user = _auth.currentUser;
    if (user == null) return null;

    DocumentSnapshot userDoc = await _firestore
        .collection('users')
        .doc(user.uid)
        .get();

    if (!userDoc.exists || (userDoc.data() as Map?)?['username'] == null) {
      return null;
    }

    return AppUser.fromFirestore(
      user.uid,
      userDoc.data() as Map<String, dynamic>,
      authEmail: user.email,
    );
  }

  Future<void> signOut() async {
    try {
      if (!kIsWeb) {
        await GoogleSignIn.instance.signOut();
      }
    } catch (e) {
      debugPrint('Handled error: $e');
    }
    await _auth.signOut();
  }

  Future<DeletionStatus> getAccountDeletionStatus() async {
    final result = await _functions.httpsCallable('getAccountDeletionStatus').call();
    return DeletionStatus.parse(result.data);
  }

  Future<DeletionStatus> cancelAccountDeletion(String requestId) async {
    final result = await _functions
        .httpsCallable('cancelAccountDeletion')
        .call({'requestId': requestId});
    final reply = DeletionStatus.parse(result.data);
    if (reply.requestId != requestId) throw const FormatException();
    return reply;
  }

  Future<void> requestAccountDeletion() async {
    if (_auth.currentUser == null) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'يرجى تسجيل الدخول إلى الحساب الذي تريد حذفه.',
      );
    }

    try {
      final response = await _functions
          .httpsCallable('requestAccountDeletion')
          .call(<String, dynamic>{'confirm': true});
      final data = response.data;
      if (data is! Map || data['status'] != 'pending') {
        throw StateError('لم يتأكد استلام طلب حذف الحساب.');
      }
    } on FirebaseFunctionsException catch (error) {
      final details = error.details;
      if (error.code == 'failed-precondition' &&
          details is Map &&
          details['reason'] == 'RECENT_SIGN_IN_REQUIRED') {
        throw FirebaseAuthException(
          code: 'requires-recent-login',
          message: 'سجّل الدخول مجددًا إلى الحساب نفسه',
        );
      }
      rethrow;
    }
  }
}

class DeletionStatus {
  const DeletionStatus._(this.status, [this.requestId, this.deleteAfter]);

  final String status;
  final String? requestId;
  final DateTime? deleteAfter;

  factory DeletionStatus.parse(dynamic data) {
    if (data is! Map) throw const FormatException();
    final status = data['status'];
    if (status == 'none') return const DeletionStatus._('none');
    final id = data['requestId'];
    final deadline = data['deleteAfter'];
    if (status is! String ||
        !const {'pending', 'cancelled', 'processing', 'finalizing', 'completed'}.contains(status) ||
        id is! String || id.isEmpty || deadline is! num || !deadline.isFinite) {
      throw const FormatException();
    }
    return DeletionStatus._(
      status, id, DateTime.fromMillisecondsSinceEpoch(deadline.ceil()),
    );
  }

  bool closedAt(DateTime now) => status == 'pending'
      ? !now.isBefore(deleteAfter!)
      : status != 'none' && status != 'cancelled';
}
