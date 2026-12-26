import 'package:alsheikh_app/core/widgets/vertical_mic_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const double _meterHeight = 40.0;
const _sampleInterval = Duration(milliseconds: 100);
const _animationDuration = Duration(milliseconds: 150);

Widget _indicator(ValueNotifier<double> soundLevel, {required bool isListening}) {
  return Center(
    child: VerticalMicIndicatorWidget(
      soundLevel: soundLevel,
      height: _meterHeight,
      width: 6,
      isListening: isListening,
    ),
  );
}

void main() {
  final bar = find.byType(AnimatedContainer);

  testWidgets('Silence keeps the listening meter at zero', (tester) async {
    final soundLevel = ValueNotifier<double>(0);
    addTearDown(soundLevel.dispose);

    await tester.pumpWidget(_indicator(soundLevel, isListening: true));
    await tester.pump(_sampleInterval);
    await tester.pump(_animationDuration);

    expect(tester.getSize(bar).height, 0.0);
  });

  testWidgets('A sound level of 5 fills half the meter', (tester) async {
    final soundLevel = ValueNotifier<double>(0);
    addTearDown(soundLevel.dispose);

    await tester.pumpWidget(_indicator(soundLevel, isListening: true));
    soundLevel.value = 5;
    await tester.pump(_sampleInterval);
    await tester.pump(_animationDuration);

    expect(tester.getSize(bar).height, closeTo(_meterHeight / 2, 0.01));
  });

  testWidgets('The meter decays to zero when listening stops', (tester) async {
    final soundLevel = ValueNotifier<double>(5);
    addTearDown(soundLevel.dispose);

    await tester.pumpWidget(_indicator(soundLevel, isListening: true));
    await tester.pump(_sampleInterval);
    await tester.pump(_animationDuration);
    expect(tester.getSize(bar).height, closeTo(_meterHeight / 2, 0.01));

    await tester.pumpWidget(_indicator(soundLevel, isListening: false));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(_animationDuration);

    expect(tester.getSize(bar).height, closeTo(0.0, 0.01));
  });
}
