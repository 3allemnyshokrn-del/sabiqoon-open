class UserRoutinePlan {
  final String id;
  final String title;
  final String subtitle;
  final String
  type; // 'friday_kahf' | 'night_mulk' | 'daily_tadabbur' | 'custom'
  final int startPage;
  final int endPage;
  final int dailyPages;
  final int currentPage;
  final List<int> activeDays; // 1 = Monday .. 7 = Sunday
  final bool isEnabled;
  final bool autoRecurring;
  final DateTime? lastCompletedAt;
  final int streakCount;

  const UserRoutinePlan({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.type,
    this.startPage = 1,
    this.endPage = 1,
    this.dailyPages = 1,
    int? currentPage,
    this.activeDays = const [1, 2, 3, 4, 5, 6, 7],
    this.isEnabled = false,
    this.autoRecurring = true,
    this.lastCompletedAt,
    this.streakCount = 0,
  }) : currentPage = currentPage ?? startPage;

  /// Check whether the routine is currently in its active time window
  bool get isCurrentlyActive {
    if (!isEnabled) return false;
    final now = DateTime.now();

    switch (type) {
      case 'friday_kahf':
        // Solar-time routines are evaluated by UserRoutinesProvider using the
        // shared local solar schedule and the device's saved location.
        return false;

      case 'night_mulk':
        return false;

      case 'daily_tadabbur':
        if (activeDays.isNotEmpty && !activeDays.contains(now.weekday)) {
          return false;
        }
        return true;

      default:
        return true;
    }
  }

  /// Whether the routine has already been completed in the current cycle
  bool get isCompletedInCurrentCycle {
    if (lastCompletedAt == null) return false;
    final now = DateTime.now();
    final completed = lastCompletedAt!;

    switch (type) {
      case 'friday_kahf':
        // If completed between Thursday 6pm and Friday midnight
        final daysDiff = now.difference(completed).inDays;
        return daysDiff < 4 &&
            (completed.weekday == DateTime.friday ||
                completed.weekday == DateTime.thursday);

      case 'night_mulk':
      case 'daily_tadabbur':
      default:
        return now.year == completed.year &&
            now.month == completed.month &&
            now.day == completed.day;
    }
  }

  /// The ordered sequence of pages for this routine
  List<int> get targetPages {
    switch (type) {
      case 'friday_kahf':
        return [for (int p = 293; p <= 304; p++) p];
      case 'night_mulk':
        return const [415, 416, 417, 562, 563, 564];
      default:
        return [for (int p = startPage; p <= endPage; p++) p];
    }
  }

  /// Total pages in this routine range
  int get totalPages => targetPages.length;

  /// Progress percentage (0.0 to 1.0)
  double get progressRatio {
    if (totalPages <= 1) return 0.0;
    final index = targetPages.indexOf(currentPage);
    if (index == -1) return 0.0;
    return (index / (totalPages - 1)).clamp(0.0, 1.0);
  }

  UserRoutinePlan copyWith({
    String? id,
    String? title,
    String? subtitle,
    String? type,
    int? startPage,
    int? endPage,
    int? dailyPages,
    int? currentPage,
    List<int>? activeDays,
    bool? isEnabled,
    bool? autoRecurring,
    DateTime? lastCompletedAt,
    int? streakCount,
  }) {
    return UserRoutinePlan(
      id: id ?? this.id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      type: type ?? this.type,
      startPage: startPage ?? this.startPage,
      endPage: endPage ?? this.endPage,
      dailyPages: dailyPages ?? this.dailyPages,
      currentPage: currentPage ?? this.currentPage,
      activeDays: activeDays ?? this.activeDays,
      isEnabled: isEnabled ?? this.isEnabled,
      autoRecurring: autoRecurring ?? this.autoRecurring,
      lastCompletedAt: lastCompletedAt ?? this.lastCompletedAt,
      streakCount: streakCount ?? this.streakCount,
    );
  }

  factory UserRoutinePlan.fromMap(String id, Map<String, dynamic> data) {
    final start = (data['startPage'] as num?)?.toInt() ?? 1;
    final rawDays = data['activeDays'] as List?;
    final days = rawDays != null
        ? rawDays.map((d) => (d as num).toInt()).toList()
        : const [1, 2, 3, 4, 5, 6, 7];

    return UserRoutinePlan(
      id: id,
      title: data['title'] ?? '',
      subtitle: data['subtitle'] ?? '',
      type: data['type'] ?? 'custom',
      startPage: start,
      endPage: (data['endPage'] as num?)?.toInt() ?? 1,
      dailyPages: (data['dailyPages'] as num?)?.toInt() ?? 1,
      currentPage: (data['currentPage'] as num?)?.toInt() ?? start,
      activeDays: days,
      isEnabled: data['isEnabled'] ?? false,
      autoRecurring: data['autoRecurring'] ?? true,
      lastCompletedAt: data['lastCompletedAt'] != null
          ? DateTime.tryParse(data['lastCompletedAt'].toString())
          : null,
      streakCount: (data['streakCount'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'subtitle': subtitle,
      'type': type,
      'startPage': startPage,
      'endPage': endPage,
      'dailyPages': dailyPages,
      'currentPage': currentPage,
      'activeDays': activeDays,
      'isEnabled': isEnabled,
      'autoRecurring': autoRecurring,
      if (lastCompletedAt != null)
        'lastCompletedAt': lastCompletedAt!.toIso8601String(),
      'streakCount': streakCount,
    };
  }

  /// Default presets available for one-click setup
  static List<UserRoutinePlan> defaultPresets() {
    return const [
      UserRoutinePlan(
        id: 'friday_kahf',
        title: 'نور الجمعة (سورة الكهف)',
        subtitle: 'قراءة سورة الكهف كل يوم جمعة تلقائياً (ص 293 - 304)',
        type: 'friday_kahf',
        startPage: 293,
        endPage: 304,
        currentPage: 293,
        isEnabled: false,
        autoRecurring: true,
      ),
      UserRoutinePlan(
        id: 'night_mulk',
        title: 'منجيات الليل (السجدة والملك)',
        subtitle:
            'قراءة سورتي السجدة والملك كل ليلة قبل النوم (ص 415 - 417 ثم 562 - 564)',
        type: 'night_mulk',
        startPage: 415,
        endPage: 564,
        currentPage: 415,
        isEnabled: false,
        autoRecurring: true,
      ),
      UserRoutinePlan(
        id: 'daily_tadabbur',
        title: 'التدبر اليومي',
        subtitle: 'ورد تدبري يومي مع الإجابة على الأسئلة ونيل تاج التدبر',
        type: 'daily_tadabbur',
        startPage: 1,
        endPage: 604,
        dailyPages: 1,
        currentPage: 1,
        activeDays: [1, 2, 3, 4, 5, 6, 7],
        isEnabled: false,
        autoRecurring: true,
      ),
    ];
  }
}
