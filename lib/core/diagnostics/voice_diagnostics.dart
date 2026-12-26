import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Debug-only observer for voice line tracking. It never changes behaviour: it
/// records values the caller already has and writes log lines to [sink].
class VoiceDiagnostics {
  VoiceDiagnostics({
    void Function(String line)? sink,
    this.finalGraceMs = 1000,
    this.pointerIdleMs = 2000,
    this.slowFrameMs = 16.7,
    this.deafMs = 5000,
  }) : _sink = sink ?? _defaultSink;

  static void _defaultSink(String line) => debugPrint(line);

  final void Function(String line) _sink;
  final int finalGraceMs;
  final int pointerIdleMs;
  final double slowFrameMs;
  final int deafMs;

  int _results = 0;
  int _finals = 0;
  int _matches = 0;
  int _nulls = 0;
  int _rebuilds = 0;
  int _frames = 0;
  int _slowFrames = 0;
  int _ticks = 0;
  int _moved = 0;
  int _sessions = 0;
  int _finalNoStatus = 0;
  int _resets = 0;
  int _speedViolations = 0;
  double _maxFrameMs = 0;
  double? _lastPosition;
  DateTime? _pendingFinalAt;
  bool _finalNoStatusReported = false;
  bool _pointerStuckReported = false;
  DateTime? _lastEndAt;
  DateTime? _lastStartAt;
  DateTime? _secondStart;
  bool? _listening;
  DateTime? _lastResultAt;
  bool _deafReported = false;
  int _deafEvents = 0;
  double _soundSum = 0;
  int _soundCount = 0;
  double _lastSound = 0;

  void onRecognition(DateTime now, {required String text, required bool isFinal}) {
    _results++;
    _lastResultAt = now;
    _deafReported = false;
    if (isFinal) {
      _finals++;
      _pendingFinalAt ??= now;
      final words = text.split(' ').where((word) => word.trim().isNotEmpty).length;
      _sink('VOICE_DIAG|final|t=${now.millisecondsSinceEpoch}|words=$words');
    }
  }

  void onListeningChanged(DateTime now, {required bool listening}) {
    if (_listening == listening) return;
    _listening = listening;
    if (!listening) {
      _pendingFinalAt = null;
      _finalNoStatusReported = false;
      final startedAt = _lastStartAt;
      if (startedAt != null) {
        _sink('VOICE_DIAG|session_end|t=${now.millisecondsSinceEpoch}|after_ms=${now.difference(startedAt).inMilliseconds}');
      }
      _lastStartAt = null;
      _lastEndAt = now;
      return;
    }

    final endedAt = _lastEndAt;
    final blackoutMs = endedAt == null ? -1 : now.difference(endedAt).inMilliseconds;
    _sink('VOICE_DIAG|session_start|t=${now.millisecondsSinceEpoch}|blackout_ms=$blackoutMs');
    _lastEndAt = null;
    _lastStartAt = now;
    _sessions++;
    _lastResultAt = now;
    _deafReported = false;
  }

  void onSoundLevel(double level) {
    _soundSum += level;
    _soundCount++;
    _lastSound = level;
  }

  void onMatch() => _matches++;

  void onNullAdvance() => _nulls++;

  void onRebuild() => _rebuilds++;

  void onFrame({required double buildMs, required double rasterMs}) {
    _frames++;
    final total = buildMs + rasterMs;
    if (total > slowFrameMs) _slowFrames++;
    _maxFrameMs = math.max(_maxFrameMs, total);
  }

  void onSpeedViolation(DateTime now, {required int count, required int max, required bool reset}) {
    _speedViolations++;
    if (reset) _resets++;
    _sink('VOICE_DIAG|speed|t=${now.millisecondsSinceEpoch}|count=$count|max=$max|reset=$reset');
  }

  void onTick(DateTime now, {required double position, required int cursor, required int activePointers, required DateTime? lastPointerAt, required bool practiceCapture, required bool drawingTools, required bool listening, required int speedViolations}) {
    _ticks++;
    if (_lastPosition != null && (position - _lastPosition!).abs() > 1e-6) _moved++;
    _lastPosition = position;

    if (activePointers > 0 && lastPointerAt != null &&
        now.difference(lastPointerAt).inMilliseconds >= pointerIdleMs &&
        !_pointerStuckReported) {
      _sink('VOICE_DIAG|pointer_stuck|t=${now.millisecondsSinceEpoch}|count=$activePointers|idle_ms=${now.difference(lastPointerAt).inMilliseconds}|practice=$practiceCapture|drawing=$drawingTools');
      _pointerStuckReported = true;
    }
    if (activePointers == 0) _pointerStuckReported = false;

    final finalAt = _pendingFinalAt;
    if (finalAt != null && !_finalNoStatusReported &&
        now.difference(finalAt).inMilliseconds >= finalGraceMs) {
      _sink('VOICE_DIAG|final_no_status|t=${now.millisecondsSinceEpoch}|waited_ms=${now.difference(finalAt).inMilliseconds}|listening=$listening');
      _finalNoStatusReported = true;
      _finalNoStatus++;
    }

    final lastResultAt = _lastResultAt;
    if (listening && lastResultAt != null && !_deafReported &&
        now.difference(lastResultAt).inMilliseconds >= deafMs) {
      _sink('VOICE_DIAG|deaf|t=${now.millisecondsSinceEpoch}|silent_ms=${now.difference(lastResultAt).inMilliseconds}|sound=${_lastSound.toStringAsFixed(1)}');
      _deafReported = true;
      _deafEvents++;
    }

    _secondStart ??= now;
    if (now.difference(_secondStart!) >= const Duration(seconds: 1)) {
      _sink('VOICE_DIAG|sec|t=${now.millisecondsSinceEpoch}|ticks=$_ticks|moved=$_moved|rebuilds=$_rebuilds|results=$_results|finals=$_finals|matches=$_matches|nulls=$_nulls|frames=$_frames|slow_frames=$_slowFrames|max_frame_ms=${_maxFrameMs.toStringAsFixed(1)}|pointers=$activePointers|cursor=$cursor|listening=$listening|speed=$speedViolations|final_no_status=$_finalNoStatus|sessions=$_sessions|speed_events=$_speedViolations|resets=$_resets|sound_avg=${_soundCount == 0 ? "NA" : (_soundSum / _soundCount).toStringAsFixed(1)}|deaf=$_deafEvents');
      _ticks = 0;
      _moved = 0;
      _rebuilds = 0;
      _results = 0;
      _finals = 0;
      _matches = 0;
      _nulls = 0;
      _frames = 0;
      _slowFrames = 0;
      _maxFrameMs = 0;
      _soundSum = 0;
      _soundCount = 0;
      _secondStart = now;
    }
  }
}
