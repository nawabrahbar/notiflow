import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/presentation_motion.dart';

class FrostedSearchBar extends StatefulWidget {
  const FrostedSearchBar({
    super.key,
    required this.controller,
    required this.hint,
    required this.textColor,
    required this.hintColor,
    required this.backgroundColor,
    required this.borderColor,
    this.fieldKey,
    this.enabled = true,
    this.focusNode,
    this.onTapOutside,
    this.compact = false,
  });

  final TextEditingController controller;
  final String hint;
  final Color textColor;
  final Color hintColor;
  final Color backgroundColor;
  final Color borderColor;
  final Key? fieldKey;
  final bool enabled;
  final FocusNode? focusNode;
  final TapRegionCallback? onTapOutside;
  final bool compact;

  @override
  State<FrostedSearchBar> createState() => _FrostedSearchBarState();
}

class _FrostedSearchBarState extends State<FrostedSearchBar> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final reduced = PresentationMotion.reduce(context);
    final activeBorderColor = _focused
        ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.55)
        : widget.borderColor;

    final field = Focus(
      onFocusChange: (focused) {
        if (_focused != focused) {
          setState(() => _focused = focused);
        }
      },
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.controller,
        builder: (context, value, _) {
          final clearButton = AnimatedSwitcher(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 160),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.8, end: 1.0).animate(animation),
                child: child,
              ),
            ),
            child: value.text.isEmpty
                ? const SizedBox.shrink(key: ValueKey('clear-empty'))
                : IconButton(
                    key: const ValueKey('clear-visible'),
                    tooltip: 'Clear search',
                    icon: Icon(
                      Icons.close_rounded,
                      color: widget.hintColor,
                      size: 18,
                    ),
                    onPressed: widget.enabled ? widget.controller.clear : null,
                  ),
          );
          final input = TextField(
            key: widget.fieldKey,
            controller: widget.controller,
            textAlignVertical: widget.compact ? TextAlignVertical.center : null,
            focusNode: widget.focusNode,
            onTapOutside: widget.onTapOutside,
            enabled: widget.enabled,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              color: widget.textColor,
            ),
            decoration: InputDecoration(
              isCollapsed: widget.compact,
              hintText: widget.hint,
              hintStyle: GoogleFonts.plusJakartaSans(
                color: widget.hintColor,
                fontSize: 14,
              ),
              prefixIcon: widget.compact
                  ? null
                  : Icon(
                      Icons.search_rounded,
                      color: widget.hintColor,
                      size: 20,
                    ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 32,
                minHeight: 32,
              ),
              suffixIconConstraints: const BoxConstraints(
                minWidth: 0,
                minHeight: 0,
              ),
              suffixIcon: widget.compact ? null : clearButton,
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(
                vertical: widget.compact ? 0 : 14,
              ),
            ),
          );
          if (!widget.compact) return input;
          return Row(
            children: [
              SizedBox(
                width: 32,
                child: Align(
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.search_rounded,
                    color: widget.hintColor,
                    size: 20,
                  ),
                ),
              ),
              Expanded(child: Center(child: input)),
              clearButton,
            ],
          );
        },
      ),
    );
    final decoration = BoxDecoration(
      color: widget.backgroundColor.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: activeBorderColor),
    );
    if (widget.compact) {
      return SizedBox(
        height: 48,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              top: 4,
              bottom: 4,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                  child: AnimatedContainer(
                    key: const ValueKey('frosted-search-compact-surface'),
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    decoration: decoration,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: field,
            ),
          ],
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: decoration,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: field,
        ),
      ),
    );
  }
}
