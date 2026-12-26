import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/models/user_routine_plan.dart';
import '../core/services/local_solar_schedule_service.dart';

class UserRoutinesProvider extends ChangeNotifier with WidgetsBindingObserver {
  final Map<String, UserRoutinePlan> _routines = {};
  final LocalSolarScheduleService _solarSchedule = LocalSolarScheduleService();
  String? _currentUserId;
  StreamSubscription? _authSub;
  StreamSubscription? _userDocSub;
  StreamSubscription? _settingsDocSub;
  bool _isLoading = false;
  bool _disposed = false;
  Timer? _solarBoundaryTimer;

  bool get isLoading => _isLoading;
  List<UserRoutinePlan> get allRoutines => _routines.values.toList();
  SolarLocation? get solarLocation => _solarSchedule.location;
  bool get hasSolarLocation => _solarSchedule.hasLocation;

  /// Routines that are currently enabled by the user
  List<UserRoutinePlan> get enabledRoutines =>
      _routines.values.where((r) => r.isEnabled).toList();

  /// Routines that are enabled AND within their active timing window right now
  List<UserRoutinePlan> get currentlyActiveRoutines =>
      _routines.values.where(isRoutineCurrentlyActive).toList();

  bool isRoutineCurrentlyActive(UserRoutinePlan routine, [DateTime? at]) {
    final now = at ?? DateTime.now();
    if (!routine.isEnabled) return false;
    switch (routine.type) {
      case 'friday_kahf':
        return _solarSchedule.isFridayWindowOpen(now);
      case 'night_mulk':
        return _solarSchedule.isNightWindowOpen(now);
      default:
        return routine.isCurrentlyActive;
    }
  }

  bool get isFridayScheduleActive => _solarSchedule.isFridayWindowOpen();
  bool get isNightScheduleActive => _solarSchedule.isNightWindowOpen();

  Future<SolarLocation> useDeviceSolarLocation() async {
    final location = await _solarSchedule.useDeviceLocation();
    _solarStateChanged();
    return location;
  }

  Future<SolarLocation> useCitySolarLocation({
    required double latitude,
    required double longitude,
    required String label,
  }) async {
    final location = await _solarSchedule.useCity(
      latitude: latitude,
      longitude: longitude,
      label: label,
    );
    _solarStateChanged();
    return location;
  }

  Future<void> _loadSolarLocation() async {
    try {
      await _solarSchedule.loadSavedLocation();
    } catch (error) {
      debugPrint('Could not load local solar location: $error');
    }
    _solarStateChanged();
  }

  void _solarStateChanged() {
    if (_disposed) return;
    _scheduleSolarBoundaryRefresh();
    notifyListeners();
  }

  void _scheduleSolarBoundaryRefresh() {
    _solarBoundaryTimer?.cancel();
    // The same local Friday window also controls the weekly competition card,
    // even when the user's personal Friday routine is disabled.
    final next = _solarSchedule.nextBoundary(
      DateTime.now(),
      friday: true,
      night: true,
    );
    if (next == null) return;
    final delay = next.difference(DateTime.now());
    _solarBoundaryTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      _solarStateChanged,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _solarSchedule.invalidateCache();
      _solarStateChanged();
    }
  }

  static String? _getSafeFirebaseUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  UserRoutinesProvider() {
    WidgetsBinding.instance.addObserver(this);
    _initDefaults();
    unawaited(_loadSolarLocation());
    final currentUid = _getSafeFirebaseUid();
    if (currentUid != null && currentUid.isNotEmpty) {
      initialize(currentUid);
    }
    try {
      _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
        if (user != null) {
          initialize(user.uid);
        } else {
          initialize(null);
        }
      });
    } catch (_) {}
  }

  void _initDefaults() {
    for (var preset in UserRoutinePlan.defaultPresets()) {
      _routines[preset.id] = preset;
    }
  }

  Future<void> _saveLocalCache(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = <String, dynamic>{};
      _routines.forEach((k, v) => map[k] = v.toMap());
      await prefs.setString('user_routines_cache_$uid', jsonEncode(map));
    } catch (e) {
      debugPrint('Error saving local routines cache: $e');
    }
  }

  Future<void> _loadLocalCache(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString('user_routines_cache_$uid');
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final decoded = jsonDecode(jsonStr);
        if (decoded is Map) {
          decoded.forEach((key, val) {
            if (val is Map) {
              _routines[key.toString()] = UserRoutinePlan.fromMap(
                key.toString(),
                Map<String, dynamic>.from(val),
              );
            }
          });
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('Error loading local routines cache: $e');
    }
  }

  void initialize(String? userId) {
    final effectiveUid = userId ?? _getSafeFirebaseUid();
    if (_currentUserId == effectiveUid &&
        (_userDocSub != null || _settingsDocSub != null)) {
      return;
    }
    _currentUserId = effectiveUid;
    _userDocSub?.cancel();
    _settingsDocSub?.cancel();

    if (effectiveUid == null || effectiveUid.isEmpty) {
      _initDefaults();
      notifyListeners();
      return;
    }

    _loadLocalCache(effectiveUid);
    _isLoading = true;
    notifyListeners();

    try {
      final userDocRef = FirebaseFirestore.instance
          .collection('users')
          .doc(effectiveUid);

      // 1. الاستماع لحقل الأوراد مباشرة في مستند المستخدم (مسموح دائماً ولا يتأثر بقواعد المجموعات الفرعية)
      _userDocSub = userDocRef.snapshots().listen(
        (snapshot) {
          _isLoading = false;
          if (snapshot.exists && snapshot.data() != null) {
            final routinesData = snapshot.data()!['routines'];
            if (routinesData is Map && routinesData.isNotEmpty) {
              routinesData.forEach((key, val) {
                if (val is Map) {
                  _routines[key.toString()] = UserRoutinePlan.fromMap(
                    key.toString(),
                    Map<String, dynamic>.from(val),
                  );
                }
              });
              _saveLocalCache(effectiveUid);
              _solarStateChanged();
            } else {
              // مستند السحابة لا يحتوي على أوراد بعد: نقوم بالمزامنة العكسية التلقائية من الكاش المحلي
              _reconcileLocalRoutinesToCloud(effectiveUid);
            }
          } else {
            // المستند غير موجود بعد: مزامنة عكسية من الكاش المحلي إذا كان يحتوي أوراداً مفعلة
            _reconcileLocalRoutinesToCloud(effectiveUid);
          }
        },
        onError: (e) {
          _isLoading = false;
          debugPrint('Error listening to user doc routines: $e');
        },
      );

      // 2. الاستماع للمجموعة الفرعية settings/routines كمسار تكميلي
      final settingsDocRef = userDocRef.collection('settings').doc('routines');
      _settingsDocSub = settingsDocRef.snapshots().listen(
        (snapshot) {
          _isLoading = false;
          if (snapshot.exists && snapshot.data() != null) {
            final data = snapshot.data()!;
            if (data.isNotEmpty) {
              data.forEach((key, val) {
                if (val is Map) {
                  _routines[key.toString()] = UserRoutinePlan.fromMap(
                    key.toString(),
                    Map<String, dynamic>.from(val),
                  );
                }
              });
              _saveLocalCache(effectiveUid);
              notifyListeners();
            }
          }
        },
        onError: (e) {
          debugPrint('Error listening to settings routines: $e');
        },
      );
    } catch (e) {
      _isLoading = false;
      debugPrint('Error initializing routines: $e');
      notifyListeners();
    }
  }

  Map<String, dynamic> _buildAllRoutinesMap() {
    final map = <String, dynamic>{};
    _routines.forEach((id, plan) {
      map[id] = plan.toMap();
    });
    return map;
  }

  Future<void> _reconcileLocalRoutinesToCloud(String uid) async {
    final hasEnabledLocal = _routines.values.any((r) => r.isEnabled);
    if (!hasEnabledLocal) return;

    try {
      final userDocRef = FirebaseFirestore.instance
          .collection('users')
          .doc(uid);
      final allMap = _buildAllRoutinesMap();
      await userDocRef.set({'routines': allMap}, SetOptions(merge: true));

      await userDocRef
          .collection('settings')
          .doc('routines')
          .set(allMap, SetOptions(merge: true));
      debugPrint(
        'Self-healing sync: uploaded local routines to cloud for $uid',
      );
    } catch (e) {
      debugPrint('Error reconciling local routines to cloud: $e');
    }
  }

  UserRoutinePlan? getRoutine(String id) => _routines[id];

  Future<void> toggleRoutine(String id, bool enabled) async {
    final existing =
        _routines[id] ??
        UserRoutinePlan.defaultPresets().firstWhere(
          (p) => p.id == id,
          orElse: () =>
              UserRoutinePlan(id: id, title: id, subtitle: '', type: id),
        );

    final updated = existing.copyWith(isEnabled: enabled);
    await saveRoutine(updated);
  }

  Future<void> saveRoutine(UserRoutinePlan routine) async {
    _routines[routine.id] = routine;
    _solarStateChanged();

    final uid = _currentUserId ?? _getSafeFirebaseUid();
    if (uid != null && uid.isNotEmpty) {
      _saveLocalCache(uid);
      try {
        final userDocRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid);
        final allMap = _buildAllRoutinesMap();

        // 1. الحفظ في مستند المستخدم users/{uid} بالخريطة الكاملة لجميع الأوراد حتى لا يُطمس أي ورد
        await userDocRef.set({'routines': allMap}, SetOptions(merge: true));

        // 2. الحفظ التكميلي في users/{uid}/settings/routines
        await userDocRef
            .collection('settings')
            .doc('routines')
            .set(allMap, SetOptions(merge: true));
      } catch (e) {
        debugPrint('Error saving routine ${routine.id}: $e');
      }
    }
  }

  Future<void> markCompleted(String id) async {
    final routine = _routines[id];
    if (routine == null) return;

    final updated = routine.copyWith(
      lastCompletedAt: DateTime.now(),
      streakCount: routine.streakCount + 1,
    );
    await saveRoutine(updated);
  }

  Future<void> updateTadabburProgress(int newCurrentPage) async {
    final tadabbur = _routines['daily_tadabbur'];
    if (tadabbur == null) return;
    final clamped = newCurrentPage.clamp(tadabbur.startPage, tadabbur.endPage);
    final updated = tadabbur.copyWith(currentPage: clamped);
    await saveRoutine(updated);
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _solarBoundaryTimer?.cancel();
    _authSub?.cancel();
    _userDocSub?.cancel();
    _settingsDocSub?.cancel();
    super.dispose();
  }
}
