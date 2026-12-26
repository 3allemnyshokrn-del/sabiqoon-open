// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

class OfflineAwareImage extends StatefulWidget {
  final String imageUrl;
  final String fallbackUrl;

  const OfflineAwareImage({
    super.key,
    required this.imageUrl,
    required this.fallbackUrl,
  });

  @override
  State<OfflineAwareImage> createState() => _OfflineAwareImageState();
}

class _OfflineAwareImageState extends State<OfflineAwareImage> {
  Uint8List? _webBytes;
  bool _loadingWebBytes = false;

  @override
  void initState() {
    super.initState();
    _checkWebCache();
  }

  @override
  void didUpdateWidget(OfflineAwareImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _checkWebCache();
    }
  }

  Future<void> _checkWebCache() async {
    if (kIsWeb) {
      final service = DownloadService();
      if (service.hasFileSync(widget.imageUrl)) {
        setState(() => _loadingWebBytes = true);
        final bytes = await service.getLocalFileBytes(widget.imageUrl);
        if (mounted) {
          setState(() {
            _webBytes = bytes;
            _loadingWebBytes = false;
          });
        }
      } else {
        setState(() {
          _webBytes = null;
          _loadingWebBytes = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = DownloadService();

    if (kIsWeb) {
      if (_loadingWebBytes) {
        return const Center(
          child: CircularProgressIndicator(color: Colors.teal),
        );
      }
      if (_webBytes != null) {
        return GestureDetector(
          onSecondaryTap: () {},
          onLongPress: () {},
          child: Image.memory(
            _webBytes!,
            fit: BoxFit.fill,
            errorBuilder: (context, error, stackTrace) =>
                _buildNetworkFallback(),
          ),
        );
      }
    } else {
      final localPath = service.getLocalFilePathSync(widget.imageUrl);
      if (localPath != null) {
        return GestureDetector(
          onSecondaryTap: () {},
          onLongPress: () {},
          child: Image.file(
            io.File(localPath),
            fit: BoxFit.fill,
            errorBuilder: (context, error, stackTrace) =>
                _buildNetworkFallback(),
          ),
        );
      }
    }

    return _buildNetworkFallback();
  }

  Widget _buildNetworkFallback() {
    return GestureDetector(
      onSecondaryTap: () {},
      onLongPress: () {},
      child: CachedNetworkImage(
        imageUrl: widget.imageUrl,
        fit: BoxFit.fill,
        placeholder: (context, url) =>
            const Center(child: CircularProgressIndicator(color: Colors.teal)),
        errorWidget: (context, url, error) {
          if (widget.imageUrl != widget.fallbackUrl &&
              widget.fallbackUrl.isNotEmpty) {
            return CachedNetworkImage(
              imageUrl: widget.fallbackUrl,
              fit: BoxFit.fill,
              placeholder: (context, url) => const Center(
                child: CircularProgressIndicator(color: Colors.teal),
              ),
              errorWidget: (context, url, error) =>
                  const Center(child: Icon(Icons.error, color: Colors.red)),
            );
          }
          return const Center(child: Icon(Icons.error, color: Colors.red));
        },
      ),
    );
  }
}
