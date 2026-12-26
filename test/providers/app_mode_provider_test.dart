import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/providers/app_mode_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AppModeProvider', () {
    test('concurrent initialization shares stable restored state', () async {
      SharedPreferences.setMockInitialValues({
        'lastMode': 'freeReading',
        'lastPartId': 3,
        'lastBoardId': 42,
      });
      final provider = AppModeProvider();

      await Future.wait([
        provider.ensureInitialized(),
        provider.init(),
        provider.ensureInitialized(),
      ]);

      expect(provider.currentMode, AppMode.freeReading);
      expect(provider.lastPartId, 3);
      expect(provider.lastBoardId, 42);
    });

    test('free reading persists its part and board position', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = AppModeProvider();

      await provider.saveLastPosition(
        mode: AppMode.freeReading,
        partId: 5,
        boardId: 87,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(provider.currentMode, AppMode.freeReading);
      expect(provider.lastPartId, 5);
      expect(provider.lastBoardId, 87);
      expect(prefs.getString('lastMode'), 'freeReading');
      expect(prefs.getInt('lastPartId'), 5);
      expect(prefs.getInt('lastBoardId'), 87);
    });

    test(
      'competition mode cannot overwrite the free-reading position',
      () async {
        SharedPreferences.setMockInitialValues({});
        final provider = AppModeProvider();

        await provider.saveLastPosition(
          mode: AppMode.freeReading,
          partId: 1,
          boardId: 2,
        );
        await provider.saveLastPosition(
          mode: AppMode.compReading,
          partId: 99,
          boardId: 100,
          compId: 'competition-1',
        );

        final prefs = await SharedPreferences.getInstance();
        expect(provider.currentMode, AppMode.compReading);
        expect(provider.lastPartId, 1);
        expect(provider.lastBoardId, 2);
        expect(provider.lastCompId, 'competition-1');
        expect(prefs.getString('lastMode'), 'compReading');
        expect(prefs.getInt('lastPartId'), 1);
        expect(prefs.getInt('lastBoardId'), 2);
        expect(prefs.getString('lastCompId'), 'competition-1');
      },
    );

    test('plan mode cannot overwrite the free-reading position', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = AppModeProvider();

      await provider.saveLastPosition(
        mode: AppMode.freeReading,
        partId: 7,
        boardId: 140,
      );
      await provider.saveLastPosition(
        mode: AppMode.planReading,
        partId: 88,
        boardId: 200,
        planId: 'plan-1',
      );

      final prefs = await SharedPreferences.getInstance();
      expect(provider.currentMode, AppMode.planReading);
      expect(provider.lastPartId, 7);
      expect(provider.lastBoardId, 140);
      expect(provider.lastPlanId, 'plan-1');
      expect(prefs.getString('lastMode'), 'planReading');
      expect(prefs.getInt('lastPartId'), 7);
      expect(prefs.getInt('lastBoardId'), 140);
      expect(prefs.getString('lastPlanId'), 'plan-1');
    });
  });
}
