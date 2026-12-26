import 'package:flutter/material.dart';

class MasteryCalculator {
  MasteryCalculator._();

  static double calculate({
    required int totalMistakes,
    required int healedMistakes,
  }) {
    if (totalMistakes == 0) return 100.0;
    final totalObserved = totalMistakes + healedMistakes;
    if (totalObserved <= 0) return 100.0;
    return ((healedMistakes / totalObserved) * 100).clamp(0.0, 100.0);
  }

  static Color getColor(double percent) {
    if (percent > 80) return Colors.green;
    if (percent >= 50) return const Color(0xFFFFC107);
    return Colors.red;
  }

  static String getLabel(double percent) {
    if (percent > 80) return 'متقن';
    if (percent >= 50) return 'متوسط';
    return 'يحتاج مراجعة';
  }
}
