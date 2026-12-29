import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/presentation_motion.dart';

class AppIconAvatar extends StatelessWidget {
  const AppIconAvatar({
    super.key,
    required this.iconBytes,
    required this.fallback,
    this.size = 32,
    this.radius = 9,
  });

  final Uint8List? iconBytes;
  final Widget fallback;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: SizedBox(
      width: size,
      height: size,
      child: iconBytes != null
          ? Image.memory(iconBytes!, fit: BoxFit.cover, gaplessPlayback: true)
          : fallback,
    ),
  );
}

/// Wraps an app icon widget in a [Hero] whose flight is disabled when
/// [PresentationMotion.reduce] is active.
class AppHeroIcon extends StatelessWidget {
  const AppHeroIcon({super.key, required this.tag, required this.child});

  final Object? tag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (tag == null) return child;
    return HeroMode(
      enabled: !PresentationMotion.reduce(context),
      child: Hero(tag: tag!, child: child),
    );
  }
}
