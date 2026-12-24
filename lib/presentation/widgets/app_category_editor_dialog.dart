import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../domain/engine/app_category.dart';
import '../theme/app_theme.dart';

const appCategoryIcons = <({String id, String label, IconData icon})>[
  (id: 'apps', label: 'General', icon: Icons.apps_rounded),
  (id: 'messaging', label: 'Messaging', icon: Icons.chat_bubble_outline_rounded),
  (id: 'social', label: 'Social', icon: Icons.people_outline_rounded),
  (id: 'productivity', label: 'Work', icon: Icons.work_outline_rounded),
  (id: 'food_shopping', label: 'Shopping', icon: Icons.shopping_bag_outlined),
  (id: 'travel', label: 'Travel', icon: Icons.directions_transit_outlined),
  (id: 'finance', label: 'Finance', icon: Icons.account_balance_wallet_outlined),
  (id: 'entertainment', label: 'Media', icon: Icons.movie_outlined),
  (id: 'games', label: 'Games', icon: Icons.sports_esports_outlined),
  (id: 'system', label: 'System', icon: Icons.settings_outlined),
  (id: 'study', label: 'Study', icon: Icons.school_outlined),
  (id: 'fitness', label: 'Fitness', icon: Icons.fitness_center_outlined),
  (id: 'health', label: 'Health', icon: Icons.favorite_border_rounded),
  (id: 'news', label: 'News', icon: Icons.newspaper_outlined),
  (id: 'music', label: 'Music', icon: Icons.music_note_outlined),
  (id: 'home', label: 'Home', icon: Icons.home_outlined),
  (id: 'calendar', label: 'Events', icon: Icons.calendar_today_outlined),
  (id: 'star', label: 'Favorites', icon: Icons.star_outline_rounded),
  (id: 'folder', label: 'Folder', icon: Icons.folder_outlined),
  (id: 'lock', label: 'Private', icon: Icons.lock_outline_rounded),
];

IconData appCategoryIconForId(String iconId) {
  for (final entry in appCategoryIcons) {
    if (entry.id == iconId) return entry.icon;
  }
  return Icons.apps_rounded;
}

/// Shows a themed dialog to create or edit an app category.
/// Returns the saved [AppCategoryItem] (or updated item on edit), or `null` if cancelled.
Future<AppCategoryItem?> showAppCategoryEditorDialog(
  BuildContext context, {
  required ScheduleRepository repository,
  AppCategoryItem? existing,
}) {
  return showDialog<AppCategoryItem>(
    context: context,
    builder: (ctx) => _AppCategoryEditorDialog(
      repository: repository,
      existing: existing,
    ),
  );
}

class _AppCategoryEditorDialog extends StatefulWidget {
  const _AppCategoryEditorDialog({
    required this.repository,
    this.existing,
  });

  final ScheduleRepository repository;
  final AppCategoryItem? existing;

  @override
  State<_AppCategoryEditorDialog> createState() =>
      _AppCategoryEditorDialogState();
}

class _AppCategoryEditorDialogState extends State<_AppCategoryEditorDialog> {
  late final TextEditingController _nameController;
  late String _selectedIconId;
  String? _errorText;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.existing?.label ?? '',
    );
    _selectedIconId = widget.existing?.iconId ?? 'folder';
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Enter a category name.');
      return;
    }
    if (trimmed.length > 30) {
      setState(() => _errorText = 'Use 30 characters or fewer.');
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      AppCategoryItem result;
      if (_isEditing) {
        final existing = widget.existing!;
        await widget.repository.updateAppCategory(
          id: existing.id,
          name: trimmed,
          iconId: _selectedIconId,
        );
        result = existing.copyWith(label: trimmed, iconId: _selectedIconId);
      } else {
        result = await widget.repository.createAppCategory(
          name: trimmed,
          iconId: _selectedIconId,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } on ArgumentError catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = error.message?.toString() ?? 'Invalid category name.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = 'Could not save category. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? AppTheme.darkSurfaceContainerHigh
        : AppTheme.lightSurfaceContainerLowest;
    final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final onPrimary = isDark ? AppTheme.darkOnPrimary : AppTheme.lightOnPrimary;
    final textMain = isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final border = isDark
        ? AppTheme.darkOutlineVariant
        : AppTheme.lightOutlineVariant;
    final surfaceLow = isDark
        ? AppTheme.darkSurfaceContainer
        : AppTheme.lightSurfaceContainerLow;

    return AlertDialog(
      backgroundColor: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        _isEditing ? 'Edit category' : 'New category',
        style: GoogleFonts.newsreader(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          color: textMain,
        ),
      ),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('category-editor-name-field'),
                controller: _nameController,
                autofocus: !_isEditing,
                maxLength: 30,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                onChanged: (_) {
                  if (_errorText != null) setState(() => _errorText = null);
                },
                decoration: InputDecoration(
                  labelText: 'Category name',
                  hintText: 'e.g. Study, Shopping, News',
                  errorText: _errorText,
                  filled: true,
                  fillColor: surfaceLow,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'ICON',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: textMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in appCategoryIcons)
                    Semantics(
                      label: entry.label,
                      selected: _selectedIconId == entry.id,
                      button: true,
                      child: InkWell(
                        key: ValueKey('category-icon-${entry.id}'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: _saving
                            ? null
                            : () => setState(() => _selectedIconId = entry.id),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: _selectedIconId == entry.id
                                ? primary
                                : surfaceLow,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _selectedIconId == entry.id
                                  ? primary
                                  : border.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Icon(
                            entry.icon,
                            size: 20,
                            color: _selectedIconId == entry.id
                                ? onPrimary
                                : textMuted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('category-editor-save-btn'),
          onPressed: _saving ? null : _submit,
          child: _saving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: onPrimary,
                  ),
                )
              : Text(_isEditing ? 'Save' : 'Create'),
        ),
      ],
    );
  }
}
