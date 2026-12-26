import 'dart:js_interop';

@JS('Intl.DateTimeFormat')
external _JSDateTimeFormat _intlDateTimeFormat();

@JS('Intl.DateTimeFormat.prototype')
@staticInterop
abstract class _JSDateTimeFormat {}

extension on _JSDateTimeFormat {
  @JS()
  external _JSResolvedOptions resolvedOptions();
}

@JS()
@staticInterop
abstract class _JSResolvedOptions {}

extension on _JSResolvedOptions {
  @JS()
  external String get timeZone;
}

String getLocalTimezone() => _intlDateTimeFormat().resolvedOptions().timeZone;
