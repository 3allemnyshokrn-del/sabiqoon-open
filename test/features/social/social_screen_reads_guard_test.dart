import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source guards for the Social read fixes (feature audit batch 1, group C).
/// The emulator read-counter journeys cover the runtime behavior.
void main() {
  // The screen and its part files are one library, so they are read together.
  final parts = Directory('lib/features/social/social')
      .listSync()
      .whereType<File>()
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final source = [
    File('lib/features/social/social_screen.dart'),
    ...parts,
  ].map((file) => file.readAsStringSync()).join('\n');

  test('B1-05: no card builder reads a publicProfiles doc inline', () {
    expect(source.contains("collection('publicProfiles').doc("), isFalse);
    expect(source.contains('FutureBuilder<DocumentSnapshot>'), isFalse);
    expect('_profileFor('.allMatches(source).length, greaterThanOrEqualTo(5));
  });

  test('B1-05/B1-06: publicProfiles lists are chunked whereIn with limit 10',
      () {
    final lists = RegExp(
      r"collection\('publicProfiles'\)\s*\.where\('uid', whereIn: chunk\)\s*\.limit\(10\)",
    ).allMatches(source).length;
    final all = RegExp(r"collection\('publicProfiles'\)\s*\.where\(")
        .allMatches(source)
        .length;
    expect(all, lists, reason: 'every whereIn list keeps limit(10)');
  });

  test('B1-07: Social keeps linking but no longer refetches the profile', () {
    final listener = source.indexOf('_acceptedRelationshipSub = Firebase');
    final end = source.indexOf('_activeRequestSub?.cancel()', listener);
    expect(listener, greaterThan(0));
    final body = source.substring(listener, end);
    expect(body.contains('linkAssistantToStudent'), isTrue);
    expect(body.contains('publicProfiles'), isFalse);
  });
}
