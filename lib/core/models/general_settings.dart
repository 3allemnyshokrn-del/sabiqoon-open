import 'package:cloud_firestore/cloud_firestore.dart';
import 'screen_guide.dart';

class GeneralSettings {
  static const String defaultShareAppMessage =
      'تطبيق سابقون: ميدان للتنافس في القرآن الكريم والسنة النبوية. '
      'تعلّم، واحفظ، وتدبّر، وشارك رحلتك مع مجتمع يعينك على الاستمرار.';

  final int rushedSessionsWarningThreshold;
  final int redemptionPerfectSessionsRequired;
  final String feedbackFormUrl;
  final String agoraAppId;
  final String appYoutubeChannelUrl;
  final String shareAppMessage;
  final String shareAppYoutubeVideoUrl;
  
  // Session Settings
  final int minRecitationTimePerBoard;
  final int studentAutoEndSessionTimeoutPerBoard;
  final int speedViolationMaxCount;
  final double speedBaseGraceSeconds; // فترة السماح الأساسية بالثواني
  final int speedSafeZonePercent; // نسبة منطقة الأمان في بداية اللوح (%)

  // Study Plan Settings
  final int newBoardsCountPerDay;
  final int reviewBoardsCountPerDay;

  // Evaluation Settings
  final int recurringMistakeThreshold;

  // AI Prompts
  final String aiQuestionPrompt;

  // Web App Version
  final int latestWebVersionCode;

  // Screen Guides
  final Map<String, ScreenGuide> screenGuides;

  GeneralSettings({
    required this.rushedSessionsWarningThreshold,
    required this.redemptionPerfectSessionsRequired,
    required this.feedbackFormUrl,
    required this.agoraAppId,
    required this.appYoutubeChannelUrl,
    required this.shareAppMessage,
    required this.shareAppYoutubeVideoUrl,
    required this.minRecitationTimePerBoard,
    required this.studentAutoEndSessionTimeoutPerBoard,
    required this.speedViolationMaxCount,
    required this.speedBaseGraceSeconds,
    required this.speedSafeZonePercent,
    required this.newBoardsCountPerDay,
    required this.reviewBoardsCountPerDay,
    required this.recurringMistakeThreshold,
    required this.aiQuestionPrompt,
    required this.latestWebVersionCode,
    required this.screenGuides,
  });

  factory GeneralSettings.fromFirestore(Map<String, dynamic>? data) {
    if (data == null) {
      return GeneralSettings.defaultSettings();
    }

    final parsedGuides = _parseScreenGuides(data['screenGuides']);
    final defaultGuides = GeneralSettings.defaultSettings().screenGuides;

    // Merge parsedGuides with defaultGuides.
    // If the parsed guide exists but has an empty shortVideoUrl, we fall back to the default.
    final mergedGuides = <String, ScreenGuide>{};
    defaultGuides.forEach((key, defaultGuide) {
      if (parsedGuides.containsKey(key) && parsedGuides[key]!.shortVideoUrl.isNotEmpty) {
        mergedGuides[key] = parsedGuides[key]!;
      } else {
        mergedGuides[key] = defaultGuide;
      }
    });

    // Add any extra keys that might only be in Firestore
    parsedGuides.forEach((key, value) {
      if (!mergedGuides.containsKey(key)) {
        mergedGuides[key] = value;
      }
    });

    return GeneralSettings(
      rushedSessionsWarningThreshold: data['rushedSessionsWarningThreshold'] ?? 5,
      redemptionPerfectSessionsRequired: data['redemptionPerfectSessionsRequired'] ?? 2,
      feedbackFormUrl: data['feedbackFormUrl'] ?? 'https://docs.google.com/forms/d/e/ضع_رابط_الفورم_هنا/viewform',
      agoraAppId: data['agoraAppId'] ?? '',
      appYoutubeChannelUrl: data['appYoutubeChannelUrl'] ?? 'https://youtube.com',
      shareAppMessage: data['shareAppMessage'] is String
          ? data['shareAppMessage'] as String
          : defaultShareAppMessage,
      shareAppYoutubeVideoUrl: data['shareAppYoutubeVideoUrl'] is String
          ? data['shareAppYoutubeVideoUrl'] as String
          : '',
      minRecitationTimePerBoard: data['minRecitationTimePerBoard'] ?? 35,
      studentAutoEndSessionTimeoutPerBoard: data['studentAutoEndSessionTimeoutPerBoard'] ?? 90,
      speedViolationMaxCount: data['speedViolationMaxCount'] ?? 4,
      speedBaseGraceSeconds: (data['speedBaseGraceSeconds'] as num?)?.toDouble() ?? 2.5,
      speedSafeZonePercent: (data['speedSafeZonePercent'] as num?)?.toInt() ?? 5,
      newBoardsCountPerDay: data['newBoardsCountPerDay'] ?? 3,
      reviewBoardsCountPerDay: data['reviewBoardsCountPerDay'] ?? 2,
      recurringMistakeThreshold: data['recurringMistakeThreshold'] ?? 2,
      aiQuestionPrompt: data['aiQuestionPrompt'] ?? 'استخرج 5 أسئلة اختيار من متعدد ،بتركيز تام على رسائل الله تعالى و هداياته و ارشاداته للعبد،  الاسئلة يجب ان تركز على ترسيخ  أهم رسائل الايات وارشاداتها لدى المتدبر و ان تقيم مدى استيعابه لتلك الرسائل وادراكه لها، فهي اسئلة تربوية لترسيخ التدبر و ادراك مراد الله  في المقام الاول و ليس الهدف منها التقييم فقط  ،  يكون لكل سؤال 3 خيارات كحد أقصى، مع توزيع الاجابة الصحيحة بشكل عشوائي فتكون مرة الاولى و اخرى الثانية او الثالثة و هكذا ، مع  تحديد الإجابة الصحيحة.',
      latestWebVersionCode: data['latestWebVersionCode'] ?? 1,
      screenGuides: mergedGuides,
    );
  }

  static Map<String, ScreenGuide> _parseScreenGuides(dynamic guidesData) {
    if (guidesData == null || guidesData is! Map) return {};
    final map = <String, ScreenGuide>{};
    guidesData.forEach((key, value) {
      if (value is Map) {
        map[key.toString()] = ScreenGuide.fromMap(Map<String, dynamic>.from(value));
      }
    });
    return map;
  }

  factory GeneralSettings.defaultSettings() {
    const defaultShortVideoUrl = 'https://youtube.com/shorts/qaPubvJ8BRQ?feature=share';
    return GeneralSettings(
      rushedSessionsWarningThreshold: 5,
      redemptionPerfectSessionsRequired: 2,
      feedbackFormUrl: 'https://docs.google.com/forms/d/e/ضع_رابط_الفورم_هنا/viewform',
      agoraAppId: '',
      appYoutubeChannelUrl: 'https://youtube.com',
      shareAppMessage: defaultShareAppMessage,
      shareAppYoutubeVideoUrl: '',
      minRecitationTimePerBoard: 35,
      studentAutoEndSessionTimeoutPerBoard: 90,
      speedViolationMaxCount: 4,
      speedBaseGraceSeconds: 2.5,
      speedSafeZonePercent: 5,
      newBoardsCountPerDay: 3,
      reviewBoardsCountPerDay: 2,
      recurringMistakeThreshold: 2,
      aiQuestionPrompt: 'استخرج 5 أسئلة اختيار من متعدد ،بتركيز تام على رسائل الله تعالى و هداياته و ارشاداته للعبد،  الاسئلة يجب ان تركز على ترسيخ  أهم رسائل الايات وارشاداتها لدى المتدبر و ان تقيم مدى استيعابه لتلك الرسائل وادراكه لها، فهي اسئلة تربوية لترسيخ التدبر و ادراك مراد الله  في المقام الاول و ليس الهدف منها التقييم فقط  ،  يكون لكل سؤال 3 خيارات كحد أقصى، مع توزيع الاجابة الصحيحة بشكل عشوائي فتكون مرة الاولى و اخرى الثانية او الثالثة و هكذا ، مع  تحديد الإجابة الصحيحة.',
      latestWebVersionCode: 1,
      screenGuides: {
        'auth': ScreenGuide(shortVideoUrl: defaultShortVideoUrl),
        'main': ScreenGuide(shortVideoUrl: defaultShortVideoUrl),
        'plan': ScreenGuide(shortVideoUrl: defaultShortVideoUrl),
        'social': ScreenGuide(shortVideoUrl: defaultShortVideoUrl),
        'profile': ScreenGuide(shortVideoUrl: defaultShortVideoUrl),
        'parts': ScreenGuide(shortVideoUrl: defaultShortVideoUrl),
        'competitions': ScreenGuide(shortVideoUrl: defaultShortVideoUrl),
        'board_assistant': ScreenGuide(shortVideoUrl: defaultShortVideoUrl),
        'board_student': ScreenGuide(shortVideoUrl: defaultShortVideoUrl),
      },
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'rushedSessionsWarningThreshold': rushedSessionsWarningThreshold,
      'redemptionPerfectSessionsRequired': redemptionPerfectSessionsRequired,
      'feedbackFormUrl': feedbackFormUrl,
      'agoraAppId': agoraAppId,
      'appYoutubeChannelUrl': appYoutubeChannelUrl,
      'shareAppMessage': shareAppMessage,
      'shareAppYoutubeVideoUrl': shareAppYoutubeVideoUrl,
      'minRecitationTimePerBoard': minRecitationTimePerBoard,
      'studentAutoEndSessionTimeoutPerBoard': studentAutoEndSessionTimeoutPerBoard,
      'speedViolationMaxCount': speedViolationMaxCount,
      'speedBaseGraceSeconds': speedBaseGraceSeconds,
      'speedSafeZonePercent': speedSafeZonePercent,
      'newBoardsCountPerDay': newBoardsCountPerDay,
      'reviewBoardsCountPerDay': reviewBoardsCountPerDay,
      'recurringMistakeThreshold': recurringMistakeThreshold,
      'aiQuestionPrompt': aiQuestionPrompt,
      'latestWebVersionCode': latestWebVersionCode,
      'screenGuides': screenGuides.map((k, v) => MapEntry(k, v.toMap())),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  GeneralSettings copyWith({
    int? rushedSessionsWarningThreshold,
    int? redemptionPerfectSessionsRequired,
    String? feedbackFormUrl,
    String? agoraAppId,
    String? appYoutubeChannelUrl,
    String? shareAppMessage,
    String? shareAppYoutubeVideoUrl,
    int? minRecitationTimePerBoard,
    int? studentAutoEndSessionTimeoutPerBoard,
    int? speedViolationMaxCount,
    double? speedBaseGraceSeconds,
    int? speedSafeZonePercent,
    int? newBoardsCountPerDay,
    int? reviewBoardsCountPerDay,
    int? recurringMistakeThreshold,
    String? aiQuestionPrompt,
    int? latestWebVersionCode,
    Map<String, ScreenGuide>? screenGuides,
  }) {
    return GeneralSettings(
      rushedSessionsWarningThreshold: rushedSessionsWarningThreshold ?? this.rushedSessionsWarningThreshold,
      redemptionPerfectSessionsRequired: redemptionPerfectSessionsRequired ?? this.redemptionPerfectSessionsRequired,
      feedbackFormUrl: feedbackFormUrl ?? this.feedbackFormUrl,
      agoraAppId: agoraAppId ?? this.agoraAppId,
      appYoutubeChannelUrl: appYoutubeChannelUrl ?? this.appYoutubeChannelUrl,
      shareAppMessage: shareAppMessage ?? this.shareAppMessage,
      shareAppYoutubeVideoUrl:
          shareAppYoutubeVideoUrl ?? this.shareAppYoutubeVideoUrl,
      minRecitationTimePerBoard: minRecitationTimePerBoard ?? this.minRecitationTimePerBoard,
      studentAutoEndSessionTimeoutPerBoard: studentAutoEndSessionTimeoutPerBoard ?? this.studentAutoEndSessionTimeoutPerBoard,
      speedViolationMaxCount: speedViolationMaxCount ?? this.speedViolationMaxCount,
      speedBaseGraceSeconds: speedBaseGraceSeconds ?? this.speedBaseGraceSeconds,
      speedSafeZonePercent: speedSafeZonePercent ?? this.speedSafeZonePercent,
      newBoardsCountPerDay: newBoardsCountPerDay ?? this.newBoardsCountPerDay,
      reviewBoardsCountPerDay: reviewBoardsCountPerDay ?? this.reviewBoardsCountPerDay,
      recurringMistakeThreshold: recurringMistakeThreshold ?? this.recurringMistakeThreshold,
      aiQuestionPrompt: aiQuestionPrompt ?? this.aiQuestionPrompt,
      latestWebVersionCode: latestWebVersionCode ?? this.latestWebVersionCode,
      screenGuides: screenGuides ?? this.screenGuides,
    );
  }
}
