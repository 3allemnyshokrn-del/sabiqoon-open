/// Public build-time settings. Provider credentials belong in Functions secrets,
/// never in a Flutter `--dart-define` or browser bundle.
class Env {
  Env._();

  /// Local web and Android debug runs must opt in to Firebase emulators explicitly.
  static const useFirebaseEmulators = bool.fromEnvironment(
    'SABIQOON_LOCAL_FIREBASE_EMULATORS',
    defaultValue: false,
  );

  /// Public reCAPTCHA Enterprise site key used by Firebase App Check on the web.
  /// The app remains usable when it is not supplied; remote web diagnostics
  /// stay disabled until the key is configured and the app is registered.
  static const firebaseAppCheckWebSiteKey = String.fromEnvironment(
    'SABIQOON_APPCHECK_WEB_SITE_KEY',
    defaultValue: '',
  );

  /// AI-based Tadabbur (heart button) is postponed for this release.
  /// Enable only after review with --dart-define=SABIQOON_TADABBUR_AI=true.
  static const tadabburAiEnabled = bool.fromEnvironment(
    'SABIQOON_TADABBUR_AI',
    defaultValue: false,
  );

  /// The AI assistant chat and the personal AI key entry are postponed for this release.
  /// Enable only after review with --dart-define=SABIQOON_AI_CHAT=true.
  static const aiChatEnabled = bool.fromEnvironment(
    'SABIQOON_AI_CHAT',
    defaultValue: false,
  );

  /// In-app voice calls are postponed for this release.
  /// Enable only after review with --dart-define=SABIQOON_VOICE_CALLS=true.
  static const bool voiceCallsEnabled = bool.fromEnvironment(
    'SABIQOON_VOICE_CALLS',
    defaultValue: false,
  );

  /// Debug attestation is opt-in and must never be set in a release build.
  static const useAppCheckDebugProviders = bool.fromEnvironment(
    'SABIQOON_APPCHECK_DEBUG',
    defaultValue: false,
  );

  /// Set to the source release/commit identifier by the build pipeline.
  static const releaseId = String.fromEnvironment(
    'SABIQOON_RELEASE',
    defaultValue: 'unversioned',
  );

  // Note: Firebase Web/Mobile API keys are public by design.
  // The defaultValue is left to ensure the app runs out-of-the-box locally.
  // To secure it in production, restrict this key in Google Cloud Console
  // to your domain (HTTP referrers) or app package name.
  static const firebaseApiKey = String.fromEnvironment(
    'FIREBASE_API_KEY',
    defaultValue: 'YOUR_FIREBASE_API_KEY',
  );
}
