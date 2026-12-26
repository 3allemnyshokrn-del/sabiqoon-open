import 'package:alsheikh_app/providers/settings_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/competition_request_firestore.dart';

void main() {
  const path = 'settings/public_app_config';

  test('missing public config stays local until an explicit save', () async {
    final db = CompetitionRequestFirestore();
    final settings = SettingsProvider(firestore: db);
    addTearDown(settings.dispose);
    await Future<void>.delayed(Duration.zero);
    expect(settings.isLoading, isFalse);
    expect(settings.config.primaryImagesBaseUrl, isNotEmpty);
    expect(db.documents, isEmpty);
    await settings.updateConfig(settings.config);
    expect(db.documents[path], settings.config.toMap());
  });

  test(
    'stale admins preserve unrelated fields and increment from storage',
    () async {
      final db = CompetitionRequestFirestore();
      db.documents[path] = {
        'extra': true,
        'explanationVersions': {'5': 7},
      };
      final a = SettingsProvider(firestore: db);
      final b = SettingsProvider(firestore: db);
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      await Future<void>.delayed(Duration.zero);
      await a.updateConfig(a.config.copyWith(primaryImagesBaseUrl: 'one'));
      await a.updateExplanationVersion(3);
      await b.updateConfig(b.config.copyWith(defaultAudioBaseUrl: 'two'));
      await Future.wait([
        a.updateExplanationVersion(3),
        b.updateExplanationVersion(3),
      ]);
      expect(db.documents[path], {
        'extra': true,
        'primaryImagesBaseUrl': 'one',
        'defaultAudioBaseUrl': 'two',
        'explanationVersions': {'5': 7, '3': 4},
      });
    },
  );
}
