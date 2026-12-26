import 'package:alsheikh_app/core/services/firestore_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final type in ['reading', 'memorization']) {
    test('unlinked participant can continue without a $type plan', () async {
      final attempts = <String>[];
      final plan = await loadSessionStudyPlan(type, (requested) async {
        attempts.add(requested);
        throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
      }, tryOtherType: true);
      expect(plan, isNull);
      expect(attempts, [type]);
    });
  }

  test('authorized empty query still tries the other badge type', () async {
    final attempts = <String>[];
    await loadSessionStudyPlan('reading', (type) async {
      attempts.add(type);
      return null;
    }, tryOtherType: true);
    expect(attempts, ['reading', 'memorization']);
  });

  test('unexpected failures are not treated as missing permissions', () async {
    await expectLater(
      loadSessionStudyPlan('reading', (_) async => throw StateError('bad data')),
      throwsStateError,
    );
  });
}
