import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../core/models/models.dart';
import '../core/services/firestore_service.dart';

/// Streams `settings/general`. The rules allow that document to signed-in
/// users only, so the stream starts when a user signs in and is cancelled
/// on sign-out. Signed-out visitors keep the default settings, without a
/// permission-denied error, and a later sign-in loads the live settings.
class AppConfigProvider with ChangeNotifier {
  AppConfigProvider({
    Stream<User?>? authStateChanges,
    Stream<GeneralSettings> Function()? settingsStream,
  }) : _authStateChanges = authStateChanges,
       _settingsStream = settingsStream;

  final Stream<User?>? _authStateChanges;
  final Stream<GeneralSettings> Function()? _settingsStream;

  GeneralSettings _settings = GeneralSettings.defaultSettings();
  bool _isLoading = false;

  GeneralSettings get settings => _settings;
  bool get isLoading => _isLoading;

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<GeneralSettings>? _subscription;
  String? _listeningUid;

  void init() {
    _authSubscription?.cancel();
    _authSubscription =
        (_authStateChanges ?? FirebaseAuth.instance.authStateChanges())
            .listen(_onAuthChanged);
  }

  void _onAuthChanged(User? user) {
    final uid = user?.uid;
    if (uid == _listeningUid) return;
    _subscription?.cancel();
    _subscription = null;
    _listeningUid = uid;

    if (uid == null) {
      _settings = GeneralSettings.defaultSettings();
      _isLoading = false;
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();
    _subscription =
        (_settingsStream ?? FirestoreService().generalSettingsStream)().listen(
          (settings) {
            if (_listeningUid != uid) return;
            _settings = settings;
            _isLoading = false;
            notifyListeners();
          },
          onError: (Object e) {
            if (_listeningUid != uid) return;
            debugPrint('Error loading app config stream: $e');
            _isLoading = false;
            notifyListeners();
          },
        );
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  void updateSettings(GeneralSettings newSettings) {
    _settings = newSettings;
    notifyListeners();
  }
}
