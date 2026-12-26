enum PartStatus { completed, inProgress, notReady }

class PartInfo {
  final int partId;
  final PartStatus status;
  final int boardCount;
  final int completedBoards;
  final int inProgressBoards;

  PartInfo({
    required this.partId,
    required this.status,
    required this.boardCount,
    this.completedBoards = 0,
    this.inProgressBoards = 0,
  });

  double get progressPercent => boardCount > 0 ? completedBoards / boardCount : 0.0;
  double get inProgressPercent => boardCount > 0 ? inProgressBoards / boardCount : 0.0;

  String get statusLabel {
    switch (status) {
      case PartStatus.completed:
        return 'مكتمل';
      case PartStatus.inProgress:
        return 'قيد التجهيز';
      case PartStatus.notReady:
        return 'غير جاهز';
    }
  }

  String get subtitle {
    if (status == PartStatus.notReady) return statusLabel;
    if (completedBoards > 0 || inProgressBoards > 0) {
      return 'الإتقان: ${(progressPercent * 100).toStringAsFixed(0)}٪ (تم إنجاز $completedBoards من $boardCount صفحة)';
    }
    return '$boardCount صفحة';
  }
}
