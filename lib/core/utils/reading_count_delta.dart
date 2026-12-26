class ReadingCountDelta {
  final int readCount;
  final int vocalReadCount;
  final int silentReadCount;
  final int tilaawahReadCount;
  final int tilaawahVoiceCount;

  const ReadingCountDelta({
    required this.readCount,
    required this.vocalReadCount,
    required this.silentReadCount,
    required this.tilaawahReadCount,
    required this.tilaawahVoiceCount,
  });

  int get categoryCount =>
      vocalReadCount + silentReadCount + tilaawahReadCount + tilaawahVoiceCount;

  static ReadingCountDelta compute({
    required bool isTilaawahMode,
    required bool isVocalRead,
  }) {
    return ReadingCountDelta(
      readCount: 1,
      vocalReadCount: !isTilaawahMode && isVocalRead ? 1 : 0,
      silentReadCount: !isTilaawahMode && !isVocalRead ? 1 : 0,
      tilaawahReadCount: isTilaawahMode && !isVocalRead ? 1 : 0,
      tilaawahVoiceCount: isTilaawahMode && isVocalRead ? 1 : 0,
    );
  }
}
