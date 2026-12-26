// ignore_for_file: avoid_print

import 'dart:math' as math;

import 'package:alsheikh_app/features/boards/board_viewer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'board_voice_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> words;
  setUpAll(() async => words = await BoardVoiceHarness.loadFixture());

  Future<T> withVoice<T>(
    WidgetTester tester,
    Future<T> Function(BoardVoiceHarness board) run,
  ) async {
    final board = BoardVoiceHarness(tester, words);
    try {
      await board.mount();
      await board.enableVoice();
      return await run(board);
    } finally {
      await board.unmount();
    }
  }

  Future<double> pointerReplay(
    WidgetTester tester, {
    required bool captureDuringRelease,
    bool exerciseOverlay = false,
  }) => withVoice(tester, (board) async {
    final gesture = await tester.startGesture(board.trackingStart);
    await gesture.moveBy(const Offset(0, 5));
    await tester.pump();

    if (exerciseOverlay) {
      await board.setPracticeOpen(true);
      if (!captureDuringRelease) await board.setPracticeOpen(false);
    }
    await gesture.up();
    await tester.pump();
    if (captureDuringRelease) await board.setPracticeOpen(false);

    final before = board.lineY;
    expect(before, isNotNull, reason: 'CONTROL: touch drew a tracking line');
    for (var count = 2; count <= 8; count++) {
      await board.speech.emitPartial(words.take(count).join(' '));
      for (var tick = 0; tick < 5; tick++) {
        await tester.pump(voiceTick);
      }
    }
    expect(board.speech.listenCount, 1, reason: 'CONTROL: same mic session');
    expect(board.speech.listening, isTrue);
    final after = board.lineY;
    expect(after, isNotNull, reason: 'CONTROL: line is still rendered');
    return after! - before!;
  });

  testWidgets('C09 pointer-up lost while practice captures the page', (
    tester,
  ) async {
    markTestSkipped(
      'NOT_TESTABLE in the widget harness: the practice toggle is not '
      'hit-testable at the default layout. Verify on device via pointers= logs.',
    );
    return;
    // ignore: dead_code
    final normal = await pointerReplay(tester, captureDuringRelease: false);
    final overlayControl = await pointerReplay(
      tester,
      captureDuringRelease: false,
      exerciseOverlay: true,
    );
    final controlOk = normal > 0 && overlayControl > 0;
    print(
      'VOICE_CAUSE|C09a|normal_delta_px=${normal.toStringAsFixed(2)}'
      '|overlay_closed_before_up_delta_px=${overlayControl.toStringAsFixed(2)}'
      '|verdict=${controlOk ? 'CONTROL_OK' : 'CONTROL_FAILED'}',
    );
    expect(
      normal,
      greaterThan(0),
      reason: 'CONTROL: normal release allows voice',
    );
    expect(
      overlayControl,
      greaterThan(0),
      reason: 'CONTROL: opening the overlay alone does not block voice',
    );

    final blocked = await pointerReplay(
      tester,
      captureDuringRelease: true,
      exerciseOverlay: true,
    );
    print(
      'VOICE_CAUSE|C09|delta_px=${blocked.toStringAsFixed(2)}'
      '|verdict=${blocked == 0 ? 'CONFIRMED' : 'REFUTED'}',
    );
    expect(blocked, 0, reason: 'HYPOTHESIS: voice line remains fixed');
  });

  for (final factor in [1.0, 1.5, 2.0]) {
    testWidgets('C10 speed reset at ${factor}x expected pace', (tester) async {
      // The board uses DateTime.now() for elapsed reading and the two-second
      // violation cooldown. A compressed wall clock invalidates even the
      // baseline control, so never interpret its result as a pace verdict.
      if (!await _canAdvanceBoardClocks(tester)) {
        const reason = 'board_wall_clocks_do_not_follow_tester_pump';
        print(
          'VOICE_CAUSE|C10|f=$factor|violations=NA|warnings=NA|resets=NA'
          '|first_reset_s=NA|reason=$reason|verdict=NOT_TESTABLE',
        );
        markTestSkipped(reason);
        return;
      }

      await withVoice(tester, (board) async {
        final notices = _SpeedNotices(tester);
        var lineSeen = false;
        await board.replay(
          duration: const Duration(seconds: 60),
          factor: factor,
          acceptMorePartials: () => board.speech.listenCount == 1,
          afterFrame: (elapsed) {
            notices.observe(elapsed);
            lineSeen |= board.lineY != null;
          },
        );
        expect(
          lineSeen,
          isTrue,
          reason: 'CONTROL: recognition reached the board',
        );
        final reset = notices.resets > 0;
        final verdict = switch (factor) {
          1.0 => reset ? 'CONTROL_FAILED' : 'CONTROL_OK',
          _ => reset ? 'CONFIRMED' : 'REFUTED',
        };
        print(
          'VOICE_CAUSE|C10|f=$factor|violations=${notices.violations}'
          '|warnings=${notices.warnings}|resets=${notices.resets}'
          '|first_reset_s=${notices.firstResetSeconds}|verdict=$verdict',
        );
        if (factor == 1.0) {
          expect(
            notices.resets,
            0,
            reason: 'CONTROL: expected pace is accepted',
          );
        } else if (factor == 2.0) {
          expect(
            notices.resets,
            greaterThan(0),
            reason: 'HYPOTHESIS: double pace causes a speed reset',
          );
        }
      });
    });
  }

  testWidgets('C11 counts board rebuilds during movement and idle', (
    tester,
  ) async {
    final clocksFollowPump = await _canAdvanceBoardClocks(tester);
    final idle = await withVoice(
      tester,
      (board) => _measureRebuilds(board, moving: false),
    );
    final moving = await withVoice(
      tester,
      (board) => _measureRebuilds(board, moving: true),
    );

    print(
      'VOICE_CAUSE|C11a|rebuilds_per_s_idle=${idle.rate.toStringAsFixed(2)}'
      '|verdict=${idle.rate <= 1 ? 'CONTROL_OK' : 'CONTROL_FAILED'}',
    );
    expect(
      idle.lineUpdates,
      0,
      reason: 'CONTROL: no voice-driven motion at idle',
    );
    expect(
      idle.rate,
      lessThanOrEqualTo(1),
      reason: 'CONTROL: idle rebuild rate',
    );
    expect(
      moving.lineUpdates,
      greaterThan(0),
      reason: 'CONTROL: the moving run drives the rendered line',
    );
    final verdict = !clocksFollowPump
        ? 'NOT_TESTABLE'
        : moving.rate >= 10
        ? 'CONFIRMED'
        : 'REFUTED';
    print(
      'VOICE_CAUSE|C11|rebuilds_per_s_moving=${moving.rate.toStringAsFixed(2)}'
      '|rebuilds_per_s_idle=${idle.rate.toStringAsFixed(2)}'
      '|mean_elements_per_board_rebuild=${moving.meanElements.toStringAsFixed(2)}'
      '|line_updates=${moving.lineUpdates}|moving_frames_with_board_rebuild='
      '${moving.lineUpdatesWithBoardRebuild}'
      '|board_clocks_follow_pump=$clocksFollowPump|verdict=$verdict',
    );
    if (!clocksFollowPump) {
      markTestSkipped('The board Stopwatch is not advanced by tester.pump');
      return;
    }
    expect(
      moving.rate,
      greaterThanOrEqualTo(10),
      reason: 'HYPOTHESIS: moving voice rebuilds the board at least 10 times/s',
    );
  });

  testWidgets('C14 hung native cancel blocks a later queued restart', (
    tester,
  ) async {
    markTestSkipped(
      'NOT_TESTABLE in the widget harness: it reaches the restart through the '
      'same practice toggle as C09. Code-level risk: the mic queue has no timeout.',
    );
    return;
    // ignore: dead_code
    Future<int> restartAfterCancel({required bool hang}) =>
        withVoice(tester, (board) async {
          final listensBefore = board.speech.listenCount;
          final cancelsBefore = board.speech.cancelCalls;
          board.speech.hangNextCancel = hang;

          Future<void> restartThroughPractice() async {
            await board.setPracticeOpen(true);
            await tester.pump(voiceTick);
            await board.setPracticeOpen(false);
            await tester.pump(voiceTick);
          }

          await restartThroughPractice();
          expect(
            board.speech.cancelCalls - cancelsBefore,
            1,
            reason: 'CONTROL: first restart reaches native cancel',
          );
          expect(board.speech.hungCancelCalls, hang ? 1 : 0);
          await restartThroughPractice();
          await board.replay(duration: const Duration(seconds: 5));
          return board.speech.listenCount - listensBefore;
        });

    final healthyListens = await restartAfterCancel(hang: false);
    print(
      'VOICE_CAUSE|C14a|later_listens=$healthyListens'
      '|verdict=${healthyListens > 0 ? 'CONTROL_OK' : 'CONTROL_FAILED'}',
    );
    expect(
      healthyListens,
      greaterThan(0),
      reason: 'CONTROL: restart can listen',
    );

    final hungListens = await restartAfterCancel(hang: true);
    print(
      'VOICE_CAUSE|C14|later_listen_after_hang=${hungListens > 0}'
      '|later_listens=$hungListens|window_s=5'
      '|verdict=${hungListens == 0 ? 'CONFIRMED' : 'REFUTED'}',
    );
    expect(
      hungListens,
      0,
      reason: 'HYPOTHESIS: later listen waits behind cancel',
    );
  });
}

Future<bool> _canAdvanceBoardClocks(WidgetTester tester) async {
  const step = Duration(seconds: 3);
  final wallStart = DateTime.now();
  final stopwatch = Stopwatch()..start();
  await tester.pump(step);
  stopwatch.stop();
  return DateTime.now().difference(wallStart) >= step &&
      stopwatch.elapsed >= step;
}

class _SpeedNotices {
  _SpeedNotices(this.tester);

  final WidgetTester tester;
  final _seen = Set<Widget>.identity();
  int violations = 0;
  int warnings = 0;
  int resets = 0;
  Duration? _firstReset;

  String get firstResetSeconds => _firstReset == null
      ? 'none'
      : (_firstReset!.inMilliseconds / 1000).toStringAsFixed(2);

  void observe(Duration elapsed) {
    final notices = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          (widget.data?.contains('مخالفة سرعة') == true ||
              widget.data?.contains('تحذير تجاوز سرعة') == true ||
              widget.data?.contains('تم إعادتك إلى خط البداية') == true),
    );
    // AppNotice uses the SnackBar's original Text inside its overlay.
    for (final notice in tester.widgetList<Text>(notices)) {
      if (!_seen.add(notice)) continue;
      final text = notice.data!;
      if (text.contains('مخالفة سرعة')) violations++;
      if (text.contains('تحذير تجاوز سرعة')) warnings++;
      if (text.contains('تم إعادتك إلى خط البداية')) {
        resets++;
        _firstReset ??= elapsed;
      }
    }
  }
}

class _Rebuilds {
  int boardRebuilds = 0;
  int elementsInBoardRebuildFrames = 0;
  int lineUpdates = 0;
  int lineUpdatesWithBoardRebuild = 0;

  double get rate => boardRebuilds / 10;
  double get meanElements =>
      elementsInBoardRebuildFrames / math.max(1, boardRebuilds);
}

Future<_Rebuilds> _measureRebuilds(
  BoardVoiceHarness board, {
  required bool moving,
}) async {
  final element = board.tester.element(find.byType(BoardViewerScreen));
  final result = _Rebuilds();
  final previousHook = debugOnRebuildDirtyWidget;
  var boardRebuiltThisFrame = false;
  var rebuiltElementsThisFrame = 0;
  var previousY = board.lineY;

  debugOnRebuildDirtyWidget = (rebuilt, builtOnce) {
    previousHook?.call(rebuilt, builtOnce);
    if (identical(rebuilt, element)) {
      result.boardRebuilds++;
      boardRebuiltThisFrame = true;
      rebuiltElementsThisFrame++;
    } else {
      rebuilt.visitAncestorElements((ancestor) {
        if (!identical(ancestor, element)) return true;
        rebuiltElementsThisFrame++;
        return false;
      });
    }
  };

  try {
    await board.replay(
      duration: const Duration(seconds: 10),
      factor: moving ? 1 : null,
      afterFrame: (_) {
        final y = board.lineY;
        if (y != null && previousY != null && y != previousY) {
          result.lineUpdates++;
          if (boardRebuiltThisFrame) result.lineUpdatesWithBoardRebuild++;
        }
        previousY = y;
        if (boardRebuiltThisFrame) {
          result.elementsInBoardRebuildFrames += rebuiltElementsThisFrame;
        }
        boardRebuiltThisFrame = false;
        rebuiltElementsThisFrame = 0;
      },
    );
  } finally {
    debugOnRebuildDirtyWidget = previousHook;
  }

  return result;
}
