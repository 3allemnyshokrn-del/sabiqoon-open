part of '../part_details_screen.dart';

/// Checks and shows whether tadabbur audio is available.
extension _PartTadabburAudio on _PartDetailsScreenState {
  Widget _buildTadabburIndicator(
    AppPalette p, {
    required IconData icon,
    required bool isReady,
    required String tooltip,
  }) {
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: (isReady ? p.success : p.danger).withValues(alpha: 0.12),
          shape: BoxShape.circle,
          border: Border.all(color: isReady ? p.success : p.danger, width: 1),
        ),
        child: Icon(icon, size: 10, color: isReady ? p.success : p.danger),
      ),
    );
  }

  Future<bool?> _probeTadabburAudio(Board board) {
    final page = board.pageNumber ?? board.boardId;
    final url = QuranLibrary.getExplanationUrl(page).trim();
    if (url.isEmpty) return Future.value(false);
    return _tadabburAudioAvailability.putIfAbsent(
      url,
      () => _probeAudioUrl(url),
    );
  }

  Future<bool?> _probeAudioUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) return false;

    Future<bool?> tryRangeRequest() async {
      final client = http.Client();
      try {
        final request = http.Request('GET', uri)
          ..headers['Range'] = 'bytes=0-0';
        final response = await client
            .send(request)
            .timeout(const Duration(seconds: 5));
        final status = response.statusCode;
        // Cancel immediately if the host ignores Range and returns the full file.
        await response.stream.listen((_) {}).cancel();
        if (status >= 200 && status < 400) return true;
        if (status == 404 || status == 410) return false;
        return null;
      } catch (_) {
        return null;
      } finally {
        client.close();
      }
    }

    final client = http.Client();
    try {
      final response = await client
          .head(uri)
          .timeout(const Duration(seconds: 5));
      if (response.statusCode == 405 || response.statusCode == 501) {
        return await tryRangeRequest();
      }
      if (response.statusCode >= 200 && response.statusCode < 400) return true;
      if (response.statusCode == 404 || response.statusCode == 410) {
        return false;
      }
      return null;
    } catch (_) {
      // A CORS/network error is unknown, not proof that the file is missing.
      return await tryRangeRequest();
    } finally {
      client.close();
    }
  }

  Widget _buildTadabburAudioIndicator(Board board) {
    return FutureBuilder<bool?>(
      future: _probeTadabburAudio(board),
      builder: (context, snapshot) {
        final p = AppPalette.of(context);
        final available = snapshot.data;
        final isChecking = snapshot.connectionState != ConnectionState.done;
        final Color color;
        final String tooltip;
        if (isChecking) {
          color = p.yellow;
          tooltip = 'جارٍ التحقق من توفر الشرح الصوتي';
        } else if (available == true) {
          color = p.success;
          tooltip = 'الشرح الصوتي متاح';
        } else if (available == false) {
          color = p.danger;
          tooltip = 'الشرح الصوتي غير متاح';
        } else {
          color = p.mutedText;
          tooltip = 'تعذر التحقق من توفر الشرح الصوتي';
        }
        return Tooltip(
          message: tooltip,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              shape: BoxShape.circle,
              border: Border.all(
                color: color.withValues(alpha: 0.45),
                width: 1,
              ),
            ),
            child: Icon(
              isChecking ? Icons.more_horiz : Icons.mic,
              size: 10,
              color: color,
            ),
          ),
        );
      },
    );
  }
}
