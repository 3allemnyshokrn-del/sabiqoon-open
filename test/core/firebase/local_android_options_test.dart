import 'package:alsheikh_app/firebase_options.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('local Android emulator key passes the Firebase API key format', () {
    // Firebase Installations accepts only "A" followed by 38 word or dash
    // characters. A shorter placeholder makes every Cloud Functions call fail
    // on Android before it reaches the emulator.
    final key = DefaultFirebaseOptions.localAndroidEmulators.apiKey;

    expect(RegExp(r'^A[\w-]{38}$').hasMatch(key), isTrue);
  });

  test('local Android emulator options stay on the demo project', () {
    expect(
      DefaultFirebaseOptions.localAndroidEmulators.projectId,
      'demo-alsheikh-hifz',
    );
  });
}
