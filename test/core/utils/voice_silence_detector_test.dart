import 'package:alsheikh_app/core/utils/voice_silence_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime.utc(2026, 1, 1, 12);

  test('the pause length defaults to three seconds', () {
    expect(VoiceSilenceDetector().pauseAfter, const Duration(seconds: 3));
  });

  test('is not silent before any speech has been heard', () {
    final detector = VoiceSilenceDetector();
    expect(detector.isSilentAt(start.add(const Duration(minutes: 1))), isFalse);
  });

  test('is silent only after the pause length without new words', () {
    final detector = VoiceSilenceDetector()..heard(start);
    expect(
      detector.isSilentAt(start.add(const Duration(milliseconds: 2999))),
      isFalse,
    );
    expect(detector.isSilentAt(start.add(const Duration(seconds: 3))), isTrue);
    expect(detector.isSilentAt(start.add(const Duration(seconds: 20))), isTrue);
  });

  test('a short gap between words keeps the countdown running', () {
    final detector = VoiceSilenceDetector()..heard(start);
    detector.heard(start.add(const Duration(milliseconds: 1500)));
    expect(
      detector.isSilentAt(start.add(const Duration(milliseconds: 3000))),
      isFalse,
    );
  });

  test('new words end a silence', () {
    final detector = VoiceSilenceDetector()..heard(start);
    expect(detector.isSilentAt(start.add(const Duration(seconds: 10))), isTrue);
    detector.heard(start.add(const Duration(seconds: 10)));
    expect(
      detector.isSilentAt(start.add(const Duration(seconds: 11))),
      isFalse,
    );
  });

  test('reset forgets earlier speech', () {
    final detector = VoiceSilenceDetector()..heard(start);
    detector.reset();
    expect(detector.isSilentAt(start.add(const Duration(minutes: 1))), isFalse);
  });
}
