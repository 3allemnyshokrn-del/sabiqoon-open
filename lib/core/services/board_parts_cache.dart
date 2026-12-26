import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

import '../models/board.dart';
import '../offline/hive_boxes.dart';

class PartBoardsResult {
  const PartBoardsResult(this.boardsByPart, {required this.trusted});

  final Map<int, List<Board>> boardsByPart;
  final bool trusted;
}

class BoardCatalogVersion {
  const BoardCatalogVersion(this._epoch, this._parts);

  final int _epoch;
  final Map<String, dynamic> _parts;

  String stamp(int part) => '$_epoch:${_parts['$part'] ?? 0}';

  static bool same(BoardCatalogVersion? a, BoardCatalogVersion? b) {
    if (a == null || b == null) return a == null && b == null;
    return a._epoch == b._epoch && mapEquals(a._parts, b._parts);
  }
}

class _CatalogReads {
  final invalidations = StreamController<void>.broadcast();
  DateTime? expiresAt;
  Future<BoardCatalogVersion?>? version;
  Future<PartBoardsResult>? catalog;
}

class BoardPartsCache {
  BoardPartsCache(this._firestore, {Box<Map>? box}) : _box = box;

  static const _versionLifetime = Duration(minutes: 5);
  static final _catalogParts = {for (var part = 1; part <= 30; part++) part};
  static final _readsByFirestore = Expando<_CatalogReads>();

  final FirebaseFirestore _firestore;
  final Box<Map>? _box;

  _CatalogReads get _reads => _readsByFirestore[_firestore] ??= _CatalogReads();

  static DocumentReference<Map<String, dynamic>> versionRef(
    FirebaseFirestore firestore,
  ) => firestore.collection('metadata').doc('boards_catalog');

  static void invalidateVersion(FirebaseFirestore firestore) {
    final reads = _readsByFirestore[firestore];
    if (reads == null) return;
    reads.version = null;
    reads.catalog = null;
    reads.invalidations.add(null);
  }

  Future<BoardCatalogVersion?>? get currentVersionRead {
    final reads = _reads;
    final expiry = reads.expiresAt;
    return expiry != null && DateTime.now().isBefore(expiry)
        ? reads.version
        : null;
  }

  Future<BoardCatalogVersion?> readVersion() {
    final current = currentVersionRead;
    if (current != null) return current;
    final reads = _reads;
    reads.expiresAt = DateTime.now().add(_versionLifetime);
    reads.catalog = null;
    return reads.version = _readVersionFromServer();
  }

  Future<BoardCatalogVersion?> _readVersionFromServer() async {
    try {
      final snapshot = await versionRef(
        _firestore,
      ).get(const GetOptions(source: Source.server));
      final data = snapshot.data();
      final epoch = data?['epoch'];
      if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
        return null;
      }
      // The document appears with the first admin edit, which bumps the edited
      // part. Until then the catalog is at its initial version; refusing to
      // cache here would download every board again on each refresh.
      if (!snapshot.exists) return const BoardCatalogVersion(0, {});
      if (epoch is! int) return null;
      final parts = data?['parts'] as Map<String, dynamic>?;
      return BoardCatalogVersion(epoch, parts ?? const {});
    } catch (_) {
      return null;
    }
  }

  Future<PartBoardsResult> load(Set<int> parts) => _load(parts, readVersion());

  Future<PartBoardsResult> _load(
    Set<int> parts,
    Future<BoardCatalogVersion?> versionRead,
  ) async {
    final version = await versionRead;
    final boards = <int, List<Board>>{};
    Box<Map>? box;
    if (version != null) {
      try {
        box = _box ?? Hive.box<Map>(HiveBoxes.boardParts);
        for (final part in parts) {
          final entry = box.get(part);
          if (entry?['stamp'] != version.stamp(part)) continue;
          final docs = entry!['docs'] as Map;
          boards[part] = [
            for (final doc in docs.entries)
              Board.fromFirestore(
                doc.key as String,
                Map<String, dynamic>.from(doc.value as Map),
              ),
          ];
        }
      } catch (_) {
        box = null;
        boards.clear();
      }
    }

    final misses = parts.where((part) => !boards.containsKey(part)).toList();
    final entries = <int, Map>{};
    var trusted = true;
    for (var start = 0; start < misses.length; start += 10) {
      final chunk = misses.skip(start).take(10).toList();
      final snapshot = await _firestore
          .collection('boards')
          .where('partId', whereIn: chunk)
          .get();
      final fromServer =
          !snapshot.metadata.isFromCache && !snapshot.metadata.hasPendingWrites;
      trusted = trusted && fromServer;
      final docsByPart = {for (final part in chunk) part: <String, dynamic>{}};
      for (final doc in snapshot.docs) {
        final data = doc.data();
        docsByPart[data['partId']]?[doc.id] = data;
      }
      for (final part in chunk) {
        final docs = docsByPart[part]!;
        boards[part] = [
          for (final doc in docs.entries)
            Board.fromFirestore(doc.key, doc.value as Map<String, dynamic>),
        ];
        if (box != null && version != null && fromServer) {
          entries[part] = {
            'stamp': version.stamp(part),
            'docs': _hiveValue(docs),
          };
        }
      }
    }
    if (entries.isNotEmpty && identical(_reads.version, versionRead)) {
      try {
        await box!.putAll(entries);
      } catch (_) {
        // The Firestore result remains usable when Hive cannot store it.
      }
    }

    for (final part in boards.values) {
      part.sort((a, b) => a.boardId.compareTo(b.boardId));
    }
    return PartBoardsResult({
      for (final part in parts) part: boards[part]!,
    }, trusted: trusted);
  }

  static Object? _hiveValue(Object? value) => switch (value) {
    Timestamp timestamp => timestamp.toDate(),
    Map map => map.map((key, value) => MapEntry(key, _hiveValue(value))),
    List list => list.map(_hiveValue).toList(),
    _ => value,
  };

  Future<PartBoardsResult> _loadCatalog() {
    final reads = _reads;
    final version = readVersion();
    final pending = reads.catalog;
    if (pending != null) return pending;
    late final Future<PartBoardsResult> request;
    request = _load(_catalogParts, version).whenComplete(() {
      if (identical(reads.catalog, request)) reads.catalog = null;
    });
    return reads.catalog = request;
  }

  Stream<PartBoardsResult> watchCatalog() => Stream.multi((controller) {
    Future<PartBoardsResult>? latest;
    Timer? timer;
    void refresh() {
      final request = _loadCatalog();
      latest = request;
      timer?.cancel();
      timer = Timer(_reads.expiresAt!.difference(DateTime.now()), refresh);
      unawaited(
        request.then(
          (result) {
            if (identical(latest, request)) controller.add(result);
          },
          onError: (Object error, StackTrace stack) {
            if (identical(latest, request)) controller.addError(error, stack);
          },
        ),
      );
    }

    final changes = _reads.invalidations.stream.listen((_) => refresh());
    controller.onCancel = () {
      latest = null;
      timer?.cancel();
      return changes.cancel();
    };
    refresh();
  }, isBroadcast: true);
}
