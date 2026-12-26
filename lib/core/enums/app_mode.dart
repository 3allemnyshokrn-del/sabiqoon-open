enum AppMode {
  freeReading('قراءة حرة', '📖'),
  planMemorization('خطة الحفظ', '🧠'),
  compMemorization('منافسة الحفظ', '🏆'),
  planReading('خطة التلاوة', '📖'),
  compReading('منافسة التلاوة', '🏆');

  final String label;
  final String icon;
  const AppMode(this.label, this.icon);

  bool get isCompetition => this == compMemorization || this == compReading;
  bool get isPlan => this == planMemorization || this == planReading;
  bool get hasRecitationButton =>
      this == planMemorization || this == compMemorization;
}
