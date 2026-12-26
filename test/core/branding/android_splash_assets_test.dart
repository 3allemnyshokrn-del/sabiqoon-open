import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Reads the width and height from the IHDR chunk of a PNG file.
(int, int) _pngSize(File file) {
  final bytes = file.readAsBytesSync();
  expect(
    bytes.sublist(0, 8),
    [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
    reason: '${file.path} is not a PNG file',
  );
  final header = ByteData.sublistView(bytes);
  return (header.getUint32(16), header.getUint32(20));
}

/// Android 12 shows the splash icon inside a circle, so a splash image must be
/// square. A wide image is cropped and its text gets cut off, which happened
/// when a non-square cover logo was copied into the splash folders.
void main() {
  const densities = <String, int>{
    'mdpi': 256,
    'hdpi': 384,
    'xhdpi': 512,
    'xxhdpi': 768,
    'xxxhdpi': 1024,
  };

  for (final entry in densities.entries) {
    test('${entry.key} splash icons are square and at least ${entry.value}px', () {
      final paths = [
        'android/app/src/main/res/drawable-${entry.key}/splash.png',
        'android/app/src/main/res/drawable-${entry.key}/android12splash.png',
        'android/app/src/main/res/drawable-night-${entry.key}/android12splash.png',
      ];
      for (final path in paths) {
        final (width, height) = _pngSize(File(path));
        expect(width, height, reason: '$path must be square');
        expect(width, greaterThanOrEqualTo(entry.value), reason: path);
      }
    });
  }
}
