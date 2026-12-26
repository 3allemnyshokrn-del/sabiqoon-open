// Probe test: prints VOICE_CAUSE verdict lines by design.
// ignore_for_file: avoid_print
import 'package:alsheikh_app/core/services/madinah_page_layout_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'voice_sim.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('C06 recognition latency and display lag', () async {
    final layout = await MadinahPageLayoutService.getPageLayout(182);
    expect(layout, isNotNull);
    final lines = [for (final line in layout!.lines) if (line.isText) line.words];
    final results = <double, VoiceSimResult>{};
    for (final latency in <double>[0.0, 0.3, 0.7, 1.2]) {
      final result = runVoiceSimulation(lines, VoiceSimConfig(
        wordsPerSecond: 2.5,
        latencySeconds: latency,
        partialPeriodSeconds: 0.3,
        totalSeconds: 60,
      ));
      results[latency] = result;
      print('VOICE_CAUSE|C06|latency_s=${latency.toStringAsFixed(2)}|meanLagWords=${result.meanLagWords.toStringAsFixed(2)}|p95LagWords=${result.p95LagWords.toStringAsFixed(2)}|meanLagSeconds=${(result.meanLagWords / 2.5).toStringAsFixed(2)}');
    }
    final mean03 = results[0.3]!.meanLagWords;
    final mean12 = results[1.2]!.meanLagWords;
    final confirmed = mean12 >= mean03 + 0.5 && results[0.0]!.meanLagWords < 1.0;
    print('VOICE_CAUSE|C06|hypothesis=meanLag12>=meanLag03+0.5_and_meanLag0<1|meanLag_0_3=${mean03.toStringAsFixed(2)}|meanLag_1_2=${mean12.toStringAsFixed(2)}|meanLag_0=${results[0.0]!.meanLagWords.toStringAsFixed(2)}|verdict=${confirmed ? 'CONFIRMED' : 'REFUTED'}');
    expect(mean12, greaterThanOrEqualTo(mean03 + 0.5));
    expect(results[0.0]!.meanLagWords, lessThan(1.0));

    final burst = runVoiceSimulation(lines, const VoiceSimConfig(
      wordsPerSecond: 2.5,
      latencySeconds: 0.3,
      partialPeriodSeconds: 1.0,
      totalSeconds: 60,
    ));
    print('VOICE_CAUSE|C06b|measurement=burst_partials|meanLagWords=${burst.meanLagWords.toStringAsFixed(2)}|p95LagWords=${burst.p95LagWords.toStringAsFixed(2)}');
  });
}
