part of '../competition_service.dart';

class _TadabburManifestPageRef {
  final int pageNumber;
  final String boardDocId;
  final String docId;
  final Map<String, dynamic> data;

  const _TadabburManifestPageRef({
    required this.pageNumber,
    required this.boardDocId,
    required this.docId,
    required this.data,
  });
}

/// One session scan of a cycle manifest from a starting page.
///
/// The page list, cursor and exhausted flag live together so a launch only
/// ever advances the scan it started with; a reset swaps in a new object
/// instead of clearing state an in-flight launch is still writing.
class _TadabburManifestScan {
  _TadabburManifestScan(this.start);

  /// The page the manifest query started from; the scan holds every manifest
  /// page from here up to [cursor], so it serves any first open page >= it.
  final int start;
  final List<_TadabburManifestPageRef> pages = [];
  QueryDocumentSnapshot<Map<String, dynamic>>? cursor;
  bool exhausted = false;

  /// True while every query on this scan was served by the server.
  bool fromServer = true;
}

bool isRecitationCompetitionLaunchable({
  required Object? rawStatus,
  required bool hasStoredStatus,
  required DateTime? endDate,
  required DateTime now,
}) {
  if (endDate == null || now.isAfter(endDate)) return false;
  if (!hasStoredStatus || rawStatus == null) return true;
  return rawStatus is String && rawStatus == 'active';
}

class RecitationRequestTarget {
  final int pageToStart;
  final List<int> missingPages;
  const RecitationRequestTarget({
    required this.pageToStart,
    required this.missingPages,
  });
}

DateTime? _strictDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}

int? _strictIntegralInt(Object? value) {
  if (value is int) return value;
  if (value is num &&
      value.isFinite &&
      value.toDouble() == value.toInt().toDouble()) {
    return value.toInt();
  }
  return null;
}
