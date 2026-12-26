import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'core/utils/env.dart';

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform => web;

  static FirebaseOptions get localEmulators => FirebaseOptions(
    // Firebase Auth Emulator accepts this documented placeholder. Never put
    // the production project's API key in local emulator configuration.
    apiKey: 'fake-api-key',
    appId: '1:1234567890:web:local-emulator',
    messagingSenderId: '1234567890',
    projectId: 'demo-alsheikh-hifz',
    authDomain: '127.0.0.1',
    storageBucket: 'demo-alsheikh-hifz.appspot.com',
  );

  static FirebaseOptions get localAndroidEmulators => FirebaseOptions(
    // Keep native Android debug runs isolated from the production google-services config.
    // Firebase Installations, which Cloud Functions calls use, rejects any key
    // that is not 39 characters starting with "A". This placeholder is only for
    // the local emulators, which do not check it.
    apiKey: 'AIzaLocalEmulatorPlaceholderKey00000000',
    appId: '1:1234567890:android:abcdef1234567890',
    messagingSenderId: '1234567890',
    projectId: 'demo-alsheikh-hifz',
    storageBucket: 'demo-alsheikh-hifz.appspot.com',
  );

  static final FirebaseOptions web = FirebaseOptions(
    apiKey: Env.firebaseApiKey,
    appId: '1:000000000000:web:0000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'your-firebase-project',
    authDomain: 'your-firebase-project.firebaseapp.com',
    storageBucket: 'your-firebase-project.firebasestorage.app',
  );
}
