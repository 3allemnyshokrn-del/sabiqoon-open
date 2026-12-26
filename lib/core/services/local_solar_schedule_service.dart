import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SolarLocation {
  const SolarLocation({
    required this.latitude,
    required this.longitude,
    required this.label,
    required this.source,
  });

  final double latitude;
  final double longitude;
  final String label;
  final String source;
}

class LocalSolarWindow {
  const LocalSolarWindow({required this.opensAt, required this.closesAt});

  final DateTime opensAt;
  final DateTime closesAt;

  bool contains(DateTime value) =>
      !value.isBefore(opensAt) && value.isBefore(closesAt);
}

/// Calculates the app's Friday and night windows locally from one saved
/// coordinate and the device's current timezone. Coordinates never leave the
/// device. Fajr uses the Umm al-Qura 18.5 degree twilight angle.
class LocalSolarScheduleService {
  LocalSolarScheduleService({SolarLocation? initialLocation})
    : _location = initialLocation;

  static const _latitudeKey = 'local_solar_latitude';
  static const _longitudeKey = 'local_solar_longitude';
  static const _labelKey = 'local_solar_location_label';
  static const _sourceKey = 'local_solar_location_source';
  static const fajrAngleDegrees = 18.5;

  SolarLocation? _location;
  final Map<String, DateTime?> _eventCache = {};

  SolarLocation? get location => _location;
  bool get hasLocation => _location != null;

  void invalidateCache() => _eventCache.clear();

  Future<SolarLocation?> loadSavedLocation() async {
    final prefs = await SharedPreferences.getInstance();
    final latitude = prefs.getDouble(_latitudeKey);
    final longitude = prefs.getDouble(_longitudeKey);
    if (latitude == null || longitude == null) return null;
    _location = SolarLocation(
      latitude: latitude,
      longitude: longitude,
      label: prefs.getString(_labelKey) ?? 'موقع محفوظ على هذا الجهاز',
      source: prefs.getString(_sourceKey) ?? 'device',
    );
    _eventCache.clear();
    return _location;
  }

  Future<SolarLocation> useDeviceLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocalSolarLocationException('location-service-disabled');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const LocalSolarLocationException('location-denied');
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocalSolarLocationException('location-denied-forever');
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.low,
        timeLimit: Duration(seconds: 12),
      ),
    );
    return saveLocation(
      latitude: position.latitude,
      longitude: position.longitude,
      label: 'موقع الجهاز',
      source: 'device',
    );
  }

  Future<SolarLocation> useCity({
    required double latitude,
    required double longitude,
    required String label,
  }) => saveLocation(
    latitude: latitude,
    longitude: longitude,
    label: label,
    source: 'city',
  );

  Future<SolarLocation> saveLocation({
    required double latitude,
    required double longitude,
    required String label,
    required String source,
  }) async {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      throw ArgumentError('Invalid solar coordinates.');
    }
    final location = SolarLocation(
      latitude: latitude,
      longitude: longitude,
      label: label,
      source: source,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_latitudeKey, latitude);
    await prefs.setDouble(_longitudeKey, longitude);
    await prefs.setString(_labelKey, label);
    await prefs.setString(_sourceKey, source);
    _location = location;
    _eventCache.clear();
    return location;
  }

  DateTime? sunsetOn(DateTime localDate) =>
      _solarEvent(localDate, zenithDegrees: 90.833, morning: false);

  DateTime? fajrOn(DateTime localDate) => _solarEvent(
    localDate,
    zenithDegrees: 90 + fajrAngleDegrees,
    morning: true,
  );

  LocalSolarWindow? fridayWindow(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final daysUntilFriday = (DateTime.friday - today.weekday) % 7;
    final friday = today.add(Duration(days: daysUntilFriday));
    final thursday = friday.subtract(const Duration(days: 1));
    final sunsetThursday = sunsetOn(thursday);
    final sunsetFriday = sunsetOn(friday);
    if (sunsetThursday == null || sunsetFriday == null) return null;
    return LocalSolarWindow(
      opensAt: sunsetThursday.add(const Duration(minutes: 30)),
      closesAt: sunsetFriday,
    );
  }

  LocalSolarWindow? nightWindow(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final sunsetToday = sunsetOn(today);
    final fajrTomorrow = fajrOn(today.add(const Duration(days: 1)));
    if (sunsetToday != null &&
        fajrTomorrow != null &&
        !now.isBefore(sunsetToday)) {
      return LocalSolarWindow(opensAt: sunsetToday, closesAt: fajrTomorrow);
    }
    final sunsetYesterday = sunsetOn(today.subtract(const Duration(days: 1)));
    final fajrToday = fajrOn(today);
    if (sunsetYesterday == null || fajrToday == null) return null;
    return LocalSolarWindow(opensAt: sunsetYesterday, closesAt: fajrToday);
  }

  bool isFridayWindowOpen([DateTime? at]) {
    final time = at ?? DateTime.now();
    return fridayWindow(time)?.contains(time) ?? false;
  }

  bool isNightWindowOpen([DateTime? at]) {
    final time = at ?? DateTime.now();
    return nightWindow(time)?.contains(time) ?? false;
  }

  DateTime? nextBoundary(
    DateTime now, {
    required bool friday,
    required bool night,
  }) {
    if (_location == null || (!friday && !night)) return null;
    final candidates = <DateTime>[];
    for (var offset = -1; offset <= 8; offset++) {
      final day = DateTime(now.year, now.month, now.day + offset);
      if (friday) {
        final weekdayOffset = (DateTime.friday - day.weekday) % 7;
        final targetFriday = day.add(Duration(days: weekdayOffset));
        final sunsetThursday = sunsetOn(
          targetFriday.subtract(const Duration(days: 1)),
        );
        final sunsetFriday = sunsetOn(targetFriday);
        if (sunsetThursday != null) {
          candidates.add(sunsetThursday.add(const Duration(minutes: 30)));
        }
        if (sunsetFriday != null) candidates.add(sunsetFriday);
      }
      if (night) {
        final sunset = sunsetOn(day);
        final fajr = fajrOn(day);
        if (sunset != null) candidates.add(sunset);
        if (fajr != null) candidates.add(fajr);
      }
    }
    candidates.sort();
    for (final candidate in candidates) {
      if (candidate.isAfter(now)) return candidate;
    }
    return null;
  }

  DateTime? _solarEvent(
    DateTime localDate, {
    required double zenithDegrees,
    required bool morning,
  }) {
    final location = _location;
    if (location == null) return null;
    final key =
        '${location.latitude}:${location.longitude}:'
        '${localDate.year}-${localDate.month}-${localDate.day}:'
        '$zenithDegrees:$morning';
    if (_eventCache.containsKey(key)) return _eventCache[key];

    final dateUtc = DateTime.utc(
      localDate.year,
      localDate.month,
      localDate.day,
    );
    final dayOfYear =
        dateUtc.difference(DateTime.utc(localDate.year)).inDays + 1;
    final gamma = 2 * math.pi / 365 * (dayOfYear - 1);
    final equationOfTime =
        229.18 *
        (0.000075 +
            0.001868 * math.cos(gamma) -
            0.032077 * math.sin(gamma) -
            0.014615 * math.cos(2 * gamma) -
            0.040849 * math.sin(2 * gamma));
    final declination =
        0.006918 -
        0.399912 * math.cos(gamma) +
        0.070257 * math.sin(gamma) -
        0.006758 * math.cos(2 * gamma) +
        0.000907 * math.sin(2 * gamma) -
        0.002697 * math.cos(3 * gamma) +
        0.00148 * math.sin(3 * gamma);
    final latitude = location.latitude * math.pi / 180;
    final zenith = zenithDegrees * math.pi / 180;
    final denominator = math.cos(latitude) * math.cos(declination);
    if (denominator.abs() < 1e-10) {
      _eventCache[key] = null;
      return null;
    }
    final cosineHourAngle =
        (math.cos(zenith) - math.sin(latitude) * math.sin(declination)) /
        denominator;
    if (cosineHourAngle < -1 || cosineHourAngle > 1) {
      _eventCache[key] = null;
      return null;
    }
    final hourAngle = math.acos(cosineHourAngle) * 180 / math.pi;
    final solarNoonUtcMinutes = 720 - 4 * location.longitude - equationOfTime;
    final eventUtcMinutes =
        solarNoonUtcMinutes + (morning ? -4 : 4) * hourAngle;
    final event = dateUtc
        .add(Duration(minutes: eventUtcMinutes.round()))
        .toLocal();
    _eventCache[key] = event;
    return event;
  }
}

class LocalSolarLocationException implements Exception {
  const LocalSolarLocationException(this.code);
  final String code;

  @override
  String toString() => code;
}
