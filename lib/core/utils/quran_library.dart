import '../models/app_config.dart';

class QuranLibrary {
  static AppConfig? appConfig;

  // الرابط المباشر لمستودعك على GitHub كاحتياطي
  static const String fallbackGithubBase =
      "https://raw.githubusercontent.com/3allemnyshokrn-del/alsheikhQuran/main";

  // ذاكرة مؤقتة لصفحات مصحف المدينة المرفوعة بملف الـ PDF
  static Map<int, String> _pdfPagesMadina = {};

  // ذاكرة مؤقتة لصفحات مصحف الشمرلي المرفوعة بملف الـ PDF
  static Map<int, String> _pdfPagesShamrali = {};

  /// تحديث خريطة الصفحات المخصصة
  static void updatePdfPages({required bool isMadina, required Map<int, String> pages}) {
    if (isMadina) {
      _pdfPagesMadina = pages;
    } else {
      _pdfPagesShamrali = pages;
    }
  }

  static String _buildPageUrl(String baseUrl, int pageNumber, bool isMadina) {
    String fileName = pageNumber.toString().padLeft(3, '0');
    baseUrl = baseUrl.trim();
    
    // إذا كان الرابط تابعاً لـ Archive.org، نقوم بمعالجة المسار وعدم استخدام مجلدات داخلية
    if (baseUrl.contains('archive.org')) {
      if (baseUrl.contains('archive.org/details/')) {
        baseUrl = baseUrl.replaceAll('archive.org/details/', 'archive.org/download/');
      }
      return "$baseUrl/$fileName.jpg";
    } else {
      // للروابط الأخرى (مثل GitHub)، نستخدم المجلدات الداخلية
      String folder = isMadina ? "madina" : "shamrali";
      return "$baseUrl/$folder/$fileName.jpg";
    }
  }

  // دالة توليد الرابط بناءً على رقم الصفحة للرابط الأساسي (للمحاولة الأولى)
  static String getPrimaryPageUrl(int pageNumber, bool isMadina) {
    if (isMadina) {
      if (_pdfPagesMadina.containsKey(pageNumber)) return _pdfPagesMadina[pageNumber]!;
    } else {
      if (_pdfPagesShamrali.containsKey(pageNumber)) return _pdfPagesShamrali[pageNumber]!;
    }
    String baseUrl = appConfig?.primaryImagesBaseUrl ?? fallbackGithubBase;
    return _buildPageUrl(baseUrl, pageNumber, isMadina);
  }

  // دالة توليد الرابط بناءً على رقم الصفحة للرابط الاحتياطي (للمحاولة الثانية)
  static String getFallbackPageUrl(int pageNumber, bool isMadina) {
    if (isMadina) {
      if (_pdfPagesMadina.containsKey(pageNumber)) return _pdfPagesMadina[pageNumber]!;
    } else {
      if (_pdfPagesShamrali.containsKey(pageNumber)) return _pdfPagesShamrali[pageNumber]!;
    }
    String baseUrl = appConfig?.fallbackImagesBaseUrl ?? "https://archive.org/download/293_20260531";
    return _buildPageUrl(baseUrl, pageNumber, isMadina);
  }

  // للتوافق مع الأكواد الحالية التي تعتمد على رابط واحد، سنرجع الرابط الأساسي
  static String getPageUrl(int pageNumber, bool isMadina) {
    return getPrimaryPageUrl(pageNumber, isMadina);
  }

  // دالة توليد رابط الصوت التلقائي
  static String getAudioUrl(int pageNumber) {
    String fileName = pageNumber.toString().padLeft(3, '0');
    String baseUrl = appConfig?.defaultAudioBaseUrl ?? "https://archive.org/download/quran-604-part-page-mp3-by-alhosary-teacher-kids-without-repeat--high-quality";
    return "$baseUrl/$fileName.mp3";
  }

  // دالة توليد رابط الشرح التلقائي
  static String getExplanationUrl(int pageNumber) {
    String fileName = pageNumber.toString().padLeft(3, '0');
    // Get the base URL from settings or use default, and trim whitespace
    String baseUrl = (appConfig?.explanationBaseUrl ?? "https://archive.org/download/qurankalemny").trim();
    
    // Auto-correct details to download for archive.org
    if (baseUrl.contains('archive.org/details/')) {
      baseUrl = baseUrl.replaceAll('archive.org/details/', 'archive.org/download/');
    }
    
    String url = "$baseUrl/$fileName.mp3";
    
    // Append version for cache invalidation if exists
    final versions = appConfig?.explanationVersions;
    if (versions != null && versions.containsKey(pageNumber.toString())) {
      url += "?v=${versions[pageNumber.toString()]}";
    }
    return url;
  }
}
