import 'package:flutter_test/flutter_test.dart';

import 'package:alsheikh_app/core/services/speech_service.dart';

void main() {
  final speech = SpeechService();

  test('interim transcript growth replaces the shorter hypothesis', () {
    expect(
      speech.mergeSpeechStrings('بسم الله', 'بسم الله الرحمن'),
      'بسم الله الرحمن',
    );
  });

  test('overlapping final phrases are appended once', () {
    expect(
      speech.mergeSpeechStrings('بسم الله الرحمن', 'الله الرحمن الرحيم'),
      'بسم الله الرحمن الرحيم',
    );
  });

  test('Arabic diacritics do not create duplicate overlap', () {
    expect(
      speech.mergeSpeechStrings('ينفقون', 'يُنفِقُونَ'),
      'ينفقون',
    );
  });
}
