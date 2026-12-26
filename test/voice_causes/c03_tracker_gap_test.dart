// Probe test: prints VOICE_CAUSE verdict lines by design.
// ignore_for_file: avoid_print
import 'package:alsheikh_app/core/services/madinah_page_layout_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'voice_sim.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('C03 tracker recovery after restart gaps', () async {
    final layout = await MadinahPageLayoutService.getPageLayout(182);
    expect(layout, isNotNull);
    final lines = [for (final line in layout!.lines) if (line.isText) line.words];
    final control = runVoiceSimulation(lines, const VoiceSimConfig(
      wordsPerSecond: 2.5, sessionSeconds: 1e9, latencySeconds: 0.4, totalSeconds: 60,
    ));
    final controlOk = control.maxCursorLagAfterGapWords == 0 && control.trackerRejections <= 2;
    _printResult('C03a', control, 'measurement=full_result');
    print('VOICE_CAUSE|C03a|hypothesis=maxCursorLagAfterGapWords==0_and_trackerRejections<=2|maxCursorLagAfterGapWords=${control.maxCursorLagAfterGapWords.toStringAsFixed(2)}|trackerRejections=${control.trackerRejections}|verdict=${controlOk ? 'CONTROL_OK' : 'CONTROL_FAILED'}');
    expect(control.maxCursorLagAfterGapWords, 0);
    expect(control.trackerRejections, lessThanOrEqualTo(2));

    final result = runVoiceSimulation(lines, const VoiceSimConfig(
      wordsPerSecond: 2.5, sessionSeconds: 4, gapSeconds: 0.85,
      latencySeconds: 0.4, totalSeconds: 60,
    ));
    final confirmed = result.maxCursorLagAfterGapWords >= 2;
    _printResult('C03', result, 'measurement=full_result');
    print('VOICE_CAUSE|C03|hypothesis=maxCursorLagAfterGapWords>=2|maxCursorLagAfterGapWords=${result.maxCursorLagAfterGapWords.toStringAsFixed(2)}|meanLagWords=${result.meanLagWords.toStringAsFixed(2)}|verdict=${confirmed ? 'CONFIRMED' : 'REFUTED'}');
    expect(result.maxCursorLagAfterGapWords, greaterThanOrEqualTo(2));

    final longGap = runVoiceSimulation(lines, const VoiceSimConfig(
      wordsPerSecond: 2.5, sessionSeconds: 4, gapSeconds: 16,
      latencySeconds: 0.4, totalSeconds: 60,
    ));
    print('VOICE_CAUSE|C03b|measurement=long_gap|maxStallSeconds=${longGap.maxStallSeconds.toStringAsFixed(2)}|trackerRejections=${longGap.trackerRejections}|meanLagWords=${longGap.meanLagWords.toStringAsFixed(2)}');
    _printResult('C03b', longGap, 'measurement=long_gap');
  });
}

void _printResult(String id, VoiceSimResult r, String label) {
  print('VOICE_CAUSE|$id|$label|wordCount=${r.wordCount}|firstMatchSeconds=${r.firstMatchSeconds?.toStringAsFixed(2) ?? 'null'}|sessions=${r.sessions}|wordsSpoken=${r.wordsSpoken}|wordsLostInGaps=${r.wordsLostInGaps}|trackerAdvances=${r.trackerAdvances}|trackerRejections=${r.trackerRejections}|meanLagWords=${r.meanLagWords.toStringAsFixed(2)}|p95LagWords=${r.p95LagWords.toStringAsFixed(2)}|maxLagWords=${r.maxLagWords.toStringAsFixed(2)}|maxStallSeconds=${r.maxStallSeconds.toStringAsFixed(2)}|maxCursorLagAfterGapWords=${r.maxCursorLagAfterGapWords.toStringAsFixed(2)}');
}
