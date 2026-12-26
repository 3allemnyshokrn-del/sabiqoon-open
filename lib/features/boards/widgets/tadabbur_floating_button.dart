import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/app_themed.dart';
import '../../../core/theme/app_palette.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/models/board.dart';
import '../../../core/models/ai_generated_content.dart';
import '../../../core/services/madinah_page_layout_service.dart';
import '../../../core/services/secure_ai_service.dart';
import '../../../core/services/tadabbur_reading_service.dart';
import '../../../core/services/tadabbur_reading_service_types.dart';
import '../../../widgets/pulsing_wrapper.dart';
import '../../../core/ui/app_notice.dart';

class TadabburFloatingButton extends StatefulWidget {
  final Board activeBoard;
  final bool isStatic;
  final double? staticCornerSize;

  const TadabburFloatingButton({
    super.key,
    required this.activeBoard,
    this.isStatic = false,
    this.staticCornerSize,
  });

  @override
  State<TadabburFloatingButton> createState() => _TadabburFloatingButtonState();
}

class _TadabburFloatingButtonState extends State<TadabburFloatingButton> {
  Offset? _position;
  bool _isDragging = false;
  final Map<int, TadabburConversation> _conversations = {};

  @override
  void initState() {
    super.initState();
    _loadPosition();
  }

  @override
  void dispose() {
    for (final conversation in _conversations.values) {
      conversation.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPosition() async {
    if (widget.isStatic) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final px = prefs.getDouble('tadabbur_pos_x');
      final py = prefs.getDouble('tadabbur_pos_y');
      if (mounted) {
        final screenSize = MediaQuery.of(context).size;
        final topPadding = MediaQuery.of(context).padding.top;
        if (px != null && py != null && py < screenSize.height - 120.0) {
          setState(() {
            _position = Offset(px, py);
          });
        } else {
          setState(() {
            _position = Offset(
              screenSize.width - 32.0 - 16.0,
              topPadding + 6.0,
            );
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading tadabbur button position: $e');
    }
  }

  void _updatePosition(DragUpdateDetails details) {
    final currentWidth = widget.isStatic ? 20.0 : 32.0;
    final defaultDx = MediaQuery.of(context).size.width - currentWidth - 16.0;
    final defaultDy = MediaQuery.of(context).padding.top + 6.0;

    setState(() {
      _isDragging = true;
      _position = Offset(
        (_position?.dx ?? defaultDx) + details.delta.dx,
        (_position?.dy ?? defaultDy) + details.delta.dy,
      );
    });
  }

  void _onDragEnd(DragEndDetails details) async {
    setState(() {
      _isDragging = false;
    });
    if (widget.isStatic) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_position != null) {
        await prefs.setDouble('tadabbur_pos_x', _position!.dx);
        await prefs.setDouble('tadabbur_pos_y', _position!.dy);
      }
    } catch (e) {
      debugPrint('Error saving tadabbur button position: $e');
    }
  }

  void _openConversation() {
    final pageNumber =
        widget.activeBoard.pageNumber ?? widget.activeBoard.boardId;
    if (!_conversations.containsKey(pageNumber) && _conversations.length >= 5) {
      final oldestPage = _conversations.keys.first;
      _conversations.remove(oldestPage)?.dispose();
    }
    final conversation = _conversations.putIfAbsent(
      pageNumber,
      () => TadabburConversation(
        activeBoard: widget.activeBoard,
        pageNumber: pageNumber,
      ),
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => AppThemed(child: Directionality(
        textDirection: TextDirection.rtl,
        child: TadabburResultSheet(conversation: conversation),
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final collapsedSize = widget.isStatic
        ? (widget.staticCornerSize ?? 20.0)
        : 32.0;
    final width = collapsedSize;
    final height = collapsedSize;

    // Position default: top-right margin (right side of Surah header)
    final dx = _position?.dx ?? (screenSize.width - width - 16.0);
    final dy = _position?.dy ?? (topPadding + 6.0);

    final safeDx = dx.clamp(16.0, screenSize.width - width - 16.0);
    final safeDy = dy.clamp(
      topPadding + 4.0,
      screenSize.height - height - math.max(bottomPadding, 36.0) - 8.0,
    );

    // Self-healing: if loaded position is out of bounds, reset and save it
    if (!widget.isStatic && (safeDx != dx || safeDy != dy)) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (mounted) {
          setState(() {
            _position = Offset(safeDx, safeDy);
          });
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setDouble('tadabbur_pos_x', safeDx);
            await prefs.setDouble('tadabbur_pos_y', safeDy);
          } catch (e) {
            debugPrint('Error auto-correcting position: $e');
          }
        }
      });
    }

    final button = GestureDetector(
      onPanUpdate: _updatePosition,
      onPanEnd: _onDragEnd,
      onTap: _openConversation,
      child: Material(
        color: Colors.transparent,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          width: width,
          height: height,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.teal.shade800.withValues(alpha: 0.9),
                Colors.teal.shade900.withValues(alpha: 0.95),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: widget.isStatic
                ? const BorderRadius.only(bottomLeft: Radius.circular(8))
                : BorderRadius.circular(16.0),
            border: Border.all(
              color: Colors.tealAccent.withValues(alpha: 0.4),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.teal.withValues(alpha: _isDragging ? 0.1 : 0.4),
                blurRadius: 8,
                spreadRadius: 1,
              ),
            ],
          ),
          child: PulsingWrapper(
            isPulsing: true,
            scaleEnd: 1.1,
            duration: const Duration(seconds: 2),
            child: Center(
              child: Icon(
                Icons.favorite,
                color: Colors.white,
                size: widget.isStatic
                    ? ((widget.staticCornerSize ?? 20.0) * 0.78)
                    : 30,
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.isStatic) return button;

    return Positioned(left: safeDx, top: safeDy, child: button);
  }
}

class TadabburConversation extends ChangeNotifier {
  final Board activeBoard;
  final int pageNumber;
  final List<TadabburChatMessage> messages = [];
  bool _disposed = false;

  TadabburConversation({required this.activeBoard, required this.pageNumber});

  void notifyMessagesChanged() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class TadabburChatMessage {
  final bool isUser;
  final String text;
  AiGeneratedContent? generatedContent;
  bool isLoading;
  String error;

  TadabburChatMessage.user(this.text)
    : isUser = true,
      isLoading = false,
      error = '';

  TadabburChatMessage.assistant({
    this.generatedContent,
    this.isLoading = false,
    this.error = '',
  }) : isUser = false,
       text = '';
}

class TadabburResultSheet extends StatefulWidget {
  final TadabburConversation conversation;

  const TadabburResultSheet({super.key, required this.conversation});

  @override
  State<TadabburResultSheet> createState() => _TadabburResultSheetState();
}

class _TadabburResultSheetState extends State<TadabburResultSheet> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();
  final TadabburReadingService _readingService = TadabburReadingService();
  List<TadabburReadingVoice> _availableVoices = const [];
  String _contentLanguage = 'ar';
  String? _readingVoiceName;
  bool _readingActive = false;
  bool _readingPaused = false;
  bool _isSending = false;
  double _readingRate = 1;
  AiGeneratedContent? _latestGeneratedContent;
  String _latestResult = '';

  TadabburConversation get _conversation => widget.conversation;

  @override
  void initState() {
    super.initState();
    _conversation.addListener(_onConversationChanged);
    _restoreLatestResponse();
    unawaited(_initializeSheet());
  }

  @override
  void dispose() {
    _conversation.removeListener(_onConversationChanged);
    _readingService.stop();
    _inputController.dispose();
    _chatScrollController.dispose();
    super.dispose();
  }

  void _onConversationChanged() {
    if (!mounted) return;
    setState(() {
      _restoreLatestResponse();
    });
    _scrollToLatest();
  }

  void _restoreLatestResponse() {
    for (final message in _conversation.messages.reversed) {
      if (!message.isUser && message.generatedContent != null) {
        _latestGeneratedContent = message.generatedContent;
        _latestResult = message.generatedContent!.content;
        break;
      }
    }
  }

  Future<void> _initializeSheet() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedLanguage = prefs.getString('tadabbur_reading_language');
      final savedVoice = prefs.getString('tadabbur_reading_voice');
      if (mounted) {
        setState(() {
          _contentLanguage = savedLanguage == 'en' ? 'en' : 'ar';
          _readingVoiceName = savedVoice?.isNotEmpty == true
              ? savedVoice
              : null;
        });
      }
    } catch (error) {
      debugPrint('Error loading tadabbur settings: $error');
    }

    try {
      final voices = await _readingService.getVoices();
      if (mounted) setState(() => _availableVoices = voices);
    } catch (error) {
      debugPrint('Error loading tadabbur reading voices: $error');
    }
  }

  bool get _hasPendingMessage =>
      _conversation.messages.any((message) => message.isLoading);

  List<Map<String, String>> _conversationHistory() {
    return _conversation.messages
        .where((message) => !message.isLoading)
        .map((message) {
          if (message.isUser) {
            return {'role': 'user', 'content': message.text};
          }
          final content =
              message.generatedContent?.content ?? message.error.trim();
          return {'role': 'assistant', 'content': content};
        })
        .where((message) => message['content']!.isNotEmpty)
        .toList(growable: false);
  }

  Future<void> _sendMessage() async {
    final query = _inputController.text.trim();
    if (query.isEmpty || _isSending || _hasPendingMessage) return;

    FocusScope.of(context).unfocus();
    final history = _conversationHistory();
    final assistantMessage = TadabburChatMessage.assistant(isLoading: true);
    setState(() {
      _isSending = true;
      _inputController.clear();
      _conversation.messages
        ..add(TadabburChatMessage.user(query))
        ..add(assistantMessage);
    });
    _conversation.notifyMessagesChanged();
    _scrollToLatest();

    try {
      final pageNumber = _conversation.pageNumber;
      final pageLayout = await MadinahPageLayoutService.getPageLayout(
        pageNumber,
      );
      final pageText =
          pageLayout?.lines
              .where((line) => line.isText)
              .map((line) => line.text.trim())
              .where((line) => line.isNotEmpty)
              .join('\n')
              .trim() ??
          '';
      if (pageText.isEmpty) {
        throw StateError(
          'نص الصفحة القرآني غير متاح في بيانات التطبيق حاليًا.',
        );
      }

      final result = await SecureAiService.generateTadabbur(
        query: query,
        history: history,
        language: _contentLanguage,
        boardContext: {
          'boardId': _conversation.activeBoard.boardId,
          'pageNumber': pageNumber,
          'startSurah': _conversation.activeBoard.startSurah,
          'startVerse': _conversation.activeBoard.startVerse,
          'endSurah': _conversation.activeBoard.endSurah,
          'endVerse': _conversation.activeBoard.endVerse,
          'quranPageLines': pageLayout?.lines
              .map((line) => {'type': line.type, 'text': line.text})
              .toList(growable: false),
          'quranPageText': pageText,
        },
      );
      assistantMessage.generatedContent = result;
      _latestGeneratedContent = result;
      _latestResult = result.content;
    } catch (error) {
      debugPrint('Tadabbur chat request failed: $error');
      final errorText = error.toString();
      assistantMessage.error = errorText.contains('غير مفعّل')
          ? 'الذكاء الاصطناعي غير مفعّل لهذا الحساب. تواصل مع الإدارة.'
          : errorText.contains('تسجيل الدخول')
          ? 'سجّل الدخول لاستخدام التدبر بالذكاء الاصطناعي.'
          : 'تعذر إكمال الطلب الآن. تأكد من الاتصال وحاول مرة أخرى.';
    } finally {
      assistantMessage.isLoading = false;
      _conversation.notifyMessagesChanged();
      if (mounted) {
        setState(() => _isSending = false);
        _scrollToLatest();
      }
    }
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_chatScrollController.hasClients) return;
      _chatScrollController.animateTo(
        _chatScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  List<TadabburReadingVoice> get _voicesForLanguage => _availableVoices
      .where(
        (voice) => voice.language
            .toLowerCase()
            .replaceAll('_', '-')
            .startsWith(_contentLanguage == 'en' ? 'en' : 'ar'),
      )
      .toList(growable: false);

  Future<void> _saveReadingSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('tadabbur_reading_language', _contentLanguage);
    if (_readingVoiceName == null) {
      await prefs.remove('tadabbur_reading_voice');
    } else {
      await prefs.setString('tadabbur_reading_voice', _readingVoiceName!);
    }
  }

  Future<void> _changeReadingLanguage(String language) async {
    if (language != 'ar' && language != 'en') return;
    if (language == _contentLanguage) return;
    await _stopReading();
    if (!mounted) return;
    setState(() {
      _contentLanguage = language;
      _readingVoiceName = null;
    });
    await _saveReadingSettings();
  }

  Future<void> _speakResult() async {
    if (!(_latestGeneratedContent?.isAnswered ?? false)) return;
    final text = TadabburReadingService.extractExplanationText(_latestResult);
    if (text.isEmpty) return;
    if (mounted) {
      setState(() {
        _readingActive = true;
        _readingPaused = false;
      });
    }
    await _readingService.speak(
      text,
      language: _contentLanguage,
      rate: _readingRate,
      voiceName: _readingVoiceName,
      onStarted: () {
        if (mounted) setState(() => _readingActive = true);
      },
      onFinished: () {
        if (mounted) {
          setState(() {
            _readingActive = false;
            _readingPaused = false;
          });
        }
      },
      onError: (error) {
        if (mounted) {
          setState(() {
            _readingActive = false;
            _readingPaused = false;
          });
          AppNotice.show(context, SnackBar(content: Text('تعذر تشغيل الصوت: $error')));
        }
      },
    );
  }

  Future<void> _pauseReading() async {
    await _readingService.pause();
    if (mounted) setState(() => _readingPaused = true);
  }

  Future<void> _resumeReading() async {
    await _readingService.resume();
    if (mounted) setState(() => _readingPaused = false);
  }

  Future<void> _stopReading() async {
    await _readingService.stop();
    if (mounted) {
      setState(() {
        _readingActive = false;
        _readingPaused = false;
      });
    }
  }

  Future<void> _selectReadingVoice(String? voiceName) async {
    setState(() => _readingVoiceName = voiceName);
    await _saveReadingSettings();
    if (mounted && _latestResult.trim().isNotEmpty) {
      await _speakResult();
    }
  }

  Widget _buildReadingControls() {
    final palette = AppPalette.of(context);
    if (!(_latestGeneratedContent?.isAnswered ?? false)) {
      return const SizedBox.shrink();
    }
    final voices = _voicesForLanguage;
    final isActive = _readingActive && !_readingPaused;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton(
          tooltip: isActive ? 'إيقاف مؤقت' : 'تشغيل آخر رد صوتيًا',
          onPressed: !_readingService.supported
              ? null
              : isActive
              ? _pauseReading
              : _readingPaused
              ? _resumeReading
              : _speakResult,
          icon: Icon(
            isActive ? Icons.pause_circle_outline : Icons.volume_up_outlined,
            color: palette.accent,
          ),
        ),
        IconButton(
          tooltip: 'إيقاف القراءة',
          onPressed: _readingActive ? _stopReading : null,
          icon: Icon(Icons.stop_circle_outlined, color: palette.mutedText),
        ),
        PopupMenuButton<String>(
          tooltip: 'لغة الردود الجديدة والصوت',
          onSelected: _changeReadingLanguage,
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'ar', child: Text('العربية')),
            PopupMenuItem(value: 'en', child: Text('English')),
          ],
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              _contentLanguage == 'ar' ? 'العربية' : 'English',
              style: TextStyle(color: palette.mutedText, fontSize: 12),
            ),
          ),
        ),
        PopupMenuButton<String>(
          enabled: _readingService.supported && voices.isNotEmpty,
          tooltip: voices.isEmpty ? 'لا توجد أصوات متاحة' : 'اختيار الصوت',
          onSelected: (value) =>
              _selectReadingVoice(value.isEmpty ? null : value),
          itemBuilder: (_) => [
            const PopupMenuItem<String>(value: '', child: Text('تلقائي')),
            for (final voice in voices)
              PopupMenuItem<String>(
                value: voice.name,
                child: Text(voice.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          child: Padding(
            padding: EdgeInsets.all(8),
            child: Icon(
              Icons.record_voice_over_outlined,
              color: palette.mutedText,
            ),
          ),
        ),
        PopupMenuButton<double>(
          tooltip: 'سرعة القراءة',
          onSelected: (value) {
            setState(() => _readingRate = value);
            if (_readingActive) _speakResult();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: .75, child: Text('بطيء 0.75×')),
            PopupMenuItem(value: 1, child: Text('عادي 1×')),
            PopupMenuItem(value: 1.25, child: Text('سريع 1.25×')),
          ],
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              '$_readingRate×',
              style: TextStyle(color: palette.mutedText),
            ),
          ),
        ),
      ],
    );
  }

  String _cleanMarkdown(String text) {
    return text
        .replaceAll('**', '')
        .replaceAll('*', '•')
        .replaceAll('### ', '')
        .replaceAll('## ', '')
        .replaceAll('# ', '');
  }

  Widget _buildWelcome() {
    final palette = AppPalette.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.accent.withValues(alpha: .2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'اسأل عن آية أو كلمة في الصفحة الحالية. أساعدك على فهم معناها والتأمل في أثرها العملي، ولا أقدم فتاوى.',
            style: TextStyle(color: palette.mutedText, height: 1.55),
          ),
          const SizedBox(height: 12),
          Text(
            'مثال لسؤال:',
            style: TextStyle(color: palette.mutedText, fontSize: 12),
          ),
          const SizedBox(height: 7),
          ActionChip(
            avatar: Icon(
              Icons.chat_bubble_outline,
              size: 17,
              color: palette.accent,
            ),
            label: const Text('تدبر معي الآية الأولى في الصفحة'),
            labelStyle: TextStyle(color: palette.text),
            backgroundColor: palette.cardAlt,
            onPressed: () {
              _inputController.text = 'تدبر معي الآية الأولى في الصفحة';
            },
          ),
          const SizedBox(height: 4),
          Text(
            'راجع مصادر التفسير المرفقة مع الرد.',
            style: TextStyle(color: palette.mutedText, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildMessage(TadabburChatMessage message) {
    final palette = AppPalette.of(context);
    if (message.isUser) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          margin: const EdgeInsets.only(bottom: 10, top: 3),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: palette.accent.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Text(
            message.text,
            style: TextStyle(color: palette.text, height: 1.5),
          ),
        ),
      );
    }

    if (message.isLoading) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: palette.accent,
                ),
              ),
              SizedBox(width: 10),
              Text(
                'أراجع المصدر وأجهز ردًا مختصرًا...',
                style: TextStyle(color: palette.mutedText, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    if (message.error.isNotEmpty) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10, top: 3),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.danger.withValues(alpha: .1),
            border: Border.all(color: palette.danger.withValues(alpha: .25)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            message.error,
            style: TextStyle(color: palette.mutedText, height: 1.5),
          ),
        ),
      );
    }

    final generated = message.generatedContent;
    if (generated == null) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 10, top: 3),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (generated.needsReferral)
              Padding(
                padding: EdgeInsets.only(bottom: 7),
                child: Text(
                  'تعذر التحقق من مصدر كافٍ',
                  style: TextStyle(
                    color: palette.warning,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            Text(
              _cleanMarkdown(generated.content),
              style: TextStyle(color: palette.text, height: 1.6),
            ),
            if (generated.references.isNotEmpty ||
                (generated.provider?.isNotEmpty ?? false) ||
                (generated.model?.isNotEmpty ?? false)) ...[
              const SizedBox(height: 5),
              _buildReferences(
                generated.references,
                provider: generated.provider,
                model: generated.model,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildReferences(
    List<AiReference> references, {
    String? provider,
    String? model,
  }) {
    final palette = AppPalette.of(context);
    final hasModel =
        (provider?.isNotEmpty ?? false) || (model?.isNotEmpty ?? false);
    if (references.isEmpty && !hasModel) return const SizedBox.shrink();
    return Theme(
      data: Theme.of(context).copyWith(
        dividerColor: palette.border,
      ),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 4),
        collapsedIconColor: palette.accent,
        iconColor: palette.accent,
        title: Text(
          references.isEmpty
              ? 'معلومات النموذج'
              : 'المراجع (${references.length})',
          style: TextStyle(color: palette.accent, fontSize: 13),
        ),
        children: [
          if (hasModel)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.smart_toy_outlined,
                size: 18,
                color: palette.accent,
              ),
              title: Text(
                'نموذج الذكاء الاصطناعي الذي أنشأ الرد',
                style: TextStyle(color: palette.mutedText, fontSize: 12),
              ),
              subtitle: Text(
                [
                  if (provider != null && provider.trim().isNotEmpty)
                    _providerDisplayName(provider),
                  if (model != null && model.trim().isNotEmpty) model.trim(),
                ].join(' · '),
                style: TextStyle(color: palette.mutedText, fontSize: 11),
              ),
            ),
          for (final reference in references)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                reference.title,
                style: TextStyle(color: palette.mutedText, fontSize: 12),
              ),
              subtitle: reference.basis.isEmpty
                  ? null
                  : Text(
                      reference.basis,
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 11,
                      ),
                    ),
              trailing: IconButton(
                tooltip: 'فتح المصدر',
                onPressed: () => _openReference(reference.url),
                icon: Icon(
                  Icons.open_in_new,
                  size: 17,
                  color: palette.accent,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _providerDisplayName(String provider) {
    switch (provider.trim().toLowerCase()) {
      case 'openai':
        return 'OpenAI API';
      case 'gemini':
        return 'Google Gemini';
      case 'openrouter':
        return 'OpenRouter';
      case 'groq':
        return 'Groq';
      case 'opencode':
        return 'OpenCode';
      default:
        return provider.trim();
    }
  }

  Future<void> _openReference(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        AppNotice.show(context, const SnackBar(content: Text('تعذر فتح رابط المصدر.')));
      }
    }
  }

  Future<void> _copyLatest() async {
    if (_latestResult.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _latestResult));
    if (mounted) {
      AppNotice.show(context, const SnackBar(content: Text('تم نسخ آخر رد.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final screenSize = MediaQuery.of(context).size;
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: SafeArea(
        top: false,
        child: Container(
          height: math.max(240.0, screenSize.height * .78 - keyboardInset),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.auto_awesome, color: palette.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'تدبر مع القرآن',
                          style: TextStyle(
                            color: palette.text,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'الصفحة ${_conversation.pageNumber}',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_latestResult.isNotEmpty)
                    IconButton(
                      tooltip: 'نسخ آخر رد',
                      onPressed: _copyLatest,
                      icon: Icon(
                        Icons.copy,
                        color: palette.mutedText,
                        size: 18,
                      ),
                    ),
                  IconButton(
                    tooltip: 'تصغير المحادثة',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(
                      Icons.keyboard_arrow_down,
                      color: palette.mutedText,
                    ),
                  ),
                ],
              ),
              Divider(color: palette.border, height: 14),
              if (_latestGeneratedContent?.isAnswered ?? false)
                _buildReadingControls(),
              Expanded(
                child: ListView(
                  controller: _chatScrollController,
                  padding: const EdgeInsets.only(bottom: 8),
                  children: [
                    if (_conversation.messages.isEmpty) _buildWelcome(),
                    for (final message in _conversation.messages)
                      _buildMessage(message),
                  ],
                ),
              ),
              Divider(color: palette.border, height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      style: TextStyle(color: palette.text),
                      decoration: InputDecoration(
                        hintText: 'اكتب سؤالك عن آية أو كلمة...',
                        hintStyle: TextStyle(
                          color: palette.mutedText,
                          fontSize: 13,
                        ),
                        filled: true,
                        fillColor: palette.cardAlt,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'إرسال السؤال',
                    onPressed: _isSending || _hasPendingMessage
                        ? null
                        : _sendMessage,
                    style: IconButton.styleFrom(
                      backgroundColor: palette.accent,
                      foregroundColor: palette.onAccent,
                  disabledBackgroundColor: palette.track,
                    ),
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  'مساعد للتدبر، وليس بديلًا عن أهل العلم.',
                  style: TextStyle(color: palette.mutedText, fontSize: 10),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
