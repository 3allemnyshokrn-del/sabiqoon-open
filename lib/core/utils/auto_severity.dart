import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

int calculateSeverity(int previousMistakeCount) {
  if (previousMistakeCount <= 2) return 0;
  if (previousMistakeCount <= 5) return 1;
  if (previousMistakeCount <= 10) return 2;
  return 3;
}

int masteryLevelFromMistakes(int totalMistakes) {
  if (totalMistakes == 0) return 0;
  if (totalMistakes <= 2) return 1;
  if (totalMistakes <= 5) return 2;
  return 3;
}

Color masteryColor(int level) {
  switch (level) {
    case 0: return Colors.green;
    case 1: return Colors.amber;
    case 2: return Colors.brown;
    case 3: return Colors.red;
    default: return Colors.grey;
  }
}

String masteryLabel(int level) {
  switch (level) {
    case 0: return 'متقن';
    case 1: return 'يحتاج مراجعة';
    case 2: return 'ضعيف';
    case 3: return 'يحتاج إعادة';
    default: return '';
  }
}

Future<int> getAutoSeverity({
  required String studentUid,
  required String boardDocId,
}) async {
  try {
    final doc = await FirebaseFirestore.instance
        .collection('students')
        .doc(studentUid)
        .collection('evaluations')
        .doc(boardDocId)
        .get();

    if (!doc.exists) return 0;

    final totalMistakes = (doc.data()!['totalMistakes'] as num?)?.toInt() ?? 0;
    return calculateSeverity(totalMistakes);
  } catch (_) {
    return 0;
  }
}
