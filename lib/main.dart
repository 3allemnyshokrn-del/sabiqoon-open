import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'core/theme/app_palette.dart';
import 'core/theme/app_themed.dart';
import 'providers/theme_provider.dart';
import 'firebase_options.dart';
import 'providers/providers.dart';
import 'features/auth/login_screen.dart';
import 'core/offline/offline.dart';
import 'core/services/download_service.dart';
import 'core/services/audio_call_service.dart';
import 'core/services/app_telemetry_service.dart';
import 'core/utils/env.dart';
import 'core/utils/firebase_emulator_origin.dart';
import 'core/utils/plan_calendar.dart';
import 'core/ui/app_popup_route_observer.dart';
import 'core/ui/app_route_observer.dart';
import 'core/widgets/web_update_checker.dart';
import 'providers/global_video_provider.dart';
import 'widgets/global_video_overlay.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();
final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

const String notificationChannelId = 'recitation_requests';
const String notificationChannelName = 'طلبات التسميع';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final font in const ['Tajawal', 'Amiri']) {
      yield LicenseEntryWithLineBreaks(
        [font],
        await rootBundle.loadString('assets/fonts/$font-OFL.txt'),
      );
    }
  });
  if (kIsWeb && kDebugMode && !Env.useFirebaseEmulators) {
    throw StateError(
      'Local web runs must use scripts/run-local-emulators.ps1 so Firebase '
      'cannot access production data.',
    );
  }
  final supportsAndroidEmulatorRun =
      !kIsWeb && kDebugMode && defaultTargetPlatform == TargetPlatform.android;
  if (Env.useFirebaseEmulators && !kIsWeb && !supportsAndroidEmulatorRun) {
    throw StateError(
      'SABIQOON_LOCAL_FIREBASE_EMULATORS is supported for local web or '
      'Android debug runs only.',
    );
  }
  await PlanCalendar.initialize();
  if (kIsWeb) {
    await BrowserContextMenu.disableContextMenu();
  }
  if (Env.useFirebaseEmulators) {
    if (kIsWeb) {
      // Must run before initializeApp; see firebase_emulator_origin.dart.
      presetWebAuthEmulatorOrigin('[DEFAULT]', 'http://127.0.0.1:19099');
    }
    await Firebase.initializeApp(
      options: kIsWeb
          ? DefaultFirebaseOptions.localEmulators
          : DefaultFirebaseOptions.localAndroidEmulators,
    );
  } else if (kIsWeb) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } else {
    await Firebase.initializeApp();
  }

  if (Env.useFirebaseEmulators) {
    // Auth's emulator connection is asynchronous. Await it before runApp so
    // the login screen cannot send its first request to production Auth.
    await FirebaseAuth.instance.useAuthEmulator(
      '127.0.0.1',
      19099,
      automaticHostMapping: false,
    );
    FirebaseFirestore.instance.useFirestoreEmulator(
      '127.0.0.1',
      18081,
      automaticHostMapping: false,
    );
    FirebaseFunctions.instance.useFunctionsEmulator(
      '127.0.0.1',
      15001,
      automaticHostMapping: false,
    );
    await FirebaseStorage.instance.useStorageEmulator(
      '127.0.0.1',
      19199,
      automaticHostMapping: false,
    );
    debugPrint(
      'Firebase emulator mode active for demo-alsheikh-hifz. '
      'No production Firebase services are configured.',
    );
  }

  await AppTelemetryService.initialize(
    useFirebaseEmulators: Env.useFirebaseEmulators,
  );

  // تهيئة flutter_local_notifications (غير مدعوم على Web/Desktop)
  try {
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );
    await flutterLocalNotificationsPlugin
        .initialize(initSettings)
        .timeout(const Duration(seconds: 5));

    // إنشاء قناة الإشعارات الصوتية
    final prefs = await SharedPreferences.getInstance();
    final soundEnabled = prefs.getBool('notificationSoundEnabled') ?? true;
    final androidChannel = AndroidNotificationChannel(
      notificationChannelId,
      notificationChannelName,
      description: 'إشعارات طلبات التسميع',
      importance: soundEnabled ? Importance.high : Importance.low,
      playSound: soundEnabled,
    );
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(androidChannel);
  } catch (e) {
    debugPrint('Local notifications not available on this platform: $e');
  }

  FlutterError.onError = (errorDetails) {
    FlutterError.dumpErrorToConsole(errorDetails);
    AppTelemetryService.recordFlutterFatalError(errorDetails);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    AppTelemetryService.recordUncaughtError(error, stack);
    if (kDebugMode) debugPrint('Uncaught error: $error\n$stack');
    return true;
  };

  await Hive.initFlutter();
  Hive.registerAdapter(MistakeAdapter());
  Hive.registerAdapter(EvaluationAdapter());
  Hive.registerAdapter(BoardAdapter());

  for (var boxName in HiveBoxes.all) {
    await Hive.openBox<Map>(boxName);
  }

  await DownloadService().init();

  runApp(const AlSheikhApp());
}

class AlSheikhApp extends StatefulWidget {
  const AlSheikhApp({super.key});

  @override
  State<AlSheikhApp> createState() => _AlSheikhAppState();
}

class _AlSheikhAppState extends State<AlSheikhApp> {
  @override
  void initState() {
    super.initState();
    // Initialize connectivity after the framework has registered handlers
    ConnectivityService().initialize();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => StudyPlanProvider()),
        ChangeNotifierProvider(create: (_) => UserRoutinesProvider()),
        ChangeNotifierProvider(create: (_) => ReadingPreferencesProvider()),
        ChangeNotifierProvider(create: (_) => CompetitionProvider()),
        ChangeNotifierProvider(
          create: (_) => BoardProvider(
            currentAccountUid: () => FirebaseAuth.instance.currentUser?.uid,
          ),
        ),
        ChangeNotifierProvider(
          create: (context) => AuthProvider(
            onAccountSwitch: () => context.read<BoardProvider>().reset(),
            onAuthExit: () async {
              // Capture provider instances synchronously, then tear down
              // authenticated-session streams before Firebase auth loss.
              context.read<BoardProvider>().reset();
              final notifications = Provider.of<NotificationProvider>(
                context,
                listen: false,
              );
              final studyPlan = Provider.of<StudyPlanProvider>(
                context,
                listen: false,
              );
              final routines = Provider.of<UserRoutinesProvider>(
                context,
                listen: false,
              );
              await Future.wait([
                context.read<CompetitionProvider>().reset(),
                notifications.reset(),
              ]);
              await studyPlan.reset();
              routines.initialize(null);
            },
            onAuthResume: (uid, isAdmin) {
              context.read<BoardProvider>().resume(uid, isAdmin: isAdmin);
              final notifications = Provider.of<NotificationProvider>(
                context,
                listen: false,
              );
              final studyPlan = Provider.of<StudyPlanProvider>(
                context,
                listen: false,
              );
              final routines = Provider.of<UserRoutinesProvider>(
                context,
                listen: false,
              );
              notifications.initialize(uid);
              routines.initialize(uid);
              context.read<CompetitionProvider>().init(uid);
              // Restart the study-plan session with an explicitly consumed future
              // so the still-authenticated screen is not left with cleared plans.
              unawaited(
                studyPlan
                    .loadStudyPlan(uid)
                    .then<void>(
                      (_) {},
                      onError: (error, _) {
                        debugPrint('Study plan resume load error: $error');
                      },
                    ),
              );
            },
          )..init(),
        ),
        ChangeNotifierProvider(
          create: (_) => AppConfigProvider()..init(),
          lazy: false,
        ),
        ChangeNotifierProvider(create: (_) => SessionProvider()),
        ChangeNotifierProvider(create: (_) => EvaluationProvider()),
        ChangeNotifierProvider(create: (_) => ReciterProvider()),
        ChangeNotifierProvider(create: (_) => SettingsProvider(), lazy: false),
        ChangeNotifierProvider(create: (_) => AudioCallService()),
        ChangeNotifierProvider(create: (_) => GlobalVideoProvider()),
        ChangeNotifierProvider(create: (_) => AppModeProvider()..init()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, preferences, home) => MaterialApp(
          navigatorKey: navigatorKey,
          navigatorObservers: [appPopupRouteObserver, appRouteObserver],
          scaffoldMessengerKey: scaffoldMessengerKey,
          title: 'سابقون',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            dragDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.stylus,
              PointerDeviceKind.trackpad,
            },
          ),

          theme: appLightTheme,
          darkTheme: appDarkTheme,
          themeMode: preferences.mode,
          themeAnimationDuration: Duration.zero,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [
            Locale('ar', ''), // Arabic
          ],
          locale: const Locale('ar', ''),
          builder: (context, child) {
            final wrappedChild = ColoredBox(
              // Bottom inset strip: dark in every mode, it also sits under the reader.
              color: AppPalette.dark.background,
              child: SafeArea(
                top: false,
                left: false,
                right: false,
                bottom: true,
                child: child ?? const SizedBox.shrink(),
              ),
            );
            final theme = Theme.of(context);
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: theme.brightness == Brightness.dark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark,
              child: Theme(
                data: readerTheme,
                child: GlobalVideoOverlay(
                  child: WebUpdateChecker(
                    child: Theme(data: theme, child: wrappedChild),
                  ),
                ),
              ),
            );
          },
          home: home,
        ),
        child: const LoginScreen(),
      ),
    );
  }
}
