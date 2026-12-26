import 'package:alsheikh_app/core/diagnostics/voice_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VoiceDiagnostics', () {
    final base = DateTime.utc(2026, 12, 1);

    test('reports a final without status once after the grace period', () {
      final lines = <String>[];
      final diagnostics = VoiceDiagnostics(sink: lines.add);
      diagnostics.onRecognition(base, text: 'one two', isFinal: true);
      diagnostics.onTick(
        base.add(const Duration(milliseconds: 1001)),
        position: 0,
        cursor: 0,
        activePointers: 0,
        lastPointerAt: null,
        practiceCapture: false,
        drawingTools: false,
        listening: true,
        speedViolations: 0,
      );
      final length = lines.length;
      diagnostics.onTick(
        base.add(const Duration(milliseconds: 1002)),
        position: 0,
        cursor: 0,
        activePointers: 0,
        lastPointerAt: null,
        practiceCapture: false,
        drawingTools: false,
        listening: true,
        speedViolations: 0,
      );
      expect(lines.where((line) => line.contains('|final_no_status|')), hasLength(1));
      expect(lines, hasLength(length));
    });

    test('clears a pending final when listening ends', () {
      final lines = <String>[];
      final diagnostics = VoiceDiagnostics(sink: lines.add);
      diagnostics.onRecognition(base, text: 'one', isFinal: true);
      diagnostics.onListeningChanged(base.add(const Duration(milliseconds: 500)), listening: false);
      diagnostics.onTick(
        base.add(const Duration(milliseconds: 1500)),
        position: 0,
        cursor: 0,
        activePointers: 0,
        lastPointerAt: null,
        practiceCapture: false,
        drawingTools: false,
        listening: false,
        speedViolations: 0,
      );
      expect(lines.where((line) => line.contains('|final_no_status|')), isEmpty);
    });

    test('reports session blackout and an initial start', () {
      final lines = <String>[];
      final diagnostics = VoiceDiagnostics(sink: lines.add);
      diagnostics.onListeningChanged(base, listening: false);
      diagnostics.onListeningChanged(base.add(const Duration(milliseconds: 800)), listening: true);
      diagnostics.onListeningChanged(base.add(const Duration(seconds: 2)), listening: false);
      diagnostics.onListeningChanged(base.add(const Duration(seconds: 3)), listening: true);
      expect(lines.where((line) => line.contains('|session_start|')).first, contains('blackout_ms=800'));
      expect(lines.where((line) => line.contains('|session_start|')).last, contains('blackout_ms=1000'));
      final initialLines = <String>[];
      VoiceDiagnostics(sink: initialLines.add).onListeningChanged(base, listening: true);
      expect(initialLines.single, contains('blackout_ms=-1'));
    });

    test('does not repeat an unchanged listening state', () {
      final lines = <String>[];
      final diagnostics = VoiceDiagnostics(sink: lines.add);
      diagnostics.onListeningChanged(base, listening: true);
      diagnostics.onListeningChanged(base.add(const Duration(milliseconds: 1)), listening: true);
      expect(lines.where((line) => line.contains('|session_start|')), hasLength(1));
    });

    test('reports a stuck pointer once per stuck period', () {
      final lines = <String>[];
      final diagnostics = VoiceDiagnostics(sink: lines.add);
      void tick(DateTime now, int pointers) => diagnostics.onTick(
            now,
            position: 0,
            cursor: 0,
            activePointers: pointers,
            lastPointerAt: base,
            practiceCapture: false,
            drawingTools: true,
            listening: false,
            speedViolations: 0,
          );
      tick(base.add(const Duration(milliseconds: 2500)), 1);
      tick(base.add(const Duration(milliseconds: 2600)), 1);
      tick(base.add(const Duration(milliseconds: 2700)), 0);
      expect(lines.where((line) => line.contains('|pointer_stuck|')), hasLength(1));
    });

    test('rolls per-second counters over', () {
      final lines = <String>[];
      final diagnostics = VoiceDiagnostics(sink: lines.add);
      for (var i = 0; i < 5; i++) { diagnostics.onRebuild(); }
      for (var i = 0; i < 3; i++) { diagnostics.onMatch(); }
      for (var i = 0; i < 2; i++) { diagnostics.onNullAdvance(); }
      void tick(DateTime now) => diagnostics.onTick(
            now,
            position: 0,
            cursor: 0,
            activePointers: 0,
            lastPointerAt: null,
            practiceCapture: false,
            drawingTools: false,
            listening: false,
            speedViolations: 0,
          );
      tick(base);
      tick(base.add(const Duration(milliseconds: 1100)));
      tick(base.add(const Duration(milliseconds: 2200)));
      final seconds = lines.where((line) => line.contains('|sec|')).toList();
      expect(seconds, hasLength(2));
      expect(seconds.first, allOf(contains('rebuilds=5'), contains('matches=3'), contains('nulls=2')));
      expect(seconds.last, allOf(contains('rebuilds=0'), contains('matches=0'), contains('nulls=0')));
    });

    test('reports slow frame statistics in the second line', () {
      final lines = <String>[];
      final diagnostics = VoiceDiagnostics(sink: lines.add);
      diagnostics.onFrame(buildMs: 12, rasterMs: 9);
      void tick(DateTime now) => diagnostics.onTick(
            now,
            position: 0,
            cursor: 0,
            activePointers: 0,
            lastPointerAt: null,
            practiceCapture: false,
            drawingTools: false,
            listening: false,
            speedViolations: 0,
          );
      tick(base);
      tick(base.add(const Duration(milliseconds: 1100)));
      expect(lines.singleWhere((line) => line.contains('|sec|')),
          allOf(contains('slow_frames=1'), contains('max_frame_ms=21.0')));
    });

    test('logs speed violations and includes the cumulative value in sec', () {
      final lines = <String>[];
      final diagnostics = VoiceDiagnostics(sink: lines.add);
      diagnostics.onSpeedViolation(base, count: 3, max: 3, reset: true);
      void tick(DateTime now) => diagnostics.onTick(
            now,
            position: 0,
            cursor: 0,
            activePointers: 0,
            lastPointerAt: null,
            practiceCapture: false,
            drawingTools: false,
            listening: false,
            speedViolations: 1,
          );
      tick(base);
      tick(base.add(const Duration(milliseconds: 1100)));
      expect(lines.first, contains('reset=true'));
      expect(lines.singleWhere((line) => line.contains('|sec|')), contains('speed=1'));
    });

    test('non-final recognition does not print a final or start a pending final', () {
      final lines = <String>[];
      final diagnostics = VoiceDiagnostics(sink: lines.add);
      diagnostics.onRecognition(base, text: 'one two', isFinal: false);
      diagnostics.onTick(
        base.add(const Duration(seconds: 2)),
        position: 0,
        cursor: 0,
        activePointers: 0,
        lastPointerAt: null,
        practiceCapture: false,
        drawingTools: false,
        listening: false,
        speedViolations: 0,
      );
      expect(lines.where((line) => line.contains('|final|')), isEmpty);
      expect(lines.where((line) => line.contains('|final_no_status|')), isEmpty);
    });
  });
}
