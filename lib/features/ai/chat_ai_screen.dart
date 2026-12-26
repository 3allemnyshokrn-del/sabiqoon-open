import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../core/services/advanced_ai_service.dart';
import '../../core/services/secure_ai_service.dart';

class ChatAiScreen extends StatefulWidget {
  const ChatAiScreen({super.key});

  @override
  State<ChatAiScreen> createState() => _ChatAiScreenState();
}

class _ChatAiScreenState extends State<ChatAiScreen> {
  bool? _hasAccess;

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _textController = TextEditingController();
  final List<Map<String, String>> _messages = [];
  bool _isLoading = false;
  // دالة لتنظيف النص من النجوم
  String _cleanText(String text) {
    return text.replaceAll('**', '').replaceAll('*', '');
  }

  final FocusNode _focusNode = FocusNode();

  void _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent) {
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        _scrollController.animateTo(
          _scrollController.offset + 50,
          duration: const Duration(milliseconds: 100),
          curve: Curves.linear,
        );
      } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        _scrollController.animateTo(
          _scrollController.offset - 50,
          duration: const Duration(milliseconds: 100),
          curve: Curves.linear,
        );
      } else if (event.logicalKey == LogicalKeyboardKey.pageDown) {
        _scrollController.animateTo(
          _scrollController.offset + 400,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeIn,
        );
      } else if (event.logicalKey == LogicalKeyboardKey.pageUp) {
        _scrollController.animateTo(
          _scrollController.offset - 400,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeIn,
        );
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();

    // رسالة الترحيب التلقائية
    _messages.add({
      "role": "ai",
      "text":
          "أهلاً بك في (اسأل وتدبر). أنا هنا لمساعدتك في فهم و وتدبر آيات القرآن الكريم بضوابط علمية. اذكر لي رقم الآية أو المقطع الذي تود تدبره.",
    });

    _checkAiAccess();
  }

  Future<void> _checkAiAccess() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final hasAccess = await AdvancedAiService.hasAiAccess(uid);
      if (!mounted) return;
      setState(() => _hasAccess = hasAccess);
    } catch (e) {
      debugPrint('Error checking AI access: $e');
      if (mounted) {
        setState(() {
          _hasAccess = false;
        });
      }
    }
  }

  String _buildHistoryText() {
    return _messages
        .map(
          (message) =>
              '${message['role'] == 'user' ? 'المستخدم' : 'المساعد'}: ${message['text'] ?? ''}',
        )
        .join('\n');
  }

  Future<void> _sendMessage() async {
    if (_textController.text.isEmpty) return;

    String userMessage = _textController.text;
    setState(() {
      _messages.add({"role": "user", "text": userMessage});
      _isLoading = true;
      _textController.clear();
    });

    try {
      final replyText = await SecureAiService.generateText(
        systemPrompt: '''
أنت مساعد متخصص في التدبر العام للقرآن الكريم والتربية على هداياته.
ركّز على الجوانب العملية والتربوية، وأجب فقط عن الآيات أو السؤال الذي يذكره المستخدم.
لا تقدم فتوى أو حكما ملزما؛ وإذا احتاج السؤال إلى فتوى أو بحث متخصص فأحِل المستخدم إلى عالم موثوق.
إذا نقلت نصا أو قولا فاذكر مصدرا قابلا للتحقق، ولا تخترع رابطا أو مرجعا.
''',
        userPrompt:
            '''
سجل الحوار السابق:
${_buildHistoryText()}

رسالة المستخدم الحالية:
$userMessage
''',
      );
      if (!mounted) return;
      setState(() => _messages.add({"role": "ai", "text": replyText}));
    } catch (e) {
      debugPrint("Chat Fatal Error: $e");
      if (!mounted) return;
      setState(() {
        _messages.add({
          "role": "ai",
          "text":
              "تعذر تنفيذ الطلب حاليا. يرجى المحاولة لاحقا أو الرجوع إلى أهل العلم في المسائل الشرعية المتخصصة.",
        });
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent + 100,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  Widget _buildBlockedUI() {
    final palette = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: palette.yellow.withValues(alpha: .12),
                shape: BoxShape.circle,
                border: Border.all(color: palette.yellow, width: 2),
              ),
              child: Icon(
                Icons.lock_person_rounded,
                size: 80,
                color: palette.yellow,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              "الذكاء الاصطناعي غير مدعوم لحسابك حالياً",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: palette.accent,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              "الرجاء التواصل مع إدارة التطبيق لتفعيل الخدمة لحسابك.",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                color: palette.mutedText,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text(
                "العودة للرئيسية",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.onAccent,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_hasAccess == true) {
      _focusNode.requestFocus();
    }
    return KeyboardListener(
      focusNode: _focusNode,
      onKeyEvent: _handleKeyEvent,
      child: Directionality(
        textDirection: TextDirection.rtl, // تفعيل اليمين لليسار
        child: Scaffold(
          appBar: AppBar(
            title: const Text("اسأل وتدبر"),
          ),
          body: _hasAccess == null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(color: palette.accent),
                      SizedBox(height: 16),
                      Text(
                        "جاري التحقق من صلاحيات الذكاء الاصطناعي...",
                        style: TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                )
              : _hasAccess == false
              ? _buildBlockedUI()
              : Column(
                  children: [
                    Expanded(
                      child: ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.all(16),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          bool isUser = _messages[index]["role"] == "user";
                          return Align(
                            alignment: isUser
                                ? Alignment.centerLeft
                                : Alignment.centerRight,
                            child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 5),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isUser
                                    ? palette.accent.withValues(alpha: .12)
                                    : palette.cardAlt,
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Text(
                                _cleanText(
                                  (_messages[index]["text"] ?? ""),
                                ), // استخدام دالة التنظيف هنا
                                style: const TextStyle(
                                  fontSize: 16,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_isLoading) const LinearProgressIndicator(),
                    Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _textController,
                              decoration: const InputDecoration(
                                hintText: "اكتب رقم الآية أو سؤالك هنا...",
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.send, color: palette.accent),
                            onPressed: _sendMessage,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
