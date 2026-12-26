import 'package:alsheikh_app/features/boards/part_details_screen.dart';
import 'package:alsheikh_app/providers/auth_provider.dart';
// ignore: depend_on_referenced_packages
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'dart:async';
import 'dart:math';
import 'package:alsheikh_app/core/theme/app_palette.dart';
import 'package:alsheikh_app/core/theme/app_themed.dart';
import 'package:alsheikh_app/features/settings/widgets/app_settings_dialog.dart';
import 'package:alsheikh_app/providers/reading_preferences_provider.dart';
import 'package:alsheikh_app/providers/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends ChangeNotifier implements AuthProvider {
  @override
  Null get user => null;
  @override
  bool get isAdmin => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BoardsStore extends FirebaseFirestorePlatform {
  @override
  FirebaseFirestorePlatform delegateFor({
    required FirebaseApp app,
    required String databaseId,
  }) => this;
  @override
  CollectionReferencePlatform collection(String path) => _Boards(this, path);
}

class _Boards extends CollectionReferencePlatform {
  _Boards(this.store, String path) : super(store, path);
  final _BoardsStore store;
  @override
  Map<String, dynamic> get parameters => const {
    'where': <List<dynamic>>[],
    'orderBy': <List<dynamic>>[],
  };
  @override
  QueryPlatform where(List<List<dynamic>> conditions) => this;
  @override
  Stream<QuerySnapshotPlatform> snapshots({
    bool includeMetadataChanges = false,
    required ListenSource listenSource,
  }) => Stream.value(
    QuerySnapshotPlatform(
      [
        DocumentSnapshotPlatform(
          store,
          'boards/one',
          {'partId': 1, 'boardId': 1, 'title': 'الفاتحة'},
          PigeonSnapshotMetadata(hasPendingWrites: false, isFromCache: true),
        ),
      ],
      [],
      SnapshotMetadataPlatform(false, true),
    ),
  );
}

void main() {
  testWidgets('part details renders a board in light at 320px', (t) async {
    setupFirebaseCoreMocks();
    addTearDown(() => TestFirebaseCoreHostApi.setUp(null));
    await Firebase.initializeApp();
    final previous = FirebaseFirestorePlatform.instance;
    addTearDown(() => FirebaseFirestorePlatform.instance = previous);
    FirebaseFirestorePlatform.instance = _BoardsStore();
    await t.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ChangeNotifierProvider<AuthProvider>(
        create: (_) => _Auth(),
        child: MaterialApp(
          theme: appLightTheme,
          home: const PartDetailsScreen(partNumber: 1),
        ),
      ),
    );
    await t.pump();
    await t.pump();
    expect(AppPalette.of(t.element(find.byType(ListView))), AppPalette.light);
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('dark by default and last selection persists', () async {
    final provider = ThemeProvider();
    await provider.ready;
    expect(provider.mode, ThemeMode.dark);
    provider.setMode(ThemeMode.system);
    await provider.setMode(ThemeMode.light);
    final next = ThemeProvider();
    await next.ready;
    expect(next.mode, ThemeMode.light);
  });

  test('early choice wins even when it matches the default', () async {
    SharedPreferences.setMockInitialValues({'app_theme_mode': 'light'});
    final prefs = await SharedPreferences.getInstance();
    final lateLoad = Completer<SharedPreferences>();
    final provider = ThemeProvider(preferences: () => lateLoad.future);
    final saved = provider.setMode(ThemeMode.dark);
    lateLoad.complete(prefs);
    await provider.ready;
    await saved;
    expect(provider.mode, ThemeMode.dark);
    expect(prefs.getString('app_theme_mode'), 'dark');
  });

  test('failed reads and writes preserve the current mode', () async {
    final provider = ThemeProvider(
      preferences: () async => throw StateError('offline'),
    );
    await provider.ready;
    expect(provider.mode, ThemeMode.dark);
    await provider.setMode(ThemeMode.system);
    expect(provider.mode, ThemeMode.system);
  });

  test('normal text contrast on every surface', () {
    void check(Color foreground, Color surface) {
      final a = foreground.computeLuminance();
      final b = surface.computeLuminance();
      expect(
        (max(a, b) + 0.05) / (min(a, b) + 0.05),
        greaterThanOrEqualTo(4.5),
        reason: '$foreground on $surface',
      );
    }

    for (final p in [AppPalette.light, AppPalette.dark]) {
      for (final surface in [p.background, p.card, p.cardAlt]) {
        for (final color in [
          p.text,
          p.mutedText,
          p.accent,
          p.warning,
          p.info,
          p.success,
          p.danger,
          p.brown,
          p.violet,
          p.yellow,
        ]) {
          check(color, surface);
        }
      }
      check(p.onAccent, p.accent);
    }
  });

  testWidgets('standard palette text meets Flutter contrast guideline', (
    t,
  ) async {
    for (final p in [AppPalette.dark, AppPalette.light]) {
      await t.pumpWidget(
        MaterialApp(
          theme: p == AppPalette.dark ? appDarkTheme : appLightTheme,
          home: Scaffold(
            body: Center(
              child: Text('Appearance', style: TextStyle(color: p.mutedText)),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await expectLater(t, meetsGuideline(textContrastGuideline));
    }
  });

  testWidgets('fallback follows brightness without an extension', (t) async {
    for (final dark in [false, true]) {
      await t.pumpWidget(
        Theme(
          data: dark ? ThemeData.dark() : ThemeData.light(),
          child: const SizedBox(),
        ),
      );
      expect(
        AppPalette.of(t.element(find.byType(SizedBox))),
        dark ? AppPalette.dark : AppPalette.light,
      );
    }
  });

  testWidgets(
    '320px reader retains state while open settings and app follow mode',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final platform = t.platformDispatcher;
      platform.textScaleFactorTestValue = 1.3;
      platform.platformBrightnessTestValue = Brightness.light;
      addTearDown(platform.clearTextScaleFactorTestValue);
      addTearDown(platform.clearPlatformBrightnessTestValue);
      final provider = ThemeProvider();
      final key = GlobalKey();
      final reader = ReaderSurface(
        child: StatefulBuilder(
          key: key,
          builder: (context, _) => Material(
            child: Center(
              child: TextButton(
                onPressed: () => AppSettingsDialog.show(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: provider),
            ChangeNotifierProvider(create: (_) => ReadingPreferencesProvider()),
          ],
          child: Consumer<ThemeProvider>(
            builder: (_, theme, child) => MaterialApp(
              locale: const Locale('ar'),
              supportedLocales: const [Locale('ar')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              theme: appLightTheme,
              darkTheme: appDarkTheme,
              themeMode: theme.mode,
              themeAnimationDuration: Duration.zero,
              home: child,
            ),
            child: reader,
          ),
        ),
      );
      await t.pumpAndSettle();
      final state = key.currentState;
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      void verify(AppPalette palette) {
        expect(key.currentState, same(state));
        expect(
          key.currentContext!.findAncestorWidgetOfExactType<Theme>()!.data,
          same(readerTheme),
        );
        expect(
          Theme.of(key.currentContext!).colorScheme,
          readerTheme.colorScheme,
        );
        expect(AppPalette.of(t.element(find.byType(Navigator))), palette);
        expect(AppPalette.of(t.element(find.text('المظهر'))), palette);
        expect(t.takeException(), isNull);
      }

      verify(AppPalette.dark);
      for (final choice in ['فاتح', 'داكن', 'حسب الجهاز']) {
        final target = find
            .ancestor(of: find.text(choice), matching: find.byType(InkWell))
            .first;
        expect(t.getSize(target).height, greaterThanOrEqualTo(48));
        await t.tap(target);
        await t.pumpAndSettle();
        verify(choice == 'داكن' ? AppPalette.dark : AppPalette.light);
      }
      platform.platformBrightnessTestValue = Brightness.dark;
      await t.pumpAndSettle();
      verify(AppPalette.dark);
    },
  );
}
