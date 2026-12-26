import 'dart:convert';
import 'dart:io';

import 'package:alsheikh_app/core/services/madinah_page_layout_service.dart';
import 'package:alsheikh_app/core/services/speech_service.dart';
import 'package:alsheikh_app/core/utils/voice_reading_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

/// Text lines of one Madinah page, built the way the reading screen builds them.
List<List<String>> _pageTextLines(int page) {
  final file = File(
    'assets/data/madina_pages/page-${page.toString().padLeft(3, '0')}.json',
  );
  final layout = MadinahPageLayout.fromJson(
    jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
  );
  return [
    for (final line in layout.lines)
      if (line.isText) line.words,
  ];
}

/// Feeds the recognizer's cumulative transcript: at each (time in ms, count)
/// the transcript is the first [count] words of [words].
List<VoiceReadingAdvance?> _feed(
  VoiceReadingTracker tracker,
  List<String> words,
  List<(int, int)> events,
) => [
  for (final (t, count) in events)
    tracker.advance(
      words.take(count).join(' '),
      now: DateTime.fromMillisecondsSinceEpoch(t),
    ),
];

const List<String> _fatihaWords = [
  'بسم', 'الله', 'الرحمن', 'الرحيم', 'الحمد', 'لله', 'رب', 'العالمين', //
  'الرحمن', 'الرحيم', 'مالك', 'يوم', 'الدين', 'اياك', 'نعبد', 'واياك',
  'نستعين', 'اهدنا', 'الصراط', 'المستقيم', 'صراط', 'الذين', 'انعمت',
  'عليهم', 'غير', 'المغضوب', 'عليهم', 'ولا', 'الضالين',
];

/// Owner's Android read of Al-Fatiha: the first result holds four words.
const List<(int, int)> _fatihaEvents = [
  (1796060984305, 4),
  (1796060985518, 5),
  (1796060985700, 6),
  (1796060986617, 7),
  (1796060986983, 8),
  (1796060988358, 9),
  (1796060988878, 10),
  (1796060990112, 11),
  (1796060990409, 12),
  (1796060991057, 13),
  (1796060997366, 14),
  (1796060997809, 15),
  (1796060998327, 16),
  (1796060998908, 17),
  (1796060999977, 18),
  (1796061000448, 19),
  (1796061001080, 20),
  (1796061002338, 21),
  (1796061002604, 22),
  (1796061003526, 23),
  (1796061003695, 24),
  (1796061004922, 25),
  (1796061005682, 26),
  (1796061006097, 27),
  (1796061006572, 28),
  (1796061009950, 29),
];

const List<String> _page2Words = [
  'بسم', 'الله', 'الرحمن', 'الرحيم', 'ذلك', 'الكتاب', 'لا', 'ريب', //
  'فيه', 'هدى', 'للمتقين', 'الذين', 'يؤمنون', 'بالغيب', 'ويقيمون',
  'الصلاه', 'ومما', 'رزقناهم', 'ينفقون', 'والذين', 'يؤمنون', 'بما',
  'انزل', 'اليك', 'وما', 'انزل', 'من', 'قبلك', 'وبالاخره', 'هم',
  'يوقنون', 'اولئك', 'على', 'هدى',
];

/// Owner's Android read of page 2. The first result already holds 25 words,
/// which the matcher used to reject as one jump from the top of the page.
const List<(int, int)> _page2Events = [
  (1796061038994, 25),
  (1796061039369, 25),
  (1796061039447, 26),
  (1796061039764, 26),
  (1796061039888, 26),
  (1796061040005, 27),
  (1796061040463, 28),
  (1796061040848, 28),
  (1796061041047, 28),
  (1796061041240, 28),
  (1796061041541, 28),
  (1796061041863, 29),
  (1796061042024, 29),
  (1796061042081, 29),
  (1796061042183, 30),
  (1796061042247, 30),
  (1796061042925, 31),
  (1796061043532, 31),
  (1796061043725, 31),
  (1796061043859, 31),
  (1796061044249, 31),
  (1796061044425, 32),
  (1796061044491, 32),
  (1796061044811, 32),
  (1796061044891, 33),
  (1796061045129, 33),
  (1796061045451, 34),
];

void main() {
  test('reads Al-Fatiha from the owner log to the last word', () {
    final tracker = VoiceReadingTracker(_pageTextLines(1));
    final advances = _feed(tracker, _fatihaWords, _fatihaEvents);

    expect(advances, everyElement(isNotNull));
    expect(advances.last!.wordIndex, 28);
    expect(advances.last!.isLastWordOnPage, isTrue);
  });

  test('the first Fatiha burst credits only confirmed reading time', () {
    final tracker = VoiceReadingTracker(_pageTextLines(1));
    expect(tracker.confirmedProgress, 0);

    final advance = _feed(tracker, _fatihaWords, [_fatihaEvents.first]).single;
    expect(advance?.wordIndex, 3);
    expect(tracker.confirmedProgress, closeTo(4 / 29, 0.0001));

    // At 19 seconds per page this burst represents 2.62 seconds of reading.
    // The timer had formerly started at the first result with zero elapsed.
    const requiredSeconds = 19;
    const firstResultMs = 2600;
    const allowanceMs = 1500 + 0.05 * requiredSeconds * 1000;
    final expectedMs = requiredSeconds * 1000 * tracker.confirmedProgress;
    final elapsedMs = tracker.initialRecognitionElapsedMs(
      elapsedMs: firstResultMs,
      requiredSeconds: requiredSeconds,
    );
    expect(expectedMs, greaterThan(allowanceMs));
    expect(expectedMs - elapsedMs, lessThan(allowanceMs));
    expect(elapsedMs, firstResultMs);
    expect(
      tracker.initialRecognitionElapsedMs(
        elapsedMs: 60000,
        requiredSeconds: requiredSeconds,
      ),
      expectedMs.round(),
    );
  });

  test('reads page 2 from the owner log through the first five verses', () {
    final tracker = VoiceReadingTracker(_pageTextLines(2));
    // The first words before the logged part, one per recognizer update.
    final earlier = [
      for (var count = 1; count <= 24; count++)
        (1796061038994 - (25 - count) * 200, count),
    ];
    _feed(tracker, _page2Words, [...earlier, ..._page2Events]);

    // Word 30 is هدى at the end of verse 5, the last word the log reached.
    expect(tracker.cursor, 30);
    expect(tracker.isComplete, isFalse);
  });

  test('page 2 keeps advancing through a recognizer segment restart', () {
    final tracker = VoiceReadingTracker(_pageTextLines(2));
    final speech = SpeechService();
    final firstResultMs = _page2Events.first.$1;
    _feed(tracker, _page2Words, [_page2Events.first]);
    expect(tracker.cursor, 21);

    final prefix = _page2Words.take(25).join(' ');
    final nextSegment = _page2Words.skip(24).take(3).join(' ');
    final accumulated = speech.mergeSpeechStrings(prefix, nextSegment);
    expect(accumulated, _page2Words.take(27).join(' '));
    tracker.advance(
      accumulated,
      now: DateTime.fromMillisecondsSinceEpoch(firstResultMs + 1500),
    );
    expect(tracker.cursor, greaterThan(21));
  });

  test('a long first result on page 2 is accepted, not rejected as a jump', () {
    final tracker = VoiceReadingTracker(_pageTextLines(2));
    final advance = _feed(tracker, _page2Words, _page2Events.take(1).toList())
        .single;

    expect(advance, isNotNull);
    expect(advance!.wordIndex, 21);
  });

  test('page 2 read from a fresh start keeps advancing after the first result',
      () {
    final tracker = VoiceReadingTracker(_pageTextLines(2))
      ..reset(now: DateTime.fromMillisecondsSinceEpoch(1796061032494));
    final advances = _feed(tracker, _page2Words, _page2Events);

    expect(
      advances.whereType<VoiceReadingAdvance>().length,
      greaterThanOrEqualTo(10),
    );
    expect(tracker.cursor, 30);
  });
}
