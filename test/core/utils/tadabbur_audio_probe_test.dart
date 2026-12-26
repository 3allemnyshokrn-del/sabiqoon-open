import 'dart:async';

import 'package:alsheikh_app/core/utils/tadabbur_audio_probe.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class AudioProbeClient extends http.BaseClient {
  AudioProbeClient(this.respond);

  final Future<http.StreamedResponse> Function(http.BaseRequest) respond;
  final requests = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request);
    return respond(request);
  }
}

void main() {
  final uri = Uri.https('example.test', '/audio.mp3');

  test('uses one HEAD for a confirmed missing file', () async {
    final client = AudioProbeClient((_) async {
      return http.StreamedResponse(const Stream.empty(), 404);
    });

    expect(await probeTadabburAudioHeaders(client, uri), 404);
    expect(client.requests.map((request) => request.method), ['HEAD']);
  });

  test('range fallback returns without waiting for the audio body', () async {
    var canceled = false;
    final body = StreamController<List<int>>(onCancel: () => canceled = true);
    addTearDown(body.close);
    final client = AudioProbeClient((request) async {
      return request.method == 'HEAD'
          ? http.StreamedResponse(const Stream.empty(), 405)
          : http.StreamedResponse(body.stream, 200);
    });

    expect(await probeTadabburAudioHeaders(client, uri), 200);
    expect(client.requests.map((request) => request.method), ['HEAD', 'GET']);
    expect(client.requests.last.headers['range'], 'bytes=0-0');
    expect(canceled, isTrue);
  });

  test('applies one deadline to an unresponsive request', () async {
    final client = AudioProbeClient(
      (_) => Completer<http.StreamedResponse>().future,
    );

    await expectLater(
      probeTadabburAudioHeaders(
        client,
        uri,
        timeout: const Duration(milliseconds: 10),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(client.requests, hasLength(1));
  });
}
