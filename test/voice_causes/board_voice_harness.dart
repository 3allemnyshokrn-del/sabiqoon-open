// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/models/app_user.dart';
import 'package:alsheikh_app/core/models/board.dart';
import 'package:alsheikh_app/core/services/audio_call_service.dart';
import 'package:alsheikh_app/core/services/madinah_page_layout_service.dart';
import 'package:alsheikh_app/core/ui/app_notice.dart';
import 'package:alsheikh_app/core/utils/quran_library.dart';
import 'package:alsheikh_app/features/boards/board_viewer_screen.dart';
import 'package:alsheikh_app/features/boards/widgets/mushaf_practice_overlay.dart';
import 'package:alsheikh_app/providers/app_config_provider.dart';
import 'package:alsheikh_app/providers/auth_provider.dart' as app_auth;
import 'package:alsheikh_app/providers/competition_provider.dart';
import 'package:alsheikh_app/providers/evaluation_provider.dart';
import 'package:alsheikh_app/providers/reading_preferences_provider.dart';
import 'package:alsheikh_app/providers/reciter_provider.dart';
import 'package:alsheikh_app/providers/user_routines_provider.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/mushaf_competition_recitation_test.dart'
    show StubCompetitionProvider, StubEvaluationProvider;

const voiceTick = Duration(milliseconds: 66);
const _codec = StandardMethodCodec();
const _speech = MethodChannel('plugin.csdcorp.com/speech_to_text');
const _permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
const _audio = MethodChannel('xyz.luan/audioplayers');
const _globalAudio = MethodChannel('xyz.luan/audioplayers.global');
const _globalAudioEvents = MethodChannel('xyz.luan/audioplayers.global/events');
const _tts = MethodChannel('flutter_tts');

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

Future<void> _sendPlatformMessage(String name, ByteData data) async {
  await Future<void>.value();
  await _messenger.handlePlatformMessage(name, data, (_) {});
}

class BoardSpeechFake {
  final listenCalls = <Map<Object?, Object?>>[];
  int get listenCount => listenCalls.length;
  int stopCalls = 0;
  int cancelCalls = 0;
  bool listening = false;
  bool resultSent = false;
  bool hangNextCancel = false;
  int hungCancelCalls = 0;
  Timer? _endOfSpeech;

  void install() {
    _messenger.setMockMethodCallHandler(_speech, (call) async {
      switch (call.method) {
        case 'initialize':
        case 'has_permission':
          return true;
        case 'listen':
          listenCalls.add(Map<Object?, Object?>.of(call.arguments as Map));
          listening = true;
          resultSent = false;
          await _sendStatus('listening');
          return true;
        case 'stop':
          stopCalls++;
          if (listening) await _sendNotListening();
          return true;
        case 'cancel':
          cancelCalls++;
          if (hangNextCancel) {
            hangNextCancel = false;
            hungCancelCalls++;
            return Completer<bool>().future;
          }
          if (listening) await _sendNotListening();
          return true;
        case 'locales':
          return <String>[];
        default:
          return null;
      }
    });
  }

  Future<void> _sendStatus(String status) => _sendPlatformMessage(
    _speech.name,
    _codec.encodeMethodCall(MethodCall('notifyStatus', status)),
  );

  Future<void> _sendNotListening() async {
    listening = false;
    emitBeginningOfSpeech();
    await _sendStatus('notListening');
    await _sendStatus(resultSent ? 'done' : 'doneNoResult');
  }

  Future<void> emitPartial(String text) => _emitResult(text, 0);
  Future<void> emitFinal(String text) => _emitResult(text, 2);

  Future<void> _emitResult(String text, int resultType) {
    resultSent = true;
    return _sendPlatformMessage(
      _speech.name,
      _codec.encodeMethodCall(
        MethodCall(
          'textRecognition',
          jsonEncode({
            'alternates': [
              {'recognizedWords': text, 'confidence': 0.0},
            ],
            'resultType': resultType,
          }),
        ),
      ),
    );
  }

  void emitEndOfSpeech() {
    emitBeginningOfSpeech();
    final pauseFor = listenCalls.lastOrNull?['pauseFor'] as int? ?? 1000;
    _endOfSpeech = Timer(Duration(milliseconds: pauseFor), () {
      if (listening) unawaited(_sendNotListening());
    });
  }

  void emitBeginningOfSpeech() => _endOfSpeech?.cancel();
  Future<void> emitNotListeningNow() => _sendNotListening();

  void dispose() {
    emitBeginningOfSpeech();
    _messenger.setMockMethodCallHandler(_speech, null);
  }
}

class _FirebaseCoreHostApi implements TestFirebaseCoreHostApi {
  @override
  Future<CoreInitializeResponse> initializeApp(
    String appName,
    CoreFirebaseOptions initializeAppRequest,
  ) async => CoreInitializeResponse(
    name: appName,
    options: initializeAppRequest,
    pluginConstants: <String, Object?>{},
  );

  @override
  Future<List<CoreInitializeResponse>> initializeCore() async => [];

  @override
  Future<CoreFirebaseOptions> optionsFromResource() async =>
      CoreFirebaseOptions(
        apiKey: 'test-api-key',
        appId: 'test-app-id',
        messagingSenderId: 'test-sender-id',
        projectId: 'test-project-id',
      );
}

class _SignedOutAuth extends ChangeNotifier implements app_auth.AuthProvider {
  @override
  AppUser? get user => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignedOutFirebaseAuth extends FirebaseAuthPlatform {
  _SignedOutFirebaseAuth({super.appInstance});

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) =>
      _SignedOutFirebaseAuth(appInstance: app);

  @override
  FirebaseAuthPlatform setInitialValues({
    PigeonUserDetails? currentUser,
    String? languageCode,
  }) => this;

  @override
  UserPlatform? get currentUser => null;
}

// The shared mushaf stub does not implement the mistake-scope calls that the
// board makes when a page is shown. These no-ops keep the voice path isolated.
class _BoardEvaluationStub extends StubEvaluationProvider {
  @override
  void setBoard(
    String boardDocId, {
    required String studentUid,
    int pageNumber = 1,
    int boardNumber = 1,
  }) {}

  @override
  void clearActiveMistakeScope() {}
}

class BoardVoiceHarness {
  BoardVoiceHarness(this.tester, this.words);

  static const pageNumber = 182;
  static const trackingColor = Color(0xFFFFD54F);
  static const _pageFlipAsset = 'audio/page-flip.mp3';

  final WidgetTester tester;
  final List<String> words;
  final speech = BoardSpeechFake();
  final _audioEvents = <MethodChannel>[];
  final _imageKey = CachedNetworkImageProvider(
    QuranLibrary.getPageUrl(pageNumber, true),
  );
  Uri? _previousAudioCacheEntry;

  static Future<List<String>> loadFixture() async {
    TestFirebaseCoreHostApi.setUp(_FirebaseCoreHostApi());
    await Firebase.initializeApp();
    final previousAuth = FirebaseAuthPlatform.instance;
    FirebaseAuthPlatform.instance = _SignedOutFirebaseAuth();
    addTearDown(() => FirebaseAuthPlatform.instance = previousAuth);
    final layout = await MadinahPageLayoutService.getPageLayout(pageNumber);
    expect(layout, isNotNull, reason: 'CONTROL: page 182 layout loads');
    final textLines = [
      for (final line in layout!.lines)
        if (line.isText) line.words,
    ];
    return [for (final line in textLines) ...line];
  }

  Future<void> mount({
    bool includeAssignment = true,
    AppMode? mode,
    String? routineTitle,
    Future<void> Function()? onRefreshRequested,
    bool includeSecondBoard = false,
    Widget Function(Board board)? homeBuilder,
    Map<String, Object> extraPreferences = const {},
  }) async {
    _installPlatformFakes();
    SharedPreferences.setMockInitialValues({
      'quran_page_$pageNumber': words.join(' '),
      ...extraPreferences,
    });
    // Provide the page image in memory to keep network and cache I/O out.
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const Color(0xFFFFFFFF), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(1, 1);
    picture.dispose();
    final completer = OneFrameImageStreamCompleter(
      SynchronousFuture(ImageInfo(image: image)),
    );
    PaintingBinding.instance.imageCache.putIfAbsent(_imageKey, () => completer);

    final board = Board(
      boardId: pageNumber,
      partId: 10,
      title: 'Page $pageNumber',
      startSurah: '',
      startVerse: '',
      endSurah: '',
      endVerse: '',
      pageNumber: pageNumber,
      imageMadina: '',
      imageShamrali: '',
      videoUrl: '',
      audioUrl: '',
      hTop: 8,
      hLeft: 0,
      hWidth: 100,
      hHeight: 84,
    );
    final boards = <Board>[
      board,
      if (includeSecondBoard)
        board.copyWith(
          boardId: pageNumber + 1,
          title: 'Page ${pageNumber + 1}',
        ),
    ];

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<app_auth.AuthProvider>(
            create: (_) => _SignedOutAuth(),
          ),
          ChangeNotifierProvider<CompetitionProvider>(
            create: (_) => StubCompetitionProvider(),
          ),
          ChangeNotifierProvider<EvaluationProvider>(
            create: (_) => _BoardEvaluationStub(),
          ),
          ChangeNotifierProvider(create: (_) => AppConfigProvider()),
          ChangeNotifierProvider(create: (_) => AudioCallService()),
          ChangeNotifierProvider(create: (_) => ReadingPreferencesProvider()),
          ChangeNotifierProvider(create: (_) => ReciterProvider()),
          ChangeNotifierProvider(create: (_) => UserRoutinesProvider()),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child:
                homeBuilder?.call(board) ??
                BoardViewerScreen(
                  board: board,
                  allBoards: boards,
                  requiredBoards: includeAssignment ? boards : [],
                  mode: mode ?? AppMode.planReading,
                  routineTitle: routineTitle,
                  onRefreshRequested: onRefreshRequested,
                  hideFloatingBackButton: true,
                ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  void _installPlatformFakes() {
    speech.install();
    _messenger.setMockMethodCallHandler(_permissions, (call) async {
      final granted = PermissionStatus.granted.index;
      return switch (call.method) {
        'requestPermissions' => {Permission.microphone.value: granted},
        'checkPermissionStatus' => granted,
        _ => null,
      };
    });

    _previousAudioCacheEntry = AudioCache.instance.loadedFiles[_pageFlipAsset];
    AudioCache.instance.loadedFiles[_pageFlipAsset] = Uri.file(
      'assets/$_pageFlipAsset',
    );
    _messenger.setMockMethodCallHandler(_globalAudio, (_) async => null);
    _messenger.setMockMethodCallHandler(_globalAudioEvents, (_) async => null);
    _messenger.setMockMethodCallHandler(_tts, (call) async {
      return call.method == 'getVoices' ? <Object>[] : 1;
    });
    _messenger.setMockMethodCallHandler(_audio, (call) async {
      final arguments = call.arguments as Map;
      final events = MethodChannel(
        '${_audio.name}/events/${arguments['playerId']}',
      );
      if (call.method == 'create') {
        _audioEvents.add(events);
        _messenger.setMockMethodCallHandler(events, (_) async => null);
      } else if (call.method == 'setSourceUrl') {
        await _sendPlatformMessage(
          events.name,
          _codec.encodeSuccessEnvelope({
            'event': 'audio.onPrepared',
            'value': true,
          }),
        );
      } else if (call.method == 'getCurrentPosition') {
        return 0;
      }
      return null;
    });
  }

  void _uninstallPlatformFakes() {
    speech.dispose();
    for (final channel in [
      _permissions,
      _audio,
      _globalAudio,
      _globalAudioEvents,
      _tts,
      ..._audioEvents,
    ]) {
      _messenger.setMockMethodCallHandler(channel, null);
    }
    final prior = _previousAudioCacheEntry;
    if (prior == null) {
      AudioCache.instance.loadedFiles.remove(_pageFlipAsset);
    } else {
      AudioCache.instance.loadedFiles[_pageFlipAsset] = prior;
    }
    PaintingBinding.instance.imageCache.evict(_imageKey);
  }

  Future<void> enableVoice() async {
    final ear = find.byIcon(Icons.hearing).hitTestable();
    expect(ear, findsOneWidget, reason: 'CONTROL: voice button is reachable');
    await tester.tap(ear);
    for (var tick = 0; tick < 15 && !speech.listening; tick++) {
      await tester.pump(voiceTick);
    }
    await tester.pump();
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget);
    expect(
      speech.listenCount,
      1,
      reason: 'CONTROL: native voice session starts',
    );
    expect(speech.listening, isTrue);
    AppNotice.hide();
    await tester.pump();
  }

  Future<void> unmount() async {
    try {
      AppNotice.hide();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      // SpeechToText may have scheduled a final-result timeout after stop.
      await tester.pump(const Duration(seconds: 3));
    } finally {
      _uninstallPlatformFakes();
    }
  }

  // Two opaque Listeners sit inside the InteractiveViewer: zoom and tracking.
  // The tracking Listener is the inner one, which is the last match.
  Finder get tracker => find
      .descendant(
        of: find.byType(InteractiveViewer),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Listener && widget.behavior == HitTestBehavior.opaque,
        ),
      )
      .last;

  Offset get trackingStart {
    final bounds = tester.getRect(tracker);
    return bounds.topLeft + Offset(bounds.width * 0.75, bounds.height * 0.10);
  }

  double? get lineY {
    final finder = find.descendant(
      of: tracker,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color ==
                trackingColor.withValues(alpha: 0.95) &&
            (widget.decoration! as BoxDecoration).boxShadow?.length == 1,
      ),
    );
    return finder.evaluate().isEmpty ? null : tester.getTopLeft(finder).dy;
  }

  Future<void> setPracticeOpen(bool open) async {
    final label = open ? 'أدوات التدريب البصري' : 'إغلاق الأدوات';
    final control = find
        .descendant(
          of: find.descendant(
            of: find.byType(MushafPracticeOverlay),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics && widget.properties.label == label,
            ),
          ),
          matching: find.byType(IconButton),
        )
        .hitTestable();
    expect(
      control,
      findsOneWidget,
      reason: 'CONTROL: practice toggle is reachable',
    );
    await tester.tap(control);
    // Keep the fake clock still so C09 can isolate the lost pointer-up.
    await tester.pump();
    final listener = tester.widget<Listener>(tracker);
    expect(
      listener.onPointerUp != null,
      !open,
      reason: 'CONTROL: capture state',
    );
  }

  int get requiredSeconds {
    // Read the board's displayed duration for its default Hadr selection.
    final selected = find
        .ancestor(
          of: find.byTooltip(RecitationPace.hadr.name),
          matching: find.byType(Column),
        )
        .first;
    final label = tester.widget<Text>(
      find.descendant(
        of: selected,
        matching: find.textContaining(RegExp(r'^\d+ ث$')),
      ),
    );
    final seconds = int.parse(label.data!.split(' ').first);
    expect(seconds, RecitationPace.hadr.getDurationSec(pageNumber));
    return seconds;
  }

  /// Schedule cumulative partials against the tester clock without requesting
  /// any manual recognizer restarts.
  Future<void> replay({
    required Duration duration,
    double? factor,
    bool Function()? acceptMorePartials,
    void Function(Duration elapsed)? afterFrame,
  }) async {
    const partialInterval = Duration(milliseconds: 300);
    final pace = factor == null ? 0.0 : words.length * factor / requiredSeconds;
    var elapsed = Duration.zero;
    var nextPartial = partialInterval;
    while (elapsed < duration) {
      final remaining = duration - elapsed;
      final step = remaining < voiceTick ? remaining : voiceTick;
      if (factor != null && elapsed + step >= nextPartial) {
        final count = (nextPartial.inMilliseconds * pace / 1000).floor().clamp(
          0,
          words.length,
        );
        if (count > 0 && (acceptMorePartials?.call() ?? true)) {
          await speech.emitPartial(words.take(count).join(' '));
        }
        nextPartial += partialInterval;
      }
      await tester.pump(step);
      elapsed += step;
      afterFrame?.call(elapsed);
    }
  }
}
