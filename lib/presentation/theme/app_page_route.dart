import 'package:flutter/material.dart';

import 'presentation_motion.dart';

/// Shared-axis horizontal slide and fade route that respects
/// [PresentationMotion.reduce].
class AppPageRoute<T> extends PageRouteBuilder<T> {
  AppPageRoute({
    required WidgetBuilder builder,
    super.settings,
    super.maintainState = true,
    super.fullscreenDialog = false,
  }) : super(
         transitionDuration: _motionDuration,
         reverseTransitionDuration: _reverseDuration,
         pageBuilder: (context, animation, secondaryAnimation) =>
             builder(context),
         transitionsBuilder: (context, animation, secondaryAnimation, child) {
           if (PresentationMotion.reduce(context)) {
             return child;
           }
           return FadeTransition(
             opacity: _fadeTween.animate(animation),
             child: SlideTransition(
               position: _slideTween.animate(animation),
               child: child,
             ),
           );
         },
       );

  static const Duration _motionDuration = Duration(milliseconds: 240);
  static const Duration _reverseDuration = Duration(milliseconds: 200);

  static final Animatable<Offset> _slideTween = Tween<Offset>(
    begin: const Offset(0.06, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.easeOutCubic));

  static final Animatable<double> _fadeTween = Tween<double>(
    begin: 0.0,
    end: 1.0,
  ).chain(
    CurveTween(curve: const Interval(0.0, 0.72, curve: Curves.easeOut)),
  );
}
