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

  int get _displayed => IntTween(
    begin: _from,
    end: widget.count ?? _from,
  ).lerp(Curves.easeOut.transform(_animation.value));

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
            ).lerp(Curves.easeOut.transform(_animation.value));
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
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) =>
          Text('$_displayed', semanticsLabel: '$value', style: widget.style),
    );
  }
}
