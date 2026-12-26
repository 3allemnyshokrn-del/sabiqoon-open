import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../core/services/services.dart';
import '../core/models/models.dart';
import '../core/utils/quran_library.dart';

class BoardProvider extends ChangeNotifier {
  final FirestoreService _firestoreService;

  final List<Board> _boards = [];
  List<Board> get boards => _boards;
  final bool _loading = false;
  bool get loading => _loading;

  Map<int, PartInfo> _partStatuses = {};
  Map<int, PartInfo> get partStatuses => _partStatuses;

  StreamSubscription? _partsStatusSubscription;
  String? _subscribedStudentUid;
  int _statusGeneration = 0;
  bool _statusRequested = false;

  final String? Function()? _currentAccountUid;

  BoardProvider({
    FirestoreService? firestoreService,
    String? Function()? currentAccountUid,
  }) : _currentAccountUid = currentAccountUid,
       _firestoreService = firestoreService ?? FirestoreService() {
    loadCustomPdfPageMappings();
  }

  void initCatalogStatus() => _subscribe(null);

  bool _isCurrent(String uid) =>
      _currentAccountUid == null || _currentAccountUid() == uid;

  void initStudentProgress(String studentUid) {
    if (_isCurrent(studentUid)) _subscribe(studentUid);
  }

  // A switch or failed logout need not remount MainScreen. Restore an
  // existing subscription without starting one on unrelated screens.
  void resume(String uid, {required bool isAdmin}) {
    if (_statusRequested && _isCurrent(uid)) _subscribe(isAdmin ? null : uid);
  }

  void _subscribe(String? studentUid) {
    if (_partsStatusSubscription != null &&
        _subscribedStudentUid == studentUid) {
      return;
    }
    _statusRequested = true;
    reset();
    final generation = _statusGeneration;
    _subscribedStudentUid = studentUid;
    final stream = studentUid == null
        ? _firestoreService.partsStatusStream()
        : _firestoreService.studentPartsStatusStream(studentUid);
    _partsStatusSubscription = stream.listen((statuses) {
      if (generation != _statusGeneration) return;
      _partStatuses = statuses;
      notifyListeners();
    });
  }

  void reset() {
    _statusGeneration++;
    _partsStatusSubscription?.cancel();
    _partsStatusSubscription = null;
    _subscribedStudentUid = null;
    if (_partStatuses.isNotEmpty) {
      _partStatuses = {};
      notifyListeners();
    }
  }

  PartInfo getPartStatus(int partId) {
    return _partStatuses[partId] ??
        PartInfo(partId: partId, status: PartStatus.notReady, boardCount: 0);
  }

  Future<void> createBoard(Board board) async {
    await _firestoreService.createBoard(board);
  }

  Future<void> updateBoard(String boardDocId, Map<String, dynamic> data) async {
    await _firestoreService.updateBoard(boardDocId, data);
  }

  Future<void> deleteBoard(String boardDocId) async {
    await _firestoreService.deleteBoard(boardDocId);
  }

  Future<void> loadCustomPdfPageMappings() async {
    try {
      // 1. تحميل صفحات مصحف المدينة المخصصة
      final madinaDoc = await FirebaseFirestore.instance
          .collection('metadata')
          .doc('pdf_pages_madina')
          .get();
      if (madinaDoc.exists && madinaDoc.data() != null) {
        final pagesData = madinaDoc.data()!['pages'] as Map<String, dynamic>?;
        if (pagesData != null) {
          final Map<int, String> pages = {};
          pagesData.forEach((key, value) {
            final pageNum = int.tryParse(key);
            if (pageNum != null) {
              pages[pageNum] = value.toString();
            }
          });
          QuranLibrary.updatePdfPages(isMadina: true, pages: pages);
        }
      }

      // 2. تحميل صفحات مصحف الشمرلي المخصصة
      final shamraliDoc = await FirebaseFirestore.instance
          .collection('metadata')
          .doc('pdf_pages_shamrali')
          .get();
      if (shamraliDoc.exists && shamraliDoc.data() != null) {
        final pagesData = shamraliDoc.data()!['pages'] as Map<String, dynamic>?;
        if (pagesData != null) {
          final Map<int, String> pages = {};
          pagesData.forEach((key, value) {
            final pageNum = int.tryParse(key);
            if (pageNum != null) {
              pages[pageNum] = value.toString();
            }
          });
          QuranLibrary.updatePdfPages(isMadina: false, pages: pages);
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint("Error loading custom PDF page mappings: $e");
      }
    }
  }

  @override
  void dispose() {
    _statusGeneration++;
    _partsStatusSubscription?.cancel();
    super.dispose();
  }
}
