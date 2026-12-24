import 'package:flutter/material.dart';

import '../theme/presentation_motion.dart';
import 'sliding_floating_action.dart';

class AppsFloatingActions extends StatefulWidget {
  const AppsFloatingActions({
    super.key,
    required this.isHistory,
    required this.isActive,
    required this.applyRulesButton,
    this.addAppButton,
    this.exitOnMount = false,
    this.onExited,
    this.initialModeProgress,
    this.initialVisibility,
  });

  final bool isHistory;
  final bool isActive;
  final Widget applyRulesButton;
  final Widget? addAppButton;
  final bool exitOnMount;
  final VoidCallback? onExited;
  final double? initialModeProgress;
  final double? initialVisibility;

  @override
  State<AppsFloatingActions> createState() => AppsFloatingActionsState();
}

class AppsFloatingActionsState extends State<AppsFloatingActions> {
  static const duration = SlidingFloatingAction.duration;
  static const buttonTravel = 56.0 + 12.0;
  final _slideKey = GlobalKey<SlidingFloatingActionState>();
  double _modeProgress = 0;

  double get modeProgress => _modeProgress;
  double get visibility => _slideKey.currentState?.visibility ?? 0;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = PresentationMotion.reduce(context);
    return SlidingFloatingAction(
      key: _slideKey,
      isVisible: true,
      isActive: widget.isActive,
      exitOnMount: widget.exitOnMount,
      onExited: widget.onExited,
      initialVisibility: widget.initialVisibility,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(reduceMotion),
        tween: Tween(
          begin: reduceMotion
              ? (widget.isHistory ? 1 : 0)
              : widget.initialModeProgress ?? (widget.isHistory ? 1 : 0),
          end: widget.isHistory ? 1 : 0,
        ),
        duration: reduceMotion ? Duration.zero : duration,
        curve: Curves.easeInOutCubic,
        builder: (context, value, _) {
          _modeProgress = value;
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomRight,
            children: [
              Offstage(
                offstage: widget.isHistory && value == 1,
                child: IgnorePointer(
                  ignoring: widget.isHistory,
                  child: ExcludeSemantics(
                    excluding: widget.isHistory,
                    child: FractionalTranslation(
                      translation: Offset(1.5 * value, 0),
                      child: widget.applyRulesButton,
                    ),
                  ),
                ),
              ),
              if (widget.addAppButton != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: buttonTravel),
                  child: Transform.translate(
                    offset: Offset(0, buttonTravel * value),
                    child: widget.addAppButton,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
