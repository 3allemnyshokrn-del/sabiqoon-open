// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/features/auth/login_screen.dart';
import 'package:alsheikh_app/providers/app_config_provider.dart';
import 'package:alsheikh_app/providers/auth_provider.dart' as app_auth;

/// Stub AuthProvider: only the two members the login screen actually uses are
/// implemented; everything else is forwarded to [noSuchMethod].
class FakeAuthProvider extends ChangeNotifier implements app_auth.AuthProvider {
  final Completer<AppUser?> _completer = Completer<AppUser?>();

  int signInCalls = 0;

  Completer<AppUser?> get completer => _completer;

  @override
  bool get isLoggedIn => false;

  @override
  Future<AppUser?> signInWithGoogle() {
    signInCalls++;
    return _completer.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget buildTestApp(FakeAuthProvider auth) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<app_auth.AuthProvider>.value(value: auth),
      ChangeNotifierProvider<AppConfigProvider>(
        create: (_) => AppConfigProvider(),
      ),
    ],
    child: MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: LoginScreen(),
      ),
    ),
  );
}

Future<void> pumpAt(
  WidgetTester tester,
  Size size,
  FakeAuthProvider auth,
) async {
  // Drive the real view size so MediaQuery (from MaterialApp) reports the
  // requested size — an outer MediaQuery alone does not give the cover real
  // layout constraints. Reset the view between tests.
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(buildTestApp(auth));
  await tester.pumpAndSettle();
}

bool _isAsset(Widget w, String asset) =>
    w is Image &&
    w.image is AssetImage &&
    (w.image as AssetImage).assetName == asset;

class _Launcher extends UrlLauncherPlatform {
  @override
  Null get linkDelegate => null;
  String? opened;
  PreferredLaunchMode? mode;
  bool? result = true;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    mode = options.mode;
    opened = url;
    return result ?? (throw StateError('unavailable'));
  }
}

void main() {
  const logoAsset = 'assets/images/sabiqoon-cover-logo.png';
  const oldCoverAsset = 'assets/images/mushafCover.png';
  const subtitle = 'ميدان التنافس في القرآن الكريم والسنة النبوية';
  const buttonLabel = 'الدخول بحساب Google';
  const buttonKey = Key('google-login-button');

  testWidgets('guide opens the playlist externally', (tester) async {
    final previous = UrlLauncherPlatform.instance;
    addTearDown(() => UrlLauncherPlatform.instance = previous);
    final launcher = _Launcher();
    UrlLauncherPlatform.instance = launcher;
    await pumpAt(tester, const Size(320, 568), FakeAuthProvider());
    await tester.tap(find.text('دليل المستخدم'));
    await tester.pump();
    expect(launcher.mode, PreferredLaunchMode.externalApplication);
    expect(launcher.opened, 'https://www.youtube.com/playlist?list=PLRqYSaFrd6c8');
  });

  for (final result in <bool?>[false, null]) {
    testWidgets('guide shows a notice on launch failure ($result)', (tester) async {
      final previous = UrlLauncherPlatform.instance;
      addTearDown(() => UrlLauncherPlatform.instance = previous);
      UrlLauncherPlatform.instance = _Launcher()..result = result;
      await pumpAt(tester, const Size(320, 568), FakeAuthProvider());
      await tester.tap(find.text('دليل المستخدم'));
      await tester.pump();
      expect(find.text('تعذر فتح دليل المستخدم'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('cover shows the approved logo asset and the exact subtitle, '
      'with no old cover photo and an accessible login button', (tester) async {
    final auth = FakeAuthProvider();
    await pumpAt(tester, const Size(390, 844), auth);

    expect(find.byWidgetPredicate((w) => _isAsset(w, logoAsset)), findsOneWidget);
    expect(find.text(subtitle), findsWidgets);
    expect(find.byWidgetPredicate((w) => _isAsset(w, oldCoverAsset)), findsNothing);

    // The login control is a real Material button, not a bare GestureDetector.
    expect(find.byType(ElevatedButton), findsWidgets);
    expect(find.byKey(buttonKey), findsOneWidget);
    expect(find.text(buttonLabel), findsOneWidget);
  });

  testWidgets('login button calls AuthProvider once and disables repeat taps '
      'while loading', (tester) async {
    final auth = FakeAuthProvider();
    await pumpAt(tester, const Size(390, 844), auth);

    final button = find.byKey(buttonKey);
    expect(button, findsOneWidget);

    final initial = tester.widget<ElevatedButton>(button);
    expect(initial.onPressed, isNotNull);

    await tester.tap(button);
    await tester.pump(); // rebuild with _isLoading == true

    expect(auth.signInCalls, 1);

    final loading = tester.widget<ElevatedButton>(button);
    expect(loading.onPressed, isNull, reason: 'repeat taps must be disabled');
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(find.text(buttonLabel), findsNothing);

    await tester.tap(button, warnIfMissed: false);
    await tester.pump();
    expect(auth.signInCalls, 1, reason: 'no second sign-in while loading');

    // Do not complete the completer: that path navigates to the Mushaf screen,
    // which is outside the scope of this isolated cover check.
  });

  testWidgets('no overflow at 320x568 RTL', (tester) async {
    final auth = FakeAuthProvider();
    await pumpAt(tester, const Size(320, 568), auth);

    expect(tester.takeException(), isNull);
    expect(find.byKey(buttonKey), findsOneWidget);
    expect(find.byWidgetPredicate((w) => _isAsset(w, logoAsset)), findsOneWidget);
    expect(find.text(subtitle), findsWidgets);
  });

  testWidgets('no overflow on a normal phone', (tester) async {
    final auth = FakeAuthProvider();
    await pumpAt(tester, const Size(414, 896), auth);

    expect(tester.takeException(), isNull);
    expect(find.byKey(buttonKey), findsOneWidget);
    expect(find.text(buttonLabel), findsOneWidget);
  });

  testWidgets('subtitle stays above the login button on portrait, normal '
      'phone and short landscape', (tester) async {
    for (final size in const <Size>[
      Size(320, 568),
      Size(390, 844),
      Size(640, 360),
    ]) {
      final auth = FakeAuthProvider();
      await pumpAt(tester, size, auth);

      final guide = tester.getRect(find.byKey(const Key('login-guide')));
      final cover = tester.getRect(find.byKey(const Key('login-cover')));
      expect(guide.left, lessThan(10));
      expect(guide.top, 0);
      expect(guide.height, greaterThanOrEqualTo(48));
      expect(guide.overlaps(cover), isFalse);

      final subtitleRect = tester.getRect(find.text(subtitle));
      final buttonRect = tester.getRect(find.byKey(buttonKey));
      expect(
        subtitleRect.bottom,
        lessThan(buttonRect.top),
        reason: 'subtitle must clear the login button at $size '
            '(subtitle bottom ${subtitleRect.bottom}, '
            'button top ${buttonRect.top})',
      );
    }
  });

  testWidgets('a slow connection during Google sign-in is named and the button '
      'works again', (tester) async {
    final auth = FakeAuthProvider();
    await pumpAt(tester, const Size(390, 844), auth);

    await tester.tap(find.byKey(buttonKey));
    await tester.pump();
    auth.completer.completeError(TimeoutException('sign-in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('الاتصال بالإنترنت ضعيف'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byKey(buttonKey)).onPressed,
      isNotNull,
    );
    await tester.pump(const Duration(seconds: 10));
  });
}
