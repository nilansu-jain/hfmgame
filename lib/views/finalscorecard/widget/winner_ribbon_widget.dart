import 'package:flutter/material.dart';
import 'package:gaanap_admin_new/res/images/images.dart';

class WinnerRibbonWidget extends StatelessWidget {
  final String ribbonImage;
  final String name;
  final String? profileImage;
  final int score;

  /// Dynamic rank
  final int rank;

  /// Dynamic border color for rank
  final Color rankColor;

  final double topMargin;

  const WinnerRibbonWidget({
    super.key,
    required this.ribbonImage,
    required this.name,
    required this.score,
    required this.rank,
    required this.rankColor,
    this.profileImage,
    this.topMargin = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(top: topMargin),
      child: Column(
        children: [
          Text(
            name,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
            ),
          ),

          const SizedBox(height: 6),

          Stack(
            clipBehavior: Clip.none,
            children: [
              /// Fixed Ribbon
              Image.asset(
                ribbonImage,
                height: 160,
              ),

              /// Profile Image
              Positioned(
                top: 8,
                left: 0,
                right: 0,
                child: Center(
                  child: CircleAvatar(
                    radius: 40,
                    backgroundImage: getProfileImage(profileImage),
                  ),
                ),
              ),

              /// Rank Circle
              ///
              /// IMPORTANT:
              /// This is AFTER the profile image,
              /// so it will always appear ON TOP of it.
              Positioned(
                top: -4,
                left: -4,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                    border: Border.all(
                      color: rankColor,
                      width: 3,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    rank.toString(),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.black,
                    ),
                  ),
                ),
              ),

              /// Score
              Positioned(
                left: 0,
                right: 0,
                bottom: 20,
                child: Text(
                  score.toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.black,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  ImageProvider getProfileImage(String? image) {
    if (image == null || image.isEmpty) {
      return const AssetImage(AppImages.noUserImage);
    }

    if (image.startsWith('http')) {
      return NetworkImage(image);
    }

    return AssetImage(image);
  }
}