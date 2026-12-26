class SurahMetadata {
  final int number;
  final String name;
  final int startPage;

  const SurahMetadata({
    required this.number,
    required this.name,
    required this.startPage,
  });
}

int pageToPart(int pageNumber) {
  if (pageNumber <= 21) return 1;
  if (pageNumber <= 41) return 2;
  if (pageNumber <= 61) return 3;
  if (pageNumber <= 81) return 4;
  if (pageNumber <= 101) return 5;
  if (pageNumber <= 121) return 6;
  if (pageNumber <= 141) return 7;
  if (pageNumber <= 161) return 8;
  if (pageNumber <= 181) return 9;
  if (pageNumber <= 201) return 10;
  if (pageNumber <= 221) return 11;
  if (pageNumber <= 241) return 12;
  if (pageNumber <= 261) return 13;
  if (pageNumber <= 281) return 14;
  if (pageNumber <= 301) return 15;
  if (pageNumber <= 321) return 16;
  if (pageNumber <= 341) return 17;
  if (pageNumber <= 361) return 18;
  if (pageNumber <= 381) return 19;
  if (pageNumber <= 401) return 20;
  if (pageNumber <= 421) return 21;
  if (pageNumber <= 441) return 22;
  if (pageNumber <= 461) return 23;
  if (pageNumber <= 481) return 24;
  if (pageNumber <= 501) return 25;
  if (pageNumber <= 521) return 26;
  if (pageNumber <= 541) return 27;
  if (pageNumber <= 561) return 28;
  if (pageNumber <= 581) return 29;
  return 30;
}

class QuranMetadata {
  static const List<SurahMetadata> surahs = [
    SurahMetadata(number: 1, name: 'الفاتحة', startPage: 1),
    SurahMetadata(number: 2, name: 'البقرة', startPage: 2),
    SurahMetadata(number: 3, name: 'آل عمران', startPage: 50),
    SurahMetadata(number: 4, name: 'النساء', startPage: 77),
    SurahMetadata(number: 5, name: 'المائدة', startPage: 106),
    SurahMetadata(number: 6, name: 'الأنعام', startPage: 128),
    SurahMetadata(number: 7, name: 'الأعراف', startPage: 151),
    SurahMetadata(number: 8, name: 'الأنفال', startPage: 177),
    SurahMetadata(number: 9, name: 'التوبة', startPage: 187),
    SurahMetadata(number: 10, name: 'يونس', startPage: 208),
    SurahMetadata(number: 11, name: 'هود', startPage: 221),
    SurahMetadata(number: 12, name: 'يوسف', startPage: 235),
    SurahMetadata(number: 13, name: 'الرعد', startPage: 249),
    SurahMetadata(number: 14, name: 'ابراهيم', startPage: 255),
    SurahMetadata(number: 15, name: 'الحجر', startPage: 262),
    SurahMetadata(number: 16, name: 'النحل', startPage: 267),
    SurahMetadata(number: 17, name: 'الإسراء', startPage: 282),
    SurahMetadata(number: 18, name: 'الكهف', startPage: 293),
    SurahMetadata(number: 19, name: 'مريم', startPage: 305),
    SurahMetadata(number: 20, name: 'طه', startPage: 312),
    SurahMetadata(number: 21, name: 'الأنبياء', startPage: 322),
    SurahMetadata(number: 22, name: 'الحج', startPage: 332),
    SurahMetadata(number: 23, name: 'المؤمنون', startPage: 342),
    SurahMetadata(number: 24, name: 'النور', startPage: 350),
    SurahMetadata(number: 25, name: 'الفرقان', startPage: 359),
    SurahMetadata(number: 26, name: 'الشعراء', startPage: 367),
    SurahMetadata(number: 27, name: 'النمل', startPage: 377),
    SurahMetadata(number: 28, name: 'القصص', startPage: 385),
    SurahMetadata(number: 29, name: 'العنكبوت', startPage: 396),
    SurahMetadata(number: 30, name: 'الروم', startPage: 404),
    SurahMetadata(number: 31, name: 'لقمان', startPage: 411),
    SurahMetadata(number: 32, name: 'السجدة', startPage: 415),
    SurahMetadata(number: 33, name: 'الأحزاب', startPage: 418),
    SurahMetadata(number: 34, name: 'سبإ', startPage: 428),
    SurahMetadata(number: 35, name: 'فاطر', startPage: 434),
    SurahMetadata(number: 36, name: 'يس', startPage: 440),
    SurahMetadata(number: 37, name: 'الصافات', startPage: 446),
    SurahMetadata(number: 38, name: 'ص', startPage: 453),
    SurahMetadata(number: 39, name: 'الزمر', startPage: 458),
    SurahMetadata(number: 40, name: 'غافر', startPage: 467),
    SurahMetadata(number: 41, name: 'فصلت', startPage: 477),
    SurahMetadata(number: 42, name: 'الشورى', startPage: 483),
    SurahMetadata(number: 43, name: 'الزخرف', startPage: 489),
    SurahMetadata(number: 44, name: 'الدخان', startPage: 496),
    SurahMetadata(number: 45, name: 'الجاثية', startPage: 499),
    SurahMetadata(number: 46, name: 'الأحقاف', startPage: 502),
    SurahMetadata(number: 47, name: 'محمد', startPage: 507),
    SurahMetadata(number: 48, name: 'الفتح', startPage: 511),
    SurahMetadata(number: 49, name: 'الحجرات', startPage: 515),
    SurahMetadata(number: 50, name: 'ق', startPage: 518),
    SurahMetadata(number: 51, name: 'الذاريات', startPage: 520),
    SurahMetadata(number: 52, name: 'الطور', startPage: 523),
    SurahMetadata(number: 53, name: 'النجم', startPage: 526),
    SurahMetadata(number: 54, name: 'القمر', startPage: 528),
    SurahMetadata(number: 55, name: 'الرحمن', startPage: 531),
    SurahMetadata(number: 56, name: 'الواقعة', startPage: 534),
    SurahMetadata(number: 57, name: 'الحديد', startPage: 537),
    SurahMetadata(number: 58, name: 'المجادلة', startPage: 542),
    SurahMetadata(number: 59, name: 'الحشر', startPage: 545),
    SurahMetadata(number: 60, name: 'الممتحنة', startPage: 549),
    SurahMetadata(number: 61, name: 'الصف', startPage: 551),
    SurahMetadata(number: 62, name: 'الجمعة', startPage: 553),
    SurahMetadata(number: 63, name: 'المنافقون', startPage: 554),
    SurahMetadata(number: 64, name: 'التغابن', startPage: 556),
    SurahMetadata(number: 65, name: 'الطلاق', startPage: 558),
    SurahMetadata(number: 66, name: 'التحريم', startPage: 560),
    SurahMetadata(number: 67, name: 'الملك', startPage: 562),
    SurahMetadata(number: 68, name: 'القلم', startPage: 564),
    SurahMetadata(number: 69, name: 'الحاقة', startPage: 566),
    SurahMetadata(number: 70, name: 'المعارج', startPage: 568),
    SurahMetadata(number: 71, name: 'نوح', startPage: 570),
    SurahMetadata(number: 72, name: 'الجن', startPage: 572),
    SurahMetadata(number: 73, name: 'المزمل', startPage: 574),
    SurahMetadata(number: 74, name: 'المدثر', startPage: 575),
    SurahMetadata(number: 75, name: 'القيامة', startPage: 577),
    SurahMetadata(number: 76, name: 'الانسان', startPage: 578),
    SurahMetadata(number: 77, name: 'المرسلات', startPage: 580),
    SurahMetadata(number: 78, name: 'النبإ', startPage: 582),
    SurahMetadata(number: 79, name: 'النازعات', startPage: 583),
    SurahMetadata(number: 80, name: 'عبس', startPage: 585),
    SurahMetadata(number: 81, name: 'التكوير', startPage: 586),
    SurahMetadata(number: 82, name: 'الإنفطار', startPage: 587),
    SurahMetadata(number: 83, name: 'المطففين', startPage: 587),
    SurahMetadata(number: 84, name: 'الإنشقاق', startPage: 589),
    SurahMetadata(number: 85, name: 'البروج', startPage: 590),
    SurahMetadata(number: 86, name: 'الطارق', startPage: 591),
    SurahMetadata(number: 87, name: 'الأعلى', startPage: 591),
    SurahMetadata(number: 88, name: 'الغاشية', startPage: 592),
    SurahMetadata(number: 89, name: 'الفجر', startPage: 593),
    SurahMetadata(number: 90, name: 'البلد', startPage: 594),
    SurahMetadata(number: 91, name: 'الشمس', startPage: 595),
    SurahMetadata(number: 92, name: 'الليل', startPage: 595),
    SurahMetadata(number: 93, name: 'الضحى', startPage: 596),
    SurahMetadata(number: 94, name: 'الشرح', startPage: 596),
    SurahMetadata(number: 95, name: 'التين', startPage: 597),
    SurahMetadata(number: 96, name: 'العلق', startPage: 597),
    SurahMetadata(number: 97, name: 'القدر', startPage: 598),
    SurahMetadata(number: 98, name: 'البينة', startPage: 598),
    SurahMetadata(number: 99, name: 'الزلزلة', startPage: 599),
    SurahMetadata(number: 100, name: 'العاديات', startPage: 599),
    SurahMetadata(number: 101, name: 'القارعة', startPage: 600),
    SurahMetadata(number: 102, name: 'التكاثر', startPage: 600),
    SurahMetadata(number: 103, name: 'العصر', startPage: 601),
    SurahMetadata(number: 104, name: 'الهمزة', startPage: 601),
    SurahMetadata(number: 105, name: 'الفيل', startPage: 601),
    SurahMetadata(number: 106, name: 'قريش', startPage: 602),
    SurahMetadata(number: 107, name: 'الماعون', startPage: 602),
    SurahMetadata(number: 108, name: 'الكوثر', startPage: 602),
    SurahMetadata(number: 109, name: 'الكافرون', startPage: 603),
    SurahMetadata(number: 110, name: 'النصر', startPage: 603),
    SurahMetadata(number: 111, name: 'المسد', startPage: 603),
    SurahMetadata(number: 112, name: 'الإخلاص', startPage: 604),
    SurahMetadata(number: 113, name: 'الفلق', startPage: 604),
    SurahMetadata(number: 114, name: 'الناس', startPage: 604),
  ];
}
