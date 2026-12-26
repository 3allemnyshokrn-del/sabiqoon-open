typedef TadabburReadingCallback = void Function();
typedef TadabburReadingErrorCallback = void Function(Object error);
typedef TadabburReadingParagraphCallback = void Function(int index);

class TadabburReadingVoice {
  final String name;
  final String language;
  final bool local;

  const TadabburReadingVoice({
    required this.name,
    required this.language,
    required this.local,
  });

  String get label => '$name ($language)';
}

abstract class TadabburReadingPlatform {
  bool get supported;

  Future<List<TadabburReadingVoice>> getVoices();

  Future<void> speak(
    String text, {
    required String language,
    required double rate,
    String? voiceName,
    TadabburReadingCallback? onStarted,
    TadabburReadingCallback? onFinished,
    TadabburReadingErrorCallback? onError,
  });

  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
}
