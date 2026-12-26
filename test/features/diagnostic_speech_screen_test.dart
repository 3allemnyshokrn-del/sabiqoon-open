import 'package:alsheikh_app/features/profile/diagnostic_speech_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../voice_causes/fake_speech_channel.dart';

void main() {
  testWidgets('dispose cancels only the diagnostic listener', (tester) async {
    final fake = FakeSpeechChannel()..install();
    addTearDown(fake.uninstall);
    final speech = SpeechToText();
    for (final takeover in [false, true]) {
      await tester.pumpWidget(
        const MaterialApp(home: DiagnosticSpeechScreen()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('بدء الالتقاط'));
      await tester.pump(const Duration(milliseconds: 10));
      expect(fake.listening, isTrue);
      final lateStatus = speech.statusListener!;
      if (takeover) speech.statusListener = (_) {};
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
      lateStatus('notListening');
      expect(tester.takeException(), isNull);
      expect(fake.cancelCalls, 1);
      expect(fake.listening, takeover);
    }
    final cleanup = speech.cancel();
    await tester.pump(const Duration(milliseconds: 10));
    await cleanup;
  });
}
