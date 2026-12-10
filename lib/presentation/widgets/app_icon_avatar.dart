import 'dart:typed_data';

import 'package:flutter/material.dart';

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
