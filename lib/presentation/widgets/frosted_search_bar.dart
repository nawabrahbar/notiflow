import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class FrostedSearchBar extends StatelessWidget {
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
  });

  final TextEditingController controller;
  final String hint;
  final Color textColor;
  final Color hintColor;
  final Color backgroundColor;
  final Color borderColor;
  final Key? fieldKey;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          decoration: BoxDecoration(
            color: backgroundColor.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => TextField(
              key: fieldKey,
              controller: controller,
              enabled: enabled,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                color: textColor,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: GoogleFonts.plusJakartaSans(
                  color: hintColor,
                  fontSize: 14,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: hintColor,
                  size: 20,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 32,
                ),
                suffixIcon: value.text.isEmpty
                    ? null
                    : IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          color: hintColor,
                          size: 18,
                        ),
                        onPressed: enabled ? controller.clear : null,
                      ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
