import 'package:cloud_firestore/cloud_firestore.dart';
import 'question.dart';

class Board {
  final String? id;
  final int boardId;
  final int partId;
  final String title;
  final String startSurah;
  final String startVerse;
  final String endSurah;
  final String endVerse;
  final int? pageNumber;
  final String imageMadina;
  final String imageShamrali;
  final String videoUrl;
  final String audioUrl;
  final String? tadabburText; // النص الخاص بالقراءة للتدبر
  final String tadabburVideoUrl;
  final String tadabburTeaser;
  final double hTop;
  final double hLeft;
  final double hWidth;
  final double hHeight;
  final double? hTopSham;
  final double? hLeftSham;
  final double? hWidthSham;
  final double? hHeightSham;
  final List<Question> questions;
  final List<Question> tadabburQuestions;
  final List<Question> preQuestions;
  final int minRecitationTimeSeconds;
  final bool hasTadabbur;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  // Fallback getters for Shamraly (default to Madina if null)
  double get effectiveHTopSham => hTopSham ?? hTop;
  double get effectiveHLeftSham => hLeftSham ?? hLeft;
  double get effectiveHWidthSham => hWidthSham ?? hWidth;
  double get effectiveHHeightSham => hHeightSham ?? hHeight;

  // ====================================================
  // Active recitation getters — always full page (0/0/100/100)
  // الإحداثيات المحفوظة في Firestore محفوظة للاستخدام المستقبلي
  // لكن اللوح يساوي صفحة كاملة حالياً فنستخدم القيم التالية
  // ====================================================
  double get activeHTop => 0.0;
  double get activeHLeft => 0.0;
  double get activeHWidth => 100.0;
  double get activeHHeight => 100.0;

  /// Tadabbur content editor stores post-reading cards in
  /// `tadabburQuestions`. Fall back to `questions` for older boards.
  List<Question> get effectiveTadabburQuestions =>
      tadabburQuestions.isNotEmpty ? tadabburQuestions : questions;

  String get effectiveTadabburQuestionCategory =>
      tadabburQuestions.isNotEmpty ? 'tadabburQuestions' : 'questions';

  Board({
    this.id,
    required this.boardId,
    required this.partId,
    required this.title,
    required this.startSurah,
    required this.startVerse,
    required this.endSurah,
    required this.endVerse,
    this.pageNumber,
    required this.imageMadina,
    required this.imageShamrali,
    required this.videoUrl,
    required this.audioUrl,
    this.tadabburText,
    this.tadabburVideoUrl = '',
    this.tadabburTeaser = '',
    required this.hTop,
    required this.hLeft,
    required this.hWidth,
    required this.hHeight,
    this.hTopSham,
    this.hLeftSham,
    this.hWidthSham,
    this.hHeightSham,
    this.questions = const [],
    this.tadabburQuestions = const [],
    this.preQuestions = const [],
    this.minRecitationTimeSeconds = 5,
    this.hasTadabbur = false,
    this.createdAt,
    this.updatedAt,
  });

  factory Board.fromFirestore(String docId, Map<String, dynamic> data) {
    var questionsData = data['questions'] as List? ?? [];
    List<Question> questions = questionsData
        .map((q) => Question.fromMap(Map<String, dynamic>.from(q)))
        .toList();

    var tadabburQuestionsData = data['tadabburQuestions'] as List? ?? [];
    List<Question> tadabburQuestions = tadabburQuestionsData
        .map((q) => Question.fromMap(Map<String, dynamic>.from(q)))
        .toList();

    var preQuestionsData = data['preQuestions'] as List? ?? [];
    List<Question> preQuestions = preQuestionsData
        .map((q) => Question.fromMap(Map<String, dynamic>.from(q)))
        .toList();

    return Board(
      id: docId,
      boardId: data['boardId'] ?? 0,
      partId: data['partId'] ?? 1,
      title: data['title'] ?? '',
      startSurah: data['startSurah'] ?? '',
      startVerse: data['startVerse']?.toString() ?? '',
      endSurah: data['endSurah'] ?? '',
      endVerse: data['endVerse']?.toString() ?? '',
      pageNumber: data['pageNumber'] ?? data['boardId'] ?? 1,
      imageMadina: data['imageMadina'] ?? '',
      imageShamrali: data['imageShamrali'] ?? '',
      videoUrl: data['videoUrl'] ?? '',
      audioUrl: data['audioUrl'] ?? '',
      tadabburText: data['tadabburText'],
      tadabburVideoUrl: data['tadabburVideoUrl']?.toString() ?? '',
      tadabburTeaser: data['tadabburTeaser']?.toString() ?? '',
      hTop: (data['hTop'] ?? 0).toDouble(),
      hLeft: (data['hLeft'] ?? 0).toDouble(),
      hWidth: (data['hWidth'] ?? 100).toDouble(),
      hHeight: (data['hHeight'] ?? 100).toDouble(),
      hTopSham: data['hTopSham'] != null
          ? (data['hTopSham'] as num).toDouble()
          : null,
      hLeftSham: data['hLeftSham'] != null
          ? (data['hLeftSham'] as num).toDouble()
          : null,
      hWidthSham: data['hWidthSham'] != null
          ? (data['hWidthSham'] as num).toDouble()
          : null,
      hHeightSham: data['hHeightSham'] != null
          ? (data['hHeightSham'] as num).toDouble()
          : null,
      questions: questions,
      tadabburQuestions: tadabburQuestions,
      preQuestions: preQuestions,
      minRecitationTimeSeconds: data['minRecitationTimeSeconds'] ?? 5,
      hasTadabbur: data['hasTadabbur'] ?? false,
      createdAt: _parseTimestamp(data['createdAt']),
      updatedAt: _parseTimestamp(data['updatedAt']),
    );
  }

  static DateTime? _parseTimestamp(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    return null;
  }

  Map<String, dynamic> toMap() {
    return {
      'boardId': boardId,
      'partId': partId,
      'title': title,
      'startSurah': startSurah,
      'startVerse': startVerse,
      'endSurah': endSurah,
      'endVerse': endVerse,
      if (pageNumber != null) 'pageNumber': pageNumber,
      'imageMadina': imageMadina,
      'imageShamrali': imageShamrali,
      'videoUrl': videoUrl,
      'audioUrl': audioUrl,
      if (tadabburText != null) 'tadabburText': tadabburText,
      'tadabburVideoUrl': tadabburVideoUrl,
      'tadabburTeaser': tadabburTeaser,
      'hTop': hTop,
      'hLeft': hLeft,
      'hWidth': hWidth,
      'hHeight': hHeight,
      if (hTopSham != null) 'hTopSham': hTopSham,
      if (hLeftSham != null) 'hLeftSham': hLeftSham,
      if (hWidthSham != null) 'hWidthSham': hWidthSham,
      if (hHeightSham != null) 'hHeightSham': hHeightSham,
      'questions': questions.map((q) => q.toMap()).toList(),
      'tadabburQuestions': tadabburQuestions.map((q) => q.toMap()).toList(),
      'preQuestions': preQuestions.map((q) => q.toMap()).toList(),
      'minRecitationTimeSeconds': minRecitationTimeSeconds,
      'hasTadabbur': hasTadabbur,
    };
  }

  Board copyWith({
    int? boardId,
    int? partId,
    String? title,
    String? startSurah,
    String? startVerse,
    String? endSurah,
    String? endVerse,
    int? pageNumber,
    String? imageMadina,
    String? imageShamrali,
    String? videoUrl,
    String? audioUrl,
    String? tadabburText,
    String? tadabburVideoUrl,
    String? tadabburTeaser,
    double? hTop,
    double? hLeft,
    double? hWidth,
    double? hHeight,
    double? hTopSham,
    double? hLeftSham,
    double? hWidthSham,
    double? hHeightSham,
    List<Question>? questions,
    List<Question>? tadabburQuestions,
    List<Question>? preQuestions,
    int? minRecitationTimeSeconds,
    bool? hasTadabbur,
  }) {
    return Board(
      id: id,
      boardId: boardId ?? this.boardId,
      partId: partId ?? this.partId,
      title: title ?? this.title,
      startSurah: startSurah ?? this.startSurah,
      startVerse: startVerse ?? this.startVerse,
      endSurah: endSurah ?? this.endSurah,
      endVerse: endVerse ?? this.endVerse,
      pageNumber: pageNumber ?? this.pageNumber,
      imageMadina: imageMadina ?? this.imageMadina,
      imageShamrali: imageShamrali ?? this.imageShamrali,
      videoUrl: videoUrl ?? this.videoUrl,
      audioUrl: audioUrl ?? this.audioUrl,
      tadabburText: tadabburText ?? this.tadabburText,
      tadabburVideoUrl: tadabburVideoUrl ?? this.tadabburVideoUrl,
      tadabburTeaser: tadabburTeaser ?? this.tadabburTeaser,
      hTop: hTop ?? this.hTop,
      hLeft: hLeft ?? this.hLeft,
      hWidth: hWidth ?? this.hWidth,
      hHeight: hHeight ?? this.hHeight,
      hTopSham: hTopSham ?? this.hTopSham,
      hLeftSham: hLeftSham ?? this.hLeftSham,
      hWidthSham: hWidthSham ?? this.hWidthSham,
      hHeightSham: hHeightSham ?? this.hHeightSham,
      questions: questions ?? this.questions,
      tadabburQuestions: tadabburQuestions ?? this.tadabburQuestions,
      preQuestions: preQuestions ?? this.preQuestions,
      minRecitationTimeSeconds:
          minRecitationTimeSeconds ?? this.minRecitationTimeSeconds,
      hasTadabbur: hasTadabbur ?? this.hasTadabbur,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );
  }
}
