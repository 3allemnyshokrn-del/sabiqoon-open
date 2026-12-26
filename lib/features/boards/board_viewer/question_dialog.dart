// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../board_viewer_screen.dart';

class _QuestionDialog extends StatefulWidget {
  final Question question;
  final Future<bool> Function(int selectedIndex) onCheckAnswer;
  final Function(bool) onAnswered;

  /// False in a tadabbur competition: the choice is only highlighted.
  final bool revealCorrectness;

  const _QuestionDialog({
    required this.question,
    required this.onCheckAnswer,
    required this.onAnswered,
    this.revealCorrectness = true,
  });

  @override
  State<_QuestionDialog> createState() => _QuestionDialogState();
}

class _QuestionDialogState extends State<_QuestionDialog> {
  int? _selectedIndex;
  int? _feedbackIndex;
  bool _answered = false;
  bool _isChecking = false;
  bool? _answerCorrect;

  List<String> get _options => widget.question.options;

  Future<void> _handleAnswer(int index) async {
    if (_answered || _isChecking) return;
    final stopwatch = Stopwatch()..start();
    setState(() {
      _selectedIndex = index;
      _isChecking = true;
    });
    try {
      final isCorrect = await widget.onCheckAnswer(index);
      if (stopwatch.elapsedMilliseconds > 3000) {
        debugPrint(
          'Tadabbur answer latency: ${stopwatch.elapsedMilliseconds} ms',
        );
      }
      if (!mounted) return;
      setState(() {
        _feedbackIndex = widget.revealCorrectness ? index : null;
        _answerCorrect = widget.revealCorrectness ? isCorrect : null;
        _answered = true;
        _isChecking = false;
      });
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (mounted) widget.onAnswered(isCorrect);
    } catch (error) {
      final code = error is FirebaseFunctionsException ? error.code : 'local';
      debugPrint(
        'Tadabbur answer error: $code (${stopwatch.elapsedMilliseconds} ms)',
      );
      if (!mounted) return;
      setState(() => _isChecking = false);
      final message = switch (code) {
        'unauthenticated' => 'انتهت جلسة الدخول. سجّل الدخول مرة أخرى.',
        'permission-denied' => 'حسابك غير مخوّل لتصحيح هذا السؤال.',
        'failed-precondition' || 'invalid-argument' || 'not-found' =>
          'تعذر تصحيح هذا السؤال. أعد فتح التدبر للصفحة، وبلّغ الدعم إن تكرر الخطأ.',
        'resource-exhausted' =>
          'الطلبات كثيرة الآن. انتظر قليلًا وحاول مرة أخرى.',
        'unavailable' || 'deadline-exceeded' || 'network-request-failed' =>
          'تعذر الاتصال بخدمة التصحيح. تحقق من الاتصال ثم حاول مرة أخرى.',
        _ => 'تعذر تصحيح الإجابة الآن. حاول مرة أخرى.',
      };
      AppNotice.show(
        context,
        SnackBar(
          backgroundColor: AppPalette.of(context).danger,
          content: Text(message),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: _WebTapShield(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.symmetric(
                  vertical: 24,
                  horizontal: 16,
                ),
                decoration: BoxDecoration(
                  color: palette.accent,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.onAccent.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.lightbulb_outline_rounded,
                        color: palette.onAccent,
                        size: 32,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      "سؤال تدبري",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: palette.onAccent,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Question Text
                    Text(
                      widget.question.questionText,
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: palette.text,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 32),

                    if (_isChecking) ...[
                      const LinearProgressIndicator(minHeight: 3),
                      const SizedBox(height: 14),
                    ],

                    // Options
                    ...List.generate(_options.length, (index) {
                      bool isSelected = _selectedIndex == index;
                      bool isCorrect =
                          _answerCorrect == true && _feedbackIndex == index;
                      bool showFeedback = _answered && _feedbackIndex == index;

                      Color getCardColor() {
                        if (!showFeedback) {
                          return isSelected
                              ? palette.accent.withValues(alpha: .12)
                              : palette.card;
                        }
                        return isCorrect ? palette.success : palette.danger;
                      }

                      Color getBorderColor() {
                        if (!showFeedback) {
                          return isSelected ? palette.accent : palette.border;
                        }
                        return isCorrect ? palette.success : palette.danger;
                      }

                      Color getTextColor() {
                        if (!showFeedback) {
                          return isSelected ? palette.accent : palette.text;
                        }
                        return palette.onAccent;
                      }

                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeInOut,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: getCardColor(),
                          border: Border.all(
                            color: getBorderColor(),
                            width: isSelected ? 2 : 1.5,
                          ),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: InkWell(
                          onTap: (_answered || _isChecking)
                              ? null
                              : () => _handleAnswer(index),
                          borderRadius: BorderRadius.circular(16),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            child: Row(
                              textDirection: TextDirection.rtl,
                              children: [
                                // Number or Icon
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: showFeedback
                                        ? palette.onAccent.withValues(
                                            alpha: 0.2,
                                          )
                                        : (isSelected
                                              ? palette.accent
                                              : palette.cardAlt),
                                    shape: BoxShape.circle,
                                    border: !showFeedback && !isSelected
                                        ? Border.all(color: palette.border)
                                        : null,
                                  ),
                                  child: Center(
                                    child: showFeedback
                                        ? Icon(
                                            isCorrect
                                                ? Icons.check_rounded
                                                : Icons.close_rounded,
                                            color: palette.onAccent,
                                            size: 20,
                                          )
                                        : Text(
                                            '${index + 1}',
                                            style: TextStyle(
                                              color: isSelected
                                                  ? palette.onAccent
                                                  : palette.mutedText,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                // Text
                                Expanded(
                                  child: Text(
                                    _options[index].toString(),
                                    textAlign: TextAlign.right,
                                    textDirection: TextDirection.rtl,
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: getTextColor(),
                                      fontWeight: isSelected
                                          ? FontWeight.bold
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),

                    // Competition answers are graded per page on the server, so
                    // no right/wrong banner is shown per question.
                    if (_answered && widget.revealCorrectness) ...[
                      const SizedBox(height: 24),
                      AnimatedOpacity(
                        opacity: _answered ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 480),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 16,
                          ),
                          decoration: BoxDecoration(
                            color: _answerCorrect == true
                                ? palette.success.withValues(alpha: .12)
                                : palette.danger.withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _answerCorrect == true
                                  ? palette.success
                                  : palette.danger,
                            ),
                          ),
                          child: Row(
                            textDirection: TextDirection.rtl,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _answerCorrect == true
                                    ? Icons.sentiment_very_satisfied_rounded
                                    : Icons.info_outline_rounded,
                                color: _answerCorrect == true
                                    ? palette.success
                                    : palette.danger,
                                size: 24,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  _answerCorrect == true
                                      ? 'أحسنت! إجابة صحيحة، واصل بهذا التركيز'
                                      : 'إجابة غير صحيحة، حاول مرة أخرى',
                                  textAlign: TextAlign.right,
                                  textDirection: TextDirection.rtl,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: _answerCorrect == true
                                        ? palette.success
                                        : palette.danger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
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

WidgetBuilder _themedReaderDialog(WidgetBuilder builder) =>
    (_) => AppThemed(child: Builder(builder: builder));

WidgetBuilder _themedReaderSheet(WidgetBuilder builder) => _themedReaderDialog(
  (context) => Material(
    color: AppPalette.of(context).card,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
    child: Builder(builder: builder),
  ),
);

WidgetBuilder _themedQuestion(
  Widget Function(BuildContext, AppPalette) builder,
) => _themedReaderDialog((context) => builder(context, AppPalette.of(context)));
