// ignore_for_file: depend_on_referenced_packages

import 'package:alsheikh_app/core/services/competition_service.dart';
import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/competition_request_firestore.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'ambiguous reading progress reaches the caller without resetting it',
    () async {
      setupFirebaseCoreMocks();
      addTearDown(() => TestFirebaseCoreHostApi.setUp(null));
      await Firebase.initializeApp();

      final original = FirebaseFunctionsPlatform.instance;
      addTearDown(() => FirebaseFunctionsPlatform.instance = original);
      final functions = _ReviewFunctions();
      FirebaseFunctionsPlatform.instance = functions;
      final firestore = CompetitionRequestFirestore();
      final service = CompetitionService(firestore: firestore);

      await expectLater(
        service.updateSelfReadingProgress(
          competitionId: 'competition',
          studentId: 'student',
          page: 1,
          isVocalRead: false,
          expectedCycleId: 'later-cycle',
        ),
        throwsA(predicate<Object>(isCompetitionProgressReviewRequired)),
      );
      expect(functions.calls, ['recordCompetitionReading']);
      expect(firestore.commits, isEmpty);
    },
  );
}

class _ReviewFunctions extends FirebaseFunctionsPlatform {
  _ReviewFunctions() : super(null, 'us-central1');

  final List<String> calls = [];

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
  ) {
    calls.add(name);
    return _ReviewCallable(this, origin, name, options);
  }
}

class _ReviewCallable extends HttpsCallablePlatform {
  _ReviewCallable(
    FirebaseFunctionsPlatform functions,
    String? origin,
    String name,
    HttpsCallableOptions options,
  ) : super(functions, origin, name, options, null);

  @override
  Future<Object?> call([Object? parameters]) async {
    throw FirebaseFunctionsException(
      code: 'failed-precondition',
      message: 'Competition progress requires review',
      details: const {'reason': 'ambiguous_progress_cycle'},
    );
  }
}
