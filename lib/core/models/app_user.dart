import 'package:cloud_firestore/cloud_firestore.dart';

enum UserRole { admin, assistant, student }

class AppUser {
  final String uid;
  final String email;
  final String fullName;
  final String username;
  final String gender;
  final UserRole role;
  final List<String> assistants;
  final List<String> students;
  final Map<String, dynamic> nextReviewDates;
  final bool isPublicAssistant;
  final String quranicCv;
  final int rushedSessionsCount;
  final int redemptionProgress;
  final DateTime createdAt;
  final List<DateTime> publicRequestDates;
  final List<UserBadge> badges;
  final int badgesCount;
  final String? profilePictureUrl;

  /// Returns the highest tier badge the user has earned.
  String? get highestBadge {
    if (badges.isEmpty) return null;
    if (badges.any((b) => b.type == 'gold')) return 'gold';
    if (badges.any((b) => b.type == 'silver')) return 'silver';
    return 'bronze';
  }

  // Recitation Request System fields
  final Map<String, dynamic> recitationSchedule;
  final DateTime lastSeen;
  final bool scheduleCompleted;
  final int warningCount;
  final int consecutiveWarnings;
  final bool isSuspended;
  final DateTime? suspendedUntil;
  final bool suspensionAppealSent;

  AppUser({
    required this.uid,
    required this.email,
    required this.fullName,
    required this.username,
    required this.gender,
    required this.role,
    this.assistants = const [],
    this.students = const [],
    this.nextReviewDates = const {},
    this.isPublicAssistant = false,
    this.quranicCv = '',
    this.rushedSessionsCount = 0,
    this.redemptionProgress = 0,
    required this.createdAt,
    this.publicRequestDates = const [],
    this.badges = const [],
    this.badgesCount = 0,
    this.profilePictureUrl,
    this.recitationSchedule = const {},
    DateTime? lastSeen,
    this.scheduleCompleted = false,
    this.warningCount = 0,
    this.consecutiveWarnings = 0,
    this.isSuspended = false,
    this.suspendedUntil,
    this.suspensionAppealSent = false,
  }) : lastSeen = lastSeen ?? DateTime.now();

  factory AppUser.fromFirestore(
    String docId,
    Map<String, dynamic> data, {
    String? authEmail,
  }) {
    final roleStr = data['role'] ?? 'student';
    UserRole role;
    switch (roleStr) {
      case 'admin':
        role = UserRole.admin;
        break;
      case 'assistant':
        role = UserRole.assistant;
        break;
      default:
        role = UserRole.student;
    }

    final parsedBadges = <UserBadge>[];
    if (data['badges'] is List) {
      for (final item in data['badges'] as List) {
        if (item is Map<String, dynamic>) {
          parsedBadges.add(UserBadge.fromMap(item));
        } else if (item is Map) {
          parsedBadges.add(UserBadge.fromMap(Map<String, dynamic>.from(item)));
        }
      }
    }

    return AppUser(
      uid: data['uid'] ?? docId,
      email: authEmail ?? '',
      fullName: data['fullName'] ?? '',
      username: data['username'] ?? '',
      gender: data['gender'] ?? '',
      role: role,
      assistants: _parseStringList(data['assistants']),
      students: _parseStringList(data['students']),
      nextReviewDates: data['nextReviewDates'] is Map
          ? Map<String, dynamic>.from(data['nextReviewDates'])
          : <String, dynamic>{},
      isPublicAssistant: data['isPublicAssistant'] ?? false,
      quranicCv: data['quranicCv'] ?? '',
      rushedSessionsCount: data['rushedSessionsCount'] ?? 0,
      redemptionProgress: data['redemptionProgress'] ?? 0,
      createdAt: _parseTimestamp(data['createdAt']),
      publicRequestDates: _parseTimestampList(data['publicRequestDates']),
      badges: parsedBadges,
      badgesCount: data['badgesCount'] ?? parsedBadges.length,
      profilePictureUrl: data['profilePictureUrl'],
      recitationSchedule: data['recitationSchedule'] is Map
          ? Map<String, dynamic>.from(data['recitationSchedule'])
          : <String, dynamic>{},
      lastSeen: _parseTimestamp(data['lastSeen']),
      scheduleCompleted: data['scheduleCompleted'] ?? false,
      warningCount: data['warningCount'] ?? 0,
      consecutiveWarnings: data['consecutiveWarnings'] ?? 0,
      isSuspended: data['isSuspended'] ?? false,
      suspendedUntil: data['suspendedUntil'] != null ? _parseTimestamp(data['suspendedUntil']) : null,
      suspensionAppealSent: data['suspensionAppealSent'] ?? false,
    );
  }

  static List<DateTime> _parseTimestampList(dynamic data) {
    if (data == null) return [];
    if (data is List) {
      return data.map((e) => _parseTimestamp(e)).toList();
    }
    return [];
  }

  static List<String> _parseStringList(dynamic data) {
    if (data == null) return [];
    if (data is List) return data.map((e) => e.toString()).toList();
    return [];
  }

  static DateTime _parseTimestamp(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    return DateTime.now();
  }

  Map<String, dynamic> toFirestore() {
    return {
      'uid': uid,
      'fullName': fullName,
      'username': username,
      'gender': gender,
      'role': role.name,
      'assistants': assistants,
      'students': students,
      'nextReviewDates': nextReviewDates,
      'isPublicAssistant': isPublicAssistant,
      'quranicCv': quranicCv,
      'rushedSessionsCount': rushedSessionsCount,
      'redemptionProgress': redemptionProgress,
      'createdAt': createdAt,
      'publicRequestDates': publicRequestDates,
      'badges': badges.map((b) => b.toMap()).toList(),
      'badgesCount': badgesCount,
      'profilePictureUrl': profilePictureUrl,
      'recitationSchedule': recitationSchedule,
      'lastSeen': lastSeen,
      'scheduleCompleted': scheduleCompleted,
      'warningCount': warningCount,
      'consecutiveWarnings': consecutiveWarnings,
      'isSuspended': isSuspended,
      'suspendedUntil': suspendedUntil,
      'suspensionAppealSent': suspensionAppealSent,
    };
  }

  AppUser copyWith({
    String? email,
    String? fullName,
    String? username,
    String? gender,
    UserRole? role,
    List<String>? assistants,
    List<String>? students,
    Map<String, dynamic>? nextReviewDates,
    bool? isPublicAssistant,
    String? quranicCv,
    int? rushedSessionsCount,
    int? redemptionProgress,
    List<UserBadge>? badges,
    int? badgesCount,
    String? profilePictureUrl,
    Map<String, dynamic>? recitationSchedule,
    DateTime? lastSeen,
    bool? scheduleCompleted,
    int? warningCount,
    int? consecutiveWarnings,
    bool? isSuspended,
    DateTime? suspendedUntil,
    bool? suspensionAppealSent,
  }) {
    return AppUser(
      uid: uid,
      email: email ?? this.email,
      fullName: fullName ?? this.fullName,
      username: username ?? this.username,
      gender: gender ?? this.gender,
      role: role ?? this.role,
      assistants: assistants ?? this.assistants,
      students: students ?? this.students,
      nextReviewDates: nextReviewDates ?? this.nextReviewDates,
      isPublicAssistant: isPublicAssistant ?? this.isPublicAssistant,
      quranicCv: quranicCv ?? this.quranicCv,
      rushedSessionsCount: rushedSessionsCount ?? this.rushedSessionsCount,
      redemptionProgress: redemptionProgress ?? this.redemptionProgress,
      createdAt: createdAt,
      badges: badges ?? this.badges,
      badgesCount: badgesCount ?? this.badgesCount,
      profilePictureUrl: profilePictureUrl ?? this.profilePictureUrl,
      recitationSchedule: recitationSchedule ?? this.recitationSchedule,
      lastSeen: lastSeen ?? this.lastSeen,
      scheduleCompleted: scheduleCompleted ?? this.scheduleCompleted,
      warningCount: warningCount ?? this.warningCount,
      consecutiveWarnings: consecutiveWarnings ?? this.consecutiveWarnings,
      isSuspended: isSuspended ?? this.isSuspended,
      suspendedUntil: suspendedUntil ?? this.suspendedUntil,
      suspensionAppealSent: suspensionAppealSent ?? this.suspensionAppealSent,
    );
  }
}

class UserBadge {
  final String competitionId;
  final String competitionTitle;
  final DateTime dateEarned;
  final String type; // "gold", "silver", "completion"
  final String details;

  UserBadge({
    required this.competitionId,
    required this.competitionTitle,
    required this.dateEarned,
    required this.type,
    required this.details,
  });

  factory UserBadge.fromMap(Map<String, dynamic> map) {
    return UserBadge(
      competitionId: map['competitionId'] ?? '',
      competitionTitle: map['competitionTitle'] ?? '',
      dateEarned: AppUser._parseTimestamp(map['dateEarned']),
      type: map['type'] ?? 'completion',
      details: map['details'] ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'competitionId': competitionId,
      'competitionTitle': competitionTitle,
      'dateEarned': dateEarned,
      'type': type,
      'details': details,
    };
  }
}
