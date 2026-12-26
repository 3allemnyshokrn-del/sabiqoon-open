import 'package:flutter/material.dart';
import '../core/theme/app_palette.dart';
import 'package:cached_network_image/cached_network_image.dart';

class UserAvatar extends StatelessWidget {
  final String? imageUrl;
  final String? gender;
  final double radius;
  final Color? backgroundColor;
  final String? highestBadge;

  const UserAvatar({
    super.key,
    required this.imageUrl,
    this.gender,
    this.radius = 20,
    this.backgroundColor,
    this.highestBadge,
  });

  String _getAssetForAvatar(String avatarKey, String? userGender) {
// ... keep existing switch ...
    switch (avatarKey) {
      case 'avatar_male':
        return 'assets/images/default_avatar_male.png';
      case 'avatar_female':
        return 'assets/images/default_avatar_female.png';
      case 'avatar_boy':
        return 'assets/images/default_avatar_boy.png';
      case 'avatar_girl':
        return 'assets/images/default_avatar_girl.png';
      case 'avatar_elderly_male':
        return 'assets/images/default_avatar_elderly_male.png';
      case 'avatar_elderly_female':
        return 'assets/images/default_avatar_elderly_female.png';
      default:
        return userGender == 'female'
            ? 'assets/images/default_avatar_female.png'
            : 'assets/images/default_avatar_male.png';
    }
  }

  @override
  Widget build(BuildContext context) {
    final cleanUrl = imageUrl?.trim() ?? '';
    final isAsset = cleanUrl.startsWith('avatar_');
    final isNetwork = cleanUrl.startsWith('http');

    Widget imageWidget;

    if (isAsset) {
      imageWidget = Image.asset(
        _getAssetForAvatar(cleanUrl, gender),
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
      );
    } else if (isNetwork) {
      imageWidget = CachedNetworkImage(
        imageUrl: cleanUrl,
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
        placeholder: (context, url) => SizedBox(
          width: radius * 2,
          height: radius * 2,
          child: const Padding(
            padding: EdgeInsets.all(4.0),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
        errorWidget: (context, url, error) => Image.asset(
          gender == 'female'
              ? 'assets/images/default_avatar_female.png'
              : 'assets/images/default_avatar_male.png',
          width: radius * 2,
          height: radius * 2,
          fit: BoxFit.cover,
        ),
      );
    } else {
      imageWidget = Image.asset(
        gender == 'female'
            ? 'assets/images/default_avatar_female.png'
            : 'assets/images/default_avatar_male.png',
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
      );
    }

    Widget avatar = CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor ?? AppPalette.of(context).accent.withValues(alpha: 0.08),
      child: ClipOval(
        child: imageWidget,
      ),
    );

    if (highestBadge != null) {
      String badgeAsset;
      if (highestBadge == 'gold') {
        badgeAsset = 'assets/images/badges/gold.png';
      } else if (highestBadge == 'silver') {
        badgeAsset = 'assets/images/badges/silver.png';
      } else {
        badgeAsset = 'assets/images/badges/bronze.png';
      }

      return Stack(
        clipBehavior: Clip.none,
        children: [
          avatar,
          Positioned(
            bottom: -radius * 0.2,
            right: -radius * 0.2,
            child: Image.asset(
              badgeAsset,
              width: radius * 1.1, // slightly larger so it floats visibly
              height: radius * 1.1,
              fit: BoxFit.contain,
            ),
          ),
        ],
      );
    }

    return avatar;
  }
}
