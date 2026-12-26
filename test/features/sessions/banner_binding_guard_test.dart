import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final requestSource = File(
    'lib/features/sessions/widgets/session_request_banner.dart',
  ).readAsStringSync();
  final scheduledSource = File(
    'lib/features/sessions/widgets/scheduled_session_banner.dart',
  ).readAsStringSync();
  final socialSource = File(
    'lib/features/social/social_screen.dart',
  ).readAsStringSync();

  String methodBody(String source, String marker) {
    final start = source.indexOf(marker);
    expect(start, greaterThanOrEqualTo(0));
    final open = source.indexOf('{', start);
    var depth = 1;
    for (var i = open + 1; i < source.length; i++) {
      if (source[i] == '{') depth++;
      if (source[i] == '}' && --depth == 0) {
        return source.substring(open + 1, i);
      }
    }
    fail('Unclosed method body: $marker');
  }

  test('banner builds do not create subscriptions or streams', () {
    for (final source in [requestSource, scheduledSource]) {
      final body = methodBody(source, 'Widget build(BuildContext context)');
      expect(body, isNot(contains('.listen(')));
      expect(body, isNot(contains('openRecitationRequestsForStudent(')));
      expect(body, isNot(contains('upcomingScheduledSessionsForUser(')));
      expect(body, isNot(contains('StreamBuilder')));
      expect(source, contains('didChangeDependencies'));
      expect(source, contains('_sub?.cancel()'));
      expect(source, contains('dispose()'));
    }
  });

  test(
    'session request banner relies on provider session and server expiry',
    () {
      expect(requestSource, isNot(contains('listenToRecitationRequest')));
      expect(requestSource, contains('activeSession'));
    },
  );

  test('scheduled banner uses selector and committed session', () {
    expect(scheduledSource, contains('selectNextScheduledSession'));
    expect(scheduledSource, contains('activeSession'));
  });

  test('social active sessions are ordered and bounded', () {
    final body = methodBody(
      socialSource,
      '_activeSessionsForUser(String userUid)',
    );
    expect(body, contains('.limit(5)'));
    expect(body, contains("orderBy('startedAt'"));
  });
}
