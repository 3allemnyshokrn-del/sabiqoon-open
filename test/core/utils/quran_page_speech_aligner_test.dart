import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'package:alsheikh_app/core/utils/quran_page_speech_aligner.dart';
import 'package:alsheikh_app/core/utils/quran_matcher.dart';

void main() {
  late List<List<String>> page182;

  setUpAll(() async {
    final decoded =
        jsonDecode(
              await File(
                'assets/data/madina_pages/page-182.json',
              ).readAsString(),
            )
            as Map<String, dynamic>;
    page182 = [
      for (final rawLine in decoded['lines'] as List<dynamic>)
        _wordsForLine(rawLine as Map<String, dynamic>),
    ];
  });

  test(
    'the recited first line of page 182 only fills its own word positions',
    () {
      const firstLineSpeech = 'واعلموا أنما غنمتم من شيء فأن لله خمسه وللرسول';

      final aligned = QuranPageSpeechAligner.align(
        pageLines: page182,
        recognizedText: firstLineSpeech,
      );

      expect(_matchedWords(aligned, 0), page182.first);
      expect(
        aligned
            .skip(1)
            .expand((line) => line)
            .whereType<QuranPageSpeechMatch>(),
        isEmpty,
      );
    },
  );

  test('page words hallucinated after the first line cannot jump ahead', () {
    const firstLineSpeech = 'واعلموا أنما غنمتم من شيء فأن لله خمسه وللرسول';
    const extraRecognizedWords = 'كنتم أنتم من الله من الله';

    final aligned = QuranPageSpeechAligner.align(
      pageLines: page182,
      recognizedText: '$firstLineSpeech $extraRecognizedWords',
    );

    expect(_matchedWords(aligned, 0), page182.first);
    expect(
      aligned.skip(1).expand((line) => line).whereType<QuranPageSpeechMatch>(),
      isEmpty,
    );
  });

  test(
    'repeated first-line words cannot reappear at distant page positions',
    () {
      const firstLineSpeech = 'واعلموا أنما غنمتم من شيء فأن لله خمسه وللرسول';
      const repeatedRecognition = 'غنمتم أنما من الله الله';

      final aligned = QuranPageSpeechAligner.align(
        pageLines: page182,
        recognizedText: '$firstLineSpeech $repeatedRecognition',
      );

      expect(_matchedWords(aligned, 0), page182.first);
      expect(
        aligned
            .skip(1)
            .expand((line) => line)
            .whereType<QuranPageSpeechMatch>(),
        isEmpty,
      );
    },
  );

  test('a 60 percent confusion does not match a Quran word', () {
    final aligned = QuranPageSpeechAligner.align(
      pageLines: const [
        <String>['بسم', 'غنمتم', 'من'],
      ],
      recognizedText: 'بسم كنتم',
    );

    expect(_matchedWords(aligned, 0), <String>['بسم']);
  });

  test(
    'a later exact word can recover after an unmatched recognition token',
    () {
      final aligned = QuranPageSpeechAligner.align(
        pageLines: const [
          <String>['بسم', 'غنمتم', 'من'],
        ],
        recognizedText: 'بسم كنتم غنمتم من',
      );

      expect(_matchedWords(aligned, 0), <String>['بسم', 'غنمتم', 'من']);
    },
  );

  test(
    'repeated exact words are assigned to their next occurrence in order',
    () {
      final aligned = QuranPageSpeechAligner.align(
        pageLines: const [
          <String>['الله', 'من', 'الله', 'من'],
        ],
        recognizedText: 'الله من الله',
      );

      expect(_matchedWords(aligned, 0), <String>['الله', 'من', 'الله']);
    },
  );

  test(
    'a unique close recognition can recover without a distant page search',
    () {
      final aligned = QuranPageSpeechAligner.align(
        pageLines: const [
          <String>['بسم', 'وللرسول'],
        ],
        recognizedText: 'بسم والرسول',
      );

      expect(_matchedWords(aligned, 0), <String>['بسم', 'وللرسول']);
    },
  );
}

List<String> _wordsForLine(Map<String, dynamic> line) {
  final source = line['type'] == 'basmala'
      ? 'بسم الله الرحمن الرحيم'
      : line['type'] == 'text'
      ? ((line['words'] as List<dynamic>? ?? const []).isEmpty
            ? line['text'] as String? ?? ''
            : (line['words'] as List<dynamic>).join(' '))
      : '';
  return [
    for (final match in RegExp(r'[\u0600-\u06FF]+').allMatches(source))
      if (QuranMatcher.normalizeArabicText(match.group(0)!).isNotEmpty)
        match.group(0)!,
  ];
}

List<String> _matchedWords(
  List<List<QuranPageSpeechMatch?>> aligned,
  int lineIndex,
) => [
  for (final match in aligned[lineIndex])
    if (match != null) match.text,
];
