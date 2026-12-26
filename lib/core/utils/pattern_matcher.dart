import '../models/mistake.dart';

class MistakeCluster {
  final String id;
  final List<Mistake> mistakes;
  final double centerX;
  final double centerY;
  final int frequency;
  final int maxSeverity;

  MistakeCluster({
    required this.id,
    required this.mistakes,
    required this.centerX,
    required this.centerY,
    required this.frequency,
    required this.maxSeverity,
  });

  double get averageSeverity {
    if (mistakes.isEmpty) return 0;
    return mistakes.map((m) => m.severity.toDouble()).reduce((a, b) => a + b) /
        mistakes.length;
  }

  DateTime get firstOccurrence {
    return mistakes.map((m) => m.timestamp).reduce((a, b) => a.isBefore(b) ? a : b);
  }

  DateTime get lastOccurrence {
    return mistakes.map((m) => m.timestamp).reduce((a, b) => a.isAfter(b) ? a : b);
  }
}

class PatternReport {
  final List<MistakeCluster> clusters;
  final int totalMistakes;
  final int recurringCount;
  final double patternSeverity;
  final List<String> recommendations;

  PatternReport({
    required this.clusters,
    required this.totalMistakes,
    required this.recurringCount,
    required this.patternSeverity,
    required this.recommendations,
  });
}

class PatternMatcher {
  PatternMatcher._();

  static const double clusterRadius = 0.03;

  static List<MistakeCluster> clusterMistakes(List<Mistake> mistakes) {
    if (mistakes.isEmpty) return [];

    List<List<Mistake>> clusters = [];

    for (var mistake in mistakes) {
      bool added = false;

      for (var cluster in clusters) {
        if (_belongsToCluster(mistake, cluster)) {
          cluster.add(mistake);
          added = true;
          break;
        }
      }

      if (!added) {
        clusters.add([mistake]);
      }
    }

    return clusters.asMap().entries.map((entry) {
      var clusterMistakes = entry.value;
      var center = _clusterCentroid(clusterMistakes);
      return MistakeCluster(
        id: 'cluster_${entry.key}',
        mistakes: clusterMistakes,
        centerX: center['x'] ?? 0.0,
        centerY: center['y'] ?? 0.0,
        frequency: clusterMistakes.length,
        maxSeverity: clusterMistakes.map((m) => m.severity).reduce((a, b) => a > b ? a : b),
      );
    }).toList()
      ..sort((a, b) => b.frequency.compareTo(a.frequency));
  }

  static bool _belongsToCluster(Mistake mistake, List<Mistake> cluster) {
    var mistakeCentroid = _mistakeCentroid(mistake);
    var clusterCentroid = _clusterCentroid(cluster);

    double dx = ((mistakeCentroid['x'] ?? 0.0) - (clusterCentroid['x'] ?? 0.0)).abs();
    double dy = ((mistakeCentroid['y'] ?? 0.0) - (clusterCentroid['y'] ?? 0.0)).abs();

    return dx < clusterRadius && dy < clusterRadius;
  }

  static Map<String, double> _mistakeCentroid(Mistake mistake) {
    if (mistake.paths.isEmpty) return {'x': 0, 'y': 0};

    double xSum = 0;
    double ySum = 0;
    int count = 0;

    for (var path in mistake.paths) {
      for (var point in path) {
        xSum += point['x'] ?? 0.0;
        ySum += point['y'] ?? 0.0;
        count++;
      }
    }

    return count > 0
        ? {'x': xSum / count, 'y': ySum / count}
        : {'x': 0, 'y': 0};
  }

  static Map<String, double> _clusterCentroid(List<Mistake> cluster) {
    if (cluster.isEmpty) return {'x': 0, 'y': 0};

    double xSum = 0;
    double ySum = 0;
    int count = 0;

    for (var mistake in cluster) {
      var centroid = _mistakeCentroid(mistake);
      xSum += centroid['x'] ?? 0.0;
      ySum += centroid['y'] ?? 0.0;
      count++;
    }

    return count > 0
        ? {'x': xSum / count, 'y': ySum / count}
        : {'x': 0, 'y': 0};
  }

  static List<MistakeCluster> getRecurringPatterns(List<Mistake> mistakes, {int threshold = 2}) {
    var clusters = clusterMistakes(mistakes);
    return clusters
        .where((c) => c.frequency >= threshold)
        .toList();
  }

  static Map<String, int> analyzeFrequencyByZone(
    List<Mistake> mistakes, {
    int gridRows = 4,
    int gridCols = 4,
  }) {
    Map<String, int> zoneCounts = {};

    for (int row = 0; row < gridRows; row++) {
      for (int col = 0; col < gridCols; col++) {
        zoneCounts['${row}_$col'] = 0;
      }
    }

    for (var mistake in mistakes) {
      for (var path in mistake.paths) {
        for (var point in path) {
          int row = ((point['y'] ?? 0.0) * gridRows).clamp(0, gridRows - 1).toInt();
          int col = ((point['x'] ?? 0.0) * gridCols).clamp(0, gridCols - 1).toInt();
          zoneCounts['${row}_$col'] =
              (zoneCounts['${row}_$col'] ?? 0) + 1;
        }
      }
    }

    return zoneCounts;
  }

  static PatternReport generateReport(List<Mistake> allMistakes, {int recurringThreshold = 2}) {
    if (allMistakes.isEmpty) {
      return PatternReport(
        clusters: [],
        totalMistakes: 0,
        recurringCount: 0,
        patternSeverity: 0,
        recommendations: ['لا توجد أخطاء مسجلة، استمر بالتقدم'],
      );
    }

    var clusters = clusterMistakes(allMistakes);
    var recurring = getRecurringPatterns(allMistakes, threshold: recurringThreshold);
    double severityScore = _calculatePatternSeverity(clusters);
    var recommendations = _generateRecommendations(clusters, recurring, recurringThreshold);

    return PatternReport(
      clusters: clusters,
      totalMistakes: allMistakes.length,
      recurringCount: recurring.length,
      patternSeverity: severityScore,
      recommendations: recommendations,
    );
  }

  static double _calculatePatternSeverity(List<MistakeCluster> clusters) {
    if (clusters.isEmpty) return 0;

    double totalScore = 0;
    for (var cluster in clusters) {
      double frequencyWeight = cluster.frequency.toDouble();
      double severityWeight = cluster.maxSeverity + 1;
      totalScore += frequencyWeight * severityWeight;
    }

    return (totalScore / (clusters.length * 20)).clamp(0.0, 1.0);
  }

  static List<String> _generateRecommendations(
    List<MistakeCluster> clusters,
    List<MistakeCluster> recurring,
    int threshold,
  ) {
    List<String> recs = [];

    if (recurring.isNotEmpty) {
      recs.add(
        'يوجد ${recurring.length} أنماط متكررة، ركز على مراجعتها قبل الانتقال لصفحة جديدة',
      );
    }

    var highSeverity = clusters.where((c) => c.maxSeverity >= 3).toList();
    if (highSeverity.isNotEmpty) {
      recs.add(
        'يوجد ${highSeverity.length} مناطق حرجة (أحمر)، تحتاج مراجعة فورية',
      );
    }

    var persistent = clusters.where((c) {
      var days = DateTime.now().difference(c.firstOccurrence).inDays;
      return days > 7 && c.frequency >= threshold;
    }).toList();
    if (persistent.isNotEmpty) {
      recs.add(
        'يوجد ${persistent.length} أخطاء مستمرة لأكثر من أسبوع، استعن بالمشرف',
      );
    }

    if (recs.isEmpty) {
      recs.add('أداؤك جيد، واصل المراجعة المنتظمة');
    }

    return recs;
  }
}
