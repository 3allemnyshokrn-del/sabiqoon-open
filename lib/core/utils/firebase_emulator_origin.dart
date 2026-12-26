// Presets the Firebase Auth emulator origin on web before Firebase initializes.
//
// Firebase.initializeApp starts Auth on web, so a later useAuthEmulator call is
// silently ignored (auth/emulator-config-failed) and sign-in goes to production.
// The web Auth plugin reads this session key during initialization in debug
// builds, so the emulator is connected before any sign-in request.
export 'firebase_emulator_origin_stub.dart'
    if (dart.library.js_interop) 'firebase_emulator_origin_web.dart';
