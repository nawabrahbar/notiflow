import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/presentation_motion.dart';

/// Adds subtle tactile press-down spring feedback without competing in the
/// gesture arena with child [InkWell], [GestureDetector], or [Scrollable]
/// widgets.
class TactilePress extends StatefulWidget {
  const TactilePress({
    super.key,
    required this.child,
    this.pressedScale = 0.97,
    this.enabled = true,
    this.haptic = false,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;
  final bool haptic;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    if (value && widget.haptic) {
      HapticFeedback.selectionClick().catchError((Object _) {});
    }
    setState(() => _pressed = value);
  }

  @override
  void didUpdateWidget(covariant TactilePress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pressed) {
      _pressed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = PresentationMotion.reduce(context);
    final activeScale = _pressed && widget.enabled && !reduced
        ? widget.pressedScale
        : 1.0;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: activeScale,
        duration: reduced
            ? Duration.zero
            : _pressed
            ? const Duration(milliseconds: 90)
            : const Duration(milliseconds: 220),
        curve: _pressed ? Curves.easeOutQuad : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
