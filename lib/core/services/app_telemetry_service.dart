import 'dart:async';
import 'dart:collection';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart';

import '../utils/env.dart';

/// Best-effort diagnostics for the app's supported runtime platforms.
/// Telemetry failures are deliberately isolated from user-facing operations.
class AppTelemetryService {
  AppTelemetryService._();

  static bool _initialized = false;
  static bool _appCheckReady = false;
  static bool _performanceReady = false;
  static bool _usingFirebaseEmulators = false;
  static final LinkedHashMap<String, DateTime> _recentReports =
      LinkedHashMap<String, DateTime>();

  static Future<void> initialize({required bool useFirebaseEmulators}) async {
    if (_initialized) return;
    _initialized = true;
    _usingFirebaseEmulators = useFirebaseEmulators;

    if (!useFirebaseEmulators) await _initializeAppCheck();
    unawaited(_initializePerformance());
  }

  static Future<void> _initializeAppCheck() async {
    if (kIsWeb && Env.firebaseAppCheckWebSiteKey.trim().isEmpty) {
      _debugLog(
        'App Check is not active on web: configure '
        'SABIQOON_APPCHECK_WEB_SITE_KEY for release builds.',
      );
      return;
    }

    try {
      if (kIsWeb) {
        await FirebaseAppCheck.instance.activate(
          webProvider: ReCaptchaEnterpriseProvider(
            Env.firebaseAppCheckWebSiteKey.trim(),
          ),
        );
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        await FirebaseAppCheck.instance.activate(
          androidProvider: _useDebugAttestation
              ? AndroidProvider.debug
              : AndroidProvider.playIntegrity,
        );
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        await FirebaseAppCheck.instance.activate(
          appleProvider: _useDebugAttestation
              ? AppleProvider.debug
              : AppleProvider.appAttestWithDeviceCheckFallback,
        );
      } else {
        return;
      }
      _appCheckReady = true;
    } catch (error) {
      _debugLog('App Check initialization failed: ${error.runtimeType}.');
    }
  }

  static bool get _useDebugAttestation =>
      kDebugMode && Env.useAppCheckDebugProviders;

  static Future<void> _initializePerformance() async {
    if (!kReleaseMode || _usingFirebaseEmulators) return;
    if (!kIsWeb &&
        defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }

    try {
      await FirebasePerformance.instance.setPerformanceCollectionEnabled(true);
      _performanceReady = true;
    } catch (error) {
      _debugLog(
        'Performance monitoring initialization failed: ${error.runtimeType}.',
      );
    }
  }

  static void recordFlutterFatalError(FlutterErrorDetails details) {
    if (_supportsCrashlytics) {
      unawaited(_recordMobileFlutterError(details));
    }
    unawaited(
      _reportClientIncident(
        error: details.exception,
        stack: details.stack,
        featureCode: 'unknown',
        severity: 'fatal',
      ),
    );
  }

  static Future<void> _recordMobileFlutterError(
    FlutterErrorDetails details,
  ) async {
    try {
      await FirebaseCrashlytics.instance.recordFlutterFatalError(details);
    } catch (reportError) {
      _debugLog(
        'Crash report could not be submitted: ${reportError.runtimeType}.',
      );
    }
  }

  static void recordUncaughtError(
    Object error,
    StackTrace stack, {
    String featureCode = 'bootstrap',
  }) {
    if (_supportsCrashlytics) {
      unawaited(_recordMobileError(error, stack, fatal: true));
    }
    unawaited(
      _reportClientIncident(
        error: error,
        stack: stack,
        featureCode: _safeFeature(featureCode),
        severity: 'fatal',
      ),
    );
  }

  /// Use at selected handled failures that currently have no remote signal.
  static void recordNonFatal(
    Object error,
    StackTrace stack, {
    required String featureCode,
  }) {
    final feature = _safeFeature(featureCode);
    if (_supportsCrashlytics) {
      unawaited(_recordMobileError(error, stack, fatal: false));
    }
    unawaited(
      _reportClientIncident(
        error: error,
        stack: stack,
        featureCode: feature,
        severity: 'nonfatal',
      ),
    );
  }

  static Future<void> _recordMobileError(
    Object error,
    StackTrace? stack, {
    required bool fatal,
  }) async {
    try {
      await FirebaseCrashlytics.instance.recordError(
        error,
        stack,
        fatal: fatal,
        printDetails: false,
      );
    } catch (reportError) {
      _debugLog(
        'Crash report could not be submitted: ${reportError.runtimeType}.',
      );
    }
  }

  static Future<void> _reportClientIncident({
    required Object error,
    required StackTrace? stack,
    required String featureCode,
    required String severity,
  }) async {
    final platform = _platformCode;
    if ((!_usingFirebaseEmulators && !_appCheckReady) || platform == null) {
      return;
    }

    final errorType = _safeErrorType(error.runtimeType.toString());
    final stackKey = (stack?.toString() ?? '').split('\n').take(6).join('\n');
    final fingerprint =
        '$featureCode|$errorType|${Object.hash(stackKey, severity)}';
    final now = DateTime.now();
    final previous = _recentReports[fingerprint];
    if (previous != null &&
        now.difference(previous) < const Duration(minutes: 2)) {
      return;
    }
    _recentReports
      ..remove(fingerprint)
      ..[fingerprint] = now;
    while (_recentReports.length > 200) {
      _recentReports.remove(_recentReports.keys.first);
    }

    try {
      final summary = error is FirebaseException
          ? '${error.plugin}:${error.code}'
          : error.runtimeType.toString();
      final safeStack = (stack?.toString() ?? '')
          .split('\n')
          .take(16)
          .join('\n');
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(
            'reportClientIncident',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 3)),
          )
          .call<void>({
            'schemaVersion': 1,
            'platform': platform,
            'release': Env.releaseId,
            'featureCode': featureCode,
            'severity': severity,
            'errorType': errorType,
            'summary': summary,
            'stack': safeStack,
          });
    } catch (reportError) {
      // Never report a reporting failure; telemetry must not recurse or disturb
      // the application when the network or the reporting function is down.
      _debugLog(
        'Incident report could not be submitted: ${reportError.runtimeType}.',
      );
    }
  }

  static String? get _platformCode {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return null;
    }
  }

  static bool get _supportsCrashlytics =>
      !_usingFirebaseEmulators &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Measures selected, low-frequency workflows. Names must be constant and
  /// must never contain a user ID, route parameter, or user-provided content.
  static Future<T> trace<T>(
    String traceName,
    Future<T> Function() action,
  ) async {
    if (!_performanceReady ||
        !RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,39}$').hasMatch(traceName)) {
      return action();
    }

    Trace? trace;
    try {
      trace = FirebasePerformance.instance.newTrace(traceName);
      await trace.start();
    } catch (error) {
      _debugLog('Performance trace could not start: ${error.runtimeType}.');
      trace = null;
    }

    try {
      return await action();
    } catch (_) {
      try {
        trace?.putAttribute('outcome', 'error');
      } catch (_) {}
      rethrow;
    } finally {
      try {
        await trace?.stop();
      } catch (error) {
        _debugLog('Performance trace could not stop: ${error.runtimeType}.');
      }
    }
  }

  static String _safeFeature(String value) {
    const allowed = {
      'bootstrap',
      'auth',
      'mushaf',
      'recitation',
      'competition',
      'study_plan',
      'ai',
      'notifications',
      'settings',
      'sharing',
      'unknown',
    };
    return allowed.contains(value) ? value : 'unknown';
  }

  static String _safeErrorType(String value) {
    var safe = value.replaceAll(RegExp(r'[^A-Za-z0-9_.$]'), '_');
    if (safe.isEmpty || !RegExp(r'^[A-Za-z]').hasMatch(safe)) {
      safe = 'RuntimeError_$safe';
    }
    return safe.length <= 80 ? safe : safe.substring(0, 80);
  }

  static void _debugLog(String message) {
    if (kDebugMode) debugPrint('[Sabiqoon telemetry] $message');
  }
}
