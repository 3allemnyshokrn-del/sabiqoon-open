class Reciter {
  final String id;
  final String name;
  final String type;
  final String baseUrl;

  Reciter({
    required this.id,
    required this.name,
    required this.type,
    required this.baseUrl,
  });

  factory Reciter.fromMap(Map<String, dynamic> map, String id) {
    return Reciter(
      id: id,
      name: map['name'] ?? '',
      type: map['type'] ?? '',
      baseUrl: map['baseUrl'] ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'type': type,
      'baseUrl': baseUrl,
    };
  }

  /// يولد رابط ملف التلاوة الصوتية للصفحة المحددة مع تنظيف الرابط وضمان الشرطة المائلة
  String buildPageAudioUrl(int pageNumber) {
    String cleanBase = baseUrl.trim();
    if (cleanBase.contains('archive.org/details/')) {
      cleanBase = cleanBase.replaceAll('archive.org/details/', 'archive.org/download/');
    }
    if (!cleanBase.endsWith('/')) {
      cleanBase = '$cleanBase/';
    }
    final fileName = pageNumber.toString().padLeft(3, '0');
    return '$cleanBase$fileName.mp3';
  }

  /// قائمة القراء الافتراضية المعتمدة في حال عدم وجود قراء في قاعدة البيانات أو انقطاع الاتصال
  static final List<Reciter> defaultReciters = [
    Reciter(
      id: 'default_husary_teacher',
      name: 'الشيخ محمود خليل الحصري',
      type: 'مصحف معلم للأطفال',
      baseUrl: 'https://archive.org/download/quran-604-part-page-mp3-by-alhosary-teacher-kids-without-repeat--high-quality/',
    ),
    Reciter(
      id: 'default_minshawi_murattal',
      name: 'الشيخ محمد صديق المنشاوي',
      type: 'مرتل',
      baseUrl: 'https://archive.org/download/Quran-Page-604-Al-Minshawi-Murattal/',
    ),
    Reciter(
      id: 'default_alafasy',
      name: 'الشيخ مشاري راشد العفاسي',
      type: 'مرتل',
      baseUrl: 'https://archive.org/download/quran-604-page-alafasy/',
    ),
    Reciter(
      id: 'default_abdulbasit',
      name: 'الشيخ عبد الباسط عبد الصمد',
      type: 'مرتل',
      baseUrl: 'https://archive.org/download/Quran-Page-604-Abdul-Basit-Murattal/',
    ),
  ];
}
