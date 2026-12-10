import 'package:flutter/material.dart';

class FrostedSearchListFade extends StatelessWidget {
  const FrostedSearchListFade({
    super.key,
    required this.child,
    required this.startFromBottom,
  });

  final Widget child;
  final double startFromBottom;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (bounds) {
      final height = bounds.height <= 0 ? 1.0 : bounds.height;
      double at(double px) => (px / height).clamp(0.0, 1.0).toDouble();
      return LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [Colors.black, Colors.black, Colors.transparent],
        stops: [0, at(height - startFromBottom), at(height - 12)],
      ).createShader(bounds);
    },
    child: child,
  );
}
