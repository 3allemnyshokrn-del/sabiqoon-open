import 'package:web/web.dart' as web;

/// True for Chrome-based Android browsers where Web Speech can return
/// duplicated phrases when the plugin aggregates browser results.
bool get isAndroidChrome {
  final userAgent = web.window.navigator.userAgent.toLowerCase();
  return userAgent.contains('android') &&
      (userAgent.contains('chrome/') || userAgent.contains('chromium/'));
}
