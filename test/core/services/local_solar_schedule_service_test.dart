import 'package:alsheikh_app/core/services/local_solar_schedule_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late LocalSolarScheduleService service;

  setUp(() {
    service = LocalSolarScheduleService(
      initialLocation: const SolarLocation(
        latitude: 24.7136,
        longitude: 46.6753,
        label: 'الرياض',
        source: 'city',
      ),
    );
  });

  group('LocalSolarScheduleService', () {
    test('calculates Riyadh sunset and Fajr near the Umm al-Qura defaults', () {
      final sunset = service.sunsetOn(DateTime(2026, 11, 26));
      final fajr = service.fajrOn(DateTime(2026, 11, 27));

      expect(sunset, isNotNull);
      expect(fajr, isNotNull);
      expect(sunset!.toUtc().hour, inInclusiveRange(14, 15));
      expect(fajr!.toUtc().hour, inInclusiveRange(1, 3));
    });

    test(
      'opens Friday from Thursday sunset plus 30 minutes to Friday sunset',
      () {
        final friday = DateTime(2026, 11, 27);
        final window = service.fridayWindow(
          friday.add(const Duration(hours: 10)),
        )!;
        final thursdaySunset = service.sunsetOn(
          friday.subtract(const Duration(days: 1)),
        )!;
        final fridaySunset = service.sunsetOn(friday)!;

        expect(
          window.opensAt.toUtc(),
          thursdaySunset.add(const Duration(minutes: 30)).toUtc(),
        );
        expect(window.closesAt.toUtc(), fridaySunset.toUtc());
        expect(window.contains(window.opensAt), isTrue);
        expect(window.contains(window.closesAt), isFalse);
      },
    );

    test('night window runs from local sunset until the next local Fajr', () {
      final date = DateTime(2026, 11, 26);
      final sunset = service.sunsetOn(date)!;
      final fajr = service.fajrOn(date.add(const Duration(days: 1)))!;
      final window = service.nightWindow(
        sunset.add(const Duration(minutes: 5)),
      )!;

      expect(window.opensAt.toUtc(), sunset.toUtc());
      expect(window.closesAt.toUtc(), fajr.toUtc());
      expect(window.contains(sunset.add(const Duration(minutes: 5))), isTrue);
    });

    test('finds the next shared solar boundary for local-window consumers', () {
      final sunset = service.sunsetOn(DateTime(2026, 11, 26))!;
      final next = service.nextBoundary(
        sunset.subtract(const Duration(minutes: 1)),
        friday: true,
        night: true,
      );

      expect(next?.toUtc(), sunset.toUtc());
    });

    test(
      'returns no solar event when the selected latitude has no twilight event',
      () {
        final polar = LocalSolarScheduleService(
          initialLocation: const SolarLocation(
            latitude: 89,
            longitude: 0,
            label: 'القطب الشمالي',
            source: 'city',
          ),
        );
        expect(polar.sunsetOn(DateTime(2026, 6, 21)), isNull);
        expect(polar.fajrOn(DateTime(2026, 6, 21)), isNull);
      },
    );
  });
}
