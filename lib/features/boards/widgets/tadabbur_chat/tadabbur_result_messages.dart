part of '../tadabbur_floating_button.dart';

/// The messages and their references.
extension _TadabburResultMessages on _TadabburResultSheetState {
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
      data: Theme.of(context).copyWith(dividerColor: palette.border),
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
                      style: TextStyle(color: palette.mutedText, fontSize: 11),
                    ),
              trailing: IconButton(
                tooltip: 'فتح المصدر',
                onPressed: () => _openReference(reference.url),
                icon: Icon(Icons.open_in_new, size: 17, color: palette.accent),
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
        AppNotice.show(
          context,
          const SnackBar(content: Text('تعذر فتح رابط المصدر.')),
        );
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
}
