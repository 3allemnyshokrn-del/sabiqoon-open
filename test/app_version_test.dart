import 'dart:io';

import 'package:alsheikh_app/core/app_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('appVersionLabel matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([^\s+]+)\+(\d+)\s*$',
      multiLine: true,
    ).firstMatch(pubspec)!;

    expect(appVersionLabel, '${version[1]} (${version[2]})');
  });
}
