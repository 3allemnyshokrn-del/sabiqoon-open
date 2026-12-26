import 'package:flutter/material.dart';
import '../core/theme/app_palette.dart';
import '../core/theme/app_themed.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../core/models/competition.dart';
import '../core/models/app_user.dart';

void showTrophyWall(BuildContext context, String uid, String name) {
  showDialog(
    context: context,
    builder: (context) => AppThemed(child: TrophyWallDialog(uid: uid, name: name)),
  );
}

/// What the dialog can show for a user: the full badge list (the student and
/// their assistants), only the badge count (everyone else), or nothing.
class _TrophyData {
  const _TrophyData._({
    this.missing = false,
    this.countOnly = false,
    this.count = 0,
    this.badges = const [],
  });

  factory _TrophyData.missing() => const _TrophyData._(missing: true);
  factory _TrophyData.countOnly(int count) =>
      _TrophyData._(countOnly: true, count: count);
  factory _TrophyData.full(List<UserBadge> badges) =>
      _TrophyData._(badges: badges);

  final bool missing;
  final bool countOnly;
  final int count;
  final List<UserBadge> badges;
}

class TrophyWallDialog extends StatelessWidget {
  final String uid;
  final String name;

  const TrophyWallDialog({super.key, required this.uid, required this.name});

  String _formatDate(DateTime dt) {
    return "${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}";
  }

  Widget _getBadgeIcon(String type) {
    String badgeAsset;
    switch (type) {
      case 'gold':
        badgeAsset = 'assets/images/badges/gold.png';
        break;
      case 'silver':
        badgeAsset = 'assets/images/badges/silver.png';
        break;
      default:
        badgeAsset = 'assets/images/badges/bronze.png';
    }
    
    return Image.asset(
      badgeAsset,
      width: 55, // Increased slightly since it doesn't have background
      height: 55,
      fit: BoxFit.contain,
    );
  }

  String _getBadgeTypeName(String type) {
    switch (type) {
      case 'gold':
        return 'الوسام الذهبي (المركز الأول)';
      case 'silver':
        return 'الوسام الفضي (المركز الثاني)';
      default:
        return 'وسام إتمام المنافسة';
    }
  }

  Color _getBadgeBorderColor(BuildContext context, String type) {
    switch (type) {
      case 'gold':
        return AppPalette.of(context).yellow;
      case 'silver':
        return AppPalette.of(context).mutedText;
      default:
        return AppPalette.of(context).brown;
    }
  }

  void _showBadgeDetail(BuildContext context, UserBadge badge) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppPalette.of(context).card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            _getBadgeIcon(badge.type),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                Competition.normalizeDisplayTitle(badge.competitionTitle),
                style: TextStyle(
                  color: AppPalette.of(context).text,
                  fontFamily: 'Cairo',
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _getBadgeTypeName(badge.type),
              style: TextStyle(
                color: _getBadgeBorderColor(context, badge.type),
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              badge.details,
              style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo', fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(Icons.calendar_today, size: 14, color: AppPalette.of(context).mutedText),
                const SizedBox(width: 6),
                Text(
                  'تاريخ المكتسب: ${_formatDate(badge.dateEarned)}',
                  style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 11, fontFamily: 'Cairo'),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('إغلاق', style: TextStyle(color: AppPalette.of(context).accent, fontFamily: 'Cairo')),
          ),
        ],
      ),
    );
  }

  List<UserBadge> _parseBadges(Map<String, dynamic> userData) {
    final parsed = <UserBadge>[];
    if (userData['badges'] is List) {
      for (final item in userData['badges'] as List) {
        if (item is Map<String, dynamic>) {
          parsed.add(UserBadge.fromMap(item));
        } else if (item is Map) {
          parsed.add(UserBadge.fromMap(Map<String, dynamic>.from(item)));
        }
      }
    }
    return parsed;
  }

  /// The full users document is readable only by the user and their assistants.
  /// Anyone else gets the public badge count, never the badge details.
  Future<_TrophyData> _loadTrophies() async {
    final db = FirebaseFirestore.instance;
    try {
      final snap = await db.collection('users').doc(uid).get();
      if (!snap.exists) return _TrophyData.missing();
      return _TrophyData.full(_parseBadges(snap.data() ?? const <String, dynamic>{}));
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
    }
    final profile = await db.collection('publicProfiles').doc(uid).get();
    if (!profile.exists) return _TrophyData.missing();
    final count = (profile.data()?['badgesCount'] as num?)?.toInt() ?? 0;
    return _TrophyData.countOnly(count);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppPalette.of(context).card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        padding: const EdgeInsets.all(16),
        width: MediaQuery.of(context).size.width * 0.85,
        height: MediaQuery.of(context).size.height * 0.65,
        child: Column(
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'جدارية أوسمة $name',
                    style: TextStyle(
                      color: AppPalette.of(context).text,
                      fontFamily: 'Cairo',
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: AppPalette.of(context).mutedText),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const Divider(height: 20),

            // Content
            Expanded(
              child: FutureBuilder<_TrophyData>(
                future: _loadTrophies(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final data = snapshot.data;
                  if (data == null || data.missing) {
                    return Center(
                      child: Text(
                        'المستخدم غير موجود',
                        style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo'),
                      ),
                    );
                  }

                  if (data.countOnly) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('🏆', style: TextStyle(fontSize: 64)),
                          const SizedBox(height: 16),
                          Text(
                            'لديه ${data.count} وسام.\nتفاصيل الأوسمة تظهر للطالب ومساعديه فقط.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo', fontSize: 13),
                          ),
                        ],
                      ),
                    );
                  }

                  final parsedBadges = List<UserBadge>.of(data.badges);

                  if (parsedBadges.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('🏆', style: TextStyle(fontSize: 64)),
                          const SizedBox(height: 16),
                          Text(
                            name == 'أنا' || name.isEmpty ? 'لم تكتسب أي أوسمة بعد.\nشارك في المنافسات وتصدر للحصول عليها!' : 'لم يكتسب هذا الطالب أي أوسمة بعد.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppPalette.of(context).mutedText, fontFamily: 'Cairo', fontSize: 13),
                          ),
                        ],
                      ),
                    );
                  }

                  // Sort badges chronologically (newest first)
                  parsedBadges.sort((a, b) => b.dateEarned.compareTo(a.dateEarned));

                  return GridView.builder(
                    padding: const EdgeInsets.only(top: 8),
                    itemCount: parsedBadges.length,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 0.85,
                    ),
                    itemBuilder: (context, index) {
                      final badge = parsedBadges[index];
                      return GestureDetector(
                        onTap: () => _showBadgeDetail(context, badge),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppPalette.of(context).card,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _getBadgeBorderColor(context, badge.type).withValues(alpha: 0.3),
                              width: 1.5,
                            ),
                          ),
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _getBadgeIcon(badge.type),
                              const SizedBox(height: 8),
                              Text(
                                Competition.normalizeDisplayTitle(badge.competitionTitle),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppPalette.of(context).text,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _formatDate(badge.dateEarned),
                                style: TextStyle(
                                  color: AppPalette.of(context).mutedText,
                                  fontSize: 10,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
