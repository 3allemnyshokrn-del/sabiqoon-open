import 'dart:async';
import 'dart:io';

import 'package:alsheikh_app/core/services/recitation_preloader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const audio = {'content-type': 'audio/mpeg'};
  String page(int n) => 'https://example.com/$n.mp3';

  test('keeps the next page ready and asks for it once', () async {
    var requests = 0;
    final preloader = RecitationPreloader(
      client: MockClient((_) async {
        requests++;
        return http.Response.bytes([1, 2, 3], 200, headers: audio);
      }),
    );
    expect(preloader.bytesFor(page(2)), isNull);
    await preloader.preload(page(2));
    await preloader.preload(page(2));
    expect(preloader.bytesFor(page(2)), [1, 2, 3]);
    expect(requests, 1);
  });

  test('keeps no more than two pages', () async {
    final preloader = RecitationPreloader(
      client: MockClient(
        (_) async => http.Response.bytes([1], 200, headers: audio),
      ),
    );
    for (final n in [1, 2, 3]) {
      await preloader.preload(page(n));
    }
    expect(preloader.bytesFor(page(1)), isNull);
    expect(preloader.bytesFor(page(2)), isNotNull);
    expect(preloader.bytesFor(page(3)), isNotNull);
  });

  test('an error page is never kept, nor requested in a loop', () async {
    var requests = 0;
    final preloader = RecitationPreloader(
      client: MockClient((_) async {
        requests++;
        return http.Response('busy', 503, headers: {'content-type': 'text/html'});
      }),
    );
    await preloader.preload(page(1));
    await preloader.preload(page(1));
    expect(preloader.bytesFor(page(1)), isNull);
    expect(requests, 1);
  });

  test('HTML answered with 200 is refused', () async {
    final preloader = RecitationPreloader(
      client: MockClient(
        (_) async =>
            http.Response('<html>', 200, headers: {'content-type': 'text/html'}),
      ),
    );
    await preloader.preload(page(1));
    expect(preloader.bytesFor(page(1)), isNull);
  });

  test('a lost connection is ignored and a larger file is refused', () async {
    final offline = RecitationPreloader(
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    await offline.preload(page(1));
    expect(offline.bytesFor(page(1)), isNull);

    final small = RecitationPreloader(
      maxBytes: 2,
      client: MockClient(
        (_) async => http.Response.bytes([1, 2, 3], 200, headers: audio),
      ),
    );
    await small.preload(page(1));
    expect(small.bytesFor(page(1)), isNull);
  });

  test('a stalled download is really stopped before the next one', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final closed = Completer<void>();
    server.listen((request) async {
      final response = request.response
        ..bufferOutput = false
        ..contentLength = 1 << 20
        ..headers.contentType = ContentType('audio', 'mpeg');
      if (request.uri.path == '/slow.mp3') {
        final stream = Stream<List<int>>.periodic(
          const Duration(milliseconds: 20),
          (_) => [0],
        );
        try {
          await response.addStream(stream);
        } catch (_) {}
        if (!closed.isCompleted) closed.complete();
      }
    });
    final preloader = RecitationPreloader(
      client: http.Client(),
      timeout: const Duration(milliseconds: 200),
    );
    addTearDown(preloader.dispose);
    final url = 'http://127.0.0.1:${server.port}/slow.mp3';
    await preloader.preload(url);
    expect(preloader.bytesFor(url), isNull);
    expect(preloader.isBusy, isFalse);
    await closed.future.timeout(const Duration(seconds: 5));
  });

  test('one download at a time, and nothing is kept after dispose', () async {
    final gate = Completer<http.Response>();
    var requests = 0;
    final preloader = RecitationPreloader(
      client: MockClient((_) {
        requests++;
        return gate.future;
      }),
    );
    final first = preloader.preload(page(1));
    await preloader.preload(page(2));
    preloader.dispose();
    gate.complete(http.Response.bytes([1], 200, headers: audio));
    await first;
    expect(requests, 1);
    expect(preloader.bytesFor(page(1)), isNull);
  });
}
