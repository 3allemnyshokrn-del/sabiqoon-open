import 'package:http/http.dart' as http;

/// Checks availability without downloading the audio body. The caller closes
/// its client when the total deadline expires.
Future<int> probeTadabburAudioHeaders(
  http.Client client,
  Uri uri, {
  Duration timeout = const Duration(seconds: 3),
}) {
  Future<int> statusFor(http.Request request) async {
    final response = await client.send(request);
    final subscription = response.stream.listen((_) {}, onError: (Object _) {});
    await subscription.cancel();
    return response.statusCode;
  }

  Future<int> probe() async {
    int? headStatus;
    try {
      headStatus = await statusFor(http.Request('HEAD', uri));
    } on http.ClientException {
      // Some hosts reject HEAD while allowing playback through GET.
    }
    if (headStatus != null && headStatus != 405 && headStatus != 501) {
      return headStatus;
    }
    final rangeRequest = http.Request('GET', uri);
    rangeRequest.headers['Range'] = 'bytes=0-0';
    return statusFor(rangeRequest);
  }

  return probe().timeout(timeout);
}
