import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import 'package:flutter/services.dart';
import '../../../../core/services/download_service.dart';
import '../../../../core/utils/quran_library.dart';
import '../../../core/ui/app_notice.dart';

class DownloadManagerDialog extends StatefulWidget {
  final int currentPage;
  
  const DownloadManagerDialog({super.key, required this.currentPage});

  @override
  State<DownloadManagerDialog> createState() => _DownloadManagerDialogState();
}

class _DownloadManagerDialogState extends State<DownloadManagerDialog> {
  late TextEditingController _startPageCtrl;
  late TextEditingController _endPageCtrl;

  bool _downloadImages = true;
  bool _downloadAudio = true;
  bool _downloadExplanation = false;

  bool _isDownloading = false;
  double _progress = 0.0;
  String _statusText = '';

  @override
  void initState() {
    super.initState();
    _startPageCtrl = TextEditingController(text: widget.currentPage.toString());
    _endPageCtrl = TextEditingController(text: widget.currentPage.toString());
  }

  @override
  void dispose() {
    _startPageCtrl.dispose();
    _endPageCtrl.dispose();
    super.dispose();
  }

  Future<void> _startDownload() async {
    int start = int.tryParse(_startPageCtrl.text) ?? widget.currentPage;
    int end = int.tryParse(_endPageCtrl.text) ?? widget.currentPage;

    if (start < 1) start = 1;
    if (end > 604) end = 604;
    if (start > end) {
      final temp = start;
      start = end;
      end = temp;
    }

    if (!_downloadImages && !_downloadAudio && !_downloadExplanation) {
      AppNotice.show(context, const SnackBar(content: Text('يجب اختيار مادة واحدة على الأقل للتحميل')));
      return;
    }

    setState(() {
      _isDownloading = true;
      _progress = 0.0;
      _statusText = 'جاري تحضير الملفات...';
    });

    int totalPages = (end - start) + 1;
    int totalItemsPerPage = (_downloadImages ? 1 : 0) + (_downloadAudio ? 1 : 0) + (_downloadExplanation ? 1 : 0);
    int totalItems = totalPages * totalItemsPerPage;
    int completedItems = 0;

    final service = DownloadService();

    for (int page = start; page <= end; page++) {
      if (!mounted) return;
      setState(() {
        _statusText = 'جاري تحميل الصفحة $page...';
      });

      // Download Image
      if (_downloadImages) {
        String url = QuranLibrary.getPageUrl(page, true);
        try {
          if (!service.hasFileSync(url)) {
            await service.downloadFile(url);
          }
        } catch (e) {
          debugPrint('Error downloading image for page $page: $e');
        }
        completedItems++;
        if (mounted) setState(() => _progress = completedItems / totalItems);
      }

      // Download Audio
      if (_downloadAudio) {
        String url = QuranLibrary.getAudioUrl(page);
        try {
          if (!service.hasFileSync(url)) {
            await service.downloadFile(url);
          }
        } catch (e) {
          debugPrint('Error downloading audio for page $page: $e');
        }
        completedItems++;
        if (mounted) setState(() => _progress = completedItems / totalItems);
      }

      // Download Explanation
      if (_downloadExplanation) {
        String url = QuranLibrary.getExplanationUrl(page);
        try {
          if (!service.hasFileSync(url)) {
            await service.downloadFile(url);
          }
        } catch (e) {
          debugPrint('Error downloading explanation for page $page: $e');
        }
        completedItems++;
        if (mounted) setState(() => _progress = completedItems / totalItems);
      }
    }

    if (mounted) {
      setState(() {
        _isDownloading = false;
        _progress = 1.0;
        _statusText = 'اكتمل التحميل بنجاح!';
      });
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _deleteDownloads() async {
    int start = int.tryParse(_startPageCtrl.text) ?? widget.currentPage;
    int end = int.tryParse(_endPageCtrl.text) ?? widget.currentPage;

    if (start > end) {
      final temp = start;
      start = end;
      end = temp;
    }

    setState(() {
      _isDownloading = true;
      _statusText = 'جاري الحذف...';
    });

    final service = DownloadService();
    for (int page = start; page <= end; page++) {
      if (_downloadImages) await service.deleteFile(QuranLibrary.getPageUrl(page, true));
      if (_downloadAudio) await service.deleteFile(QuranLibrary.getAudioUrl(page));
      if (_downloadExplanation) await service.deleteFile(QuranLibrary.getExplanationUrl(page));
    }

    if (mounted) {
      setState(() {
        _isDownloading = false;
        _statusText = 'تم حذف الملفات المحددة لتوفير المساحة.';
      });
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AlertDialog(
      insetPadding: MediaQuery.sizeOf(context).width < 360
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
          : null,
      title: Text('مدير التحميلات (Offline)',
        style: TextStyle(fontFamily: 'Amiri', fontWeight: FontWeight.bold, color: palette.accent),
        textAlign: TextAlign.center,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('حدد نطاق الصفحات:', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _startPageCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'من صفحة', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _endPageCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'إلى صفحة', border: OutlineInputBorder()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Text('العملية ستشمل:', style: TextStyle(fontWeight: FontWeight.bold)),
            CheckboxListTile(
              title: const Text('صور الصفحات'),
              value: _downloadImages,
              onChanged: _isDownloading ? null : (v) => setState(() => _downloadImages = v ?? false),
            ),
            CheckboxListTile(
              title: const Text('التلاوة الصوتية'),
              value: _downloadAudio,
              onChanged: _isDownloading ? null : (v) => setState(() => _downloadAudio = v ?? false),
            ),
            CheckboxListTile(
              title: const Text('الشرح الصوتي'),
              value: _downloadExplanation,
              onChanged: _isDownloading ? null : (v) => setState(() => _downloadExplanation = v ?? false),
            ),
            const SizedBox(height: 20),
            if (_isDownloading)
              Column(
                children: [
                  LinearProgressIndicator(value: _progress),
                  const SizedBox(height: 10),
                  Text(_statusText, style: TextStyle(color: palette.accent, fontWeight: FontWeight.bold)),
                  if (_progress > 0 && _progress < 1) Text('${(_progress * 100).toStringAsFixed(1)}%'),
                ],
              )
            else if (_statusText.isNotEmpty)
              Text(_statusText, style: TextStyle(color: palette.success, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: _isDownloading ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              onPressed: _isDownloading ? null : _deleteDownloads,
              icon: Icon(Icons.delete, color: palette.danger),
              tooltip: 'حذف المحمل لتوفير المساحة',
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: _isDownloading ? null : _startDownload,
              icon: const Icon(Icons.download),
              label: const Text('تحميل'),
              style: ElevatedButton.styleFrom(backgroundColor: palette.accent, foregroundColor: palette.onAccent),
            ),
          ],
        )
      ],
    );
  }
}
