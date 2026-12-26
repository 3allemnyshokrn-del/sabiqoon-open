import 'package:cloud_firestore/cloud_firestore.dart';

class Mistake {
  final String id;
  final String sessionId;
  final String boardDocId; // Board document ID
  final int boardNumber; // Board number (1, 2, 3...) for comparison
  final int pageNumber; // Page number within the board
  final int severity;
  final List<List<Map<String, double>>> paths;
  final DateTime timestamp;
  final String? healedFrom;
  final int markCount; // Number of times this mistake was marked

  Mistake({
    required this.id,
    required this.sessionId,
    required this.boardDocId,
    required this.boardNumber,
    required this.pageNumber,
    required this.severity,
    required this.paths,
    required this.timestamp,
    this.healedFrom,
    this.markCount = 1,
  });

  factory Mistake.fromFirestore(String docId, Map<String, dynamic> data) {
    var pathsData = data['paths'] as List? ?? [];
    List<List<Map<String, double>>> paths = pathsData.map((pathWrapper) {
      // Handle new format: {'points': [...]}
      if (pathWrapper is Map && pathWrapper.containsKey('points')) {
        final points = pathWrapper['points'] as List? ?? [];
        return points.map((point) {
          if (point is Map) {
            return Map<String, double>.from(point.map((k, v) => MapEntry(k, (v as num).toDouble())));
          }
          return <String, double>{};
        }).toList();
      }
      // Legacy format: direct list
      return (pathWrapper as List).map((point) {
        if (point is List) {
          return <String, double>{'x': (point[0] as num).toDouble(), 'y': (point[1] as num).toDouble()};
        }
        return Map<String, double>.from(point as Map);
      }).toList();
    }).toList();

    return Mistake(
      id: docId,
      sessionId: data['sessionId'] ?? '',
      boardDocId: data['boardDocId'] ?? docId.split('_').first,
      boardNumber: (data['boardNumber'] as num?)?.toInt() ??
          (() {
            final parsed = int.tryParse(docId.split('_').last);
            return (parsed != null && parsed < 1000) ? parsed : 1;
          })(),
      pageNumber: data['pageNumber'] as int? ?? 1,
      severity: data['severity'] ?? 0,
      paths: paths,
      timestamp: _parseTimestamp(data['timestamp']),
      healedFrom: data['healedFrom'],
      markCount: (data['markCount'] as num?)?.toInt() ?? 1,
    );
  }

  static DateTime _parseTimestamp(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    return DateTime.now();
  }

  Map<String, dynamic> toMap() {
    // Convert nested lists to a format Firestore accepts (List of Maps with coordinates)
    final List<Map<String, dynamic>> pathsData = [];
    for (final path in paths) {
      pathsData.add({'points': path});
    }
    return {
      'sessionId': sessionId,
      'boardDocId': boardDocId,
      'boardNumber': boardNumber,
      'pageNumber': pageNumber,
      'severity': severity,
      'paths': pathsData,
      'timestamp': timestamp,
      if (healedFrom != null) 'healedFrom': healedFrom,
      'markCount': markCount,
    };
  }
}
