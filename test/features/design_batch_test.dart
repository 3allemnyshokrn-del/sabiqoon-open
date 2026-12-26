import 'package:alsheikh_app/core/theme/app_palette.dart';
import 'dart:async';
import 'package:alsheikh_app/core/models/general_settings.dart';
import 'package:alsheikh_app/core/models/part_info.dart';
import 'package:alsheikh_app/core/models/recitation_request.dart';
import 'package:alsheikh_app/core/models/screen_guide.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:alsheikh_app/features/boards/admin_general_settings_screen.dart';
import 'package:alsheikh_app/features/home/main_screen.dart';
import 'package:alsheikh_app/features/mushaf/mushaf_screen.dart';
import 'package:alsheikh_app/features/mushaf/quality_notice.dart';
import 'package:alsheikh_app/providers/app_config_provider.dart';
import 'package:alsheikh_app/providers/auth_provider.dart';
import 'package:alsheikh_app/providers/session_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'competition_details_ui_test.dart'
    show StubSessionProvider, CompetitionUiAuth;

class _Settings implements FirestoreService {
  final stored = GeneralSettings.defaultSettings().copyWith(
    screenGuides: {
      'legacy': ScreenGuide(shortVideoUrl: 'old', detailedGuideUrl: 'detail'),
    },
    appYoutubeChannelUrl: 'https://youtube.com/@legacy',
  );
  GeneralSettings? saved;
  @override
  Future<GeneralSettings> getGeneralSettings() async => stored;
  @override
  Future<void> updateGeneralSettings(GeneralSettings settings) async {
    saved = settings;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Sessions extends StubSessionProvider {
  final requests = StreamController<List<RecitationRequest>>.broadcast();
  final calls = <String>[];
  @override
  Stream<List<RecitationRequest>> openRecitationRequestsForStudent(
    String studentUid,
  ) => requests.stream;
  @override
  Future<void> cancelRecitationRequest(String requestId) async {
    calls.add('cancel $requestId');
  }

  @override
  Future<void> studentRejectsHelper({
    required String requestId,
    required String rejectedAssistantUid,
  }) async {
    calls.add('reject $rejectedAssistantUid');
  }

  @override
  Future<String> studentAcceptsHelper({
    required String requestId,
    required String studentUid,
    required String assistantUid,
  }) async {
    calls.add('accept $assistantUid');
    return '';
  }
}

void main() {
  test(
    'quality threshold, acknowledgement per user, increase, lowering and failed storage',
    () async {
      SharedPreferences.setMockInitialValues({});
      final seen = <String>[];
      Future<void> check(String uid, int n) => checkQualityNotice(
        uid: uid,
        count: n,
        threshold: 5,
        acknowledge: () async {
          seen.add('$uid$n');
          return true;
        },
      );
      for (final n in [5, 6, 6, 7, 6, 7, 3, 6]) {
        await check('a', n);
      }
      await check('b', 6);
      expect(seen, ['a6', 'a7', 'a7', 'a6', 'b6']);
      await checkQualityNotice(
        uid: 'a',
        count: 10,
        threshold: 5,
        preferences: () async => throw StateError('unavailable'),
        acknowledge: () async => true,
      );
    },
  );
  test('quality wording agrees with the configured number', () {
    for (final entry in {
      1: 'جلسة متقنة تحسّن',
      2: 'جلستين متقنتين تحسّنان',
      3: '3 جلسات متقنة',
      10: '10 جلسات متقنة',
      11: '11 جلسة متقنة',
    }.entries) {
      expect(qualityMessage(entry.key), contains(entry.value));
    }
  });
  testWidgets(
    'admin save retains both legacy settings from the loaded document',
    (t) async {
      final db = _Settings();
      await t.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AppConfigProvider(),
          child: MaterialApp(home: AdminGeneralSettingsScreen(service: db)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('أدلة الاستخدام'), findsNothing);
      await t.tap(find.text('حفظ'));
      await t.pump();
      expect(db.saved?.appYoutubeChannelUrl, db.stored.appYoutubeChannelUrl);
      expect(db.saved?.screenGuides, db.stored.screenGuides);
      await t.pump(const Duration(seconds: 5));
    },
  );
  testWidgets(
    'mastery summary weights pages and hides for admins and missing data',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pump({
        bool admin = false,
        bool loaded = true,
        int rushed = 6,
      }) async {
        await t.pumpWidget(
          MaterialApp(
            theme: AppPalette.lightTheme(),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: MasteryOverview(
                controller: controller,
                parts: List.generate(
                  30,
                  (i) => PartInfo(
                    partId: i + 1,
                    status: i < 2 ? PartStatus.inProgress : PartStatus.notReady,
                    boardCount: i == 0
                        ? 2
                        : i == 1
                        ? 6
                        : 0,
                    completedBoards: i == 0 ? 1 : 0,
                  ),
                ),
                loaded: loaded,
                admin: admin,
                rushed: rushed,
                threshold: 5,
              ),
            ),
          ),
        );
        await t.pump();
        expect(t.takeException(), isNull);
      }

      await pump();
      expect(find.text('13٪'), findsOneWidget);
      expect(find.text('جودة التسميع'), findsOneWidget);
      expect(find.text('مجتمعي'), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byIcon(Icons.calendar_month), findsNothing);
      expect(find.byIcon(Icons.more_vert), findsNothing);
      await pump(rushed: 5);
      expect(find.text('جودة التسميع'), findsNothing);
      await pump(admin: true);
      expect(find.text('إتقانك العام'), findsNothing);
      expect(find.text('جودة التسميع'), findsNothing);
      await pump(loaded: false);
      expect(find.text('إتقانك العام'), findsNothing);
    },
  );
  testWidgets(
    'reader slot stays empty when idle, hides waiting with tools, cancels and responds',
    (t) async {
      final sessions = _Sessions();
      addTearDown(sessions.requests.close);
      final auth = CompetitionUiAuth();
      var pageTaps = 0;
      Future<void> pump(bool panel) => t.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<SessionProvider>.value(value: sessions),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
                child: SizedBox(
                  width: 304,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => pageTaps++,
                        ),
                      ),
                      Positioned.fill(
                        child: ReaderSessionAlerts(panelOpen: panel),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await pump(false);
      Future<void> emit(List<RecitationRequest> requests) async {
        sessions.requests.add(requests);
        await t.pump();
        await t.pump();
      }

      void expectIdle() {
        expect(find.textContaining('طلبك'), findsNothing);
        expect(find.textContaining('موعدك'), findsNothing);
      }

      Future<void> expectPageTap(Offset at) async {
        final before = pageTaps;
        await t.tapAt(at);
        await t.pump();
        expect(pageTaps, before + 1);
      }

      RecitationRequest request(bool pending) => RecitationRequest(
        id: 'r',
        studentUid: 'me',
        studentName: 'طالب',
        assistantUids: ['a'],
        createdAt: DateTime.now(),
        pendingAcceptance: pending
            ? {
                'assistantUid': 'a',
                'assistantName': 'أحمد',
                'expiresAt': DateTime.now().add(const Duration(minutes: 3)),
              }
            : null,
      );
      await emit([]);
      expectIdle();
      await emit([
        RecitationRequest(
          id: 'later',
          studentUid: 'me',
          studentName: 'طالب',
          assistantUids: ['a'],
          createdAt: DateTime.now(),
          scheduledAt: DateTime.now().add(const Duration(days: 3)),
        ),
      ]);
      expectIdle();
      await emit([request(false)]);
      final waiting = find.text('طلبك قيد الانتظار');
      expect(waiting, findsOneWidget);
      final slot = t.getRect(find.byType(ReaderSessionAlerts));
      expect(t.getRect(waiting).top, greaterThan(slot.bottom - 40));
      await expectPageTap(slot.center);
      await expectPageTap(slot.topLeft + const Offset(5, 5));
      await pump(true);
      expect(waiting, findsNothing);
      await pump(false);
      await t.tap(waiting);
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      await t.tap(find.text('نعم، إلغاء'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      await pump(true);
      await emit([request(true)]);
      expect(find.textContaining('أحمد'), findsOneWidget);
      expect(find.textContaining('متبقي'), findsOneWidget);
      await t.tap(find.text('اعتذار'));
      await t.pump();
      await t.tap(find.text('بدء الجلسة'));
      await t.pump();
      expect(sessions.calls, ['cancel r', 'reject a', 'accept a']);
      expect(t.takeException(), isNull);
    },
    // Desktop scroll views get a scrollbar, which once blocked the page.
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );
}
