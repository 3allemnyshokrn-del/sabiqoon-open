import 'tadabbur_reading_service_types.dart';

TadabburReadingPlatform createTadabburReadingPlatform() =>
    const _UnsupportedTadabburReadingPlatform();

class _UnsupportedTadabburReadingPlatform implements TadabburReadingPlatform {
  const _UnsupportedTadabburReadingPlatform();

  @override
  bool get supported => false;

  @override
  Future<List<TadabburReadingVoice>> getVoices() async => const [];

  @override
  Future<void> speak(
    String text, {
    required String language,
    required double rate,
    String? voiceName,
    TadabburReadingCallback? onStarted,
    TadabburReadingCallback? onFinished,
    TadabburReadingErrorCallback? onError,
  }) async {
    onError?.call(
      UnsupportedError('القراءة الصوتية غير متاحة على هذه المنصة.'),
    );
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> stop() async {}
}
