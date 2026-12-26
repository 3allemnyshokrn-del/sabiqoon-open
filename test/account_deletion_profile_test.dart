import 'dart:async';

import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/services/auth_service.dart';
import 'package:alsheikh_app/features/profile/profile_screen.dart';
import 'package:alsheikh_app/providers/auth_provider.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException, User;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'support/competition_ui_firestore.dart';

class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
}

DeletionStatus _status(String state, DateTime deadline) => DeletionStatus.parse({
  'status': state,
  'requestId': 'first',
  'deleteAfter': deadline.millisecondsSinceEpoch,
});

class _Auth extends Fake implements AuthService {
  final events = StreamController<User?>.broadcast(sync: true);
  final deadline = DateTime.now().add(const Duration(days: 30));
  late final cancellation = Completer<DeletionStatus>();
  Future<DeletionStatus>? delayed;
  var state = 'none';
  var stale = false;
  var reads = 0;

  @override
  User? currentUser;

  @override
  Stream<User?> get authStateChanges => events.stream;

  @override
  Future<bool> getHasAdminClaim({bool forceRefresh = false}) async => false;

  @override
  Future<AppUser?> getCurrentUser() async {
    final uid = currentUser!.uid;
    return AppUser(
      uid: uid, email: uid, username: uid, fullName: uid,
      gender: '', role: UserRole.student, createdAt: DateTime(2026),
    );
  }

  @override
  Future<DeletionStatus> getAccountDeletionStatus() {
    reads++;
    return delayed ?? Future.value(_status(state, deadline));
  }

  @override
  Future<void> requestAccountDeletion() async {
    if (stale) throw FirebaseAuthException(code: 'requires-recent-login');
    state = 'pending'; // Legacy acknowledgement carries no deadline.
  }

  @override
  Future<DeletionStatus> cancelAccountDeletion(String requestId) {
    expect(requestId, 'first');
    return cancellation.future;
  }
}

void main() {
  test('deadline is exclusive and a bare acknowledgement is not status', () {
    final end = DateTime.utc(2027, 1, 1);
    final pending = _status('pending', end);
    expect(pending.closedAt(end.subtract(const Duration(milliseconds: 1))), isFalse);
    expect(pending.closedAt(end), isTrue);
    expect(() => DeletionStatus.parse({'status': 'pending'}), throwsFormatException);
  });

  late _Auth auth;
  late AuthProvider provider;
  Future<void> login(String uid) async {
    auth.currentUser = _User(uid);
    auth.events.add(auth.currentUser);
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() async {
    auth = _Auth();
    provider = AuthProvider(
      authService: auth,
      firestore: CompetitionUiFirestore(),
      initializeNotifications: () async {},
    );
    await provider.init();
    await login('A');
  });

  tearDown(() async {
    provider.dispose();
    await auth.events.close();
  });

  test('late status from A cannot replace the sign-in refresh for B', () async {
    final lateReply = Completer<DeletionStatus>();
    auth.delayed = lateReply.future;
    final refresh = provider.refreshDeletionStatus();
    auth.delayed = null;
    await login('B');
    lateReply.complete(_status('pending', auth.deadline));
    await refresh;
    expect(provider.user?.uid, 'B');
    expect(provider.deletion?.status, 'none');
    expect(provider.deletionBusy, isFalse);
  });

  test('stale login prompts reauthentication and uncertainty requires refresh', () async {
    auth.stale = true;
    await provider.requestAccountDeletion();
    expect(provider.deletionMessage, 'سجّل الدخول مجددًا إلى الحساب نفسه');
    auth.stale = false;
    auth.delayed = Future<DeletionStatus>.error(TimeoutException('lost reply'));
    await provider.refreshDeletionStatus();
    expect(provider.deletionMessage, 'تعذّر تأكيد حالة الطلب. حاول مجددًا');
    await provider.requestAccountDeletion();
    expect(auth.state, 'none');
    auth.delayed = null;
    await provider.refreshDeletionStatus();
    expect(provider.deletion?.status, 'none');
  });

  testWidgets('keeps session, displays local deadline and waits for cancel acknowledgement',
      (tester) async {
    final initialReads = auth.reads;
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: provider,
      child: const MaterialApp(home: Scaffold(body: AccountDeletionSection())),
    ));
    await tester.pumpAndSettle();
    expect(auth.reads, greaterThan(initialReads));
    await tester.tap(find.text('طلب حذف الحساب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إرسال طلب الحذف'));
    await tester.pumpAndSettle();
    expect(auth.currentUser?.uid, 'A');
    expect(find.textContaining('طلب الحذف قيد الانتظار'), findsOneWidget);
    expect(find.textContaining(auth.deadline.timeZoneName), findsOneWidget);
    await tester.tap(find.text('إلغاء طلب الحذف'));
    await tester.pumpAndSettle();
    expect(find.text('هل تريد إلغاء طلب الحذف؟'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, 'إلغاء طلب الحذف'));
    await tester.pump();
    expect(find.text('أُلغي طلب الحذف'), findsNothing);
    auth.cancellation.complete(_status('cancelled', auth.deadline));
    await tester.pumpAndSettle();
    expect(find.text('أُلغي طلب الحذف'), findsOneWidget);
    expect(find.text('طلب حذف الحساب'), findsOneWidget);
  });
}
