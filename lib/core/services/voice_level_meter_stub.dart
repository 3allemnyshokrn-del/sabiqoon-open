/// Used on platforms without `dart:js_interop` (mobile builds and VM tests).
/// The level meter is web-only for now, so it reports itself as unavailable.
class VoiceLevelMeterService {
  Future<bool> start(void Function(double level) onLevel) async => false;

  Future<void> stop() async {}
}
