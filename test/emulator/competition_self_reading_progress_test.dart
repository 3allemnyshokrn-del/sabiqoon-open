import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsheikh_app/core/services/competition_service.dart';

const _enabled = bool.fromEnvironment('SABIQOON_EMULATOR_TESTS');
const _projectId = 'demo-alsheikh-hifz';

late FirebaseApp _app;
late FirebaseAuth _auth;
late FirebaseFirestore _firestore;
late CompetitionService _service;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    if (!_enabled) return;
    _app = await Firebase.initializeApp(
      name: 'sabiqoon-self-reading-emulator-test',
      options: const FirebaseOptions(
        apiKey: 'fake-api-key',
        appId: '1:1234567890:web:sabiqoonemulatortest',
        messagingSenderId: '1234567890',
        projectId: _projectId,
        authDomain: 'demo-alsheikh-hifz.firebaseapp.com',
      ),
    );
    _auth = FirebaseAuth.instanceFor(app: _app);
    _auth.useAuthEmulator('127.0.0.1', 19099);
    await _auth.signInWithEmailAndPassword(
      email: 'student-b@sabiqoon.local',
      password: 'local-test-password',
    );
    _firestore = FirebaseFirestore.instanceFor(app: _app);
    _firestore.useFirestoreEmulator('127.0.0.1', 18081);
    _firestore.settings = const Settings(persistenceEnabled: false);
    _service = CompetitionService(firestore: _firestore);
  });

  tearDownAll(() async {
    if (!_enabled) return;
    await _auth.signOut();
    await _app.delete();
  });

  test(
    'concurrent accepted pages are merged by transaction under Firestore rules',
    () async {
      final acceptedAt = DateTime.now();
      final results = await Future.wait([
        _service.updateSelfReadingProgress(
          competitionId: 'emulator-self-read-concurrent',
          studentId: 'local-student-b',
          page: 1,
          isVocalRead: false,
          acceptedAt: acceptedAt,
          expectedCycleId: 'cycle-current',
        ),
        _service.updateSelfReadingProgress(
          competitionId: 'emulator-self-read-concurrent',
          studentId: 'local-student-b',
          page: 2,
          isVocalRead: true,
          acceptedAt: acceptedAt,
          expectedCycleId: 'cycle-current',
        ),
      ]);

      final progress =
          (await _firestore
                  .collection('competitions')
                  .doc('emulator-self-read-concurrent')
                  .collection('progress')
                  .doc('local-student-b')
                  .get())
              .data()!;
      expect(progress['completedPages'], [1, 2]);
      expect(progress['progressPercent'], 100);
      expect(results.where((result) => result.didBecomeComplete), hasLength(1));
    },
    skip: _enabled
        ? false
        : 'Run only through the guarded local emulator command.',
  );

  test(
    'legacy competition keeps cycleId absent and still accepts progress',
    () async {
      final result = await _service.updateSelfReadingProgress(
        competitionId: 'emulator-self-read-legacy',
        studentId: 'local-student-b',
        page: 1,
        isVocalRead: false,
        expectedCycleId: 'emulator-self-read-legacy',
      );
      final progress =
          (await _firestore
                  .collection('competitions')
                  .doc('emulator-self-read-legacy')
                  .collection('progress')
                  .doc('local-student-b')
                  .get())
              .data()!;
      expect(result.newPercent, 50);
      expect(progress['completedPages'], [1]);
      expect(progress.containsKey('cycleId'), isFalse);
    },
    skip: _enabled
        ? false
        : 'Run only through the guarded local emulator command.',
  );

  test(
    'stale-cycle and out-of-window swipes preserve current displayed progress',
    () async {
      final competitionRef = _firestore
          .collection('competitions')
          .doc('emulator-self-read-current');
      final progressRef = competitionRef
          .collection('progress')
          .doc('local-student-b');
      final staleCycleResult = await _service.updateSelfReadingProgress(
        competitionId: 'emulator-self-read-current',
        studentId: 'local-student-b',
        page: 2,
        isVocalRead: false,
        expectedCycleId: 'cycle-old',
      );
      final competition = (await competitionRef.get()).data()!;
      final startDate = (competition['startDate'] as Timestamp).toDate();
      final outOfWindowResult = await _service.updateSelfReadingProgress(
        competitionId: 'emulator-self-read-current',
        studentId: 'local-student-b',
        page: 2,
        isVocalRead: false,
        acceptedAt: startDate.subtract(const Duration(seconds: 1)),
        expectedCycleId: 'cycle-new',
      );
      final progress = (await progressRef.get()).data()!;

      expect(staleCycleResult.didBecomeComplete, isFalse);
      expect(staleCycleResult.newPercent, 50);
      expect(outOfWindowResult.didBecomeComplete, isFalse);
      expect(outOfWindowResult.newPercent, 50);
      expect(progress['completedPages'], [1]);
      expect(progress['progressPercent'], 50);
    },
    skip: _enabled
        ? false
        : 'Run only through the guarded local emulator command.',
  );
}
