import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../core/services/services.dart';
import '../core/models/models.dart';

class SessionProvider extends ChangeNotifier {
  final FirestoreService _firestoreService = FirestoreService();

  Session? _activeSession;
  Session? get activeSession => _activeSession;

  StreamSubscription<Session?>? _sessionSubscription;
  String? _listenedSessionId;
  int _ownTerminalWrites = 0;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _recitationRequestSubscription;

  bool get isInLiveSession =>
      _activeSession != null && _activeSession?.status == SessionStatus.active;

  bool get isEditMode => isInLiveSession && _isAssistantInSession;

  bool _isAssistantInSession = false;
  bool get isAssistantInSession => _isAssistantInSession;

  String? get studentUid => _activeSession?.studentUid;
  String? get currentBoardDocId => _activeSession?.boardDocId;
  // For new recitation flow
  RecitationRequest? _activeRecitationRequest;
  RecitationRequest? get activeRecitationRequest => _activeRecitationRequest;
  String? _recitationSessionId;
  String? get recitationSessionId => _recitationSessionId;

  Future<String> requestSession({
    required String studentUid,
    required String assistantUid,
    String? boardDocId,
    int? partId,
    DateTime? proposedTime,
    String? message,
  }) async {
    return await _firestoreService.createSession(
      studentUid: studentUid,
      assistantUid: assistantUid,
      boardDocId: boardDocId,
      partId: partId,
      proposedTime: proposedTime,
      message: message,
    );
  }

  Future<void> acceptSession(String sessionId) async {
    await _firestoreService.acceptSession(sessionId);
    _activeSession = await _getSession(sessionId);
    _isAssistantInSession = true;
    notifyListeners();
  }

  Future<void> rejectSession(String sessionId) async {
    await _firestoreService.rejectSession(sessionId);
  }

  Future<void> rescheduleSession({
    required String sessionId,
    required DateTime proposedTime,
  }) async {
    await _firestoreService.rescheduleSession(
      sessionId: sessionId,
      proposedTime: proposedTime,
    );
    _activeSession = await _getSession(sessionId);
    notifyListeners();
  }

  Future<void> studentAcceptReschedule(String sessionId) async {
    await _firestoreService.studentAcceptReschedule(sessionId);
    _activeSession = await _getSession(sessionId);
    notifyListeners();
  }

  Future<void> cancelSession({
    required String sessionId,
    required String cancelledBy,
  }) async {
    await _writeTerminalState(
      sessionId,
      () => _firestoreService.cancelSession(
        sessionId: sessionId,
        cancelledBy: cancelledBy,
      ),
    );
    _activeSession = null;
    _isAssistantInSession = false;
    notifyListeners();
  }

  Future<bool> endSession({
    required String sessionId,
    String? notes,
    int totalMistakes = 0,
    int criticalMistakes = 0,
    List<String> completedBoardDocIds = const [],
  }) async {
    final recurringRenewed = await _writeTerminalState(
      sessionId,
      () => _firestoreService.endSession(
        sessionId: sessionId,
        notes: notes,
        totalMistakes: totalMistakes,
        criticalMistakes: criticalMistakes,
        completedBoardDocIds: completedBoardDocIds,
      ),
    );

    _activeSession = null;
    _isAssistantInSession = false;
    notifyListeners();
    return recurringRenewed;
  }

  Future<void> updateSessionBoardIndex(String sessionId, int newIndex) async {
    await FirebaseFirestore.instance
        .collection('sessions')
        .doc(sessionId)
        .update({'currentBoardIndex': newIndex});
  }

  /// While this device's own completion or cancel is unacknowledged, the
  /// listener must stay: the server can still reject it and roll it back.
  Future<T> _writeTerminalState<T>(
    String sessionId,
    Future<T> Function() write,
  ) async {
    _ownTerminalWrites++;
    try {
      final result = await write();
      if (_listenedSessionId == sessionId) _sessionSubscription?.cancel();
      return result;
    } finally {
      _ownTerminalWrites--;
    }
  }

  void _stopListeningIfOver(
    Session? session,
    StreamSubscription<Session?>? subscription,
  ) {
    if (_ownTerminalWrites > 0) return;
    if (session?.status != SessionStatus.completed &&
        session?.status != SessionStatus.cancelled) {
      return;
    }
    // A listener callback may have started listening to another session.
    if (identical(_sessionSubscription, subscription)) subscription?.cancel();
  }

  void listenToSession(String sessionId, String currentUid) {
    _listenedSessionId = sessionId;
    _sessionSubscription?.cancel();
    _sessionSubscription = _firestoreService
        .sessionStream(sessionId)
        .listen(
          (session) {
            debugPrint(
              'DEBUG_SESSION: stream received session status=${session?.status} activeSession was=${_activeSession?.status}',
            );
            _activeSession = session;
            _isAssistantInSession = session?.assistantUid == currentUid;
            final subscription = _sessionSubscription;
            notifyListeners();
            _stopListeningIfOver(session, subscription);
          },
          onError: (error) {
            debugPrint('DEBUG_SESSION: STREAM ERROR: $error');
          },
          onDone: () {
            debugPrint('DEBUG_SESSION: STREAM DONE');
            // إعادة الاشتراك إذا انتهى الـ stream فجأة
            _sessionSubscription = _firestoreService
                .sessionStream(sessionId)
                .listen(
                  (session) {
                    debugPrint(
                      'DEBUG_SESSION: reconnected stream status=${session?.status}',
                    );
                    _activeSession = session;
                    _isAssistantInSession = session?.assistantUid == currentUid;
                    final subscription = _sessionSubscription;
                    notifyListeners();
                    _stopListeningIfOver(session, subscription);
                  },
                  onError: (error) {
                    debugPrint(
                      'DEBUG_SESSION: reconnected STREAM ERROR: $error',
                    );
                  },
                  onDone: () {
                    debugPrint('DEBUG_SESSION: reconnected STREAM DONE');
                  },
                );
          },
        );
  }

  void clearSession() {
    _sessionSubscription?.cancel();
    _recitationRequestSubscription?.cancel();
    _activeSession = null;
    _isAssistantInSession = false;
    _recitationSessionId = null;
    _activeRecitationRequest = null;
    notifyListeners();
  }

  Future<Session?> _getSession(String sessionId) async {
    var snapshot = await FirebaseFirestore.instance
        .collection('sessions')
        .doc(sessionId)
        .get();
    if (!snapshot.exists) return null;
    return Session.fromFirestore(snapshot.id, snapshot.data()!);
  }

  // ===== Direct Tap-to-Request Methods =====

  Future<String> createDirectRequest({
    required String studentUid,
    required String assistantUid,
    required String studentName,
  }) async {
    return await _firestoreService.createRequest(
      studentUid: studentUid,
      assistantUid: assistantUid,
      studentName: studentName,
    );
  }

  Future<String> acceptDirectRequest({
    required String requestId,
    required String studentUid,
    required String assistantUid,
    required String assistantName,
    int? partId,
  }) async {
    final sessionId = await _firestoreService.acceptRequest(
      requestId: requestId,
      studentUid: studentUid,
      assistantUid: assistantUid,
      assistantName: assistantName,
      partId: partId,
    );
    _activeSession = await _getSession(sessionId);
    _isAssistantInSession = true;
    notifyListeners();
    return sessionId;
  }

  Future<void> cancelDirectRequest(String requestId) async {
    await _firestoreService.cancelRequest(requestId);
  }

  Stream<List<StudentRequest>> pendingRequestsForAssistant(
    String assistantUid,
  ) {
    return _firestoreService.pendingRequestsForAssistant(assistantUid);
  }

  Stream<StudentRequest?> activeRequestForStudent(String studentUid) {
    return _firestoreService.activeRequestForStudent(studentUid);
  }

  // ===== Recitation Request Methods (New Flow) =====

  Future<String> createRecitationRequest({
    required String studentUid,
    required String studentName,
    required List<RequestSegment> segments,
    required String sessionType,
    String? targetAssistantUid,
    int totalPages = 0,
    DateTime? availableUntil,
    DateTime? scheduledAt,
    bool isRecurring = false,
    List<int>? recurringDays,
    String? competitionId,
    bool planDerived = false,
    String? planId,
    String planType = 'memorization',
    String planSelectionMode = 'none',
  }) async {
    final id = await _firestoreService.createRecitationRequest(
      studentUid: studentUid,
      studentName: studentName,
      segments: segments,
      sessionType: sessionType,
      targetAssistantUid: targetAssistantUid,
      totalPages: totalPages,
      availableUntil: availableUntil,
      scheduledAt: scheduledAt,
      isRecurring: isRecurring,
      recurringDays: recurringDays,
      competitionId: competitionId,
      planDerived: planDerived,
      planId: planId,
      planType: planType,
      planSelectionMode: planSelectionMode,
    );
    return id;
  }

  Future<String?> findActiveRecitationRequest(String userId) =>
      _firestoreService.findActiveRecitationRequest(userId);

  Future<void> cancelActiveRecitationRequest(
    String token, {
    required String actingUid,
  }) => _firestoreService.cancelActiveRecitationRequest(
    token,
    actingUid: actingUid,
  );

  Future<void> claimRecitationRequest({
    required String requestId,
    required String assistantUid,
    required String assistantName,
  }) async {
    await _firestoreService.claimRecitationRequest(
      requestId: requestId,
      assistantUid: assistantUid,
      assistantName: assistantName,
    );
  }

  Future<String> studentAcceptsHelper({
    required String requestId,
    required String studentUid,
    required String assistantUid,
  }) async {
    final sessionId = await _firestoreService.studentAcceptsHelper(
      requestId: requestId,
      studentUid: studentUid,
      assistantUid: assistantUid,
    );
    _activeSession = await _getSession(sessionId);
    _recitationSessionId = sessionId;
    notifyListeners();
    return sessionId;
  }

  Future<void> studentRejectsHelper({
    required String requestId,
    required String rejectedAssistantUid,
  }) async {
    await _firestoreService.studentRejectsHelper(
      requestId: requestId,
      rejectedAssistantUid: rejectedAssistantUid,
    );
  }

  Future<void> assistantRejectsHelper({
    required String requestId,
    required String assistantUid,
  }) async {
    await _firestoreService.assistantRejectsHelper(
      requestId: requestId,
      assistantUid: assistantUid,
    );
  }

  Future<void> cancelRecitationRequest(String requestId) async {
    await _firestoreService.cancelRecitationRequest(requestId);
  }

  Stream<List<RecitationRequest>> upcomingScheduledSessionsForUser(
    String uid, {
    DateTime? from,
  }) {
    return _firestoreService.upcomingScheduledSessionsForUser(uid, from: from);
  }

  Stream<List<RecitationRequest>> openRecitationRequestsForStudent(
    String studentUid,
  ) => _firestoreService.openRecitationRequestsForStudent(studentUid);

  Stream<RecitationRequest?> recitationRequestForStudent(String studentUid) {
    return _firestoreService.recitationRequestForStudent(studentUid);
  }

  void listenToRecitationRequest(String requestId) {
    _recitationRequestSubscription?.cancel();
    _recitationRequestSubscription = FirebaseFirestore.instance
        .collection('recitationRequests')
        .doc(requestId)
        .snapshots()
        .listen((snapshot) {
          if (!snapshot.exists) return;
          final data = snapshot.data()!;
          _activeRecitationRequest = RecitationRequest.fromFirestore(
            snapshot.id,
            data,
          );
          // Expiry and promotion belong to the scheduler, never a client timer.
        });
  }

  @override
  void dispose() {
    _sessionSubscription?.cancel();
    _recitationRequestSubscription?.cancel();
    super.dispose();
  }
}
