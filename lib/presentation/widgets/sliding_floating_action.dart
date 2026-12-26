import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/presentation_motion.dart';

class SlidingFloatingAction extends StatefulWidget {
  const SlidingFloatingAction({
    super.key,
    required this.child,
    required this.isVisible,
    this.isActive = true,
    this.exitOnMount = false,
    this.exitWithRoute = false,
    this.initialVisibility,
    this.onExited,
  });

  static const duration = Duration(milliseconds: 500);

  final Widget child;
  final bool isVisible;
  final bool isActive;
  final bool exitOnMount;
  final bool exitWithRoute;
  final double? initialVisibility;
  final VoidCallback? onExited;

  @override
  State<SlidingFloatingAction> createState() => SlidingFloatingActionState();
}

class SlidingFloatingActionState extends State<SlidingFloatingAction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _presence;
  bool _exitNotificationScheduled = false;

  bool get _show => widget.isVisible && widget.isActive;
  double get visibility => _presence.value;

  @override
  void initState() {
    super.initState();
    _presence =
        AnimationController(
          vsync: this,
          duration: SlidingFloatingAction.duration,
          value: widget.initialVisibility ?? (widget.exitOnMount ? 1 : 0),
        )..addStatusListener((status) {
          if (status == AnimationStatus.dismissed && widget.exitOnMount) {
            _notifyExited();
          }
        });
  }

  void _notifyExited() {
    if (_exitNotificationScheduled) return;
    _exitNotificationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_show) widget.onExited?.call();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPresence();
  }

  @override
  void didUpdateWidget(covariant SlidingFloatingAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive ||
        oldWidget.isVisible != widget.isVisible) {
      _syncPresence();
    }
  }

  void _syncPresence() {
    if (PresentationMotion.reduce(context) ||
        (!widget.isActive && !widget.exitOnMount)) {
      _presence.value = _show ? 1 : 0;
      if (widget.exitOnMount && !_show) _notifyExited();
    } else if (_show) {
      _presence.forward();
    } else {
      if (_presence.value == 0 && widget.exitOnMount) _notifyExited();
      _presence.reverse();
    }
  }

  @override
  void dispose() {
    _presence.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = PresentationMotion.reduce(context);
    final routeAnim = widget.exitWithRoute
        ? ModalRoute.of(context)?.animation
        : null;
    final listenable = routeAnim != null
        ? Listenable.merge([_presence, routeAnim])
        : _presence;

    return IgnorePointer(
      ignoring: !_show,
      child: ExcludeSemantics(
        excluding: !_show,
        child: AnimatedBuilder(
          animation: listenable,
          builder: (context, child) {
            final routePopping =
                !reduced &&
                routeAnim != null &&
                routeAnim.status == AnimationStatus.reverse;
            final t = routePopping
                ? math.min(_presence.value, routeAnim.value)
                : _presence.value;
            return Offstage(
              offstage: !_show && t == 0,
              child: FractionalTranslation(
                translation: Offset(
                  1.5 * (1 - Curves.easeInOutCubic.transform(t)),
                  0,
                ),
                child: child,
              ),
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}
