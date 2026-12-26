import 'dart:async';

import 'package:alsheikh_app/core/models/models.dart';
import 'package:alsheikh_app/providers/app_config_provider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeUser implements User {
  _FakeUser(this.uid);
  @override
  final String uid;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late StreamController<User?> auth;
  late int streamsOpened;
  late StreamController<GeneralSettings> settings;
  late AppConfigProvider provider;

  setUp(() {
    auth = StreamController<User?>.broadcast();
    streamsOpened = 0;
    provider = AppConfigProvider(
      authStateChanges: auth.stream,
      settingsStream: () {
        streamsOpened++;
        settings = StreamController<GeneralSettings>();
        return settings.stream;
      },
    )..init();
  });

  tearDown(() async {
    provider.dispose();
    await auth.close();
  });

  final defaultUrl = GeneralSettings.defaultSettings().feedbackFormUrl;
  final live = GeneralSettings.fromFirestore({'feedbackFormUrl': 'https://live'});

  test('a signed-out visitor never reads settings/general', () async {
    auth.add(null);
    await pumpEventQueue();
    expect(streamsOpened, 0);
    expect(provider.settings.feedbackFormUrl, defaultUrl);
    expect(provider.isLoading, isFalse);
  });

  test('signing in after load reads the live settings', () async {
    auth.add(null);
    await pumpEventQueue();
    auth.add(_FakeUser('student-1'));
    await pumpEventQueue();
    expect(streamsOpened, 1);
    settings.add(live);
    await pumpEventQueue();
    expect(provider.settings.feedbackFormUrl, 'https://live');
  });

  test('a stream error keeps defaults and a new sign-in retries', () async {
    auth.add(_FakeUser('student-1'));
    await pumpEventQueue();
    settings.addError(Exception('permission-denied'));
    await pumpEventQueue();
    expect(provider.settings.feedbackFormUrl, defaultUrl);
    expect(provider.isLoading, isFalse);

    auth.add(null);
    await pumpEventQueue();
    auth.add(_FakeUser('student-2'));
    await pumpEventQueue();
    expect(streamsOpened, 2);
    settings.add(live);
    await pumpEventQueue();
    expect(provider.settings.feedbackFormUrl, 'https://live');
  });

  test('signing out returns to defaults', () async {
    auth.add(_FakeUser('student-1'));
    await pumpEventQueue();
    settings.add(live);
    await pumpEventQueue();
    auth.add(null);
    await pumpEventQueue();
    expect(provider.settings.feedbackFormUrl, defaultUrl);
  });

  test('a token refresh for the same user does not reopen the stream',
      () async {
    auth.add(_FakeUser('student-1'));
    await pumpEventQueue();
    auth.add(_FakeUser('student-1'));
    await pumpEventQueue();
    expect(streamsOpened, 1);
  });
}
