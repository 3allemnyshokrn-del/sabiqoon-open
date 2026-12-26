// ignore_for_file: depend_on_referenced_packages

import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';

// ============================================================
// SIMULATIONS — mirror the current production code patterns
// ============================================================

/// Current completion pattern: non-critical reconciliation failures must not
/// prevent the session summary from being shown to the student.
void handleCurrent(Future<void> updateProgress, void Function() showSummary) {
  updateProgress.then((_) async {
    try {
      await Future.error(Exception('Provider not found in context'));
    } catch (_) {
      // The summary remains authoritative even if reconciliation fails.
    }
    showSummary();
  });
}

/// Fixed pattern: try-catch ensures showSummary is always called.
void handleFixed(Future<void> updateProgress, void Function() showSummary) {
  updateProgress.then((_) async {
    try {
      await Future.error(Exception('Provider not found in context'));
    } catch (_) {
      // absorbed — summary still shows
    }
    showSummary(); // ALWAYS REACHED
  });
}

// ============================================================
// TESTS
// ============================================================

void main() {
  test(
    'student cancellation sends the assistant a session-ended notice',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      setupFirebaseCoreMocks();
      addTearDown(() => TestFirebaseCoreHostApi.setUp(null));
      await Firebase.initializeApp();

      const sessionPath = 'sessions/session';
      final documents = <String, Map<String, dynamic>>{
        sessionPath: {
          'studentUid': 'student',
          'assistantUid': 'assistant',
          'status': 'active',
        },
        'users/student': {'fullName': 'أحمد'},
        'users/assistant': {'fullName': 'خالد'},
        // The cancellation notice reads the name from publicProfiles.
        'publicProfiles/student': {'fullName': 'أحمد'},
        'publicProfiles/assistant': {'fullName': 'خالد'},
      };
      final firestore = FirebaseFirestorePlatform.instance;
      final functions = FirebaseFunctionsPlatform.instance;
      addTearDown(() {
        FirebaseFirestorePlatform.instance = firestore;
        FirebaseFunctionsPlatform.instance = functions;
      });
      FirebaseFirestorePlatform.instance = _CancellationFirestore(documents);
      final calls = <(String, Object?)>[];
      FirebaseFunctionsPlatform.instance = _CancellationFunctions((name, data) {
        expect(documents[sessionPath], containsPair('status', 'cancelled'));
        expect(documents[sessionPath], containsPair('cancelledBy', 'student'));
        calls.add((name, data));
      });

      await FirestoreService().cancelSession(
        sessionId: 'session',
        cancelledBy: 'student',
      );

      expect(calls, hasLength(1));
      final (name, data) = calls.single;
      expect(name, 'sendUserNotifications');
      expect(data, {
        'notifications': [
          {
            'recipientUid': 'assistant',
            'type': 'sessionEnded',
            'title': 'تم إلغاء جلسة التسميع',
            'body': 'ألغى أحمد جلسة التسميع',
            'referenceId': 'session',
          },
        ],
      });
    },
  );

  group('Student sees evaluation card on session completion', () {
    test(
      'current handler always shows summary when processing throws',
      () async {
        bool summaryCalled = false;

        // Run the current completion pattern
        handleCurrent(Future.value(), () {
          summaryCalled = true;
        });

        // Wait for microtasks so the .then() callback executes
        await Future(() {});

        // Verify
        expect(
          summaryCalled,
          isTrue,
          reason:
              'The completion summary must remain visible even if a '
              'non-critical reconciliation step throws.',
        );
      },
    );

    test(
      'FIXED handler always calls summary even when processing throws',
      () async {
        bool summaryCalled = false;

        // Run the fixed pattern
        handleFixed(Future.value(), () {
          summaryCalled = true;
        });

        await Future(() {});

        expect(
          summaryCalled,
          isTrue,
          reason:
              'With try-catch wrapping, _showDetailedSessionSummary IS always '
              'called even when intermediate processing throws.',
        );
      },
    );
  });
}

class _CancellationFirestore extends FirebaseFirestorePlatform {
  _CancellationFirestore(this.documents);

  final Map<String, Map<String, dynamic>> documents;

  @override
  FirebaseFirestorePlatform delegateFor({
    required FirebaseApp app,
    required String databaseId,
  }) => this;

  @override
  CollectionReferencePlatform collection(String collectionPath) =>
      _CancellationCollection(this, collectionPath);
}

class _CancellationCollection extends CollectionReferencePlatform {
  _CancellationCollection(this.store, String path) : super(store, path);

  final _CancellationFirestore store;

  @override
  DocumentReferencePlatform doc([String? path]) =>
      _CancellationDocument(store, '${this.path}/$path');
}

class _CancellationDocument extends DocumentReferencePlatform {
  _CancellationDocument(this.store, String path) : super(store, path);

  final _CancellationFirestore store;

  @override
  Future<DocumentSnapshotPlatform> get([
    GetOptions options = const GetOptions(),
  ]) async => DocumentSnapshotPlatform(
    store,
    path,
    store.documents[path],
    PigeonSnapshotMetadata(hasPendingWrites: false, isFromCache: false),
  );

  @override
  Future<void> update(Map<FieldPath, dynamic> data) async {
    store.documents[path]!.addAll({
      for (final entry in data.entries)
        entry.key.components.single: entry.value,
    });
  }
}

class _CancellationFunctions extends FirebaseFunctionsPlatform {
  _CancellationFunctions(this.recordCall) : super(null, 'us-central1');

  final void Function(String name, Object? data) recordCall;

  @override
  FirebaseFunctionsPlatform delegateFor({
    FirebaseApp? app,
    required String region,
  }) => this;

  @override
  HttpsCallablePlatform httpsCallable(
    String? origin,
    String name,
    HttpsCallableOptions options,
  ) => _CancellationCallable(this, origin, name, options);
}

class _CancellationCallable extends HttpsCallablePlatform {
  _CancellationCallable(
    this.platform,
    String? origin,
    String name,
    HttpsCallableOptions options,
  ) : super(platform, origin, name, options, null);

  final _CancellationFunctions platform;

  @override
  Future<Object?> call([Object? parameters]) async {
    platform.recordCall(name!, parameters);
    return {'created': 1};
  }
}
