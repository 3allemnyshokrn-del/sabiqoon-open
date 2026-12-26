import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Runs [body] again when it loses a race on a busy shared document.
///
/// Rules are evaluated against the newest document. If another user commits
/// between our read and our write, the rules see a stale write and answer
/// `permission-denied`, which the SDK does not retry. The refusal is retried
/// only when [contended] confirms that the document really moved on since the
/// attempt read it, so a genuine refusal still surfaces immediately.
Future<T> runContendedTransaction<T>(
  FirebaseFirestore db,
  TransactionHandler<T> body, {
  required Future<bool> Function() contended,
  int maxAttempts = 8,
  Future<void> Function(Duration)? wait,
}) async {
  for (var attempt = 1; ; attempt++) {
    try {
      return await db.runTransaction<T>(body);
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied' || attempt >= maxAttempts) rethrow;
      var moved = false;
      try {
        moved = await contended();
      } catch (_) {
        // The original refusal is the useful error.
      }
      if (!moved) rethrow;
      final ceiling = min(150 * (1 << attempt), 2400);
      final delay = Duration(milliseconds: 50 + Random().nextInt(ceiling));
      await (wait ?? Future<void>.delayed)(delay);
    }
  }
}
