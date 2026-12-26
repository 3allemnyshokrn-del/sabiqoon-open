import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/models/reciter.dart';
import '../core/services/reciter_service.dart';

class ReciterProvider extends ChangeNotifier {
  final ReciterService _reciterService = ReciterService();
  StreamSubscription? _recitersSub;
  
  List<Reciter> _reciters = [];
  Reciter? _selectedReciter;
  String? _selectedReciterId;

  List<Reciter> get reciters => _reciters.isNotEmpty ? _reciters : Reciter.defaultReciters;
  Reciter? get selectedReciter => _selectedReciter;

  ReciterProvider() {
    _loadPreferences();
    _listenToReciters();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    _selectedReciterId = prefs.getString('selected_reciter_id');
    _updateSelectedReciter();
    notifyListeners();
  }

  void _listenToReciters() {
    _recitersSub = _reciterService.recitersStream.listen(
      (reciterList) {
        _reciters = reciterList;
        _updateSelectedReciter();
        notifyListeners();
      },
      onError: (e) {
        debugPrint('ReciterProvider: Firestore reciters stream error: $e');
      },
    );
  }

  void _updateSelectedReciter() {
    if (_selectedReciterId != null) {
      final available = reciters;
      try {
        _selectedReciter = available.firstWhere((r) => r.id == _selectedReciterId);
      } catch (e) {
        _selectedReciter = null;
      }
    } else {
      _selectedReciter = null;
    }
  }

  Future<void> selectReciter(String reciterId) async {
    // تحديث الحالة فوراً وبشكل متزامن لضمان استجابة التشغيل المباشر دون تأخير
    _selectedReciterId = reciterId;
    _updateSelectedReciter();
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('selected_reciter_id', reciterId);
    } catch (e) {
      debugPrint('ReciterProvider: Failed to persist selected reciter: $e');
    }
  }

  Future<void> clearReciter() async {
    _selectedReciterId = null;
    _selectedReciter = null;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('selected_reciter_id');
    } catch (e) {
      debugPrint('ReciterProvider: Failed to clear selected reciter: $e');
    }
  }

  @override
  void dispose() {
    _recitersSub?.cancel();
    super.dispose();
  }
}
