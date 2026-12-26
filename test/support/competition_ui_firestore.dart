// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Read-only SDK boundary. Any attempted write throws instead of being ignored.
class CompetitionUiFirestore implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> documents = {};
  final List<String> calls = [];

  /// Reads of these document paths wait for the completer.
  final Map<String, Completer<void>> holds = {};
  bool fromCache = false;
  bool hasPendingWrites = false;

  /// Query listeners on these collection paths fail with the given error.
  final Map<String, Object> queryErrors = {};
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      UiCollection(this, path);
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected database action: ${invocation.memberName}');
}

class UiQuery implements Query<Map<String, dynamic>> {
  final CompetitionUiFirestore db;
  final String path;
  final int? pageSize;
  final num? minimum;
  final Map<String, Object> equalTo;
  final String? sort;
  final bool descending;
  final DocumentSnapshot<Map<String, dynamic>>? cursor;
  final String? inField;
  final List<Object?>? inValues;
  UiQuery(
    this.db,
    this.path, {
    this.pageSize,
    this.minimum,
    this.equalTo = const {},
    this.sort,
    this.descending = false,
    this.cursor,
    this.inField,
    this.inValues,
  });
  UiQuery _with({
    int? pageSize,
    num? minimum,
    Map<String, Object>? equalTo,
    String? sort,
    bool? descending,
    DocumentSnapshot<Map<String, dynamic>>? cursor,
    String? inField,
    List<Object?>? inValues,
  }) => UiQuery(
    db,
    path,
    pageSize: pageSize ?? this.pageSize,
    minimum: minimum ?? this.minimum,
    equalTo: equalTo ?? this.equalTo,
    sort: sort ?? this.sort,
    descending: descending ?? this.descending,
    cursor: cursor ?? this.cursor,
    inField: inField ?? this.inField,
    inValues: inValues ?? this.inValues,
  );
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _docs() {
    final entries = db.documents.entries.where(
      (e) =>
          e.key.startsWith('$path/') &&
          e.key.split('/').length == path.split('/').length + 1,
    );
    var docs = entries
        .map((e) => UiDocumentSnapshot(e.key.split('/').last, e.value))
        .where((d) => equalTo.entries.every((e) => d.data()[e.key] == e.value))
        .where(
          (d) => minimum == null || (d.data()['rank'] as num? ?? 0) > minimum!,
        )
        .where(
          (d) => inField == null || inValues!.contains(d.data()[inField]),
        )
        .toList();
    if (sort != null) {
      docs.sort((a, b) {
        final left = a.data()[sort];
        final right = b.data()[sort];
        final comparison = left is Timestamp && right is Timestamp
            ? left.compareTo(right)
            : (left as num? ?? 0).compareTo(right as num? ?? 0);
        return descending ? -comparison : comparison;
      });
    }
    if (cursor != null) {
      docs = docs.skipWhile((d) => d.id != cursor!.id).skip(1).toList();
    }
    return docs.take(pageSize ?? docs.length).toList();
  }

  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #where) {
      final minimum = i.namedArguments[#isGreaterThan] as num?;
      final equalTo = i.namedArguments[#isEqualTo];
      final whereIn = i.namedArguments[#whereIn] as Iterable<Object?>?;
      final field = i.positionalArguments.first;
      if (whereIn != null) {
        db.calls.add('whereIn:$field:${whereIn.join(',')}');
        return _with(inField: field as String, inValues: whereIn.toList());
      }
      db.calls.add('where:$field:$minimum');
      return _with(
        minimum: minimum,
        equalTo: {
          ...this.equalTo,
          field as String: ?equalTo,
        },
      );
    }
    if (i.memberName == #orderBy) {
      final field = i.positionalArguments.first;
      final sort = field is String ? field : field.toString();
      db.calls.add('orderBy:$sort');
      return _with(
        sort: this.sort ?? (field is String ? field : null),
        descending: this.sort == null
            ? i.namedArguments[#descending] as bool? ?? false
            : descending,
      );
    }
    if (i.memberName == #limit) {
      final pageSize = i.positionalArguments.first as int;
      db.calls.add('limit:$pageSize');
      return _with(pageSize: pageSize);
    }
    if (i.memberName == #startAfterDocument) {
      final cursor =
          i.positionalArguments.first as DocumentSnapshot<Map<String, dynamic>>;
      db.calls.add('cursor:${cursor.id}');
      return _with(cursor: cursor);
    }
    if (i.memberName == #snapshots) {
      db.calls.add('query:$path');
      final error = db.queryErrors[path];
      if (error != null) {
        return Stream<QuerySnapshot<Map<String, dynamic>>>.error(error);
      }
      // Like the SDK, the stream may be listened to again after a cancel
      // (for example when a tab is left and re-entered); each listen replays
      // the current result.
      late final StreamController<QuerySnapshot<Map<String, dynamic>>>
      controller;
      controller = StreamController.broadcast(
        onListen: () => controller.add(
          UiQuerySnapshot(_docs(), db.fromCache, db.hasPendingWrites),
        ),
      );
      return controller.stream;
    }
    if (i.memberName == #get) {
      db.calls.add('getQuery:$path');
      return Future.value(
        UiQuerySnapshot(_docs(), db.fromCache, db.hasPendingWrites),
      );
    }
    return super.noSuchMethod(i);
  }
}

class UiCollection extends UiQuery
    implements CollectionReference<Map<String, dynamic>> {
  UiCollection(super.db, super.path);
  @override
  DocumentReference<Map<String, dynamic>> doc([String? id]) =>
      UiDocument(db, '$path/$id');
}

class UiDocument implements DocumentReference<Map<String, dynamic>> {
  final CompetitionUiFirestore db;
  @override
  final String path;
  UiDocument(this.db, this.path);
  @override
  String get id => path.split('/').last;
  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      UiCollection(db, '$path/$collectionPath');
  @override
  dynamic noSuchMethod(Invocation i) {
    final snapshot = UiDocumentSnapshot(id, db.documents[path]);
    if (i.memberName == #get) {
      db.calls.add('get:$path');
      final hold = db.holds[path];
      if (hold != null) return hold.future.then((_) => snapshot);
      return Future.value(snapshot);
    }
    if (i.memberName == #snapshots) {
      db.calls.add('watch:$path');
      return Stream.value(snapshot);
    }
    return super.noSuchMethod(i);
  }
}

class UiDocumentSnapshot
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  @override
  final String id;
  final Map<String, dynamic>? _data;
  UiDocumentSnapshot(this.id, this._data);
  @override
  bool get exists => _data != null;
  @override
  SnapshotMetadata get metadata => UiSnapshotMetadata(false, false);
  @override
  Map<String, dynamic> data() => _data ?? {};
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class UiQuerySnapshot implements QuerySnapshot<Map<String, dynamic>> {
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
  @override
  final SnapshotMetadata metadata;
  UiQuerySnapshot(this.docs, bool fromCache, bool hasPendingWrites)
    : metadata = UiSnapshotMetadata(fromCache, hasPendingWrites);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class UiSnapshotMetadata implements SnapshotMetadata {
  @override
  final bool isFromCache;
  @override
  final bool hasPendingWrites;
  UiSnapshotMetadata(this.isFromCache, this.hasPendingWrites);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
