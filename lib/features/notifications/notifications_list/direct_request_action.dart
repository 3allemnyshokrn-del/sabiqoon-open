part of '../notifications_screen.dart';

const _requestUnavailable = 'هذا الطلب لم يعد متاحاً';

@visibleForTesting
String directRequestErrorMessage(Object error) {
  if (error is RecitationRequestCancelledException ||
      error.toString().contains('الطلب غير موجود') ||
      error.toString().contains('تم بدء الجلسة')) {
    return _requestUnavailable;
  }
  return 'حدث خطأ أثناء معالجة الطلب، يرجى المحاولة مرة أخرى.';
}

/// What tapping a direct recitation request notification should do.
enum DirectRequestTapAction {
  appointment,
  unavailable,

  /// This assistant accepted and the student has not confirmed yet.
  openWaitingScreen,

  /// This assistant holds the request; enter only if its session is live.
  openWaitingScreenIfSessionLive,

  /// Another assistant accepted or booked it.
  alreadyTaken,

  /// Not taken yet: try to accept it (or follow the legacy path).
  proceed,
}

@visibleForTesting
DirectRequestTapAction directRequestTapAction(
  Map<String, dynamic> data,
  String currentUid,
) {
  final status = data['status'] as String?;
  if (recitationUnavailable(data, DateTime.now())) {
    return DirectRequestTapAction.unavailable;
  }
  if (status == 'scheduled_accepted' && data['claimedBy'] == currentUid) {
    return DirectRequestTapAction.appointment;
  }
  final pending = data['pendingAcceptance'];
  final hasSegments = data.containsKey('segments');
  if (pending is Map &&
      pending['expiresAt'] is Timestamp &&
      !(pending['expiresAt'] as Timestamp).toDate().isAfter(DateTime.now())) {
    return DirectRequestTapAction.unavailable;
  }
  if (hasSegments &&
      status == 'open' &&
      pending is Map &&
      pending['assistantUid'] == currentUid) {
    return DirectRequestTapAction.openWaitingScreen;
  }
  if (hasSegments && status == 'claimed' && data['claimedBy'] == currentUid) {
    return DirectRequestTapAction.openWaitingScreenIfSessionLive;
  }
  if (status == 'claimed' ||
      status == 'accepted' ||
      status == 'scheduled_accepted' ||
      pending != null) {
    return DirectRequestTapAction.alreadyTaken;
  }
  return DirectRequestTapAction.proceed;
}

/// Where a competition request notification opens.
///
/// Every recipient (the student's assistants, or the competitors on the peers
/// route) lands on that one request. A "my assistants" request reaches
/// assistants who may not see a private competition, so the request screen
/// works from the session document alone; it offers the competition when the
/// user can see it. A malformed reference (no session id; no sender writes
/// one) returns null and the tap says the request is no longer available,
/// rather than risking the private competition's "not found" screen.
@visibleForTesting
Widget? competitionSessionRequestDestination(String? referenceId) {
  final reference = parseCompetitionRequestReference(referenceId);
  if (reference == null) return null;
  return CompetitionRequestScreen(
    competitionId: reference.competitionId,
    sessionId: reference.sessionId,
  );
}

Future<List<Board>> competitionSessionBoards(
  FirebaseFirestore db,
  int startPage,
  int endPage,
  List<int>? requiredPages,
) async {
  final boards = db.collection('boards');
  final pages = requiredPages
      ?.where((page) => page >= startPage && page <= endPage)
      .toSet()
      .toList();
  final result = <Board>[];
  Future<void> append(Query<Map<String, dynamic>> query) async {
    final snapshot = await query.get();
    result.addAll(
      snapshot.docs.map((d) => Board.fromFirestore(d.id, d.data())),
    );
  }

  if (pages == null) {
    await append(
      boards
          .where('pageNumber', isGreaterThanOrEqualTo: startPage)
          .where('pageNumber', isLessThanOrEqualTo: endPage),
    );
  } else {
    for (var i = 0; i < pages.length; i += 10) {
      await append(
        boards.where('pageNumber', whereIn: pages.skip(i).take(10).toList()),
      );
    }
  }
  result.sort((a, b) => (a.pageNumber ?? 0).compareTo(b.pageNumber ?? 0));
  return result;
}
