import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

/// Fetches the next page's recitation while the current one is playing.
///
/// Best effort and in memory only: a page that was not fetched is streamed as
/// usual. At most [maxEntries] pages are kept, so memory stays bounded.
class RecitationPreloader {
  RecitationPreloader({
    http.Client? client,
    this.maxEntries = 2,
    this.maxBytes = 8 * 1024 * 1024,
    this.timeout = const Duration(seconds: 60),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final int maxEntries;
  final int maxBytes;
  final Duration timeout;

  final Map<String, Uint8List> _ready = {};
  String? _inFlight;
  String? _lastFailed;
  Completer<void>? _abort;
  bool _disposed = false;

  bool get isBusy => _inFlight != null;

  Uint8List? bytesFor(String url) => _ready[url];

  void forget(String url) {
    _ready.remove(url);
    _lastFailed = url;
  }

  /// Safe to call repeatedly: one download at a time, and a URL that just
  /// failed is not requested again and again.
  Future<void> preload(String url) async {
    if (_disposed ||
        url.isEmpty ||
        _inFlight != null ||
        _lastFailed == url ||
        _ready.containsKey(url)) {
      return;
    }
    _inFlight = url;
    // Aborting, unlike a plain timeout, also stops the download itself.
    final abort = _abort = Completer<void>();
    void cancel() {
      if (!abort.isCompleted) abort.complete();
    }

    final timer = Timer(timeout, cancel);
    try {
      final bytes = await _fetch(url, abort.future);
      if (_disposed) return;
      if (bytes == null) {
        _lastFailed = url;
        return;
      }
      _lastFailed = null;
      _ready[url] = bytes;
      while (_ready.length > maxEntries) {
        _ready.remove(_ready.keys.first);
      }
    } catch (error) {
      _lastFailed = url;
      debugPrint('Recitation preload skipped: ${error.runtimeType}');
    } finally {
      timer.cancel();
      _abort = null;
      _inFlight = null;
    }
  }

  Future<Uint8List?> _fetch(String url, Future<void> abortTrigger) async {
    final response = await _client.send(
      http.AbortableRequest('GET', Uri.parse(url), abortTrigger: abortTrigger),
    );
    final type = response.headers['content-type'] ?? '';
    final isAudio =
        type.startsWith('audio/') || type.startsWith('application/octet-stream');
    if (response.statusCode != 200 ||
        !isAudio ||
        (response.contentLength ?? 0) > maxBytes) {
      await response.stream.listen((_) {}).cancel();
      return null;
    }
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      buffer.add(chunk);
      if (_disposed || buffer.length > maxBytes) return null;
    }
    final expected = response.contentLength;
    if (buffer.isEmpty || (expected != null && buffer.length < expected)) {
      return null;
    }
    return buffer.takeBytes();
  }

  void dispose() {
    _disposed = true;
    _ready.clear();
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
    _client.close();
  }
}
