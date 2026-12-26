class ScreenGuide {
  final String shortVideoUrl;
  final String detailedGuideUrl;

  ScreenGuide({
    this.shortVideoUrl = '',
    this.detailedGuideUrl = '',
  });

  factory ScreenGuide.fromMap(Map<String, dynamic>? data) {
    if (data == null) {
      return ScreenGuide();
    }
    return ScreenGuide(
      shortVideoUrl: data['shortVideoUrl'] ?? '',
      detailedGuideUrl: data['detailedGuideUrl'] ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'shortVideoUrl': shortVideoUrl,
      'detailedGuideUrl': detailedGuideUrl,
    };
  }

  bool get isEmpty => shortVideoUrl.trim().isEmpty;
}
