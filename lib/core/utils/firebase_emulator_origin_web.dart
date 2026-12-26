import 'package:web/web.dart' as web;

/// Stores the Auth emulator origin under the key the web Auth plugin reads.
void presetWebAuthEmulatorOrigin(String appName, String origin) {
  web.window.sessionStorage.setItem('$appName-firebaseEmulatorOrigin', origin);
}
