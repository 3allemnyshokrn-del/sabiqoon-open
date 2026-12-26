import 'package:flutter/foundation.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;
import 'plan_calendar_timezone_stub.dart'
    if (dart.library.js_interop) 'plan_calendar_timezone_web.dart'
    as browser_timezone;

/// Calendar helpers for study plans. Plan dates are stored as date-only UTC
/// values; the plan's IANA zone determines which calendar day an instant falls
/// on, regardless of the device currently viewing the plan.
class PlanCalendar {
  PlanCalendar._();

  static bool _timezoneDataInitialized = false;
  static String? _deviceTimezoneId;

  static void _ensureTimezoneData() {
    if (_timezoneDataInitialized) return;
    timezone_data.initializeTimeZones();
    _timezoneDataInitialized = true;
  }

  static Future<void> initialize() async {
    _ensureTimezoneData();
    try {
      await getDeviceTimezoneId();
    } catch (error) {
      debugPrint('PlanCalendar: could not read device timezone: $error');
    }
  }

  static Future<String> getDeviceTimezoneId({bool refresh = false}) async {
    _ensureTimezoneData();
    final cached = _deviceTimezoneId;
    if (!refresh && cached != null) return cached;

    final String identifier;
    if (kIsWeb) {
      // On the web, read the browser's IANA zone directly. This avoids a
      // MethodChannel registration failure preventing plan creation.
      identifier = browser_timezone.getLocalTimezone();
    } else {
      final info = await FlutterTimezone.getLocalTimezone();
      identifier = info.identifier;
    }
    // Validate against the bundled IANA database before persisting the ID.
    timezone.getLocation(identifier);
    _deviceTimezoneId = identifier;
    return identifier;
  }

  static String? get cachedDeviceTimezoneId => _deviceTimezoneId;

  static DateTime today(String? timezoneId, {DateTime? instant}) =>
      dayForInstant(instant ?? DateTime.now(), timezoneId);

  static DateTime dayForInstant(DateTime instant, String? timezoneId) {
    final localZoneId = timezoneId ?? _deviceTimezoneId;
    if (localZoneId == null || localZoneId.isEmpty) {
      final local = instant.toLocal();
      return DateTime.utc(local.year, local.month, local.day);
    }

    try {
      _ensureTimezoneData();
      final zoned = timezone.TZDateTime.from(
        instant.toUtc(),
        timezone.getLocation(localZoneId),
      );
      return DateTime.utc(zoned.year, zoned.month, zoned.day);
    } catch (error) {
      debugPrint('PlanCalendar: invalid timezone "$localZoneId": $error');
      final local = instant.toLocal();
      return DateTime.utc(local.year, local.month, local.day);
    }
  }

  static DateTime dateOnly(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day);

  static DateTime? parseDateKey(String? value) {
    if (value == null) return null;
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) return null;
    final parsed = DateTime.utc(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  }

  static String dateKey(DateTime value) {
    final date = dateOnly(value);
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  static DateTime endOfDay(DateTime date, String? timezoneId) {
    final localZoneId = timezoneId ?? _deviceTimezoneId;
    if (localZoneId == null || localZoneId.isEmpty) {
      final local = DateTime(date.year, date.month, date.day, 23, 59, 59, 999);
      return local;
    }

    _ensureTimezoneData();
    final localEnd = timezone.TZDateTime(
      timezone.getLocation(localZoneId),
      date.year,
      date.month,
      date.day,
      23,
      59,
      59,
      999,
    );
    return localEnd.toUtc();
  }

  /// A compatibility timestamp for old clients. New clients use the date key.
  static DateTime legacyTimestamp(DateTime value) {
    final date = dateOnly(value);
    return DateTime.utc(date.year, date.month, date.day, 12);
  }
}
