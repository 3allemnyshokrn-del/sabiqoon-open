import 'dart:async';

import 'package:alsheikh_app/core/services/push_token_lifecycle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String? state;
  late List<String> events;
  var offline = false;
  var token = 0;
  setUp(() {
    state = null;
    events = [];
    offline = false;
    token = 0;
  });

  PushTokenLifecycle start({
    Future<String?> Function()? read,
    Future<void> Function()? revoke,
    Future<String?> Function()? fetch,
    Future<void> Function(String, String)? save,
  }) =>
      PushTokenLifecycle(
        readState: read ?? () async => state,
        writeState: (value) async {
          state = value;
        },
        deleteToken: revoke ?? () async {
          events.add('delete');
          if (offline) throw StateError('offline');
          token++;
        },
        getToken: fetch ?? () async => 't$token',
        save: save ?? (uid, value) async => events.add('$uid:$value'),
      );

  test('unknown installation rotates before A, direct A to B rotates again', () async {
    final push = start();
    await push.changeUser('A');
    await push.changeUser('B');
    await start().changeUser('B');
    expect(events, ['delete', 'A:t1', 'delete', 'B:t2', 'B:t2']);
  });

  test('refresh saves only the active installation token and owner', () async {
    final push = start();
    await push.changeUser('A');
    token++;
    await push.refresh('A', 't2');
    await push.changeUser('B');
    await push.refresh('B', 't2');
    await push.refresh('A', 't3');
    expect(events, ['delete', 'A:t1', 'A:t2', 'delete', 'B:t3']);
  });

  test('logout invalidates pending refresh even before auth clears', () async {
    final started = Completer<void>();
    final pending = Completer<String?>();
    final push = start(fetch: () async {
      if (events.length == 1) return 'first';
      started.complete();
      return pending.future;
    });
    await push.changeUser('A');
    final refresh = push.refresh('A', 'late');
    await started.future;
    final logout = push.changeUser(null);
    pending.complete('late');
    await Future.wait([refresh, logout]);
    await push.refresh('A', 'late');
    expect(events, ['delete', 'A:first', 'delete']);
  });

  test('logout still revokes when reading the owner fails', () async {
    final push = start(read: () async => throw StateError('unreadable'));
    await push.changeUser(null);
    expect(events, ['delete']);
    expect(state, 'revoked');
  });

  test('offline logout survives restart and blocks even the previous UID', () async {
    final push = start();
    await push.changeUser('A');
    offline = true;
    await push.changeUser(null);
    final restarted = start();
    await restarted.changeUser('A');
    expect(events, ['delete', 'A:t1', 'delete', 'delete']);
    offline = false;
    await restarted.changeUser('A');
    expect(events.sublist(4), ['delete', 'A:t2']);
  });

  test('signed-out startup retries pending revocation without saving', () async {
    final push = start();
    await push.changeUser('A');
    offline = true;
    await push.changeUser(null);
    offline = false;
    await start().changeUser(null);
    expect(events, ['delete', 'A:t1', 'delete', 'delete']);
  });

  testWidgets('B waits for an in-flight logout delete before fetching', (tester) async {
    state = 'owner:A';
    final pending = Completer<void>();
    final push = start(
      revoke: () {
        events.add('delete');
        return pending.future;
      },
      fetch: () async {
        events.add('fetch');
        return 'fresh';
      },
    );
    final logout = push.changeUser(null);
    await tester.pump();
    expect(events, ['delete']);
    final login = push.changeUser('B');
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    expect(events, ['delete']);
    pending.complete();
    await Future.wait([logout, login]);
    expect(events, ['delete', 'fetch', 'B:fresh']);
  });

  test('rapid changes discard an outstanding fetch and skip obsolete saves', () async {
    final started = Completer<void>();
    final pending = Completer<String?>();
    final push = start(fetch: () async {
      if (started.isCompleted) return 't$token';
      started.complete();
      return pending.future;
    });
    final first = push.changeUser('A');
    await started.future;
    final second = push.changeUser('B');
    final last = push.changeUser('C');
    pending.complete('obsolete');
    await Future.wait([first, second, last]);
    expect(events.where((e) => e.contains(':')), ['C:t$token']);
    expect(token, greaterThan(1));
  });

  test('rapid A to B to A must revoke even when B never saves', () async {
    final push = start();
    await push.changeUser('A');
    await Future.wait([push.changeUser('B'), push.changeUser('A')]);
    expect(events, ['delete', 'A:t1', 'delete', 'A:t2']);
  });

  test('offline Firestore acknowledgement cannot delay a switch', () async {
    final pending = Completer<void>();
    final push = start(save: (uid, value) async {
      events.add('$uid:$value');
      if (uid == 'A') await pending.future;
    });
    await push.changeUser('A');
    await push.changeUser('B');
    expect(events, ['delete', 'A:t1', 'delete', 'B:t2']);
    pending.complete();
    await start().changeUser('B');
    expect(token, 2);
  });
}
