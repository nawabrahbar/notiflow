import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../domain/engine/app_category.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import 'app_category_editor_dialog.dart';
import 'bottom_sheet_constraints.dart';

IconData appCategoryIcon(
  String id, {
  Iterable<AppCategoryItem>? categories,
}) {
  if (id == allAppsCategoryItem.id) return Icons.apps_rounded;
  if (categories != null) {
    for (final category in categories) {
      if (category.id == id) {
        return appCategoryIconForId(category.iconId);
      }
    }
  }
  return appCategoryIconForId(id);
}

class AppCategoryChips extends StatelessWidget {
  const AppCategoryChips({
    super.key,
    required this.selected,
    required this.onSelected,
    this.categories,
    this.counts,
    this.onCreateCategory,
    this.onManageCategories,
  });

  final String selected;
  final ValueChanged<String> onSelected;
  final List<AppCategoryItem>? categories;
  final Map<String, int>? counts;
  final Future<AppCategoryItem?> Function()? onCreateCategory;
  final VoidCallback? onManageCategories;

  static const int _maxInlineWhenOverflowing = 3;

  @override
  Widget build(BuildContext context) {
    final items =
        categories ?? [allAppsCategoryItem, ...defaultAssignableAppCategories];

    final allItem = items.firstWhere(
      (c) => c.id == allAppsCategoryItem.id,
      orElse: () => allAppsCategoryItem,
    );
    final rest = items.where((c) => c.id != allAppsCategoryItem.id).toList();

    final List<AppCategoryItem> inlineItems;
    final List<AppCategoryItem> moreItems;

    if (items.length <= 4) {
      inlineItems = [allItem, ...rest];
      moreItems = const [];
    } else {
      final topAssignables = rest.take(_maxInlineWhenOverflowing - 1).toList();
      final selectedInMore = rest
          .skip(_maxInlineWhenOverflowing - 1)
          .where((c) => c.id == selected)
          .firstOrNull;
      if (selectedInMore != null && topAssignables.isNotEmpty) {
        // Surface the currently selected category on the top row so it stays visible.
        inlineItems = [
          allItem,
          selectedInMore,
          ...topAssignables.take(topAssignables.length - 1),
        ];
        final inlineIds = {for (final c in inlineItems) c.id};
        moreItems = rest.where((c) => !inlineIds.contains(c.id)).toList();
      } else {
        inlineItems = [allItem, ...topAssignables];
        moreItems = rest.skip(_maxInlineWhenOverflowing - 1).toList();
      }
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (var i = 0; i < inlineItems.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            _CategoryPill(
              key: ValueKey('app-category-${inlineItems[i].id}'),
              icon: appCategoryIconForId(inlineItems[i].iconId),
              label: inlineItems[i].label,
              selected: selected == inlineItems[i].id,
              onTap: () => onSelected(inlineItems[i].id),
            ),
          ],
          if (moreItems.isNotEmpty) ...[
            if (inlineItems.isNotEmpty) const SizedBox(width: 8),
            _CategoryPill(
              key: const ValueKey('app-category-more'),
              icon: Icons.grid_view_rounded,
              trailingIcon: Icons.keyboard_arrow_down_rounded,
              label: 'More (${moreItems.length})',
              selected: false,
              onTap: () => showAllCategoriesSheet(
                context,
                categories: moreItems,
                allCategories: items,
                selected: selected,
                counts: counts,
                onSelected: onSelected,
                onCreateCategory: onCreateCategory,
                onManageCategories: onManageCategories,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    super.key,
    required this.icon,
    this.trailingIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData? trailingIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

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

    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: AnimatedContainer(
            duration: PresentationMotion.reduce(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? primary : surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: selected ? primary : border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: selected ? onPrimary : muted),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? onPrimary : muted,
                  ),
                ),
                if (trailingIcon != null) ...[
                  const SizedBox(width: 2),
                  Icon(
                    trailingIcon,
                    size: 16,
                    color: selected ? onPrimary : muted,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showAllCategoriesSheet(
  BuildContext context, {
  required List<AppCategoryItem> categories,
  required List<AppCategoryItem> allCategories,
  required String selected,
  Map<String, int>? counts,
  required ValueChanged<String> onSelected,
  Future<AppCategoryItem?> Function()? onCreateCategory,
  VoidCallback? onManageCategories,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    constraints: bottomSheetConstraints(context),
    builder: (sheetContext) {
      final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
      final bg = isDark
          ? AppTheme.darkSurfaceContainerLow
          : AppTheme.lightSurfaceContainerLowest;
      final textMain = isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
      final textMuted = isDark
          ? AppTheme.darkOnSurfaceVariant
          : AppTheme.lightOnSurfaceVariant;
      final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
      final secBg = isDark
          ? AppTheme.darkSecondaryContainer
          : AppTheme.lightSecondaryContainer;
      final secFg = isDark
          ? AppTheme.darkOnSecondaryContainer
          : AppTheme.lightOnSecondaryContainer;
      final border = isDark
          ? AppTheme.darkOutlineVariant
          : AppTheme.lightOutlineVariant;
      final cardBg = isDark
          ? AppTheme.darkSurfaceContainer
          : AppTheme.lightSurfaceContainerLowest;

      final pairs = <List<AppCategoryItem>>[];
      for (var i = 0; i < categories.length; i += 2) {
        pairs.add(
          categories.sublist(
            i,
            i + 2 > categories.length ? categories.length : i + 2,
          ),
        );
      }

      return Container(
        key: const ValueKey('all-categories-bottom-sheet'),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: border.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'All Categories',
                        style: GoogleFonts.newsreader(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: textMain,
                        ),
                      ),
                    ),
                    if (onCreateCategory != null)
                      Material(
                        color: secBg,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          key: const ValueKey('categories-sheet-new-btn'),
                          borderRadius: BorderRadius.circular(20),
                          onTap: () async {
                            final created = await onCreateCategory();
                            if (created != null && sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                              onSelected(created.id);
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.add_rounded, size: 16, color: secFg),
                                const SizedBox(width: 4),
                                Text(
                                  'New',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: secFg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (onManageCategories != null) ...[
                      const SizedBox(width: 4),
                      TextButton(
                        key: const ValueKey('categories-sheet-manage-btn'),
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          onManageCategories();
                        },
                        child: Text(
                          'Manage',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  child: Column(
                    children: [
                      for (var r = 0; r < pairs.length; r++) ...[
                        if (r > 0) const SizedBox(height: 10),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var c = 0; c < 2; c++) ...[
                                if (c > 0) const SizedBox(width: 10),
                                if (c < pairs[r].length)
                                  Expanded(
                                    child: _SheetCategoryCard(
                                      category: pairs[r][c],
                                      count: counts?[pairs[r][c].id],
                                      selected: selected == pairs[r][c].id,
                                      cardBg: cardBg,
                                      primary: primary,
                                      border: border,
                                      textMain: textMain,
                                      textMuted: textMuted,
                                      onTap: () {
                                        Navigator.of(sheetContext).pop();
                                        onSelected(pairs[r][c].id);
                                      },
                                    ),
                                  )
                                else
                                  const Expanded(child: SizedBox.shrink()),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _SheetCategoryCard extends StatelessWidget {
  const _SheetCategoryCard({
    required this.category,
    required this.count,
    required this.selected,
    required this.cardBg,
    required this.primary,
    required this.border,
    required this.textMain,
    required this.textMuted,
    required this.onTap,
  });

  final AppCategoryItem category;
  final int? count;
  final bool selected;
  final Color cardBg;
  final Color primary;
  final Color border;
  final Color textMain;
  final Color textMuted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? primary.withValues(alpha: 0.12) : cardBg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: ValueKey('sheet-app-category-${category.id}'),
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? primary : border.withValues(alpha: 0.45),
                width: selected ? 1.5 : 1.0,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  appCategoryIconForId(category.iconId),
                  size: 20,
                  color: primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        category.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: textMain,
                        ),
                      ),
                      if (count != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          '$count ${count == 1 ? 'app' : 'apps'}',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
