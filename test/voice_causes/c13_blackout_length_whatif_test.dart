// Probe test: prints VOICE_CAUSE verdict lines by design.
// ignore_for_file: avoid_print
import 'package:alsheikh_app/core/services/madinah_page_layout_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'voice_sim.dart';

// What-if measurement (not a cause): how long a blackout the tracker can
// recover from. Today's restart gap is about 0.85 s. A watchdog restart after
// a stuck final result would be about 1.8 s. The 16 s row is the stress case.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('C13 blackout length what-if: tracker recovery versus gap length', () async {
    final layout = await MadinahPageLayoutService.getPageLayout(182);
    expect(layout, isNotNull);
    final lines = [for (final line in layout!.lines) if (line.isText) line.words];
    final results = <double, VoiceSimResult>{};
    for (final gap in [0.85, 2.0, 4.0, 8.0, 16.0]) {
      final r = runVoiceSimulation(
        lines,
        VoiceSimConfig(
          wordsPerSecond: 2.5,
          sessionSeconds: 4,
          gapSeconds: gap,
          latencySeconds: 0.4,
          totalSeconds: 60,
        ),
      );
      results[gap] = r;
      print(
        'VOICE_CAUSE|C13|gapSeconds=${gap.toStringAsFixed(2)}'
        '|wordsLostInGaps=${r.wordsLostInGaps}'
        '|trackerRejections=${r.trackerRejections}'
        '|maxStallSeconds=${r.maxStallSeconds.toStringAsFixed(2)}'
        '|maxCursorLagAfterGapWords=${r.maxCursorLagAfterGapWords.toStringAsFixed(2)}'
        '|meanLagWords=${r.meanLagWords.toStringAsFixed(2)}'
        '|p95LagWords=${r.p95LagWords.toStringAsFixed(2)}',
      );
    }
    final twoSecond = results[2.0]!;
    final recovers = twoSecond.maxStallSeconds <= 2.0;
    print(
      'VOICE_CAUSE|C13|hypothesis=two_second_blackout_recovers_within_2s'
      '|maxStallSeconds_2s=${twoSecond.maxStallSeconds.toStringAsFixed(2)}'
      '|verdict=${recovers ? 'CONFIRMED' : 'REFUTED'}',
    );
    expect(
      recovers,
      isTrue,
      reason: 'HYPOTHESIS C13: a 2 s blackout (watchdog case) recovers within 2 s',
    );
  });
}
