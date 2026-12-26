// ignore_for_file: subtype_of_sealed_class
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Data = Map<String, dynamic>;

class _Db extends Fake implements FirebaseFirestore {
  _Db(this.events);
  final Stream<QuerySnapshot<_Data>> events;

  @override
  CollectionReference<_Data> collection(String path) => _Collection(events);
}

class _Collection extends Fake implements CollectionReference<_Data> {
  _Collection(this.events);
  final Stream<QuerySnapshot<_Data>> events;

  @override
  DocumentReference<_Data> doc([String? path]) => _Doc(events);

  @override
  Stream<QuerySnapshot<_Data>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    // Without this, an unchanged server confirmation emits no second event.
    expect(includeMetadataChanges, isTrue);
    return events;
  }
}

class _Doc extends Fake implements DocumentReference<_Data> {
  _Doc(this.events);
  final Stream<QuerySnapshot<_Data>> events;

  @override
  CollectionReference<_Data> collection(String path) => _Collection(events);
}

class _Snapshot extends Fake implements QuerySnapshot<_Data> {
  _Snapshot(this.cached);
  final bool cached;

  @override
  SnapshotMetadata get metadata => _Metadata(cached);

  @override
  List<QueryDocumentSnapshot<_Data>> get docs => const [];
}

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata(this.isFromCache);

  @override
  final bool isFromCache;
}

void main() {
  test('device-cached marks are held back until the server answers', () async {
    final service = FirestoreService(
      firestore: _Db(Stream.fromIterable([_Snapshot(true), _Snapshot(false)])),
    );
    final rows = await service
        .mistakesStream(studentUid: 's', boardDocId: 'b')
        .toList();
    expect(rows, hasLength(1));
  });
}
