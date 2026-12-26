class AppConfig {
  final String primaryImagesBaseUrl;
  final String fallbackImagesBaseUrl;
  final String explanationBaseUrl;
  final String defaultAudioBaseUrl;
  final String youtubeExplanationUrl;
  final String geminiApiKey;
  final String aiQuestionApiKey;
  final Map<String, int> explanationVersions;

  AppConfig({
    required this.primaryImagesBaseUrl,
    required this.fallbackImagesBaseUrl,
    required this.explanationBaseUrl,
    required this.defaultAudioBaseUrl,
    this.youtubeExplanationUrl = '',
    this.geminiApiKey = '',
    this.aiQuestionApiKey = '',
    this.explanationVersions = const {},
  });

  factory AppConfig.fromMap(Map<String, dynamic> data) {
    return AppConfig(
      primaryImagesBaseUrl:
          data['primaryImagesBaseUrl'] ??
          'https://raw.githubusercontent.com/3allemnyshokrn-del/alsheikhQuran/main',
      fallbackImagesBaseUrl:
          data['fallbackImagesBaseUrl'] ??
          'https://archive.org/download/293_20260531',
      explanationBaseUrl:
          data['explanationBaseUrl'] ??
          'https://archive.org/download/qurankalemny',
      defaultAudioBaseUrl:
          data['defaultAudioBaseUrl'] ??
          'https://archive.org/download/quran-604-part-page-mp3-by-alhosary-teacher-kids-without-repeat--high-quality',
      youtubeExplanationUrl: data['youtubeExplanationUrl'] ?? '',
      explanationVersions:
          (data['explanationVersions'] as Map<dynamic, dynamic>?)?.map(
            (key, value) => MapEntry(key.toString(), (value as num).toInt()),
          ) ??
          const {},
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'primaryImagesBaseUrl': primaryImagesBaseUrl,
      'fallbackImagesBaseUrl': fallbackImagesBaseUrl,
      'explanationBaseUrl': explanationBaseUrl,
      'defaultAudioBaseUrl': defaultAudioBaseUrl,
      'youtubeExplanationUrl': youtubeExplanationUrl,
      'explanationVersions': explanationVersions,
    };
  }

  AppConfig copyWith({
    String? primaryImagesBaseUrl,
    String? fallbackImagesBaseUrl,
    String? explanationBaseUrl,
    String? defaultAudioBaseUrl,
    String? youtubeExplanationUrl,
    String? geminiApiKey,
    String? aiQuestionApiKey,
    Map<String, int>? explanationVersions,
  }) {
    return AppConfig(
      primaryImagesBaseUrl: primaryImagesBaseUrl ?? this.primaryImagesBaseUrl,
      fallbackImagesBaseUrl:
          fallbackImagesBaseUrl ?? this.fallbackImagesBaseUrl,
      explanationBaseUrl: explanationBaseUrl ?? this.explanationBaseUrl,
      defaultAudioBaseUrl: defaultAudioBaseUrl ?? this.defaultAudioBaseUrl,
      youtubeExplanationUrl:
          youtubeExplanationUrl ?? this.youtubeExplanationUrl,
      geminiApiKey: geminiApiKey ?? this.geminiApiKey,
      aiQuestionApiKey: aiQuestionApiKey ?? this.aiQuestionApiKey,
      explanationVersions: explanationVersions ?? this.explanationVersions,
    );
  }
}
