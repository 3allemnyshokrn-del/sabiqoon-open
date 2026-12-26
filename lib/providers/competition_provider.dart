import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import '../core/models/competition.dart';
import '../core/models/recitation_competition_launch_context.dart';
import '../core/models/tadabbur_competition_launch_context.dart';
import '../core/services/competition_service.dart';

class CompetitionProvider with ChangeNotifier {
  final CompetitionService _service;

  CompetitionProvider({CompetitionService? service})
    : _service = service ?? CompetitionService();

  List<Competition> _allCompetitions = [];
  List<Competition> _userCompetitions = [];
  bool _isLoading = false;
  bool _hasUserCompetitionsSnapshot = false;

  List<Competition> get allCompetitions => _allCompetitions;
  List<Competition> get userCompetitions => _userCompetitions;
  bool get isLoading =>
      _isLoading ||
      (_catalogScope?.uid == _initializedUserId
          ? _isCatalogLoading
          : _isMembershipLoading);
  bool get hasUserCompetitionsSnapshot => _hasUserCompetitionsSnapshot;

  Future<RecitationCompetitionLaunchContext> resolveRecitationCompetitionStart({
    required String competitionId,
    required String studentId,
    bool serverFresh = false,
  }) {
    return _service.resolveRecitationCompetitionStart(
      competitionId: competitionId,
      studentId: studentId,
      serverFresh: serverFresh,
    );
  }

  Future<RecitationCompetitionLaunchContext> resolveHifzCompetitionStart({
    required String competitionId,
    required String studentId,
    bool serverFresh = false,
  }) {
    return _service.resolveHifzCompetitionStart(
      competitionId: competitionId,
      studentId: studentId,
      serverFresh: serverFresh,
    );
  }

  Future<TadabburCompetitionLaunchContext> resolveTadabburCompetitionStart({
    required String competitionId,
    required String studentId,
    bool serverFresh = false,
  }) {
    return _service.resolveTadabburCompetitionStart(
      competitionId: competitionId,
      studentId: studentId,
      serverFresh: serverFresh,
    );
  }

  StreamSubscription<List<Competition>>? _allSub;
  StreamSubscription<List<Competition>>? _userSub;
  ({String uid, List<String> assistants, bool isAdmin})? _catalogScope;
  bool _isCatalogLoading = false;
  bool _isMembershipLoading = false;
  String? _initializedUserId;
  int _initGeneration = 0;
  int _catalogGeneration = 0;

  void init(String userId) {
    final uid = userId.trim();
    if (uid.isEmpty) return;

    if (uid != _initializedUserId) {
      unawaited(_stopCatalog());
      unawaited(_stopMembership());
      _initializedUserId = uid;
    }

    var attached = false;
    if (_userSub == null) {
      _startMembership(uid);
      attached = true;
    }
    final scope = _catalogScope;
    if (_allSub == null && scope?.uid == uid) {
      _startCatalog(uid, scope!.assistants, isAdmin: scope.isAdmin);
      attached = true;
    }
    if (attached) notifyListeners();
  }

  void attachCatalog(
    String uid, {
    required List<String> assistantIds,
    required bool isAdmin,
  }) {
    final current = _catalogScope;
    if (current?.uid != uid ||
        current?.isAdmin != isAdmin ||
        !listEquals(current?.assistants, assistantIds)) {
      unawaited(_stopCatalog());
      _catalogScope = (
        uid: uid,
        assistants: List.of(assistantIds),
        isAdmin: isAdmin,
      );
    }
    init(uid);
  }

  void detachCatalog() {
    _catalogScope = null;
    unawaited(_stopCatalog());
  }

  Future<CompetitionHistoryPage> loadCompetitionHistory(
    String uid, {
    required List<String> assistantIds,
    required bool isAdmin,
    required bool membershipsOnly,
    required DateTime before,
    CompetitionHistoryCursor? after,
  }) => _service.loadCompetitionHistory(
    uid,
    assistantIds: assistantIds,
    isAdmin: isAdmin,
    membershipsOnly: membershipsOnly,
    before: before,
    after: after,
  );

  void _startCatalog(
    String uid,
    List<String> assistants, {
    required bool isAdmin,
  }) {
    final generation = _catalogGeneration;
    _isCatalogLoading = true;
    _allSub = _service
        .getCompetitionsStream(uid, assistantIds: assistants, isAdmin: isAdmin)
        .listen(
          (list) {
            if (generation != _catalogGeneration) return;
            _allCompetitions = List.unmodifiable(list);
            _isCatalogLoading = false;
            notifyListeners();
          },
          onError: (Object error) {
            if (generation != _catalogGeneration) return;
            debugPrint('Error listening to competition catalog: $error');
            _allSub = null;
            _allCompetitions = [];
            _isCatalogLoading = false;
            notifyListeners();
          },
          cancelOnError: true,
        );
  }

  void _startMembership(String uid) {
    final generation = _initGeneration;
    _isMembershipLoading = true;
    _userSub = _service
        .getUserCompetitionsStream(uid)
        .listen(
          (list) {
            if (generation != _initGeneration) return;
            _userCompetitions = List.unmodifiable(list);
            _hasUserCompetitionsSnapshot = true;
            _isMembershipLoading = false;
            notifyListeners();
          },
          onError: (Object error) {
            if (generation != _initGeneration) return;
            debugPrint('Error listening to user competitions: $error');
            _userSub = null;
            _userCompetitions = [];
            _hasUserCompetitionsSnapshot = false;
            _isMembershipLoading = false;
            notifyListeners();
          },
          cancelOnError: true,
        );
  }

  Future<void>? _stopCatalog() {
    _catalogGeneration++;
    final subscription = _allSub;
    _allSub = null;
    _allCompetitions = [];
    _isCatalogLoading = false;
    return subscription?.cancel();
  }

  Future<void>? _stopMembership() {
    _initGeneration++;
    final subscription = _userSub;
    _userSub = null;
    _initializedUserId = null;
    _userCompetitions = [];
    _hasUserCompetitionsSnapshot = false;
    _isMembershipLoading = false;
    _isLoading = false;
    return subscription?.cancel();
  }

  Future<void> reset() async {
    final catalog = _stopCatalog();
    final membership = _stopMembership();
    notifyListeners();
    await Future.wait([?catalog, ?membership]);
  }

  @override
  void dispose() {
    detachCatalog();
    unawaited(_stopMembership());
    super.dispose();
  }

  Future<Competition?> findDuplicateCompetition({
    required String type,
    required int startPage,
    required int endPage,
  }) {
    return _service.findDuplicateCompetition(
      type: type,
      startPage: startPage,
      endPage: endPage,
    );
  }

  Future<void> reactivateCompetition(String competitionId) {
    return _service.reactivateCompetition(competitionId);
  }

  Future<String> createCompetition({
    required String title,
    required String type,
    required String verificationType,
    String? designatedAssistantId,
    String? defaultVerificationRoute,
    required int startPage,
    required int endPage,
    required DateTime startDate,
    required DateTime endDate,
    required String creatorId,
    required bool isAdmin,
    required bool isAssistant,
    bool isGlobal = true,
    bool autoExtend = false,
    int durationDays = 7,
    List<String>? participantIds,
    String? recurrenceType,
    String? recurrenceTimeZone,
    String? requestId,
    ValueChanged<int>? onExcludedParticipants,
  }) async {
    final generation = _initGeneration;
    _isLoading = true;
    notifyListeners();
    try {
      final id = await _service.createCompetition(
        title: title,
        type: type,
        verificationType: verificationType,
        designatedAssistantId: designatedAssistantId,
        defaultVerificationRoute: defaultVerificationRoute,
        startPage: startPage,
        endPage: endPage,
        startDate: startDate,
        endDate: endDate,
        creatorId: creatorId,
        isAdmin: isAdmin,
        isAssistant: isAssistant,
        isGlobal: isGlobal,
        autoExtend: autoExtend,
        durationDays: durationDays,
        participantIds: participantIds,
        recurrenceType: recurrenceType,
        recurrenceTimeZone: recurrenceTimeZone,
        requestId: requestId,
        onExcludedParticipants: onExcludedParticipants,
      );
      return id;
    } finally {
      if (generation == _initGeneration) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<Map<String, dynamic>> beginTadabburCompetitionPage({
    required String competitionId,
    required String cycleId,
    required int pageNumber,
  }) {
    return _service.beginTadabburCompetitionPage(
      competitionId: competitionId,
      cycleId: cycleId,
      pageNumber: pageNumber,
    );
  }

  Future<Map<String, dynamic>> submitTadabburCompetitionPage({
    required String competitionId,
    required String cycleId,
    required int pageNumber,
    required String attemptId,
    required Map<String, int> answers,
  }) {
    return _service.submitTadabburCompetitionPage(
      competitionId: competitionId,
      cycleId: cycleId,
      pageNumber: pageNumber,
      attemptId: attemptId,
      answers: answers,
    );
  }

  Future<void> joinCompetition({
    required String competitionId,
    required String studentId,
  }) async {
    final generation = _initGeneration;
    _isLoading = true;
    notifyListeners();
    try {
      await _service.joinCompetition(
        competitionId: competitionId,
        studentId: studentId,
      );
    } finally {
      if (generation == _initGeneration) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<String> requestSession({
    required String competitionId,
    required String studentId,
    required int startPage,
    required int endPage,
    List<int>? requiredPages,
    String? verificationRoute,
    String? targetAssistantUid,
    String? targetPeerUid,
  }) async {
    return await _service.requestSession(
      competitionId: competitionId,
      studentId: studentId,
      startPage: startPage,
      endPage: endPage,
      requiredPages: requiredPages,
      verificationRoute: verificationRoute,
      targetAssistantUid: targetAssistantUid,
      targetPeerUid: targetPeerUid,
    );
  }

  Future<void> acceptSession({
    required String competitionId,
    required String sessionId,
    required String verifierId,
  }) async {
    await _service.acceptSession(
      competitionId: competitionId,
      sessionId: sessionId,
      verifierId: verifierId,
    );
  }

  Future<void> completeSession({
    required String competitionId,
    required String sessionId,
    required String studentId,
    required List<int> completedPages,
    required Map<String, dynamic> mistakes,
    bool qualityPassed = true,
    double qualityScore = 100.0,
    Map<int, int> severityCounts = const {},
    Map<String, double> pageScores = const {},
    List<int> recitedPages = const [],
    int? recitedCount,
  }) async {
    await _service.completeSession(
      competitionId: competitionId,
      sessionId: sessionId,
      studentId: studentId,
      completedPages: completedPages,
      mistakes: mistakes,
      qualityPassed: qualityPassed,
      qualityScore: qualityScore,
      severityCounts: severityCounts,
      pageScores: pageScores,
      recitedPages: recitedPages,
      recitedCount: recitedCount,
    );
  }

  Future<({bool didBecomeComplete, double newPercent})>
  updateSelfReadingProgress({
    required String competitionId,
    required String studentId,
    required int page,
    required bool isVocalRead,
    DateTime? acceptedAt,
    String? expectedCycleId,
  }) async {
    return await _service.updateSelfReadingProgress(
      competitionId: competitionId,
      studentId: studentId,
      page: page,
      isVocalRead: isVocalRead,
      acceptedAt: acceptedAt,
      expectedCycleId: expectedCycleId,
    );
  }

  Future<void> cancelSession({
    required String competitionId,
    required String sessionId,
    required String cancelledBy,
  }) async {
    await _service.cancelSession(
      competitionId: competitionId,
      sessionId: sessionId,
      cancelledBy: cancelledBy,
    );
  }

  Future<void> markStudentJoined({
    required String competitionId,
    required String sessionId,
    required String currentUid,
  }) async {
    await _service.markStudentJoined(
      competitionId: competitionId,
      sessionId: sessionId,
      currentUid: currentUid,
    );
  }

  Future<void> rewardCompetition(String competitionId) async {
    await _service.rewardCompetition(competitionId);
  }

  Future<void> removeDuplicateCompetitions() async {
    await _service.removeDuplicateCompetitions();
  }

  Future<void> deleteCompetition(
    String competitionId, {
    String? userId,
    bool isAdmin = false,
  }) async {
    await _service.deleteCompetition(
      competitionId,
      userId: userId,
      isAdmin: isAdmin,
    );
  }
}
