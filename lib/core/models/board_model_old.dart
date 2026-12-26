class Board {
  final int id;
  final String title;
  final int surahId;
  final int startVerse;
  final int endVerse;
  final String videoUrl;
  final String audioUrl;

  Board({
    required this.id,
    required this.title,
    required this.surahId,
    required this.startVerse,
    required this.endVerse,
    required this.videoUrl,
    required this.audioUrl,
  });
}
