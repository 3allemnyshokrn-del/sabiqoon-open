import 'dart:convert';
import 'dart:io';

import 'package:alsheikh_app/core/services/madinah_page_layout_service.dart';
import 'package:alsheikh_app/core/utils/voice_reading_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

/// Text lines of one Madinah page, or null when the page file is missing.
List<List<String>>? _pageTextLines(int page) {
  final file = File(
    'assets/data/madina_pages/page-${page.toString().padLeft(3, '0')}.json',
  );
  if (!file.existsSync()) return null;
  final layout = MadinahPageLayout.fromJson(
    jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
  );
  return [
    for (final line in layout.lines)
      if (line.isText) line.words,
  ];
}

/// How a reader writes the word in standard spelling: no marks, no digits.
String _standardSpelling(String raw) => raw
    .replaceAll(
      RegExp(r'[ؐ-ًؚ-ٰٟۖ-ۭـ٠-٩]'),
      '',
    )
    .trim();

void main() {
  // The first 20 pages, a spread through the Quran, and page 528, which stalled
  // once on a dagger alif. A full sweep of all 604 pages passed as well.
  final sampledPages = [
    for (var page = 1; page <= 604; page++)
      if (page <= 20 || page % 13 == 0 || page == 528) page,
  ];

  test('a standard-spelling read reaches the last word of sampled pages', () {
    final failures = <String>[];
    for (final page in sampledPages) {
      final lines = _pageTextLines(page);
      if (lines == null) continue;
      final words = [
        for (final line in lines)
          for (final raw in line)
            for (final piece in raw.split(RegExp(r'\s+')))
              if (_standardSpelling(piece).isNotEmpty)
                _standardSpelling(piece),
      ];
      if (words.isEmpty) continue;
      final start = DateTime.utc(2026, 1, 1);
      final tracker = VoiceReadingTracker(lines)..reset(now: start);
      var now = start.add(const Duration(seconds: 1));
      for (var count = 1; count <= words.length; count++) {
        tracker.advance(words.take(count).join(' '), now: now);
        now = now.add(const Duration(milliseconds: 400));
      }
      if (!tracker.isComplete) {
        failures.add('page $page stopped at ${tracker.cursor} of '
            '${tracker.wordCount - 1}');
      }
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}
