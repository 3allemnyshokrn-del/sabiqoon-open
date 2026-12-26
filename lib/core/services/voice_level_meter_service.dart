// Chooses the web implementation (uses dart:js_interop) when available, and the
// no-op stub everywhere else, so VM tests and mobile builds still compile.
export 'voice_level_meter_stub.dart'
    if (dart.library.js_interop) 'voice_level_meter_web.dart';
