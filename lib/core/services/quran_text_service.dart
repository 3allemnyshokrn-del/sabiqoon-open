import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';


class QuranTextService {
  static final Map<int, String> _pageTextCache = {};

  static Future<String> getPageText(int pageNumber) async {
    if (_pageTextCache.containsKey(pageNumber)) {
      return _pageTextCache[pageNumber]!;
    }
    
    final prefs = await SharedPreferences.getInstance();
    final cachedText = prefs.getString('quran_page_$pageNumber');
    if (cachedText != null && cachedText.isNotEmpty) {
      _pageTextCache[pageNumber] = cachedText;
      return cachedText;
    }
    
    try {
      final response = await http.get(Uri.parse('https://api.alquran.cloud/v1/page/$pageNumber/quran-simple'));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final ayahs = data['data']['ayahs'] as List;
        final text = ayahs.map((a) => a['text']).join(' ');
        _pageTextCache[pageNumber] = text;
        await prefs.setString('quran_page_$pageNumber', text);
        return text;
      }
    } catch (e) { debugPrint('Handled error: $e'); }
    return '';
  }
}
