import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/services/installed_apps_cache.dart';
import '../../domain/models/import_report.dart';
import '../theme/app_theme.dart';

const importAppNameFontSize = 13.5;

class ImportDetailRow extends StatelessWidget {
  const ImportDetailRow({
    super.key,
    required this.icon,
    required this.label,
    this.wrap = false,
  });

  final IconData icon;
  final String label;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: isDark
                ? AppTheme.darkOnSurfaceVariant
                : AppTheme.lightOnSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: wrap ? null : 1,
              overflow: wrap ? TextOverflow.clip : TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? AppTheme.darkOnSurface
                    : AppTheme.lightOnSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ImportAppIcon extends StatelessWidget {
  const ImportAppIcon({
    super.key,
    required this.app,
    this.iconBytes,
    this.useCache = true,
  });

  final ImportAppInfo app;
  final Uint8List? iconBytes;
  final bool useCache;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final name = app.displayName.trim();
    return ListenableBuilder(
      listenable: InstalledAppsCache.instance,
      builder: (context, _) {
        final icon =
            iconBytes ??
            (useCache
                ? InstalledAppsCache.instance.iconFor(app.packageName)
                : null);
        return ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: SizedBox(
            width: 32,
            height: 32,
            child: icon != null
                ? Image.memory(icon, fit: BoxFit.cover, gaplessPlayback: true)
                : Container(
                    color: isDark
                        ? AppTheme.darkSurfaceContainerHigh
                        : AppTheme.lightSurfaceContainerHigh,
                    alignment: Alignment.center,
                    child: Text(
                      name.isEmpty || name == 'App name unavailable'
                          ? '?'
                          : name[0].toUpperCase(),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? AppTheme.darkOnSurfaceVariant
                            : AppTheme.lightOnSurfaceVariant,
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class ImportAppNameRow extends StatelessWidget {
  const ImportAppNameRow({super.key, required this.app, this.subtitle});

  final ImportAppInfo app;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ImportAppIcon(app: app),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                app.displayName,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: importAppNameFontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
