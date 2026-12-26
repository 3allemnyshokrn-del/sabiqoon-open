import 'package:universal_io/io.dart' as io;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:dio/dio.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

class DownloadService {
  static final DownloadService _instance = DownloadService._internal();
  factory DownloadService() => _instance;
  DownloadService._internal();

  final Dio _dio = Dio();
  late LazyBox<Uint8List> _webBox;
  String? _localPath;
  bool _isInit = false;

  Future<void> init() async {
    if (_isInit) return;
    if (kIsWeb) {
      _webBox = await Hive.openLazyBox<Uint8List>('offline_downloads');
    } else {
      final dir = await getApplicationDocumentsDirectory();
      _localPath = dir.path;
    }
    _isInit = true;
  }

  String _getKey(String url) {
    // Generate a safe filename/key from URL
    String safe = url.replaceAll(RegExp(r'https?://'), '');
    safe = safe.replaceAll(RegExp(r'[^a-zA-Z0-9\.]'), '_');
    return safe;
  }

  bool hasFileSync(String url) {
    if (url.isEmpty) return false;
    final key = _getKey(url);
    if (kIsWeb) {
      if (!_isInit) return false;
      return _webBox.containsKey(key);
    } else {
      if (_localPath == null) return false;
      final file = io.File('$_localPath/offline/$key');
      return file.existsSync();
    }
  }

  String? getLocalFilePathSync(String url) {
    if (kIsWeb || url.isEmpty || _localPath == null) return null;
    final key = _getKey(url);
    final file = io.File('$_localPath/offline/$key');
    if (file.existsSync()) {
      return file.path;
    }
    return null;
  }

  Future<Uint8List?> getLocalFileBytes(String url) async {
    if (!kIsWeb || url.isEmpty) return null;
    final key = _getKey(url);
    if (_webBox.containsKey(key)) {
      return await _webBox.get(key);
    }
    return null;
  }

  Future<void> downloadFile(String url, {Function(int received, int total)? onProgress}) async {
    if (url.isEmpty) return;
    final key = _getKey(url);
    
    if (kIsWeb) {
      try {
        final response = await _dio.get<List<int>>(
          url,
          options: Options(responseType: ResponseType.bytes),
          onReceiveProgress: onProgress,
        );
        if (response.statusCode == 200 && response.data != null) {
          final bytes = Uint8List.fromList(response.data!);
          await _webBox.put(key, bytes);
        }
      } catch (e) {
        debugPrint('Web Download Error ($url): $e');
        rethrow;
      }
    } else {
      try {
        if (_localPath == null) return;
        final offlineDir = io.Directory('$_localPath/offline');
        if (!offlineDir.existsSync()) {
          offlineDir.createSync(recursive: true);
        }
        final filePath = '${offlineDir.path}/$key';
        
        await _dio.download(
          url,
          filePath,
          onReceiveProgress: onProgress,
        );
      } catch (e) {
        debugPrint('Mobile Download Error ($url): $e');
        rethrow;
      }
    }
  }

  Future<void> deleteFile(String url) async {
    if (url.isEmpty) return;
    final key = _getKey(url);
    if (kIsWeb) {
      await _webBox.delete(key);
    } else {
      if (_localPath == null) return;
      final file = io.File('$_localPath/offline/$key');
      if (file.existsSync()) {
        file.deleteSync();
      }
    }
  }
}
