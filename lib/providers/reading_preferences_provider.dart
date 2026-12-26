import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum HijriBannerMode { cycle, fixed, hidden }

enum MushafTool {
  jump('انتقال'),
  notifications('الإشعارات'),
  share('مشاركة', essential: false),
  counter('عداد الصفحات المتحققة', essential: false),
  recitation('طلب تسميع'),
  addPage('أضف للتسميع');

  const MushafTool(this.label, {this.essential = true});
  final String label;
  final bool essential;
  String get key => 'reading_pref_mushaf_tool_$name';
}

class ReadingPreferencesProvider extends ChangeNotifier {
  static const String _keyShowHandle = 'reading_pref_show_drag_handle';
  static const String _keyHandleOpacity = 'reading_pref_handle_opacity';
  static const String _keyTrackingColor = 'reading_pref_tracking_color';
  static const String _keyTrackingLineThickness =
      'reading_pref_tracking_line_thickness';
  static const String _keyShowHijriBanner = 'reading_pref_show_hijri_banner';
  static const String _keyFixedHijriBanner = 'reading_pref_fixed_hijri_banner';
  static const String _keyExpandFullScreen = 'reading_pref_expand_fullscreen';

  bool _showDragHandle = true;
  double _handleOpacity = 0.85;
  String _trackingColor = 'golden'; // 'emerald' | 'golden' | 'cyan'
  double _trackingLineThickness = 0.35;
  HijriBannerMode _hijriBannerMode = HijriBannerMode.cycle;
  final _tools = <MushafTool, bool>{};
  bool _expandFullScreenMushaf = true;
  bool _isLoaded = false;

  bool get showDragHandle => _showDragHandle;
  double get handleOpacity => _handleOpacity;
  String get trackingColor => _trackingColor;
  double get trackingLineThickness => _trackingLineThickness;
  double get trackingLineHeight => 2.0 + _trackingLineThickness * 6.0;
  HijriBannerMode get hijriBannerMode => _hijriBannerMode;
  bool get showHijriBanner => _hijriBannerMode != HijriBannerMode.hidden;
  bool get expandFullScreenMushaf => _expandFullScreenMushaf;
  bool get isLoaded => _isLoaded;

  ReadingPreferencesProvider() {
    _loadPreferences();
  }

  Color get activeTrackingColor {
    switch (_trackingColor) {
      case 'golden':
        return const Color(0xFFFFD54F);
      case 'cyan':
        return const Color(0xFF26C6DA);
      case 'emerald':
      default:
        return const Color(0xFF00E676);
    }
  }

  Future<void> _loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _showDragHandle = prefs.getBool(_keyShowHandle) ?? true;
      _handleOpacity = (prefs.getDouble(_keyHandleOpacity) ?? 0.85).clamp(0.2, 1.0);
      _trackingColor = prefs.getString(_keyTrackingColor) ?? 'golden';
      _trackingLineThickness =
          (prefs.getDouble(_keyTrackingLineThickness) ?? 0.35).clamp(0.0, 1.0);
      _hijriBannerMode = switch (prefs.getBool(_keyShowHijriBanner)) {
        false => HijriBannerMode.hidden,
        true when prefs.getBool(_keyFixedHijriBanner) == true =>
          HijriBannerMode.fixed,
        _ => HijriBannerMode.cycle,
      };
      for (final tool in MushafTool.values) {
        final value = prefs.getBool(tool.key);
        if (value != null) _tools.putIfAbsent(tool, () => value);
      }
      _expandFullScreenMushaf = prefs.getBool(_keyExpandFullScreen) ?? true;
      _isLoaded = true;
      notifyListeners();
    } catch (e) {
      debugPrint('Error loading reading preferences: $e');
    }
  }

  Future<void> setShowDragHandle(bool value) async {
    if (_showDragHandle == value) return;
    _showDragHandle = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyShowHandle, value);
    } catch (_) {}
  }

  Future<void> setHandleOpacity(double value) async {
    final clamped = value.clamp(0.2, 1.0);
    if ((_handleOpacity - clamped).abs() < 0.01) return;
    _handleOpacity = clamped;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_keyHandleOpacity, clamped);
    } catch (_) {}
  }

  Future<void> setTrackingLineThickness(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    if ((_trackingLineThickness - clamped).abs() < 0.005) return;
    _trackingLineThickness = clamped;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_keyTrackingLineThickness, clamped);
    } catch (_) {}
  }

  Future<void> setShowHijriBanner(bool value) => setHijriBannerMode(
    value ? HijriBannerMode.cycle : HijriBannerMode.hidden,
  );

  Future<void> setHijriBannerMode(HijriBannerMode mode) async {
    if (_hijriBannerMode == mode) return;
    _hijriBannerMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyShowHijriBanner, mode != HijriBannerMode.hidden);
      await prefs.setBool(_keyFixedHijriBanner, mode == HijriBannerMode.fixed);
    } catch (_) {}
  }

  Future<void> setTrackingColor(String colorKey) async {
    if (_trackingColor == colorKey) return;
    _trackingColor = colorKey;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyTrackingColor, colorKey);
    } catch (_) {}
  }

  Future<void> setExpandFullScreenMushaf(bool value) async {
    if (_expandFullScreenMushaf == value) return;
    _expandFullScreenMushaf = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyExpandFullScreen, value);
    } catch (_) {}
  }

  bool showsTool(MushafTool tool, double width) =>
      _tools[tool] ?? (tool.essential || width >= 600);

  Future<void> setTool(MushafTool tool, bool visible) =>
      _saveTools({tool: visible});

  Future<void> setTools({required bool all}) => _saveTools({
    for (final tool in MushafTool.values) tool: all || tool.essential,
  });

  Future<void> _saveTools(Map<MushafTool, bool> changes) async {
    _tools.addAll(changes);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await Future.wait([
        for (final entry in changes.entries)
          prefs.setBool(entry.key.key, entry.value),
      ]);
    } catch (_) {}
  }
}
