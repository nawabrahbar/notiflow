import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import 'frosted_search_bar.dart';

class ActivitySearchController extends ChangeNotifier {
  final TextEditingController text = TextEditingController();
  final FocusNode focus = FocusNode();
  bool _expanded = false;

  ActivitySearchController() {
    text.addListener(_onTextChanged);
    focus.addListener(_onFocusChanged);
  }

  bool get expanded => _expanded;

  void open() {
    if (_expanded) return;
    _expanded = true;
    notifyListeners();
  }

  void _onTextChanged() {
    notifyListeners();
    _closeIfEmpty();
  }

  void _onFocusChanged() => _closeIfEmpty();

  void _closeIfEmpty() {
    if (_expanded && !focus.hasFocus && text.text.isEmpty) {
      _expanded = false;
      notifyListeners();
    }
  }

  void reset() {
    text.clear();
    focus.unfocus();
    _closeIfEmpty();
  }

  @override
  void dispose() {
    text.removeListener(_onTextChanged);
    focus.removeListener(_onFocusChanged);
    text.dispose();
    focus.dispose();
    super.dispose();
  }
}

class ActivitySearchHeader extends StatefulWidget {
  const ActivitySearchHeader({
    super.key,
    required this.controller,
    required this.filterButton,
  });

  final ActivitySearchController controller;
  final Widget filterButton;

  @override
  State<ActivitySearchHeader> createState() => _ActivitySearchHeaderState();
}

class _ActivitySearchHeaderState extends State<ActivitySearchHeader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
      value: widget.controller.expanded ? 1 : 0,
    );
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = PresentationMotion.reduce(context);
    _sync();
  }

  @override
  void didUpdateWidget(ActivitySearchHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _sync();
    }
  }

  void _sync() {
    final target = widget.controller.expanded ? 1.0 : 0.0;
    if (_reduced) {
      _animation.value = target;
    } else if (target == 1 &&
        (_animation.value < 1 ||
            _animation.status == AnimationStatus.reverse) &&
        _animation.status != AnimationStatus.forward) {
      _animation.forward();
    } else if (target == 0 &&
        (_animation.value > 0 ||
            _animation.status == AnimationStatus.forward) &&
        _animation.status != AnimationStatus.reverse) {
      _animation.reverse();
    }
  }

  void _onControllerChanged() {
    _sync();
    if (mounted) setState(() {});
  }

  void _open() {
    widget.controller.open();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.controller.expanded) {
        widget.controller.focus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final text = dark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final muted = dark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final background = dark
        ? AppTheme.darkSurfaceContainer
        : AppTheme.lightSurfaceContainer;
    final border = dark
        ? AppTheme.darkOutlineVariant
        : AppTheme.lightOutlineVariant;
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => AnimatedBuilder(
              animation: _animation,
              builder: (context, _) {
                final t = Curves.easeInOutCubic.transform(_animation.value);
                final fieldOpacity = ((t - 0.7) / 0.3).clamp(0.0, 1.0);
                final left = lerpDouble(constraints.maxWidth - 48, 10, t)!;
                return SizedBox(
                  height: 60,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      if (t < 1)
                        ExcludeSemantics(
                          excluding: widget.controller.expanded,
                          child: Opacity(
                            key: const ValueKey(
                              'activity-search-title-opacity',
                            ),
                            opacity: (1 - t * 2).clamp(0.0, 1.0),
                            child: Padding(
                              padding: const EdgeInsets.only(right: 48),
                              child: Text(
                                'Activity Log',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.headerTitleStyle(context, text),
                              ),
                            ),
                          ),
                        ),
                      if (t > 0 && t < 1)
                        Positioned(
                          left: lerpDouble(constraints.maxWidth - 44, 0, t)!,
                          right: lerpDouble(4, 0, t)!,
                          top: 10,
                          height: 40,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: 1 - fieldOpacity,
                              child: DecoratedBox(
                                key: const ValueKey('activity-search-capsule'),
                                decoration: BoxDecoration(
                                  color: background.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: Theme.of(context).colorScheme.primary
                                        .withValues(alpha: 0.55),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (widget.controller.expanded || t > 0)
                        Positioned.fill(
                          child: Center(
                            child: ExcludeSemantics(
                              excluding: fieldOpacity < 1,
                              child: IgnorePointer(
                                ignoring: fieldOpacity < 1,
                                child: Opacity(
                                  key: const ValueKey(
                                    'activity-search-field-opacity',
                                  ),
                                  opacity: fieldOpacity,
                                  child: FrostedSearchBar(
                                    compact: true,
                                    controller: widget.controller.text,
                                    focusNode: widget.controller.focus,
                                    fieldKey: const ValueKey(
                                      'activity-search-field',
                                    ),
                                    hint: 'Search Activity',
                                    textColor: text,
                                    hintColor: muted,
                                    backgroundColor: background,
                                    borderColor: border,
                                    onTapOutside: (_) =>
                                        widget.controller.focus.unfocus(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (fieldOpacity < 1)
                        Positioned(
                          left: left,
                          width: 48,
                          height: 48,
                          child: Opacity(
                            opacity: 1 - fieldOpacity,
                            child: IgnorePointer(
                              ignoring: widget.controller.expanded,
                              child: IconButton(
                                key: const ValueKey('activity-open-search'),
                                tooltip: 'Search activity',
                                onPressed: _open,
                                icon: const Icon(Icons.search_rounded),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        widget.filterButton,
      ],
    );
  }
}
