import 'dart:async';
import 'dart:typed_data';

import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/services/auth_service.dart';
import 'package:alsheikh_app/providers/auth_provider.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter_test/flutter_test.dart';

import '../support/competition_request_firestore.dart';
import '../support/competition_ui_firestore.dart';

class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
}

class _Auth extends Fake implements AuthService {
  final refreshing = Completer<void>();
  final refreshed = Completer<AppUser?>();

  @override
  Future<AppUser?> getCurrentUser() {
    refreshing.complete();
    return refreshed.future;
  }

  @override
  User? currentUser;

  @override
  Future<AppUser?> signInWithPassword(String email, String password) async {
    currentUser = _User(email);
    return AppUser(
      uid: email,
      email: email,
      fullName: email,
      username: email,
      gender: '',
      role: UserRole.student,
      createdAt: DateTime(2026),
    );
  }

  @override
  Future<bool> getHasAdminClaim({bool forceRefresh = false}) async => false;

  @override
  Future<void> signOut() async => currentUser = null;
}

class _SwitchingAuth extends _Auth {
  final events = StreamController<User?>.broadcast(sync: true);
  late AppUser? firstProfile;

  @override
  Stream<User?> get authStateChanges => events.stream;

  @override
  Future<AppUser?> getCurrentUser() => currentUser?.uid == 'A'
      ? Future.value(firstProfile)
      : super.getCurrentUser();
}

void main() {
  test('19 home cannot resubscribe to A while B profile is delayed', () async {
    final auth = _SwitchingAuth();
    addTearDown(auth.events.close);
    final ready = Completer<void>();
    final resumed = Completer<void>();
    final subscriptions = <String>[];
    late final AuthProvider provider;
    void mountHome() {
      final profile = provider.user;
      if (profile != null) subscriptions.add(profile.uid);
    }

    provider = AuthProvider(
      authService: auth,
      firestore: CompetitionUiFirestore(),
      initializeNotifications: () async {},
      onAccountSwitch: () {
        subscriptions.clear();
        mountHome();
      },
      onAuthResume: (uid, _) {
        subscriptions.add(uid);
        (uid == 'A' ? ready : resumed).complete();
      },
    );
    addTearDown(provider.dispose);
    await provider.init();
    auth.firstProfile = await auth.signInWithPassword('A', '');
    auth.events.add(auth.currentUser);
    await ready.future;
    expect(subscriptions, ['A']);

    final second = await auth.signInWithPassword('B', '');
    auth.events.add(auth.currentUser);
    await auth.refreshing.future;
    mountHome();
    expect(subscriptions, isEmpty);
    expect(provider.user, isNull);
    expect(provider.isLoggedIn, isFalse);
    auth.refreshed.complete(second);
    await resumed.future;
    expect(provider.user?.uid, 'B');
    expect(subscriptions, ['B']);
  });

  test('late schedule refresh cannot restore a previous profile', () async {
    final auth = _Auth();
    final db = CompetitionRequestFirestore();
    final provider = AuthProvider(
      authService: auth,
      firestore: db,
      initializeNotifications: () async {},
    );
    addTearDown(provider.dispose);
    await provider.signInWithPassword('A', '');
    final first = provider.user;
    final pending = provider.updateRecitationSchedule({'day': 1});
    await auth.refreshing.future;
    await provider.signInWithPassword('B', '');
    auth.refreshed.complete(first);
    await pending;
    expect(provider.user?.uid, 'B');
    expect(db.documents['users/A']!['scheduleCompleted'], isTrue);
    expect(db.documents['users/B'], isNull);
  });

  for (final next in ['B', 'A', null, 'unchanged']) {
    test('upload finishes after A -> $next', () async {
      final upload = Completer<Map<String, String>>();
      final provider = AuthProvider(
        authService: _Auth(),
        initializeNotifications: () async {},
        uploadAvatar: (_) => upload.future,
      );
      addTearDown(provider.dispose);
      await provider.signInWithPassword('A', '');
      final pending = provider.uploadProfilePicture(Uint8List(1));
      if (next == null || next == 'A') await provider.signOut();
      if (next != null && next != 'unchanged') {
        await provider.signInWithPassword(next, '');
      }
      var notifications = 0;
      provider.addListener(() => notifications++);
      upload.complete({'downloadUrl': 'https://example.org/avatar'});
      await pending;
      expect(provider.user?.uid, next == 'unchanged' ? 'A' : next);
      expect(provider.user?.profilePictureUrl,
          next == 'unchanged' ? 'https://example.org/avatar' : null);
      expect(notifications, next == 'unchanged' ? 1 : 0);
    });
  }
}
