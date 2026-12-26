import '../models/question.dart';
import 'secure_ai_service.dart';

/// Compatibility facade for existing screens. Provider credentials and network
/// calls remain inside the authenticated server-side AI gateway.
class AiQuestionService {
  static Future<List<Question>> generateQuestions({
    required String prompt,
    required String explanationText,
  }) {
    return SecureAiService.generateQuestions(
      prompt: prompt,
      explanationText: explanationText,
    );
  }

  static Future<String> generateText({
    required String systemPrompt,
    required String userPrompt,
  }) {
    return SecureAiService.generateText(
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
    );
  }
}