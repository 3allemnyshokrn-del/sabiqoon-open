class Question {
  final int second;
  final String questionText;
  final List<String> options;
  final int correctIndex;
  final bool isMandatory;

  Question({
    required this.second,
    required this.questionText,
    required this.options,
    required this.correctIndex,
    this.isMandatory = true,
  });

  factory Question.fromMap(Map<String, dynamic> map) {
    return Question(
      second: map['second'] ?? 0,
      questionText: map['question'] ?? '',
      options: List<String>.from(map['options'] ?? []),
      correctIndex: map['correctIndex'] ?? 0,
      isMandatory: map['isMandatory'] ?? true,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'second': second,
      'question': questionText,
      'options': options,
      'correctIndex': correctIndex,
      'isMandatory': isMandatory,
    };
  }
}
