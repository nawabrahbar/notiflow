import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../domain/engine/app_category.dart';
import '../theme/app_theme.dart';

IconData appCategoryIcon(String id) => switch (id) {
  'all' => Icons.apps_rounded,
  'messaging' => Icons.chat_bubble_outline_rounded,
  'social' => Icons.people_outline_rounded,
  'productivity' => Icons.work_outline_rounded,
  'food_shopping' => Icons.shopping_bag_outlined,
  'travel' => Icons.directions_transit_outlined,
  'finance' => Icons.account_balance_wallet_outlined,
  'entertainment' => Icons.movie_outlined,
  'games' => Icons.sports_esports_outlined,
  'system' => Icons.settings_outlined,
  _ => Icons.apps_rounded,
};

class AppCategoryChips extends StatelessWidget {
  const AppCategoryChips({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final primary = dark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final onPrimary = dark ? AppTheme.darkOnPrimary : AppTheme.lightOnPrimary;
    final surface = dark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow;
    final muted = dark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final border = dark
        ? AppTheme.darkOutlineVariant.withValues(alpha: 0.3)
        : AppTheme.lightOutlineVariant.withValues(alpha: 0.35);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final category in appCategories) ...[
            Semantics(
              selected: selected == category.id,
              button: true,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: ValueKey('app-category-${category.id}'),
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => onSelected(category.id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected == category.id ? primary : surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: selected == category.id ? primary : border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          appCategoryIcon(category.id),
                          size: 16,
                          color: selected == category.id ? onPrimary : muted,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          category.label.toUpperCase(),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: selected == category.id
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: selected == category.id ? onPrimary : muted,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}
