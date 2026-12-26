/// A structured response from an AI-assisted Islamic-content operation.
///
/// Keeping the status and references separate from the rendered text prevents
/// the UI from treating an unverified model response as a trusted source.
class AiGeneratedContent {
  final String status;
  final String content;
  final List<AiReference> references;
  final String? refusalReason;
  final String? provider;
  final String? model;

  const AiGeneratedContent({
    required this.status,
    required this.content,
    this.references = const [],
    this.refusalReason,
    this.provider,
    this.model,
  });

  bool get isAnswered => status == 'answered' && content.trim().isNotEmpty;
  bool get needsReferral => status == 'refer' || !isAnswered;

  factory AiGeneratedContent.fromMap(Map<String, dynamic> data) {
    final rawReferences = data['references'];
    final references = rawReferences is List
        ? rawReferences
              .whereType<Map>()
              .map(
                (item) => AiReference.fromMap(Map<String, dynamic>.from(item)),
              )
              .where((reference) => reference.url.isNotEmpty)
              .toList(growable: false)
        : const <AiReference>[];

    return AiGeneratedContent(
      status: (data['status'] as String?)?.trim() == 'answered'
          ? 'answered'
          : 'refer',
      content: (data['content'] as String?)?.trim() ?? '',
      references: references,
      refusalReason: (data['refusalReason'] as String?)?.trim(),
      provider: (data['provider'] as String?)?.trim(),
      model: (data['model'] as String?)?.trim(),
    );
  }
}

class AiReference {
  final String title;
  final String url;
  final String basis;

  const AiReference({required this.title, required this.url, this.basis = ''});

  factory AiReference.fromMap(Map<String, dynamic> data) {
    return AiReference(
      title: (data['title'] as String?)?.trim() ?? '',
      url: (data['url'] as String?)?.trim() ?? '',
      basis: (data['basis'] as String?)?.trim() ?? '',
    );
  }
}
