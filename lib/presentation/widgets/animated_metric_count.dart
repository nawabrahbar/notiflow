import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/presentation_motion.dart';

class AnimatedMetricCount extends StatefulWidget {
  const AnimatedMetricCount({
    super.key,
    required this.count,
    required this.style,
    this.active = true,
  });

  final int? count;
  final TextStyle style;
  final bool active;

  @override
  State<AnimatedMetricCount> createState() => _AnimatedMetricCountState();
}

class _AnimatedMetricCountState extends State<AnimatedMetricCount>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  int _from = 0;
  bool? _reduceMotion;

  double get _curved => Curves.easeOutCubic.transform(_animation.value);

  int get _displayed => IntTween(
    begin: _from,
    end: widget.count ?? _from,
  ).lerp(_curved);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = PresentationMotion.reduce(context);
    if (_reduceMotion == null) {
      _reduceMotion = reduced;
      if (widget.count != null && widget.active && !reduced) {
        _animation.forward(from: 0);
      } else {
        _animation.value = 1;
      }
    } else if (_reduceMotion != reduced) {
      _reduceMotion = reduced;
      if (reduced) _animation.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedMetricCount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.count != oldWidget.count) {
      _from = oldWidget.count == null
          ? 0
          : IntTween(
              begin: _from,
              end: oldWidget.count!,
            ).lerp(_curved);
      if (widget.count == null || !widget.active || _reduceMotion != false) {
        _animation.value = 1;
      } else {
        _animation.forward(from: 0);
      }
    } else if (!widget.active && oldWidget.active) {
      _animation.value = 1;
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.count;
    if (value == null) return Text('–', style: widget.style);
    final reduced = PresentationMotion.reduce(context);
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) {
        final t = _animation.value;
        final text = Text(
          '$_displayed',
          semanticsLabel: '$value',
          style: widget.style,
        );
        if (reduced || t <= 0 || t >= 1 || _from == value) {
          return text;
        }
        final direction = value > _from ? 1.0 : -1.0;
        final continuous = _from + (value - _from) * _curved;
        final stepFrac = (continuous - continuous.floorToDouble());
        // Smooth odometer roll synced to each integer tick, decaying to 0 at rest.
        final envelope = math.sin(math.pi * t);
        final rollOffset =
            direction * (0.5 - stepFrac) * 5.0 * envelope;
        final scale = 1.0 + 0.04 * envelope;
        return ClipRect(
          child: Transform.translate(
            offset: Offset(0, rollOffset),
            child: Transform.scale(scale: scale, child: text),
          ),
        );
      },
    );
  }
}
