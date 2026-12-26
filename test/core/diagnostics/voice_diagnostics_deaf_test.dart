import 'package:alsheikh_app/core/diagnostics/voice_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _at(int ms) => DateTime.utc(2026, 1, 1).add(Duration(milliseconds: ms));

void _tick(VoiceDiagnostics diag, int fromMs, int toMs, {required bool listening}) {
  for (var t = fromMs; t <= toMs; t += 66) {
    diag.onTick(
      _at(t),
      position: 1.0,
      cursor: 1,
      activePointers: 0,
      lastPointerAt: null,
      practiceCapture: false,
      drawingTools: false,
      listening: listening,
      speedViolations: 0,
    );
  }
}

void main() {
  test('reports deaf once when listening and no result arrives for 5 seconds', () {
    final lines = <String>[];
    final diag = VoiceDiagnostics(sink: lines.add);
    diag.onListeningChanged(_at(0), listening: true);
    diag.onRecognition(_at(100), text: 'x', isFinal: false);
    diag.onSoundLevel(3.0);
    _tick(diag, 200, 7000, listening: true);

    final deaf = lines.where((line) => line.contains('|deaf|')).toList();
    expect(deaf, hasLength(1));
    expect(deaf.single, contains('silent_ms='));
    expect(deaf.single, contains('sound=3.0'));
  });

  test('does not report deaf while results keep arriving', () {
    final lines = <String>[];
    final diag = VoiceDiagnostics(sink: lines.add);
    diag.onListeningChanged(_at(0), listening: true);
    for (var s = 1; s <= 10; s++) {
      diag.onRecognition(_at(s * 1000), text: 'x', isFinal: false);
      _tick(diag, s * 1000, s * 1000 + 900, listening: true);
    }

    expect(lines.where((line) => line.contains('|deaf|')), isEmpty);
  });

  test('sec line carries the mean mic level of its second and the deaf count', () {
    final lines = <String>[];
    final diag = VoiceDiagnostics(sink: lines.add);
    diag.onListeningChanged(_at(0), listening: true);
    diag.onSoundLevel(2.0);
    diag.onSoundLevel(4.0);
    _tick(diag, 0, 1100, listening: true);

    final sec = lines.where((line) => line.contains('|sec|')).toList();
    expect(sec, isNotEmpty);
    expect(sec.first, contains('sound_avg=3.0'));
    expect(sec.first, contains('deaf=0'));
  });
}
