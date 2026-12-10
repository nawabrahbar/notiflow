import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

const importAppNameFontSize = 13.5;

class CompactAppIdentity extends StatelessWidget {
  const CompactAppIdentity({
    super.key,
    required this.icon,
    required this.name,
    this.subtitle,
    this.nameColor,
    this.subtitleColor,
    this.nameWeight = FontWeight.w600,
    this.maxNameLines,
  });

  final Widget icon;
  final String name;
  final String? subtitle;
  final Color? nameColor;
  final Color? subtitleColor;
  final FontWeight nameWeight;
  final int? maxNameLines;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      icon,
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              maxLines: maxNameLines,
              overflow: maxNameLines == null ? null : TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: importAppNameFontSize,
                fontWeight: nameWeight,
                color: nameColor,
              ),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  color:
                      subtitleColor ??
                      Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    ],
  );
}
