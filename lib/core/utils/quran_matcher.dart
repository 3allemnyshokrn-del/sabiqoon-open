class QuranMatcher {
  /// Strips all Arabic diacritics (Tashkeel) from a string
  static String stripTashkeel(String input) {
    return input
        .replaceAll(
          RegExp(r'[\u0617-\u061A\u064B-\u0652\u0670\u06D6-\u06ED]'),
          '',
        )
        .replaceAll('\u0640', '');
  }

  /// Normalizes Arabic text by unifying similar letters (Alef, Yaa, Taa Marbuta)
  static String normalizeArabicText(
    String input, {
    bool preserveAlefMaqsura = false,
  }) {
    // In the Uthmani script a dagger alif may replace the ordinary alif,
    // and a waw carrying that sign represents the same long-a sound (for
    // example الصَّلَوٰة and رَزَقْنَـٰهُمْ). Convert those signs before the
    // generic tashkeel stripper removes them, so plain keyboard text matches
    // the page data without requiring Quranic Unicode input.
    String text = input.replaceAll('و\u0670', 'ا').replaceAll('\u0670', 'ا');
    text = stripTashkeel(text);
    text = text.replaceAll(
      RegExp(r'[أإآٱء]'),
      'ا',
    ); // Normalize Alefs and standalone Hamza
    if (!preserveAlefMaqsura) {
      text = text.replaceAll('ى', 'ي'); // Normalize Alef Maksura to Yaa
    }
    text = text.replaceAll('ة', 'ه'); // Normalize Taa Marbuta to Haa
    text = text.replaceAll('ؤ', 'و'); // Normalize Waw with Hamza
    text = text.replaceAll('ئ', 'ي'); // Normalize Yaa with Hamza
    // Verse numbers are layout markers, not words. Remove them before matching.
    text = text.replaceAll(RegExp(r'[0-9\u0660-\u0669]'), '');
    // Remove remaining non-Arabic characters except spaces
    return text.replaceAll(RegExp(r'[^\u0600-\u06FF\s]'), '');
  }

  /// Determines if the recognized speech sufficiently matches the page text
  static bool isVocalReading(
    String recognizedSpeech,
    String pageText, {
    double minOverlapPercentage = 0.4,
  }) {
    if (recognizedSpeech.trim().isEmpty) return false;

    // Clean strings (remove tashkeel, normalize letters, remove punctuation)
    final cleanRecognized = normalizeArabicText(recognizedSpeech);
    final cleanPageText = normalizeArabicText(pageText);

    // Use a Set to ignore repetitions or out-of-order words, making it robust against STT errors
    final recognizedWords = cleanRecognized
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toSet();
    final pageWords = cleanPageText
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toSet();

    if (recognizedWords.isEmpty || pageWords.isEmpty) return false;

    // Standard matching (works for Desktop / iOS / Android Native)
    int standardMatchCount = 0;
    for (String word in recognizedWords) {
      if (pageWords.contains(word)) {
        standardMatchCount++;
      }
    }

    // We calculate the overlap as the percentage of spoken words that belong to the page.
    final double overlap = standardMatchCount / recognizedWords.length;
    if (overlap >= minOverlapPercentage) return true;

    // Smart Cleaner for Web Glued Words (Android Chrome Bug)
    // If the standard overlap failed, check if the recognized string contains multiple page words as substrings.
    // This catches glued words like "اللهبسم" or repeated fragments like "بسمبسم اللهبسم اللهالرحمن".
    // We only consider significant words (length >= 3) to avoid false positives.
    final significantPageWords = pageWords.where((w) => w.length >= 3).toSet();
    int gluedMatchCount = 0;
    for (String word in significantPageWords) {
      if (cleanRecognized.contains(word)) {
        gluedMatchCount++;
      }
    }

    // If we found at least 3 distinct significant page words inside the glued string, it's a valid match!
    if (gluedMatchCount >= 3) return true;

    // For very short phrases (like just starting the reading), 2 matches might be enough
    if (gluedMatchCount >= 2 && recognizedWords.length <= 4) return true;

    return false;
  }
}
