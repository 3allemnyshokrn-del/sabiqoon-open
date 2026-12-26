import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../../core/models/competition.dart';

bool isDeletedCompetitor(String uid) =>
    RegExp(r'(^|-)deleted-[a-f0-9]{32}$').hasMatch(uid);

class CompetitionStanding {
  final String userId;
  final int? rank;
  final int completedPages;
  final double percent;
  final double? quality;
  final Map<String, int> severity;
  final bool isCreator;

  const CompetitionStanding({
    required this.userId,
    this.rank,
    this.completedPages = 0,
    this.percent = 0,
    this.quality,
    this.severity = const {},
    this.isCreator = false,
  });

  CompetitionStanding _withRank(int? position) => CompetitionStanding(
    userId: userId,
    rank: position,
    completedPages: completedPages,
    percent: percent,
    quality: quality,
    severity: severity,
    isCreator: isCreator,
  );

  static CompetitionStanding? fromData(
    Competition competition,
    String uid,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final cycle = (data['cycleId'] as String?)?.trim();
    if ((cycle == null || cycle.isEmpty ? competition.id : cycle) !=
        competition.cycleId) {
      return null;
    }
    final pages = (data['completedPages'] as List? ?? const [])
        .whereType<num>()
        .map((page) => page.toInt())
        .where(
          (page) =>
              page >= competition.startPage && page <= competition.endPage,
        )
        .toSet();
    final scores = data['pageScores'] as Map?;
    final accreditedScores = pages
        .map((page) => scores?['$page'])
        .whereType<num>()
        .map((score) => score.toDouble())
        .toList();
    final sessionCount = (data['qualitySessionCount'] as num?)?.toInt() ?? 0;
    final double? quality = sessionCount > 0
        ? (data['qualityScoreAccumulated'] as num?)?.toDouble()
        : pages.isNotEmpty && accreditedScores.length == pages.length
        ? accreditedScores.reduce((a, b) => a + b) / accreditedScores.length
        : null;
    final severity = data['severityAccumulated'] as Map? ?? const {};
    final count = competition.type == 'tadabbur'
        ? (competition.tadabburEligiblePagesCount ?? 0)
        : competition.endPage - competition.startPage + 1;
    return CompetitionStanding(
      userId: uid,
      completedPages: pages.length,
      percent: count > 0 ? (pages.length / count * 100).clamp(0, 100) : 0,
      quality: quality,
      severity: {
        for (final entry in severity.entries)
          if (entry.value is num) '${entry.key}': (entry.value as num).toInt(),
      },
      isCreator: uid == competition.creatorId,
    );
  }
}

class CompetitionStandingsPage {
  final List<CompetitionStanding> entries;
  final Object? cursor;
  final bool hasMore;
  final bool hasCalculatedRanks;
  const CompetitionStandingsPage(
    this.entries, {
    this.cursor,
    this.hasMore = false,
    this.hasCalculatedRanks = false,
  });
}

abstract class CompetitionStandingsSource {
  static const pageSize = 50;
  Stream<CompetitionStandingsPage> watchLeaders();
  Stream<CompetitionStanding?> watchFirstPlace();
  Stream<CompetitionStanding?> watchUser(
    String uid, {
    bool refreshRankPeriodically = true,
  });
  Future<CompetitionStandingsPage> loadMore(Object cursor);
  Future<String> userName(String uid);
}

class _StandingsCursor {
  final DocumentSnapshot<Map<String, dynamic>> document;
  final int offset;
  const _StandingsCursor(this.document, this.offset);
}

class FirestoreCompetitionStandings implements CompetitionStandingsSource {
  static const defaultRankRefreshInterval = Duration(minutes: 5);

  final Competition competition;
  final FirebaseFirestore db;
  final Future<int?> Function(String competitionId)? rankResolver;
  final Duration rankRefreshInterval;
  final Map<String, Future<String>> _names = {};

  FirestoreCompetitionStandings(
    this.competition, {
    FirebaseFirestore? firestore,
    this.rankResolver,
    this.rankRefreshInterval = defaultRankRefreshInterval,
  }) : db = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _progress =>
      db.collection('competitions').doc(competition.id).collection('progress');

  Query<Map<String, dynamic>> get _leaders => _progress
      .where('cycleId', isEqualTo: competition.cycleId)
      .orderBy('rankScore', descending: true)
      .orderBy('completedCount', descending: true)
      .orderBy('rankTieAt')
      .orderBy(FieldPath.documentId)
      .limit(CompetitionStandingsSource.pageSize);

  Query<Map<String, dynamic>> get _firstPlace => _progress
      .where('cycleId', isEqualTo: competition.cycleId)
      .orderBy('rankScore', descending: true)
      .orderBy('completedCount', descending: true)
      .orderBy('rankTieAt')
      .orderBy(FieldPath.documentId)
      .limit(1);

  CompetitionStandingsPage _page(
    QuerySnapshot<Map<String, dynamic>> snapshot, {
    int offset = 0,
  }) {
    final entries = snapshot.docs
        .map(
          (document) => CompetitionStanding.fromData(
            competition,
            document.id,
            document.data(),
          ),
        )
        .whereType<CompetitionStanding>()
        .toList();
    // The trusted reward flow writes completed and isRewarded atomically after
    // committing awards. Keep those final ranks visible past endDate; an
    // expired active board is still provisional and must not calculate ranks.
    final isCommittedFinalBoard = competition.status == 'completed';
    final isOpenCurrentBoard =
        competition.status == 'active' &&
        competition.endDate.isAfter(DateTime.now());
    final canCalculateCurrentRanks =
        entries.isNotEmpty &&
        !snapshot.metadata.isFromCache &&
        !snapshot.metadata.hasPendingWrites &&
        !competition.isRenewing &&
        (isCommittedFinalBoard || isOpenCurrentBoard);
    final hasMore = snapshot.docs.length == CompetitionStandingsSource.pageSize;
    return CompetitionStandingsPage(
      canCalculateCurrentRanks
          ? List.generate(
              entries.length,
              (index) => entries[index]._withRank(offset + index + 1),
            )
          : entries,
      cursor: snapshot.docs.isEmpty
          ? null
          : _StandingsCursor(snapshot.docs.last, offset + entries.length),
      hasMore: hasMore,
      hasCalculatedRanks: canCalculateCurrentRanks,
    );
  }

  @override
  Stream<CompetitionStandingsPage> watchLeaders() =>
      _leaders.snapshots().map(_page);

  @override
  Stream<CompetitionStanding?> watchFirstPlace() =>
      _firstPlace.snapshots().map((snapshot) {
        if (snapshot.docs.isEmpty) return null;
        final document = snapshot.docs.first;
        return CompetitionStanding.fromData(
          competition,
          document.id,
          document.data(),
        )?._withRank(1);
      });

  @override
  Stream<CompetitionStanding?> watchUser(
    String uid, {
    bool refreshRankPeriodically = true,
  }) {
    final controller = StreamController<CompetitionStanding?>();
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? progressSub;
    Timer? refreshTimer;
    var isResolving = false;
    var refreshQueued = false;
    var disposed = false;
    int? lastRank;
    var hasResolvedRank = false;

    Future<void> resolve([
      DocumentSnapshot<Map<String, dynamic>>? suppliedSnapshot,
    ]) async {
      if (disposed) return;
      if (isResolving) {
        refreshQueued = true;
        return;
      }
      isResolving = true;
      try {
        final document = suppliedSnapshot ?? await _progress.doc(uid).get();
        final standing = CompetitionStanding.fromData(
          competition,
          uid,
          document.data(),
        );
        if (standing == null) {
          lastRank = null;
          if (!controller.isClosed) controller.add(null);
          return;
        }

        // A participant's position can change when another participant makes
        // progress. Refresh the aggregate rank at a low cadence while this
        // card is actually subscribed, instead of listening to the full board.
        if (refreshRankPeriodically || !hasResolvedRank) {
          try {
            if (rankResolver != null) {
              lastRank = await rankResolver!(competition.id);
            } else {
              final response =
                  await FirebaseFunctions.instanceFor(region: 'us-central1')
                      .httpsCallable('getCompetitionStanding')
                      .call({'competitionId': competition.id});
              final result = response.data;
              lastRank = result is Map && result['ready'] == true
                  ? (result['rank'] as num?)?.toInt()
                  : null;
            }
            hasResolvedRank = true;
          } catch (_) {
            // Preserve the last confirmed rank during a temporary callable
            // failure; an eligible periodic refresh will retry.
          }
        }
        if (!controller.isClosed) controller.add(standing._withRank(lastRank));
      } catch (error, stackTrace) {
        if (!controller.isClosed) controller.addError(error, stackTrace);
      } finally {
        isResolving = false;
        if (!disposed && refreshQueued) {
          refreshQueued = false;
          unawaited(resolve());
        }
      }
    }

    controller.onListen = () {
      progressSub = _progress
          .doc(uid)
          .snapshots()
          .listen(
            (snapshot) => unawaited(resolve(snapshot)),
            onError: controller.addError,
          );
      if (refreshRankPeriodically) {
        refreshTimer = Timer.periodic(
          rankRefreshInterval,
          (_) => unawaited(resolve()),
        );
      }
    };
    controller.onCancel = () {
      disposed = true;
      refreshTimer?.cancel();
      return progressSub?.cancel();
    };
    return controller.stream;
  }

  @override
  Future<CompetitionStandingsPage> loadMore(Object cursor) async {
    final page = cursor as _StandingsCursor;
    final snapshot = await _leaders.startAfterDocument(page.document).get();
    return _page(snapshot, offset: page.offset);
  }

  @override
  Future<String> userName(String uid) => _names.putIfAbsent(uid, () async {
    if (isDeletedCompetitor(uid)) return 'حساب محذوف';
    try {
      final data = (await db.collection('publicProfiles').doc(uid).get())
          .data();
      final username = data?['username'];
      return username is String && username.trim().isNotEmpty
          ? username.trim()
          : 'متنافس';
    } catch (_) {
      return 'متنافس';
    }
  });
}
