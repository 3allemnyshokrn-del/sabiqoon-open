import 'dart:async';

/// A single durable value avoids a torn owner/pending pair on process exit.
/// Missing state means an older client could have registered this installation.
class PushTokenLifecycle {
  PushTokenLifecycle({
    required this.readState,
    required this.writeState,
    required this.deleteToken,
    required this.getToken,
    required this.save,
    this.onError,
  });

  final Future<String?> Function() readState;
  final Future<void> Function(String) writeState;
  final Future<void> Function() deleteToken;
  final Future<String?> Function() getToken;
  final Future<void> Function(String, String) save;
  final void Function(Object)? onError;

  Future<void> _tail = Future.value();
  int _generation = 0;
  String? _owner;

  Future<void> refresh(String uid, String token) {
    final generation = _generation;
    return _tail = _tail.then((_) async {
      if (generation != _generation || uid != _owner || token.isEmpty) return;
      try {
        // An event delivered after a switch may describe a revoked token.
        if (await getToken() != token || generation != _generation) return;
        unawaited(_save(uid, token));
      } catch (error) {
        onError?.call(error);
      }
    });
  }

  Future<void> changeUser(String? uid) {
    _owner = null;
    final generation = ++_generation;
    // Serialize messaging mutations, including superseded sign-outs. In
    // particular A -> B -> A must revoke A even if B never gets a token.
    return _tail = _tail.then((_) async {
      try {
        String? state;
        try {
          state = await readState();
        } catch (error) {
          // An unreadable owner requires the same rotation as a missing one.
          onError?.call(error);
        }
        if (state != 'revoked' && (uid == null || state != 'owner:$uid')) {
          // A storage failure must not suppress the actual logout revoke.
          try {
            await writeState('pending');
          } catch (error) {
            onError?.call(error);
          }
          await deleteToken();
          await writeState('revoked');
        }
        if (generation != _generation || uid == null) return;

        // Persist ownership before fetching. A crash or stale completion must
        // leave enough information for the next user to rotate this token.
        await writeState('owner:$uid');
        if (generation != _generation) return;
        _owner = uid;
        final token = await getToken();
        if (generation != _generation || token == null || token.isEmpty) return;
        // Firestore may wait indefinitely for an offline write acknowledgement.
        // A later revoke must never wait for it or change its target UID.
        unawaited(_save(uid, token));
      } catch (error) {
        onError?.call(error);
      }
    });
  }

  Future<void> _save(String uid, String token) async {
    try {
      await save(uid, token);
    } catch (error) {
      onError?.call(error);
    }
  }
}
