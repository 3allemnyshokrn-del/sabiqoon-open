import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../core/models/app_config.dart';
import '../core/utils/quran_library.dart';

class SettingsProvider with ChangeNotifier {
  final FirebaseFirestore _firestore;

  AppConfig _config = AppConfig(
    primaryImagesBaseUrl:
        'https://raw.githubusercontent.com/3allemnyshokrn-del/alsheikhQuran/main',
    fallbackImagesBaseUrl: 'https://archive.org/download/293_20260531',
    explanationBaseUrl: 'https://archive.org/download/qurankalemny',
    defaultAudioBaseUrl:
        'https://archive.org/download/quran-604-part-page-mp3-by-alhosary-teacher-kids-without-repeat--high-quality',
    youtubeExplanationUrl: '',
    geminiApiKey: '',
    aiQuestionApiKey: '',
  );

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  AppConfig get config => _config;

  SettingsProvider({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance {
    QuranLibrary.appConfig = _config;
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final doc = await _firestore
          .collection('settings')
          .doc('public_app_config')
          .get();
      if (doc.exists && doc.data() != null) {
        _config = AppConfig.fromMap(doc.data()!);
        QuranLibrary.appConfig = _config;
      }
    } catch (e) {
      debugPrint('Error loading settings: $e');
      // If permission denied or offline, it will just use the default _config
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> updateConfig(AppConfig newConfig) async {
    final before = _config.toMap();
    final patch = newConfig.toMap()
      ..remove('explanationVersions')
      ..removeWhere((key, value) => before[key] == value);
    final ref = _firestore.collection('settings').doc('public_app_config');
    await _firestore.runTransaction<void>((tx) async {
      final snapshot = await tx.get(ref);
      if (!snapshot.exists) {
        tx.set(ref, newConfig.toMap());
      } else if (patch.isNotEmpty) {
        tx.set(ref, patch, SetOptions(merge: true));
      }
    });
    _config = AppConfig.fromMap({..._config.toMap(), ...patch});
    QuranLibrary.appConfig = _config;
    notifyListeners();
  }

  Future<void> updateExplanationVersion(int pageNumber) async {
    final page = pageNumber.toString();
    final ref = _firestore.collection('settings').doc('public_app_config');
    final versions = await _firestore.runTransaction<Map<String, int>>((
      tx,
    ) async {
      final snapshot = await tx.get(ref);
      final current = AppConfig.fromMap(snapshot.data() ?? {});
      final next = (current.explanationVersions[page] ?? 1) + 1;
      tx.set(ref, {
        if (!snapshot.exists) ...current.toMap(),
        'explanationVersions': {page: next},
      }, SetOptions(merge: true));
      return {...current.explanationVersions, page: next};
    });
    _config = _config.copyWith(explanationVersions: versions);
    QuranLibrary.appConfig = _config;
    notifyListeners();
  }
}
