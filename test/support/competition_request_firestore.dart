// Firebase's sealed interfaces are implemented only as test I/O doubles here.
// ignore_for_file: subtype_of_sealed_class

import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';

/// In-memory I/O boundary for testing the real request service and dialog.
class CompetitionRequestFirestore implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> documents = {};
  final List<Map<String, Map<String, dynamic>>> commits = [];
  /// Paths of documents read with [Source.server].
  final List<String> serverReads = [];
  int _nextId = 0;
  Future<void> _lastTx = Future.value();

  /// Paths whose writes must fail with a Firestore permission denial.
  /// Empty by default so existing tests keep their behaviour.
  final Set<String> forbiddenWritePaths = <String>{};

  void guardWrite(String path) {
    if (forbiddenWritePaths.contains(path)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Missing or insufficient permissions.',
      );
    }
  }

  /// Simulates the deployed completion rule rejecting an atomic transaction.
  bool denyTransactionsWithPermission = false;

  /// Simulates any other Firestore failure code (e.g. unavailable).
  String? transactionFailureCode;

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    if (transactionFailureCode != null) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: transactionFailureCode!,
        message: 'Simulated $transactionFailureCode.',
      );
    }
    if (denyTransactionsWithPermission) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Missing or insufficient permissions.',
      );
    }
    final prev = _lastTx;
    final completer = Completer<void>();
    _lastTx = completer.future;
    await prev;
    try {
      final tx = _TestTransaction(this);
      final result = await transactionHandler(tx);
      documents.addAll(tx.writes);
      for (final del in tx.deletes) {
        documents.remove(del);
      }
      return result;
    } finally {
      completer.complete();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #collection) {
      return _Collection(this, invocation.positionalArguments.single as String);
    }
    if (invocation.memberName == #batch) return _Batch(this);
    if (invocation.memberName == #runTransaction) {
      final handler = invocation.positionalArguments.first as Future<dynamic> Function(Transaction);
      return runTransaction(handler);
    }
    return super.noSuchMethod(invocation);
  }
}

class _Collection implements CollectionReference<Map<String, dynamic>> {
  _Collection(this.db, this.path);
  final CompetitionRequestFirestore db;
  @override
  final String path;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #doc) {
      final id = invocation.positionalArguments.isEmpty
          ? 'request-${db._nextId++}'
          : invocation.positionalArguments.first as String? ??
                'request-${db._nextId++}';
      return _Document(db, '$path/$id');
    }
    if (invocation.memberName == #where) {
      final field = invocation.positionalArguments.first;
      final isEqualTo = invocation.namedArguments[#isEqualTo];
      final whereIn = invocation.namedArguments[#whereIn] as List?;
      final arrayContains = invocation.namedArguments[#arrayContains];
      return _Query(db, path, [
        _QueryFilter(field, isEqualTo: isEqualTo, whereIn: whereIn, arrayContains: arrayContains)
      ]);
    }
    if (invocation.memberName == #orderBy) {
      return _Query(db, path, const []);
    }
    if (invocation.memberName == #get) {
      final prefix = '$path/';
      final docs = db.documents.entries
          .where((e) => e.key.startsWith(prefix) && !e.key.substring(prefix.length).contains('/'))
          .map((e) => _Snapshot(e.key.substring(prefix.length), e.value, db: db, path: e.key))
          .toList();
      return Future<QuerySnapshot<Map<String, dynamic>>>.value(_QuerySnapshot(docs));
    }
    if (invocation.memberName == #add) {
      final data = Map<String, dynamic>.from(invocation.positionalArguments.first as Map);
      final id = 'doc-${db._nextId++}';
      final docPath = '$path/$id';
      db.documents[docPath] = data;
      return Future<DocumentReference<Map<String, dynamic>>>.value(_Document(db, docPath));
    }
    return super.noSuchMethod(invocation);
  }
}

class _Document implements DocumentReference<Map<String, dynamic>> {
  _Document(this.db, this.path);
  final CompetitionRequestFirestore db;
  @override
  final String path;
  @override
  String get id => path.split('/').last;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #collection) {
      return _Collection(
        db,
        '$path/${invocation.positionalArguments.single as String}',
      );
    }
    if (invocation.memberName == #get) {
      final options = invocation.positionalArguments.firstOrNull;
      if (options is GetOptions && options.source == Source.server) {
        db.serverReads.add(path);
      }
      return Future<DocumentSnapshot<Map<String, dynamic>>>.value(
        _Snapshot(id, db.documents[path], db: db, path: path),
      );
    }
    if (invocation.memberName == #update) {
      db.guardWrite(path);
      final current = Map<String, dynamic>.from(db.documents[path] ?? {});
      current.addAll(Map<String, dynamic>.from(invocation.positionalArguments.first as Map));
      db.documents[path] = current;
      return Future<void>.value();
    }
    if (invocation.memberName == #set) {
      db.guardWrite(path);
      final current = Map<String, dynamic>.from(db.documents[path] ?? {});
      current.addAll(Map<String, dynamic>.from(invocation.positionalArguments.first as Map));
      db.documents[path] = current;
      return Future<void>.value();
    }
    if (invocation.memberName == #delete) {
      db.guardWrite(path);
      db.documents.remove(path);
      return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

class _Snapshot implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _Snapshot(this.id, Map<String, dynamic>? value, {this.db, String? path})
      : value = value == null ? null : Map<String, dynamic>.from(value),
        path = path ?? id;
  final CompetitionRequestFirestore? db;
  final String path;
  @override
  final String id;
  final Map<String, dynamic>? value;
  @override
  bool get exists => value != null;
  @override
  Map<String, dynamic> data() => value ?? {};
  @override
  DocumentReference<Map<String, dynamic>> get reference =>
      _Document(db ?? CompetitionRequestFirestore(), path);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _QueryFilter {
  final dynamic field;
  final dynamic isEqualTo;
  final List? whereIn;
  final dynamic arrayContains;
  _QueryFilter(this.field, {this.isEqualTo, this.whereIn, this.arrayContains});

  bool matches(Map<String, dynamic> data) {
    dynamic val;
    if (field == FieldPath.documentId || field.toString() == 'FieldPath([__name__])') {
      val = data['__id'];
    } else {
      val = data[field.toString()];
    }
    if (isEqualTo != null && val != isEqualTo) return false;
    if (whereIn != null && !whereIn!.contains(val)) return false;
    if (arrayContains != null) {
      if (val is! Iterable || !val.contains(arrayContains)) return false;
    }
    return true;
  }
}

class _Query implements Query<Map<String, dynamic>> {
  _Query(this.db, this.path, this.filters);
  final CompetitionRequestFirestore db;
  final String path;
  final List<_QueryFilter> filters;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #where) {
      final field = invocation.positionalArguments.first;
      final isEqualTo = invocation.namedArguments[#isEqualTo];
      final whereIn = invocation.namedArguments[#whereIn] as List?;
      final arrayContains = invocation.namedArguments[#arrayContains];
      return _Query(db, path, [
        ...filters,
        _QueryFilter(field, isEqualTo: isEqualTo, whereIn: whereIn, arrayContains: arrayContains)
      ]);
    }
    if (invocation.memberName == #orderBy || invocation.memberName == #limit) {
      return this;
    }
    if (invocation.memberName == #get) {
      final prefix = '$path/';
      final matchingDocs = db.documents.entries
          .where((e) =>
              e.key.startsWith(prefix) &&
              !e.key.substring(prefix.length).contains('/'))
          .where((e) {
            final docId = e.key.substring(prefix.length);
            final dataWithId = {'__id': docId, ...e.value};
            for (final f in filters) {
              if (!f.matches(dataWithId)) return false;
            }
            return true;
          })
          .map((e) => _Snapshot(e.key.substring(prefix.length), e.value, db: db, path: e.key))
          .toList();
      return Future<QuerySnapshot<Map<String, dynamic>>>.value(
        _QuerySnapshot(matchingDocs),
      );
    }
    return super.noSuchMethod(invocation);
  }
}

class _QuerySnapshot implements QuerySnapshot<Map<String, dynamic>> {
  _QuerySnapshot(this.docs);
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
  @override
  SnapshotMetadata get metadata => const _ServerMetadata();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Batch implements WriteBatch {
  _Batch(this.db);
  final CompetitionRequestFirestore db;
  final Map<String, Map<String, dynamic>> writes = {};
  final Set<String> deletes = {};
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #set) {
      final ref = invocation.positionalArguments[0] as DocumentReference;
      db.guardWrite(ref.path);
      writes[ref.path] = Map<String, dynamic>.from(
        invocation.positionalArguments[1] as Map,
      );
      return this;
    }
    if (invocation.memberName == #update) {
      final ref = invocation.positionalArguments[0] as DocumentReference;
      db.guardWrite(ref.path);
      final current = Map<String, dynamic>.from(db.documents[ref.path] ?? {});
      current.addAll(Map<String, dynamic>.from(invocation.positionalArguments[1] as Map));
      writes[ref.path] = current;
      return this;
    }
    if (invocation.memberName == #delete) {
      final ref = invocation.positionalArguments[0] as DocumentReference;
      db.guardWrite(ref.path);
      deletes.add(ref.path);
      return this;
    }
    if (invocation.memberName == #commit) {
      db.commits.add(Map.of(writes));
      db.documents.addAll(writes);
      for (final del in deletes) {
        db.documents.remove(del);
      }
      return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

class _TestTransaction implements Transaction {
  _TestTransaction(this.db);
  final CompetitionRequestFirestore db;
  final Map<String, Map<String, dynamic>> writes = {};
  final Set<String> deletes = {};
  bool _hasWritten = false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #get) {
      if (_hasWritten) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'failed-precondition',
          message:
              'READ_AFTER_WRITE: Firestore transactions require all reads to be executed before all writes.',
        );
      }
      final ref = invocation.positionalArguments[0] as DocumentReference;
      final data = db.documents[ref.path];
      return Future<DocumentSnapshot<Map<String, dynamic>>>.value(
        _Snapshot(ref.id, data),
      );
    }
    if (invocation.memberName == #update) {
      _hasWritten = true;
      final ref = invocation.positionalArguments[0] as DocumentReference;
      db.guardWrite(ref.path);
      final current = Map<String, dynamic>.from(
        writes[ref.path] ?? db.documents[ref.path] ?? {},
      );
      final updateData = Map<String, dynamic>.from(
        invocation.positionalArguments[1] as Map,
      );
      for (final entry in updateData.entries) {
        current[entry.key] = entry.value;
      }
      writes[ref.path] = current;
      return this;
    }
    if (invocation.memberName == #set) {
      _hasWritten = true;
      final ref = invocation.positionalArguments[0] as DocumentReference;
      db.guardWrite(ref.path);
      final setData = Map<String, dynamic>.from(
        invocation.positionalArguments[1] as Map,
      );
      final SetOptions? options = invocation.positionalArguments.length > 2
          ? invocation.positionalArguments[2] as SetOptions?
          : null;
      final bool isMerge = options?.merge ?? false;

      if (isMerge) {
        final current = Map<String, dynamic>.from(
          writes[ref.path] ?? db.documents[ref.path] ?? {},
        );
        for (final entry in setData.entries) {
          final existingVal = current[entry.key];
          if (existingVal is Map && entry.value is Map) {
            current[entry.key] = {
              ...Map<String, dynamic>.from(existingVal),
              ...Map<String, dynamic>.from(entry.value as Map),
            };
          } else {
            current[entry.key] = entry.value;
          }
        }
        writes[ref.path] = current;
      } else {
        writes[ref.path] = setData;
      }
      return this;
    }
    if (invocation.memberName == #delete) {
      _hasWritten = true;
      final ref = invocation.positionalArguments[0] as DocumentReference;
      db.guardWrite(ref.path);
      writes.remove(ref.path);
      deletes.add(ref.path);
      return this;
    }
    return super.noSuchMethod(invocation);
  }
}

class _ServerMetadata implements SnapshotMetadata {
  const _ServerMetadata();
  @override
  bool get isFromCache => false;
  @override
  bool get hasPendingWrites => false;
}
