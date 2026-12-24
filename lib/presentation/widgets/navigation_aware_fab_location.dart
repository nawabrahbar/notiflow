import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Keeps screen-owned floating actions above an enclosing navigation overlay.
class NavigationAwareFabLocation extends FloatingActionButtonLocation {
  const NavigationAwareFabLocation(this.bottomInset);

  final double bottomInset;

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final standard = FloatingActionButtonLocation.endFloat.getOffset(
      scaffoldGeometry,
    );
    final aboveNavigation =
        scaffoldGeometry.scaffoldSize.height -
        bottomInset -
        scaffoldGeometry.floatingActionButtonSize.height -
        kFloatingActionButtonMargin;
    return Offset(standard.dx, math.min(standard.dy, aboveNavigation));
  }
}
