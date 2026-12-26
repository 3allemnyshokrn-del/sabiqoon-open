part of '../competition_service.dart';

/// Page selection and self-reading progress inside a competition.
extension _CompetitionProgress on CompetitionService {
  Future<RecitationCompetitionLaunchContext> _resolvePageCompetitionStart({
    required String competitionId,
    required String studentId,
    required String type,
    required bool serverFresh,
  }) async {
    final cleanCompetitionId = competitionId.trim();
    final cleanStudentId = studentId.trim();
    if (cleanCompetitionId.isEmpty || cleanStudentId.isEmpty) {
      throw ArgumentError('competitionId and studentId must not be empty');
    }

    final competitionRef = _db
        .collection('competitions')
        .doc(cleanCompetitionId);
    final progressRef = competitionRef
        .collection('progress')
        .doc(cleanStudentId);
    // On an explicit refresh, read competition and progress from the same
    // server snapshot so a renewal cannot mix states between the two reads.
    final (competitionData, progressData) = serverFresh
        ? await _db.runTransaction((transaction) async {
            final competition = await transaction.get(competitionRef);
            final progress = await transaction.get(progressRef);
            return (
              competition.exists ? competition.data() : null,
              progress.exists ? progress.data() : null,
            );
          })
        : await Future.wait([competitionRef.get(), progressRef.get()]).then(
            (snapshots) => (
              snapshots.first.exists ? snapshots.first.data() : null,
              snapshots.last.exists ? snapshots.last.data() : null,
            ),
          );
    if (competitionData == null) {
      throw StateError('المنافسة غير موجودة');
    }
    if (competitionData['type'] != type) {
      throw StateError(
        type == 'hifz' ? 'هذه ليست منافسة حفظ' : 'هذه ليست منافسة تلاوة',
      );
    }

    final endDate = _strictDate(competitionData['endDate']);
    if (endDate == null) {
      throw const FormatException('تاريخ انتهاء المنافسة غير صالح');
    }
    if (competitionData['renewalState'] != null ||
        !isRecitationCompetitionLaunchable(
          rawStatus: competitionData['status'],
          hasStoredStatus: competitionData.containsKey('status'),
          endDate: endDate,
          now: DateTime.now(),
        )) {
      throw StateError('المنافسة غير نشطة');
    }

    final startPage = _strictIntegralInt(competitionData['startPage']);
    final endPage = _strictIntegralInt(competitionData['endPage']);
    if (startPage == null ||
        endPage == null ||
        startPage < 1 ||
        endPage > 604 ||
        startPage > endPage) {
      throw const FormatException('مدى صفحات المنافسة غير صالح');
    }

    final boardsSnapshot = await _db
        .collection('boards')
        .where('pageNumber', isGreaterThanOrEqualTo: startPage)
        .where('pageNumber', isLessThanOrEqualTo: endPage)
        .get();
    final boards = <Board>[];
    for (final doc in boardsSnapshot.docs) {
      try {
        boards.add(Board.fromFirestore(doc.id, doc.data()));
      } catch (_) {
        throw FormatException('بيانات الصفحة غير صالحة: ${doc.id}');
      }
    }

    final completedPages = CompetitionService._completedPagesInCurrentCycle(
      cleanCompetitionId,
      competitionData,
      progressData,
    );

    final pendingBoards = CompetitionService.buildPendingRecitationBoards(
      boards: boards,
      startPage: startPage,
      endPage: endPage,
      rawCompletedPages: completedPages,
    );
    return RecitationCompetitionLaunchContext(
      competitionId: cleanCompetitionId,
      studentId: cleanStudentId,
      orderedBoards: pendingBoards,
      currentBoardIndex: 0,
    );
  }

  List<Query<Map<String, dynamic>>> _competitionCatalogScopes(
    String userId,
    List<String> assistantIds, {
    required bool isAdmin,
  }) {
    final competitions = _db.collection('competitions');
    if (isAdmin) return [competitions];

    final creators = {userId, ...assistantIds}.toList();
    return [
      competitions.where('isGlobal', isEqualTo: true),
      for (var offset = 0; offset < creators.length; offset += 10)
        competitions.where(
          'creatorId',
          whereIn: creators.skip(offset).take(10).toList(),
        ),
    ];
  }

  Future<double> _readCurrentSelfReadingPercent({
    required String competitionId,
    required String studentId,
  }) async {
    try {
      final competitionRef = _db.collection('competitions').doc(competitionId);
      final progressRef = competitionRef.collection('progress').doc(studentId);
      final snapshots = await Future.wait([
        competitionRef.get(),
        progressRef.get(),
      ]);
      final competitionData = snapshots[0].data();
      final progressData = snapshots[1].data();
      if (competitionData == null || progressData == null) return 0.0;

      final startPage = _strictIntegralInt(competitionData['startPage']);
      final endPage = _strictIntegralInt(competitionData['endPage']);
      if (startPage == null || endPage == null || startPage > endPage) {
        return 0.0;
      }
      final rawPages = progressData['completedPages'];
      final completedPages = rawPages is List
          ? rawPages
                .whereType<int>()
                .where((page) => page >= startPage && page <= endPage)
                .toSet()
          : <int>{};
      return (completedPages.length / (endPage - startPage + 1)) * 100.0;
    } catch (_) {
      return 0.0;
    }
  }

  Future<({bool didBecomeComplete, double newPercent})>
  _updateSelfReadingProgressAttempt({
    required String competitionId,
    required String studentId,
    required int page,
    required bool isVocalRead,
    DateTime? acceptedAt,
    String? expectedCycleId,
    required bool allowCycleReset,
  }) async {
    try {
      try {
        // acceptedAt stays in the public API for existing callers; the server
        // uses its own clock and never receives a client timestamp.
        final response =
            await FirebaseFunctions.instanceFor(
              region: 'us-central1',
            ).httpsCallable('recordCompetitionReading').call(<String, dynamic>{
              'competitionId': competitionId,
              'page': page,
              'isVocalRead': isVocalRead,
              'expectedCycleId': expectedCycleId,
            });
        final data = response.data;
        if (data is! Map || data['credited'] is! bool) {
          throw StateError('استجابة تسجيل صفحة المنافسة غير صالحة');
        }
        if (data['credited'] == false) {
          if (kDebugMode) {
            debugPrint(
              'COMP_CREDIT service code=credited:false competition=$competitionId',
            );
          }
          return (
            didBecomeComplete: false,
            newPercent: await _readCurrentSelfReadingPercent(
              competitionId: competitionId,
              studentId: studentId,
            ),
          );
        }
        if (data['didBecomeComplete'] is! bool || data['newPercent'] is! num) {
          throw StateError('نتيجة تقدم المنافسة غير مكتملة');
        }
        return (
          didBecomeComplete: data['didBecomeComplete'] as bool,
          newPercent: (data['newPercent'] as num).toDouble(),
        );
      } on FirebaseFunctionsException catch (error) {
        if (isCompetitionProgressReviewRequired(error)) rethrow;
        final message = error.message ?? '';
        if (error.code == 'failed-precondition' &&
            message.contains('cycle_mismatch')) {
          final details = error.details;
          final rawCycleId = details is Map ? details['cycleId'] : null;
          if (rawCycleId is String && rawCycleId.trim().isNotEmpty) {
            if (kDebugMode) {
              debugPrint(
                'COMP_CREDIT service code=failed-precondition-cycle_mismatch competition=$competitionId',
              );
            }
            throw _CompetitionProgressCycleMismatch(rawCycleId.trim());
          }
        }
        if (error.code == 'failed-precondition' ||
            error.code == 'invalid-argument') {
          if (kDebugMode) {
            debugPrint(
              'COMP_CREDIT service code=${error.code} competition=$competitionId',
            );
          }
          return (
            didBecomeComplete: false,
            newPercent: await _readCurrentSelfReadingPercent(
              competitionId: competitionId,
              studentId: studentId,
            ),
          );
        }
        rethrow;
      }
    } on _CompetitionProgressCycleMismatch catch (mismatch) {
      if (!allowCycleReset) {
        if (kDebugMode) {
          debugPrint(
            'COMP_CREDIT service code=cycle-repair-fallback competition=$competitionId',
          );
        }
        return (
          didBecomeComplete: false,
          newPercent: await _readCurrentSelfReadingPercent(
            competitionId: competitionId,
            studentId: studentId,
          ),
        );
      }
      if (kDebugMode) {
        debugPrint(
          'COMP_CREDIT service code=cycle-repair competition=$competitionId',
        );
      }
      final response =
          await FirebaseFunctions.instanceFor(
            region: 'us-central1',
          ).httpsCallable('resetCompetitionCycleProgress').call({
            'competitionId': competitionId,
            'expectedCycleId': mismatch.cycleId,
          });
      final result = response.data;
      if (result is Map &&
          result['reset'] == false &&
          result['alreadyCurrent'] != true) {
        return (
          didBecomeComplete: false,
          newPercent: await _readCurrentSelfReadingPercent(
            competitionId: competitionId,
            studentId: studentId,
          ),
        );
      }
      return _updateSelfReadingProgressAttempt(
        competitionId: competitionId,
        studentId: studentId,
        page: page,
        isVocalRead: isVocalRead,
        acceptedAt: acceptedAt,
        expectedCycleId: expectedCycleId,
        allowCycleReset: false,
      );
    }
  }
}
