// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../tadabbur_floating_button.dart';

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
