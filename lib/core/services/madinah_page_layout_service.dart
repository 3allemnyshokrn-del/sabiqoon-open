import 'dart:convert';

import 'package:flutter/services.dart';

class MadinahPageLine {
  final String type;
  final String text;
  final List<String> words;

  const MadinahPageLine({
    required this.type,
    required this.text,
    required this.words,
  });

  factory MadinahPageLine.fromJson(Map<String, dynamic> json) {
    return MadinahPageLine(
      type: json['type'] as String? ?? 'text',
      text: json['text'] as String? ?? '',
      words: [
        for (final word in (json['words'] as List<dynamic>? ?? const []))
          word.toString(),
      ],
    );
  }

  bool get isText => type == 'text';
}

class MadinahPageLayout {
  final int pageNumber;
  final List<MadinahPageLine> lines;

  const MadinahPageLayout({required this.pageNumber, required this.lines});

  factory MadinahPageLayout.fromJson(Map<String, dynamic> json) {
    return MadinahPageLayout(
      pageNumber: (json['page'] as num?)?.toInt() ?? 0,
      lines: [
        for (final line in (json['lines'] as List<dynamic>? ?? const []))
          MadinahPageLine.fromJson(line as Map<String, dynamic>),
      ],
    );
  }
}

class MadinahPageLayoutService {
  static const String _assetDirectory = 'assets/data/madina_pages';
  static final Map<int, MadinahPageLayout> _cache = {};

  static Future<MadinahPageLayout?> getPageLayout(int pageNumber) async {
    if (pageNumber < 1 || pageNumber > 604) return null;
    final cached = _cache[pageNumber];
    if (cached != null) return cached;

    try {
      final raw = await rootBundle.loadString(
        '$_assetDirectory/page-${pageNumber.toString().padLeft(3, '0')}.json',
      );
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final layout = MadinahPageLayout.fromJson(decoded);
      _cache[pageNumber] = layout;
      return layout;
    } catch (_) {
      return null;
    }
  }
}
