import 'dart:js_interop';

import 'package:flutter/foundation.dart' show kIsWeb;

@JS('window.sabiqoonLevelMeter.start')
external JSPromise<JSBoolean> _startLevelMeter(JSFunction onLevel);

@JS('window.sabiqoonLevelMeter.stop')
external JSPromise<JSAny?> _stopLevelMeter();

class VoiceLevelMeterService {
  Future<bool> start(void Function(double level) onLevel) async {
    if (!kIsWeb) return false;

    try {
      final callback = ((JSNumber level) {
        final value = level.toDartDouble;
        if (value.isFinite) {
          onLevel(value.clamp(0.0, 1.0).toDouble());
        }
      }).toJS;
      return (await _startLevelMeter(callback).toDart).toDart;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    if (!kIsWeb) return;

    try {
      await _stopLevelMeter().toDart;
    } catch (_) {}
  }
}
