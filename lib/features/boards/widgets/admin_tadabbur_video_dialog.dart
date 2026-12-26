import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';

import '../../../core/services/board_question_security_service.dart';
import '../../../core/ui/app_notice.dart';
import '../../../core/utils/youtube_video_url.dart';

class AdminTadabburVideoDialog extends StatefulWidget {
  const AdminTadabburVideoDialog({super.key});

  static bool isValidYouTubeUrl(String value) => YouTubeVideoUrl.isValid(value);

  @override
  State<AdminTadabburVideoDialog> createState() =>
      _AdminTadabburVideoDialogState();
}

class _AdminTadabburVideoDialogState extends State<AdminTadabburVideoDialog> {
  final _pageController = TextEditingController();
  final _urlController = TextEditingController();
  bool _isSaving = false;
  bool _isLoadingExisting = false;

  @override
  void dispose() {
    _pageController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  int? _validatedPage({bool showNotice = true}) {
    final page = int.tryParse(_pageController.text.trim());
    if (page == null || page < 1 || page > 604) {
      if (showNotice) {
        AppNotice.show(
          context,
          SnackBar(
            backgroundColor: AppPalette.of(context).danger,
            content: const Text('أدخل رقم صفحة صحيحًا من 1 إلى 604.'),
          ),
        );
      }
      return null;
    }
    return page;
  }

  Future<DocumentSnapshot<Map<String, dynamic>>?> _findPage(int page) async {
    final boards = FirebaseFirestore.instance.collection('boards');
    final byPage = await boards
        .where('pageNumber', isEqualTo: page)
        .limit(1)
        .get();
    if (byPage.docs.isNotEmpty) return byPage.docs.first;

    final legacyByBoardId = await boards
        .where('boardId', isEqualTo: page)
        .limit(1)
        .get();
    return legacyByBoardId.docs.isEmpty ? null : legacyByBoardId.docs.first;
  }

  Future<void> _loadExistingUrl() async {
    final page = _validatedPage();
    if (page == null) return;
    setState(() => _isLoadingExisting = true);
    try {
      final board = await _findPage(page);
      if (!mounted) return;
      if (board == null) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('لم نعثر على بيانات هذه الصفحة.')),
        );
        return;
      }
      final data = board.data() ?? const <String, dynamic>{};
      final tadabburUrl = data['tadabburVideoUrl']?.toString() ?? '';
      final legacyUrl = data['videoUrl']?.toString() ?? '';
      _urlController.text = tadabburUrl.isNotEmpty
          ? tadabburUrl
          : (YouTubeVideoUrl.isValid(legacyUrl) ? legacyUrl : '');
      if (_urlController.text.isEmpty) {
        AppNotice.show(
          context,
          SnackBar(content: Text('لا يوجد فيديو تدبر محفوظ للصفحة $page.')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      AppNotice.show(
        context,
        SnackBar(content: Text('تعذر تحميل رابط الصفحة: $error')),
      );
    } finally {
      if (mounted) setState(() => _isLoadingExisting = false);
    }
  }

  Future<void> _save() async {
    final page = _validatedPage();
    if (page == null) return;
    final url = _urlController.text.trim();
    if (!AdminTadabburVideoDialog.isValidYouTubeUrl(url)) {
      AppNotice.show(
        context,
        SnackBar(
          backgroundColor: AppPalette.of(context).danger,
          content: const Text('أدخل رابط فيديو YouTube صحيحًا يبدأ بـ https://.'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final board = await _findPage(page);
      if (board == null) {
        throw StateError('لم نعثر على صفحة المصحف رقم $page.');
      }
      await BoardQuestionSecurityService().saveBoardData(
        boardDocId: board.id,
        data: {'tadabburVideoUrl': url},
        merge: true,
      );
      if (!mounted) return;
      AppNotice.show(
        context,
        SnackBar(
          backgroundColor: AppPalette.of(context).success,
          content: Text('تم حفظ فيديو التدبر للصفحة $page.'),
        ),
      );
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      AppNotice.show(
        context,
        SnackBar(content: Text('تعذر حفظ فيديو التدبر: $error')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.video_library_outlined,
                      color: AppPalette.of(context).accent,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'إضافة فيديو تدبر لصفحة',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'إغلاق',
                      onPressed: _isSaving
                          ? null
                          : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'رقم الصفحة مطلوب. يُحفظ هذا الرابط في خانة مستقلة عن رابط شرح الصفحة الصوتي.',
                  style: TextStyle(color: AppPalette.of(context).mutedText, height: 1.4),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const ValueKey('tadabbur_video_page'),
                  controller: _pageController,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.rtl,
                  decoration: InputDecoration(
                    labelText: 'رقم الصفحة (1–604) — إجباري',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: 'تحميل الرابط المحفوظ لهذه الصفحة',
                      onPressed: _isLoadingExisting ? null : _loadExistingUrl,
                      icon: _isLoadingExisting
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.search),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey('tadabbur_video_url'),
                  controller: _urlController,
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رابط فيديو YouTube',
                    hintText: 'https://youtu.be/…',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.link),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _isSaving ? null : _save,
                  icon: _isSaving
                      ? SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppPalette.of(context).mutedText,
                          ),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_isSaving ? 'جارٍ الحفظ…' : 'حفظ فيديو الصفحة'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
