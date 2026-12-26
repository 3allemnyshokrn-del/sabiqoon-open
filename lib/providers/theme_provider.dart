import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeProvider extends ChangeNotifier {
  ThemeProvider({Future<SharedPreferences> Function()? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance {
    ready = _load();
  }

  static const _key = 'app_theme_mode';
  final Future<SharedPreferences> Function() _preferences;
  late final Future<void> ready;
  Future<void> _writes = Future.value();
  ThemeMode _mode = ThemeMode.dark;
  ThemeMode get mode => _mode;
  bool _ignoreLoad = false;

  Future<void> _load() async {
    try {
      final value = (await _preferences()).getString(_key);
      if (_ignoreLoad) return;
      final loaded = ThemeMode.values.byName(value ?? 'dark');
      if (loaded != _mode) {
        _mode = loaded;
        notifyListeners();
      }
    } catch (_) {
      // Missing or invalid preferences leave the in-memory choice intact.
    }
  }

  Future<void> setMode(ThemeMode mode) {
    _ignoreLoad = true;
    _mode = mode;
    final saved = _writes = _writes.then((_) async {
      try {
        await (await _preferences()).setString(_key, mode.name);
      } catch (_) {
        // A storage failure must not interrupt the current session.
      }
    });
    notifyListeners();
    return saved;
  }

  @override
  void dispose() {
    _ignoreLoad = true;
    super.dispose();
  }
}
