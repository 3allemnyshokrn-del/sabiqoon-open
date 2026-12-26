import 'dart:math' as math;

/// A Hijri (Islamic) calendar date.
class HijriDate {
  const HijriDate({required this.year, required this.month, required this.day});

  final int year;

  /// 1 = محرم … 12 = ذو الحجة.
  final int month;

  /// 1..30.
  final int day;

  @override
  bool operator ==(Object other) =>
      other is HijriDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => 'HijriDate($year-$month-$day)';
}

/// Arithmetical (tabular) Hijri calendar.
///
/// The app has no Hijri helper or data package, so this is a small conversion
/// that needs no data files and no new dependency. It is the civil arithmetic
/// calendar, so it can differ by one day from the official calendar of a
/// country (for example Umm al-Qura or local moon sighting). Show it as a
/// convenience, not as a legal date.
///
/// Valid for Gregorian dates from 16 July 622 onward (1 Muharram 1 AH).
class HijriCalendar {
  HijriCalendar._();

  static const List<String> monthNamesAr = [
    'محرم',
    'صفر',
    'ربيع الأول',
    'ربيع الآخر',
    'جمادى الأولى',
    'جمادى الآخرة',
    'رجب',
    'شعبان',
    'رمضان',
    'شوال',
    'ذو القعدة',
    'ذو الحجة',
  ];

  /// Index 0 is Monday, matching [DateTime.weekday] minus one.
  static const List<String> weekdayNamesAr = [
    'الاثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];

  /// Fixed day number of 1 Muharram 1 AH (Julian 16 July 622).
  static const int _islamicEpoch = 227015;

  static const List<int> _daysBeforeMonth = [
    0,
    31,
    59,
    90,
    120,
    151,
    181,
    212,
    243,
    273,
    304,
    334,
  ];

  /// Converts the calendar day of [date] (its local year, month and day).
  static HijriDate fromGregorian(DateTime date) {
    final fixed = _gregorianToFixed(date.year, date.month, date.day);
    final year = (30 * (fixed - _islamicEpoch) + 10646) ~/ 10631;
    final priorDays = fixed - _islamicToFixed(year, 1, 1);
    // Month m starts at ceil(29.5 * (m - 1)) days into the year (see
    // _islamicToFixed), so the month of a day is floor(priorDays / 29.5) + 1.
    // Computed in integers; the 355-day year ends with month 12 still open.
    final month = math.min(12, ((2 * priorDays) ~/ 59) + 1);
    final day = fixed - _islamicToFixed(year, month, 1) + 1;
    return HijriDate(year: year, month: month, day: day);
  }

  /// Arabic label such as «الخميس 6 جمادى الآخرة 1448 هـ».
  static String formatArabic(DateTime gregorianDate) {
    final hijri = fromGregorian(gregorianDate);
    final weekday = weekdayNamesAr[gregorianDate.weekday - 1];
    return '$weekday ${hijri.day} ${monthNamesAr[hijri.month - 1]} ${hijri.year} هـ';
  }

  static int _gregorianToFixed(int year, int month, int day) {
    final priorYears = year - 1;
    var fixed =
        365 * priorYears +
        priorYears ~/ 4 -
        priorYears ~/ 100 +
        priorYears ~/ 400;
    fixed += _daysBeforeMonth[month - 1];
    if (month > 2 && _isGregorianLeapYear(year)) fixed += 1;
    return fixed + day;
  }

  static bool _isGregorianLeapYear(int year) =>
      (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;

  static int _islamicToFixed(int year, int month, int day) {
    // ceil(29.5 * (month - 1)) in integers.
    final daysBeforeMonth = (59 * (month - 1) + 1) ~/ 2;
    return day +
        daysBeforeMonth +
        (year - 1) * 354 +
        (3 + 11 * year) ~/ 30 +
        _islamicEpoch -
        1;
  }
}
