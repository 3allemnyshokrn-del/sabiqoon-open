import 'package:alsheikh_app/core/enums/app_mode.dart';
import 'package:alsheikh_app/core/models/models.dart';
import 'package:alsheikh_app/features/mushaf/mushaf_screen.dart';
import 'package:alsheikh_app/providers/study_plan_provider.dart';
import 'package:flutter_test/flutter_test.dart';

class _Plans extends Fake implements StudyPlanProvider {
  _Plans({
    this.loaded = true,
    this.isLoading = false,
    this.currentPlan,
    this.readingPlan,
  });
  final bool loaded;
  @override
  final bool isLoading;
  @override
  final StudyPlan? currentPlan;
  @override
  final StudyPlan? readingPlan;
  @override
  bool hasLoadedPlansFor(String studentUid) => loaded && studentUid == 'me';
}

class _Plan extends Fake implements StudyPlan {}

void main() {
  bool leaves(_Plans plans, AppMode mode, {String uid = 'me'}) =>
      planProviderLacksPlan(plans, mode, uid);

  test('a plan mode ends only when its own plan is gone', () {
    final none = _Plans();
    expect(leaves(none, AppMode.planMemorization), isTrue);
    expect(leaves(none, AppMode.planReading), isTrue);
    for (final mode in [
      AppMode.freeReading,
      AppMode.compMemorization,
      AppMode.compReading,
    ]) {
      expect(leaves(none, mode), isFalse);
    }
    final memorization = _Plans(currentPlan: _Plan());
    expect(leaves(memorization, AppMode.planMemorization), isFalse);
    expect(leaves(memorization, AppMode.planReading), isTrue);
    final reading = _Plans(readingPlan: _Plan());
    expect(leaves(reading, AppMode.planReading), isFalse);
    expect(leaves(reading, AppMode.planMemorization), isTrue);
  });

  test('loading, offline or another account never ends the mode', () {
    const mode = AppMode.planMemorization;
    expect(leaves(_Plans(isLoading: true), mode), isFalse);
    expect(leaves(_Plans(loaded: false), mode), isFalse);
    expect(leaves(_Plans(), mode, uid: 'other'), isFalse);
  });

  test('only the two memorization modes offer a recitation request', () {
    expect(AppMode.values.where((mode) => mode.hasRecitationButton), [
      AppMode.planMemorization,
      AppMode.compMemorization,
    ]);
  });
}
