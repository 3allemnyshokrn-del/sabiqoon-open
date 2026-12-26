import 'dart:async';

import 'package:alsheikh_app/core/services/voice_level_meter_service.dart';
import 'package:alsheikh_app/core/utils/pace_tracker.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

class DiagnosticSpeechScreen extends StatefulWidget {
  const DiagnosticSpeechScreen({super.key});

  @override
  State<DiagnosticSpeechScreen> createState() => _DiagnosticSpeechScreenState();
}

class _DiagnosticSpeechScreenState extends State<DiagnosticSpeechScreen> {
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isInitialized = false;
  final List<String> _logs = [];
  bool _isListening = false;
  bool _usePartialResults = false;

  @override
  void initState() {
    super.initState();
    _initSpeech();
  }

  void _log(String msg) {
    if (!mounted) return;
    setState(() {
      final time = DateTime.now().toIso8601String().split('T')[1].substring(0, 8);
      _logs.insert(0, '[$time] $msg');
    });
  }

  Future<void> _initSpeech() async {
    final initialized = await _speech.initialize();
    if (!mounted) return;
    _isInitialized = initialized;
    _log('Initialized: $_isInitialized');
  }

  void _onStatus(String status) {
    if (!mounted) return;
    if (status == 'notListening') _isListening = false;
    _log('Status: $status');
  }

  Future<void> _startListening() async {
    if (!_isInitialized || _speech.isListening) return;
    // SpeechService also claims these singleton callbacks before listening.
    _speech.statusListener = _onStatus;
    _speech.errorListener = (error) => _log('Error: ${error.errorMsg}');
    _log('--- Starting Listen ---');
    setState(() => _isListening = true);
    await _speech.listen(
      onResult: (result) {
        _log('Result [final=${result.finalResult}]: ${result.recognizedWords}');
      },
      listenOptions: stt.SpeechListenOptions(
        localeId: 'ar-SA',
        cancelOnError: false,
        partialResults: _usePartialResults,
        listenMode: stt.ListenMode.dictation,
        listenFor: const Duration(minutes: 30),
        pauseFor: const Duration(minutes: 30),
      ),
    );
  }

  Future<void> _stopListening() async {
    if (_speech.statusListener != _onStatus) return;
    _log('--- Stopping Listen ---');
    await _speech.stop();
    if (!mounted) return;
    setState(() => _isListening = false);
  }

  @override
  void dispose() {
    if (_speech.statusListener == _onStatus) {
      _speech.statusListener = null;
      _speech.errorListener = null;
      if (_isListening) unawaited(_speech.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('اختبار المايك التشخيصي'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                const Text('استخدام Partial Results:'),
                Switch(
                  value: _usePartialResults,
                  onChanged: (val) {
                    setState(() => _usePartialResults = val);
                    _log('Changed partialResults to $val');
                  },
                ),
              ],
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              ElevatedButton(
                onPressed: _isListening ? null : _startListening,
                child: const Text('بدء الالتقاط'),
              ),
              ElevatedButton(
                onPressed: _isListening ? _stopListening : null,
                child: const Text('إيقاف'),
              ),
            ],
          ),
          const Divider(),
          Expanded(
            child: ListView.builder(
              itemCount: _logs.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return const Padding(
                    padding: EdgeInsets.all(8.0),
                    child: _PaceTrackingExperiment(),
                  );
                }
                final logIndex = index - 1;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 2.0),
                  child: Text(
                    _logs[logIndex],
                    style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PaceTrackingExperiment extends StatefulWidget {
  const _PaceTrackingExperiment();

  @override
  State<_PaceTrackingExperiment> createState() =>
      _PaceTrackingExperimentState();
}

class _PaceTrackingExperimentState extends State<_PaceTrackingExperiment> {
  final VoiceLevelMeterService _meter = VoiceLevelMeterService();
  final PaceTracker _tracker = PaceTracker();
  final Stopwatch _watch = Stopwatch();
  Duration _lastSample = Duration.zero;
  bool _starting = false;
  bool _running = false;
  String? _error;
  int _generation = 0;

  Future<void> _startMeter() async {
    if (_starting || _running) return;

    final generation = ++_generation;
    _tracker.reset();
    _watch
      ..reset()
      ..start();
    _lastSample = Duration.zero;
    setState(() {
      _starting = true;
      _error = null;
    });

    final started = await _meter.start((level) {
      if (!mounted ||
          generation != _generation ||
          (!_starting && !_running)) {
        return;
      }
      final now = _watch.elapsed;
      final elapsed = now - _lastSample;
      _lastSample = now;
      _tracker.addLevel(level, elapsed);
      setState(() {});
    });

    if (!mounted) {
      await _meter.stop();
      return;
    }
    if (generation != _generation) {
      if (started) await _meter.stop();
      return;
    }

    if (!started) _watch.stop();
    setState(() {
      _starting = false;
      _running = started;
      if (!started) {
        _error =
            'تعذر الوصول إلى الميكروفون. قد لا يدعم المتصفح القياس الصوتي أو قد يكون الإذن مرفوضًا. تحقق من الإذن ثم أعد المحاولة.';
      }
    });
  }

  Future<void> _stopMeter() async {
    if (!_starting && !_running) return;
    ++_generation;
    _watch.stop();
    setState(() {
      _starting = false;
      _running = false;
    });
    await _meter.stop();
  }

  void _syncToTap(TapDownDetails details, double height) {
    if (height <= 0) return;
    setState(() {
      _tracker.syncTo(details.localPosition.dy / height * 100.0);
    });
  }

  @override
  void dispose() {
    ++_generation;
    _watch.stop();
    unawaited(_meter.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isActive = _starting || _running;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'تجربة التتبع بالإيقاع (نسخة تجريبية)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ElevatedButton.icon(
                onPressed: isActive ? _stopMeter : _startMeter,
                icon: Icon(isActive ? Icons.stop : Icons.play_arrow),
                label: Text(isActive ? 'إيقاف' : 'بدء'),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 4),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 8),
            SizedBox(
              height: 300,
              width: double.infinity,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final lineTop = (_tracker.percent / 100.0) *
                      (constraints.maxHeight - 2.0);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) =>
                        _syncToTap(details, constraints.maxHeight),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.cardAlt,
                        border: Border.all(color: palette.border),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 32,
                                vertical: 28,
                              ),
                              child: Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  for (var i = 0; i < 8; i++)
                                    Container(
                                      height: 2,
                                      width: i % 3 == 2
                                          ? constraints.maxWidth * 0.58
                                          : constraints.maxWidth * 0.78,
                                      color: palette.track,
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            top: lineTop,
                            left: 0,
                            right: 0,
                            child: Container(
                              height: 2,
                              color: palette.warning,
                            ),
                          ),
                          PositionedDirectional(
                            top: 8,
                            start: 8,
                            child: Text(
                              '${_tracker.percent.toStringAsFixed(1)}%',
                              style: TextStyle(color: palette.brown),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                Text(_tracker.isSpeaking ? 'الحالة: تقرأ' : 'الحالة: ساكت'),
                Text(
                  'السرعة: ${_tracker.speedPerSecond.toStringAsFixed(2)}%/ثانية',
                ),
                Text('التقدم: ${_tracker.percent.toStringAsFixed(1)}%'),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Text('معامل السرعة'),
                Expanded(
                  child: Slider(
                    min: 0.5,
                    max: 2.0,
                    divisions: 15,
                    label: _tracker.speedMultiplier.toStringAsFixed(1),
                    value: _tracker.speedMultiplier,
                    onChanged: (value) {
                      setState(() => _tracker.speedMultiplier = value);
                    },
                  ),
                ),
                Text(_tracker.speedMultiplier.toStringAsFixed(1)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
