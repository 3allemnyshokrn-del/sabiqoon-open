import 'dart:async';

import 'package:alsheikh_app/core/models/models.dart';
import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:alsheikh_app/providers/board_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('19 stale home and resume requests cannot start a student stream', () {
    final service = _CatalogService();
    String? current = 'A';
    final provider = _BoardProvider(service, currentAccountUid: () => current);
    addTearDown(provider.dispose);
    provider.initStudentProgress('A');
    current = 'B';
    provider.reset();
    provider.initStudentProgress('A');
    provider.resume('A', isAdmin: false);
    expect(service.studentCalls, 1);
    provider.resume('B', isAdmin: false);
    expect(service.studentCalls, 2);
    current = null;
    provider.reset();
    provider.initStudentProgress('B');
    expect(service.studentCalls, 2);
  });

  test('switch clears immediately and rejects late callbacks even A-B-A', () {
    final service = _DelayedService();
    final provider = _BoardProvider(service);
    addTearDown(provider.dispose);
    provider.initStudentProgress('A');
    final first = service.streams.single;
    first.send();
    expect(provider.partStatuses, isNotEmpty);
    provider.initStudentProgress('B');
    expect(provider.partStatuses, isEmpty);
    first.send();
    expect(provider.partStatuses, isEmpty);
    provider.initStudentProgress('A');
    first.send();
    expect(provider.partStatuses, isEmpty);
    service.streams.last.send();
    expect(provider.partStatuses, isNotEmpty);
    provider.initCatalogStatus();
    expect(provider.partStatuses, isEmpty);
    service.streams.last.send();
    expect(provider.partStatuses, isEmpty);
    provider.initStudentProgress('B');
    final beforeLogout = service.streams.last;
    beforeLogout.send();
    provider.reset();
    expect(provider.partStatuses, isEmpty);
    beforeLogout.send();
    expect(provider.partStatuses, isEmpty);
    provider.resume('B', isAdmin: false);
    service.streams.last.send();
    expect(provider.partStatuses, isNotEmpty);
  });

  test(
    'BoardProvider starts catalog status only when explicitly initialized',
    () {
      final service = _CatalogService();
      final provider = _BoardProvider(service);
      addTearDown(provider.dispose);

      expect(service.catalogCalls, 0);
      expect(service.studentCalls, 0);

      provider.initCatalogStatus();
      provider.initCatalogStatus();
      expect(service.catalogCalls, 1);

      provider.initStudentProgress('student');
      expect(service.studentCalls, 1);
      expect(service.catalogCalls, 1);
    },
  );
}

class _BoardProvider extends BoardProvider {
  _BoardProvider(FirestoreService service, {super.currentAccountUid})
      : super(firestoreService: service);

  @override
  Future<void> loadCustomPdfPageMappings() async {}
}

class _CatalogService extends Fake implements FirestoreService {
  int catalogCalls = 0;
  int studentCalls = 0;

  @override
  Stream<Map<int, PartInfo>> partsStatusStream() {
    catalogCalls++;
    return const Stream.empty();
  }

  @override
  Stream<Map<int, PartInfo>> studentPartsStatusStream(String studentUid) {
    studentCalls++;
    return const Stream.empty();
  }
}

class _DelayedService extends _CatalogService {
  final streams = <_Delayed>[];

  @override
  Stream<Map<int, PartInfo>> studentPartsStatusStream(String studentUid) {
    streams.add(_Delayed());
    return streams.last;
  }
}

class _Delayed extends Stream<Map<int, PartInfo>> {
  late void Function(Map<int, PartInfo>) sendData;
  void send() => sendData({
    1: PartInfo(partId: 1, status: PartStatus.notReady, boardCount: 4),
  });

  @override
  StreamSubscription<Map<int, PartInfo>> listen(
    void Function(Map<int, PartInfo>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    sendData = onData!;
    return const Stream<Map<int, PartInfo>>.empty().listen(null);
  }
}
