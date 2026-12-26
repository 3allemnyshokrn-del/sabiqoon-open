import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'board_voice_harness.dart';

/// The board reads the wall clock, so these tests let real time pass.
Future<void> _realTime(WidgetTester tester, int milliseconds) async {
  final duration = Duration(milliseconds: milliseconds);
  await tester.runAsync(() => Future<void>.delayed(duration));
  await tester.pump(duration);
}

int? _remaining(WidgetTester tester) {
  for (final text in tester.widgetList<Text>(find.textContaining('تبقى'))) {
    final match = RegExp(r'^تبقى (\d+) ثانية$').firstMatch(text.data ?? '');
    if (match != null) return int.parse(match.group(1)!);
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> words;
  setUpAll(() async => words = await BoardVoiceHarness.loadFixture());

  Future<void> readWords(BoardVoiceHarness board, int from, int to) async {
    for (var count = from; count <= to; count++) {
      await board.speech.emitPartial(words.take(count).join(' '));
      await _realTime(board.tester, 350);
    }
  }

  testWidgets('a touch during voice tracking keeps the countdown', (
    tester,
  ) async {
    final board = BoardVoiceHarness(tester, words);
    try {
      await board.mount();
      await board.enableVoice();
      await readWords(board, 1, 14);
      final before = _remaining(tester);
      expect(before, isNotNull);
      expect(before, lessThanOrEqualTo(board.requiredSeconds - 4));
      final lineBefore = board.lineY!;

      final touch = await tester.startGesture(board.trackingStart);
      await tester.pump();
      await touch.up();
      await tester.pump();
      await readWords(board, 15, 18);

      expect(_remaining(tester), lessThan(before!));
      expect(board.lineY, greaterThan(lineBefore));
    } finally {
      await board.unmount();
    }
  });

  testWidgets('a resting finger does not collect silent time', (tester) async {
    final board = BoardVoiceHarness(tester, words);
    try {
      await board.mount();
      await board.enableVoice();
      await readWords(board, 1, 6);

      final touch = await tester.startGesture(board.trackingStart);
      for (var i = 0; i < 70; i++) {
        await _realTime(tester, 66);
      }
      final paused = _remaining(tester)!;
      for (var i = 0; i < 30; i++) {
        await _realTime(tester, 66);
      }
      expect(_remaining(tester), paused);

      // Moving the line by hand counts as reading, as it always did.
      for (var i = 0; i < 25; i++) {
        await touch.moveBy(const Offset(0, 4));
        await _realTime(tester, 100);
      }
      final moved = _remaining(tester)!;
      expect(moved, inInclusiveRange(paused - 4, paused - 1));
      await touch.up();
      await readWords(board, 7, 10);
      expect(_remaining(tester), inInclusiveRange(moved - 3, moved));
    } finally {
      await board.unmount();
    }
  });

  // Reads a whole page at its real pace, so the approval path itself runs.
  for (final repeatedWords in [0, 3]) {
    testWidgets(
      'late speech after an approval is ignored '
      '($repeatedWords words already repeated)',
      (tester) async {
        final board = BoardVoiceHarness(tester, words);
        void expectNoRejection() =>
            expect(find.textContaining('أنهيت الصفحة'), findsNothing);
        try {
          await board.mount();
          await board.enableVoice();
          final readMs = (board.requiredSeconds + 1) * 1000;
          final clock = Stopwatch()..start();
          while (clock.elapsedMilliseconds < readMs) {
            final count =
                words.length * 0.97 * clock.elapsedMilliseconds ~/ readMs;
            if (count > 0) {
              await board.speech.emitPartial(words.take(count).join(' '));
            }
            await _realTime(tester, 200);
          }
          await board.speech.emitPartial(words.join(' '));
          for (var i = 0; i < 60 && board.speech.listenCount < 2; i++) {
            await _realTime(tester, 66);
          }
          expect(board.speech.stopCalls, 1, reason: 'CONTROL: page approved');
          expect(board.speech.listenCount, 2, reason: 'CONTROL: next read');
          expectNoRejection();

          for (var count = 1; count <= repeatedWords; count++) {
            await board.speech.emitPartial(words.take(count).join(' '));
            await _realTime(tester, 200);
          }
          await board.speech.emitFinal(words.join(' '));
          for (var i = 0; i < 15; i++) {
            await _realTime(tester, 66);
            expectNoRejection();
          }
          expect(board.lineY, isNull, reason: 'old speech draws no line');
          expect(board.speech.listenCount, 3, reason: 'a clean session opens');

          // The reader's own words still start the read from the top.
          await readWords(board, 1, 6);
          expect(board.lineY, isNotNull);
          expect(_remaining(tester), greaterThan(board.requiredSeconds - 6));
        } finally {
          await board.unmount();
        }
      },
    );
  }
}
