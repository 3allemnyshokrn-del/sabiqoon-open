import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../core/enums/app_mode.dart';
import '../core/models/study_plan.dart';

class AppModeProvider extends ChangeNotifier {
  AppMode _currentMode = AppMode.freeReading;
  AppMode get currentMode => _currentMode;

  int? _lastPartId;
  int? get lastPartId => _lastPartId;

  int? _lastBoardId;
  int? get lastBoardId => _lastBoardId;

  String? _lastPlanId;
  String? get lastPlanId => _lastPlanId;

  String? _lastCompId;
  String? get lastCompId => _lastCompId;

  int _sessionCounter = 0;
  int get sessionCounter => _sessionCounter;

  String _currentPlanId = '';
  String get currentPlanId => _currentPlanId;
  String _currentCompId = '';
  String get currentCompId => _currentCompId;

  bool _initialized = false;
  Future<void>? _initFuture;

  Future<void> ensureInitialized() {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _doInit();
  }

  Future<void> _doInit() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final modeStr = prefs.getString('lastMode') ?? 'freeReading';
      _lastPartId = prefs.getInt('lastPartId');
      _lastBoardId = prefs.getInt('lastBoardId');
      _lastPlanId = prefs.getString('lastPlanId');
      _lastCompId = prefs.getString('lastCompId');

      _currentMode = AppMode.values.firstWhere(
        (m) => m.name == modeStr,
        orElse: () => AppMode.freeReading,
      );
      _initialized = true;
      notifyListeners();
    } catch (_) {
      _initFuture = null;
      rethrow;
    }
  }

  Future<void> init() async {
    await ensureInitialized();
  }

  Future<void> saveLastPosition({
    required AppMode mode,
    int? partId,
    int? boardId,
    String? planId,
    String? compId,
  }) async {
    await ensureInitialized();
    _currentMode = mode;
    if (mode == AppMode.freeReading) {
      if (partId != null) _lastPartId = partId;
      if (boardId != null) _lastBoardId = boardId;
    }
    if (mode.isPlan) {
      if (planId != null && planId.isNotEmpty) _lastPlanId = planId;
    }
    if (mode.isCompetition) {
      if (compId != null && compId.isNotEmpty) _lastCompId = compId;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lastMode', mode.name);
    if (mode == AppMode.freeReading) {
      if (partId != null) await prefs.setInt('lastPartId', partId);
      if (boardId != null) await prefs.setInt('lastBoardId', boardId);
    }
    if (mode.isPlan) {
      if (planId != null && planId.isNotEmpty) {
        await prefs.setString('lastPlanId', planId);
      }
    }
    if (mode.isCompetition) {
      if (compId != null && compId.isNotEmpty) {
        await prefs.setString('lastCompId', compId);
      }
    }
    notifyListeners();
  }

  Future<AppMode> validateMode(
    AppMode mode, {
    StudyPlan? plan,
    String? compId,
  }) async {
    await ensureInitialized();
    if (mode.isCompetition) {
      final cid = compId ?? _lastCompId;
      if (cid == null) return AppMode.freeReading;
      try {
        final doc = await FirebaseFirestore.instance
            .collection('competitions')
            .doc(cid)
            .get();
        if (doc.exists && doc.data()?['status'] == 'active') return mode;
      } on FirebaseException catch (error) {
        if (error.code != 'permission-denied') rethrow;
      }
      await _clearCompId();
      return AppMode.freeReading;
    }
    if (mode == AppMode.planMemorization && plan == null) {
      return AppMode.freeReading;
    }
    if (mode == AppMode.planReading && plan == null) return AppMode.freeReading;
    return mode;
  }

  Future<void> _clearCompId() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('lastCompId');
    _lastCompId = null;
  }

  void setPlanId(String id) {
    _currentPlanId = id;
  }

  void setCompId(String id) {
    _currentCompId = id;
  }

  void incrementSession() {
    _sessionCounter++;
    notifyListeners();
  }

  void setMode(AppMode mode) {
    _currentMode = mode;
    notifyListeners();
  }
}
