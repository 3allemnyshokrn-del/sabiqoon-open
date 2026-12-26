import 'dart:convert';
import 'dart:io';

import 'package:alsheikh_app/core/utils/voice_reading_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

/// Three short text lines, as a page would hold them.
const List<List<String>> _page = [
  ['بسم', 'الله', 'الرحمن', 'الرحيم'],
  ['الحمد', 'لله', 'رب', 'العالمين'],
  ['الرحمن', 'الرحيم'],
];

/// Seven ayat of Al-Fatiha, with the basmala as the first line.
const List<List<String>> _fatihaLines = [
  ['بسم', 'الله', 'الرحمن', 'الرحيم'],
  ['الحمد', 'لله', 'رب', 'العالمين'],
  ['الرحمن', 'الرحيم'],
  ['مالك', 'يوم', 'الدين'],
  ['إياك', 'نعبد', 'وإياك', 'نستعين'],
  ['اهدنا', 'الصراط', 'المستقيم'],
  [
    'صراط',
    'الذين',
    'أنعمت',
    'عليهم',
    'غير',
    'المغضوب',
    'عليهم',
    'ولا',
    'الضالين',
  ],
];

/// A distinct, distinctive Arabic word for each [n] below 72. Any two ids
/// differ in at least two letters, so the one-letter tolerance never merges
/// them. The third letter is a parity check on the first two.
String _arabicId(int n) {
  const letters = 'ابتثجحخدذرزسشصضطظعغ';
  final a = n ~/ 8;
  final b = n % 8;
  final c = (a + b) % 8;
  return 'ك${letters[a]}${letters[b]}${letters[c]}ة';
}

List<List<String>> _numberedLines({required int lines, required int perLine}) =>
    [
      for (var line = 0; line < lines; line++)
        [
          for (var word = 0; word < perLine; word++)
            _arabicId(line * perLine + word),
        ],
    ];

void main() {
  group('normalization', () {
    test('removes diacritics, Uthmani signs and letter variants', () {
      // The dagger alif of the Uthmani script becomes an alif, as in the
      // app's QuranMatcher. One letter of difference is then absorbed by the
      // fuzzy rule (checked below), so the spelling is not a blocker.
      expect(VoiceReadingTracker.normalizeWord('ٱلرَّحْمَٰنِ'), 'الرحمان');
      expect(VoiceReadingTracker.wordsMatch('الرحمن', 'الرحمان'), isTrue);
      expect(VoiceReadingTracker.normalizeWord('الصَّلَوٰةَ'), 'الصلاه');
      expect(VoiceReadingTracker.normalizeWord('إِبْرَاهِيمَ'), 'ابراهيم');
      expect(VoiceReadingTracker.normalizeWord('ٱلْقَيُّومُ ٢'), 'القيوم');
    });

    test('tokenize keeps Arabic words only', () {
      expect(
        VoiceReadingTracker.tokenize('قُلْ، هُوَ 1 ٱللَّهُ.'),
        ['قل', 'هو', 'الله'],
      );
      expect(VoiceReadingTracker.tokenize(''), isEmpty);
      expect(VoiceReadingTracker.tokenize('123 ...'), isEmpty);
    });

    test('accepts the لله / الله spelling and one-letter slips in long words', () {
      expect(VoiceReadingTracker.wordsMatch('لله', 'الله'), isTrue);
      expect(VoiceReadingTracker.wordsMatch('العالمن', 'العالمين'), isTrue);
      expect(VoiceReadingTracker.wordsMatch('الصلوه', 'الصلاه'), isTrue);
      // Short words must be exact, so common words do not match loosely.
      expect(VoiceReadingTracker.wordsMatch('من', 'من'), isTrue);
      expect(VoiceReadingTracker.wordsMatch('مين', 'من'), isFalse);
      expect(VoiceReadingTracker.wordsMatch('الرحمن', 'الرحيم'), isFalse);
      // Uthmani dagger alifs: ذَٰلِكَ and عَلَىٰ still match the standard words.
      expect(VoiceReadingTracker.wordsMatch('ذلك', 'ذالك'), isTrue);
      expect(
        VoiceReadingTracker.wordsMatch(
          VoiceReadingTracker.normalizeWord('على'),
          VoiceReadingTracker.normalizeWord('عَلَىٰ'),
        ),
        isTrue,
      );
      expect(VoiceReadingTracker.wordsMatch('قل', 'قال'), isFalse);
    });
  });

  group('forward movement', () {
    test('wordsHeard rises only with new words', () {
      final tracker = VoiceReadingTracker(_numberedLines(lines: 3, perLine: 6));
      final now = DateTime.utc(2026, 1, 1);
      final firstThree =
          '${_arabicId(0)} ${_arabicId(1)} ${_arabicId(2)}';

      tracker.advance(firstThree, now: now);
      expect(tracker.wordsHeard, 3);

      tracker.advance(firstThree, now: now.add(const Duration(seconds: 1)));
      expect(tracker.wordsHeard, 3);

      tracker.advance(
        '$firstThree ${_arabicId(3)}',
        now: now.add(const Duration(seconds: 2)),
      );
      expect(tracker.wordsHeard, 4);
    });

    test('moves the cursor through a sentence in order', () {
      final tracker = VoiceReadingTracker(_page);
      final now = DateTime.utc(2026, 1, 1);
      final first = tracker.advance('بسم الله الرحمن', now: now);
      expect(first, isNotNull);
      expect(tracker.cursor, 2); // "الرحمن" of line 0
      expect(first!.lineIndex, 0);
      expect(first.fractionInLine, closeTo(3 / 4, 1e-9));

      final second = tracker.advance(
        'بسم الله الرحمن الرحيم الحمد لله',
        now: now.add(const Duration(seconds: 1)),
      );
      expect(second, isNotNull);
      expect(second!.lineIndex, 1);
      expect(second.fractionInLine, closeTo(2 / 4, 1e-9));
      expect(tracker.cursor, 5); // "لله"
    });

    test('never moves backwards', () {
      final tracker = VoiceReadingTracker(_page);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('بسم الله الرحمن الرحيم', now: now);
      tracker.advance(
        'بسم الله الرحمن الرحيم الحمد لله',
        now: now.add(const Duration(seconds: 1)),
      );
      final cursorAfter = tracker.cursor;
      expect(
        tracker.advance(
          'بسم الله الرحمن الرحيم الحمد',
          now: now.add(const Duration(seconds: 2)),
        ),
        isNull,
      );
      expect(tracker.cursor, cursorAfter);
    });

    test('an unchanged transcript does not advance twice', () {
      final tracker = VoiceReadingTracker(_page);
      final now = DateTime.utc(2026, 1, 1);
      expect(tracker.advance('بسم الله الرحمن', now: now), isNotNull);
      final cursorAfterFirst = tracker.cursor;
      expect(
        tracker.advance(
          'بسم الله الرحمن',
          now: now.add(const Duration(seconds: 1)),
        ),
        isNull,
      );
      expect(tracker.cursor, cursorAfterFirst);
    });

    test('counts the revised suffix after the longest common prefix', () {
      final tracker = VoiceReadingTracker(_page);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('بسم الله الرحمن الرحيم الحمد لله', now: now);
      final advance = tracker.advance(
        'بسم الله الرحمن الرحيم الحمد العالمين',
        now: now.add(const Duration(seconds: 1)),
      );
      expect(advance, isNotNull);
      expect(advance!.wordIndex, 7);
    });

    test('a single common short word is not enough to move', () {
      final tracker = VoiceReadingTracker([
        ['من', 'الله', 'كلمة'],
      ]);
      expect(tracker.advance('من'), isNull);
      expect(tracker.cursor, -1);
    });

    test('a single distinctive word moves the cursor when it is unambiguous', () {
      final tracker = VoiceReadingTracker(_page);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('بسم الله الرحمن الرحيم الحمد لله', now: now);
      final advance = tracker.advance(
        'بسم الله الرحمن الرحيم الحمد لله العالمين',
        now: now.add(const Duration(seconds: 1)),
      );
      expect(advance, isNotNull);
      expect(advance!.lineIndex, 1);
      expect(advance.matchedWords, 1);
    });

    test('repeated words pick the nearest forward occurrence', () {
      final tracker = VoiceReadingTracker(_page);
      final now = DateTime.utc(2026, 1, 1);
      // "الرحمن الرحيم" appears in lines 0 and 2; the reader is at line 0.
      tracker.advance('بسم الله', now: now);
      final advance = tracker.advance(
        'بسم الله الرحمن الرحيم',
        now: now.add(const Duration(seconds: 1)),
      );
      expect(advance, isNotNull);
      expect(advance!.lineIndex, 0);
      expect(advance.wordIndex, 3);
    });

    test('tolerates a recognizer slip inside a longer phrase', () {
      final tracker = VoiceReadingTracker(_page);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('بسم الله الرحمن الرحيم', now: now);
      // "العالمين" heard as "العالمن": one letter short.
      final advance = tracker.advance(
        'بسم الله الرحمن الرحيم الحمد لله رب العالمن',
        now: now.add(const Duration(seconds: 1)),
      );
      expect(advance, isNotNull);
      expect(advance!.lineIndex, 1);
      expect(advance.wordIndex, 7); // "العالمين"
    });

    test('reports the last word of the page and then stops', () {
      final tracker = VoiceReadingTracker(_page);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('بسم الله الرحمن الرحيم', now: now);
      tracker.advance(
        'بسم الله الرحمن الرحيم الحمد لله رب العالمين',
        now: now.add(const Duration(seconds: 1)),
      );
      final last = tracker.advance(
        'بسم الله الرحمن الرحيم الحمد لله رب العالمين الرحمن الرحيم',
        now: now.add(const Duration(seconds: 2)),
      );
      expect(last, isNotNull);
      expect(last!.isLastWordOnPage, isTrue);
      expect(tracker.isComplete, isTrue);
      expect(tracker.advance('الرحمن الرحيم'), isNull);
    });

    test('empty and digit-only transcripts do nothing', () {
      final tracker = VoiceReadingTracker(_page);
      expect(tracker.advance(''), isNull);
      expect(tracker.advance('١٢٣'), isNull);
      expect(tracker.cursor, -1);
    });
  });

  group('re-anchoring', () {
    test(
      'a far five-word run waits when an in-window match was rejected for time',
      () {
        final words = [for (var n = 0; n < 72; n++) _arabicId(n)];
        for (var offset = 0; offset < 3; offset++) {
          words[52 + offset] = _arabicId(14 + offset);
        }
        final lines = [
          for (var start = 0; start < words.length; start += 6)
            words.sublist(start, start + 6),
        ];
        final tracker = VoiceReadingTracker(lines);
        final t0 = DateTime.utc(2026, 1, 1);

        final first = tracker.advance(
          '${_arabicId(0)} ${_arabicId(1)} ${_arabicId(2)}',
          now: t0,
        );
        expect(first, isNotNull);
        expect(tracker.cursor, 2);

        final second = tracker.advance(
          [0, 1, 2, 50, 51, 14, 15, 16].map(_arabicId).join(' '),
          now: t0.add(const Duration(milliseconds: 500)),
        );
        expect(second, isNull);
        expect(tracker.cursor, 2);
      },
    );

    test('confirms a unique four-word run beyond the forward window', () {
      final lines = _numberedLines(lines: 12, perLine: 6);
      final tracker = VoiceReadingTracker(lines);
      // Line 9 is 54 words in; the first window only covers 30 words.
      final now = DateTime.utc(2026, 1, 1);
      final phrase =
          '${_arabicId(54)} ${_arabicId(55)} ${_arabicId(56)} ${_arabicId(57)}';
      expect(tracker.advance(phrase, now: now), isNull);
      final advance = tracker.advance(
        '$phrase ${_arabicId(58)}',
        now: now.add(const Duration(seconds: 15)),
      );
      expect(advance, isNotNull);
      expect(advance!.lineIndex, 9);
      expect(advance.matchedWords, 4);
    });

    test('a unique five-word phrase beyond the window moves the line at once', () {
      final lines = _numberedLines(lines: 12, perLine: 6);
      final tracker = VoiceReadingTracker(lines);
      final now = DateTime.utc(2026, 1, 1);
      final phrase = [for (var word = 54; word <= 58; word++) _arabicId(word)].join(' ');
      final advance = tracker.advance(phrase, now: now);
      expect(advance, isNotNull);
      expect(advance!.wordIndex, 58);
      expect(advance.isJump, isTrue);
    });

    test('a short repeated ending does not beat a unique phrase beyond the window', () {
      // "وانتم تنظرون" ends word 27 and word 93. Words 89-93 are unique to 93.
      final words = [
        for (var word = 0; word < 26; word++) _arabicId(word),
        'وانتم',
        'تنظرون',
        for (var word = 28; word < 89; word++) _arabicId(word),
        'جهره',
        'فاخذتكم',
        'الصاعقه',
        'وانتم',
        'تنظرون',
      ];
      final lines = [
        for (var start = 0; start < words.length; start += 6)
          words.sublist(start, start + 6 > words.length ? words.length : start + 6),
      ];
      final tracker = VoiceReadingTracker(lines);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance(words.sublist(0, 19).join(' '), now: now);
      expect(tracker.cursor, 18);
      final advance = tracker.advance(
        words.sublist(89, 94).join(' '),
        now: now.add(const Duration(seconds: 3)),
      );
      expect(advance, isNotNull);
      expect(advance!.wordIndex, 93);
      expect(advance.isJump, isTrue);
    });

    test('a reader who said every word catches up without a jump warning', () {
      final lines = _numberedLines(lines: 12, perLine: 6);
      final tracker = VoiceReadingTracker(lines);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance(
        [for (var word = 0; word <= 3; word++) _arabicId(word)].join(' '),
        now: now,
      );
      final advance = tracker.advance(
        [for (var word = 0; word <= 40; word++) _arabicId(word)].join(' '),
        now: now.add(const Duration(seconds: 2)),
      );
      expect(advance, isNotNull);
      expect(advance!.wordIndex, 40);
      expect(advance.isJump, isFalse);
    });

    test('reading word by word never flags a jump', () {
      final lines = _numberedLines(lines: 5, perLine: 6);
      final tracker = VoiceReadingTracker(lines);
      final now = DateTime.utc(2026, 1, 1);
      for (var word = 0; word < 30; word++) {
        final advance = tracker.advance(
          [for (var n = 0; n <= word; n++) _arabicId(n)].join(' '),
          now: now.add(Duration(milliseconds: 500 * word)),
        );
        if (advance != null) expect(advance.isJump, isFalse);
      }
      expect(tracker.cursor, 29);
    });

    test('a skip of one line is not flagged as a jump', () {
      final tracker = VoiceReadingTracker(_numberedLines(lines: 6, perLine: 6));
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance(
        '${_arabicId(0)} ${_arabicId(1)} ${_arabicId(2)}',
        now: now,
      );
      final advance = tracker.advance(
        [for (final n in [0, 1, 2, 9, 10, 11, 12, 13]) _arabicId(n)].join(' '),
        now: now.add(const Duration(seconds: 3)),
      );
      expect(advance, isNotNull);
      expect(advance!.wordIndex, 13);
      expect(advance.isJump, isFalse);
    });

    test('a skip of about two lines is flagged as a jump', () {
      final tracker = VoiceReadingTracker(_numberedLines(lines: 6, perLine: 6));
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance(
        '${_arabicId(0)} ${_arabicId(1)} ${_arabicId(2)}',
        now: now,
      );
      final advance = tracker.advance(
        [for (final n in [0, 1, 2, 19, 20, 21, 22, 23]) _arabicId(n)].join(' '),
        now: now.add(const Duration(seconds: 6)),
      );
      expect(advance, isNotNull);
      expect(advance!.wordIndex, 23);
      expect(advance.isJump, isTrue);
    });

    test('syncToLine moves the cursor before that line', () {
      final tracker = VoiceReadingTracker(_page);
      final now = DateTime.utc(2026, 1, 1);
      tracker.syncToLine(1);
      expect(tracker.cursor, 3); // last word of line 0
      final advance = tracker.advance('الحمد لله رب', now: now);
      expect(advance, isNotNull);
      expect(advance!.lineIndex, 1);
    });

    test('reset starts again from the top of the page', () {
      final tracker = VoiceReadingTracker(_page);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('بسم الله الرحمن', now: now);
      tracker.reset(now: now.add(const Duration(seconds: 1)));
      expect(tracker.cursor, -1);
      expect(
        tracker.advance(
          'بسم الله الرحمن الرحيم الحمد لله',
          now: now.add(const Duration(seconds: 2)),
        ),
        isNotNull,
      );
    });
  });

  group('recognition timing and recovery', () {
    test('reads all seven Al-Fatiha lines accurately', () {
      final tracker = VoiceReadingTracker(_fatihaLines);
      final now = DateTime.utc(2026, 1, 1);
      var transcript = '';
      for (var lineIndex = 0; lineIndex < _fatihaLines.length; lineIndex++) {
        final line = _fatihaLines[lineIndex].join(' ');
        transcript = transcript.isEmpty ? line : '$transcript $line';
        expect(
          tracker.advance(
            transcript,
            now: now.add(Duration(seconds: lineIndex)),
          ),
          isNotNull,
        );
      }
      expect(tracker.cursor, tracker.wordCount - 1);
    });

    test('matches الرحمن الرحيم first in the basmala, then in ayah three', () {
      final tracker = VoiceReadingTracker(_fatihaLines);
      final words = _fatihaLines.expand((line) => line).toList();
      final firstPhraseEnd = words.indexOf('الرحيم');
      final thirdAyahPhraseStart = words.indexOf('الرحمن', firstPhraseEnd + 1);
      final now = DateTime.utc(2026, 1, 1);

      final first = tracker.advance('بسم الله الرحمن الرحيم', now: now);
      expect(first!.wordIndex, firstPhraseEnd);
      final second = tracker.advance(
        'بسم الله الرحمن الرحيم الحمد لله رب العالمين الرحمن الرحيم',
        now: now.add(const Duration(seconds: 1)),
      );
      expect(second, isNotNull);
      expect(second!.wordIndex, thirdAyahPhraseStart + 1);
    });

    test('continues after one wrong word in the middle', () {
      final tracker = VoiceReadingTracker(_fatihaLines);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('بسم الله الرحمن الرحيم', now: now);
      tracker.advance(
        'بسم الله الرحمن الرحيم الحمد لله رب',
        now: now.add(const Duration(seconds: 1)),
      );
      final advance = tracker.advance(
        'بسم الله الرحمن الرحيم الحمد لله رب خطأ العالمين الرحمن الرحيم',
        now: now.add(const Duration(seconds: 2)),
      );
      expect(advance, isNotNull);
      expect(advance!.wordIndex, 9);
    });

    test('accepts one skipped word at distance two', () {
      final tracker = VoiceReadingTracker(_fatihaLines);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('بسم الله الرحمن', now: now);
      final advance = tracker.advance(
        'بسم الله الرحمن الحمد',
        now: now.add(const Duration(seconds: 1)),
      );
      expect(advance, isNotNull);
      expect(
        advance!.wordIndex,
        _fatihaLines.expand((line) => line).toList().indexOf('الحمد'),
      );
    });

    test('rejects a short phrase jumped two lines ahead', () {
      final tracker = VoiceReadingTracker(_numberedLines(lines: 5, perLine: 6));
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('${_arabicId(0)} ${_arabicId(1)} ${_arabicId(2)}', now: now);
      final cursorBeforeJump = tracker.cursor;
      final advance = tracker.advance(
        '${_arabicId(0)} ${_arabicId(1)} ${_arabicId(2)} ${_arabicId(12)} ${_arabicId(13)}',
        now: now.add(const Duration(seconds: 3)),
      );
      expect(advance, isNull);
      expect(tracker.cursor, cursorBeforeJump);
    });

    test('allows a fast burst after a three-second delay', () {
      final tracker = VoiceReadingTracker(_numberedLines(lines: 5, perLine: 6));
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('${_arabicId(0)} ${_arabicId(1)} ${_arabicId(2)}', now: now);
      final burst = [for (var word = 3; word <= 12; word++) _arabicId(word)];
      final advance = tracker.advance(
        '${_arabicId(0)} ${_arabicId(1)} ${_arabicId(2)} ${burst.join(' ')}',
        now: now.add(const Duration(seconds: 3)),
      );
      expect(advance, isNotNull);
      expect(advance!.wordIndex, 12);
    });

    test('a long first result counts its spoken words, not a jump', () {
      final tracker = VoiceReadingTracker(_numberedLines(lines: 5, perLine: 6));
      final now = DateTime.utc(2026, 1, 1);
      final words = [for (var word = 0; word < 20; word++) _arabicId(word)];
      final advance = tracker.advance(words.join(' '), now: now);
      expect(advance, isNotNull);
      expect(advance!.wordIndex, 19);
    });

    test('recovers backward internally after five quiet seconds', () {
      final tracker = VoiceReadingTracker(_numberedLines(lines: 5, perLine: 6));
      tracker.syncToWord(20);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance(
        '${_arabicId(0)} ${_arabicId(1)} ${_arabicId(2)} ${_arabicId(3)} ${_arabicId(4)}',
        now: now,
      );
      final recovery = tracker.advance(
        '${_arabicId(0)} ${_arabicId(1)} ${_arabicId(2)} ${_arabicId(3)} ${_arabicId(4)} ${_arabicId(5)} ${_arabicId(6)} ${_arabicId(7)} ${_arabicId(8)} ${_arabicId(9)}',
        now: now.add(const Duration(seconds: 5)),
      );
      expect(recovery, isNull);
      expect(tracker.cursor, 9);
    });

    test('reset ignores old tokens and a rewrite of the old partial text', () {
      final tracker = VoiceReadingTracker(_fatihaLines);
      final now = DateTime.utc(2026, 1, 1);
      tracker.advance('بسم الله الرحمن', now: now);
      tracker.reset(now: now.add(const Duration(seconds: 1)));

      expect(
        tracker.advance(
          'بسم الله الرحيم',
          now: now.add(const Duration(seconds: 2)),
        ),
        isNull,
      );
      expect(tracker.cursor, -1);

      final advance = tracker.advance(
        'بسم الله الرحيم الحمد لله',
        now: now.add(const Duration(seconds: 3)),
      );
      expect(advance, isNotNull);
      expect(advance!.wordIndex, 5);
    });

    test('syncToWord places and clamps the cursor', () {
      final tracker = VoiceReadingTracker(_fatihaLines);
      tracker.syncToWord(3);
      expect(tracker.cursor, 3);
      tracker.syncToWord(-10);
      expect(tracker.cursor, -1);
      tracker.syncToWord(tracker.wordCount + 10);
      expect(tracker.cursor, tracker.wordCount - 1);
    });
  });

  group('line geometry', () {
    test('positionAt eases between matched words within a line', () {
      final tracker = VoiceReadingTracker(_page);
      final end = tracker.positionAt(0);
      expect(end.lineIndex, 0);
      expect(end.fractionInLine, closeTo(1 / 4, 1e-9));
      final halfway = tracker.positionAt(1.5);
      expect(halfway.lineIndex, 0);
      expect(halfway.fractionInLine, closeTo(0.625, 1e-9));
    });

    test('spreads lines evenly across the text block', () {
      expect(
        VoiceLineGeometry.yPercent(
          topPercent: 8,
          heightPercent: 76,
          lineCount: 15,
          lineIndex: 0,
          fractionInLine: 1,
        ),
        closeTo(8 + 76 / 15, 1e-9),
      );
      expect(
        VoiceLineGeometry.yPercent(
          topPercent: 8,
          heightPercent: 76,
          lineCount: 15,
          lineIndex: 14,
          fractionInLine: 1,
        ),
        closeTo(84, 1e-9),
      );
    });

    test('clamps the fraction inside the line', () {
      expect(
        VoiceLineGeometry.yPercent(
          topPercent: 10,
          heightPercent: 50,
          lineCount: 10,
          lineIndex: 0,
          fractionInLine: 2,
        ),
        closeTo(15, 1e-9),
      );
    });
  });

  group('late speech from an earlier read of the page', () {
    // Distinct words, so that no phrase repeats on the page.
    const letters = 'بتثجحخدذرزسشصضطظعغفقكلمنه';
    final words = [
      for (var i = 0; i < 60; i++)
        '${letters[i % 25]}${letters[(i * 7 + i ~/ 25 * 5) % 25]}'
            '${letters[(i * 3 + i ~/ 25) % 25]}${letters[(i * 11 + i ~/ 25 * 9) % 25]}',
    ];
    final lines = [
      for (var i = 0; i < 60; i += 10) words.sublist(i, i + 10),
    ];
    final start = DateTime(2026, 12, 18, 12);
    VoiceReadingTracker newTracker({bool followsEarlierRead = true}) =>
        VoiceReadingTracker(lines, followsEarlierRead: followsEarlierRead)
          ..reset(now: start);
    DateTime after(int milliseconds) =>
        start.add(Duration(milliseconds: milliseconds));

    test('does not move the line and is reported', () {
      final tracker = newTracker();
      expect(tracker.advance(words.join(' '), now: after(300)), isNull);
      expect(tracker.cursor, -1);
      expect(tracker.heardLeftoverSpeech, isTrue);
      tracker.reset(now: after(800));
      expect(tracker.heardLeftoverSpeech, isFalse);
    });

    test('is ignored after the opening words of the new read', () {
      final tracker = newTracker();
      expect(
        tracker.advance(words.take(3).join(' '), now: after(1000))?.wordIndex,
        2,
      );
      expect(tracker.advance(words.join(' '), now: after(1400)), isNull);
      expect(tracker.cursor, 2);
      expect(tracker.heardLeftoverSpeech, isTrue);
    });

    test('does not block a fast but possible first result', () {
      final tracker = newTracker();
      final advance = tracker.advance(
        words.take(15).join(' '),
        now: after(2000),
      );
      expect(advance?.wordIndex, 14);
      expect(tracker.heardLeftoverSpeech, isFalse);
    });

    test('is not assumed after the window or on a first read', () {
      final phrase = words.sublist(40, 46).join(' ');
      expect(newTracker().advance(phrase, now: after(5000))?.wordIndex, 45);
      expect(
        newTracker(
          followsEarlierRead: false,
        ).advance(phrase, now: after(300))?.wordIndex,
        45,
      );
    });
  });

  group('real Madinah page', () {
    test('follows the first line of page 182 from its layout data', () async {
      final decoded =
          jsonDecode(
                await File(
                  'assets/data/madina_pages/page-182.json',
                ).readAsString(),
              )
              as Map<String, dynamic>;
      final textLines = [
        for (final rawLine in decoded['lines'] as List<dynamic>)
          if ((rawLine as Map<String, dynamic>)['type'] == 'text')
            [
              for (final word in (rawLine['words'] as List<dynamic>))
                word.toString(),
            ],
      ];
      final tracker = VoiceReadingTracker(textLines);
      final advance = tracker.advance('واعلموا أنما غنمتم من شيء');
      expect(advance, isNotNull);
      expect(advance!.lineIndex, 0);
      expect(advance.isLastWordOnPage, isFalse);
    });
  });
}
