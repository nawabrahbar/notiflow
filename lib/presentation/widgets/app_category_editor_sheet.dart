import 'package:flutter/material.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../domain/engine/app_category.dart';
import '../theme/app_theme.dart';
import 'bottom_sheet_constraints.dart';
import 'sheet_elements.dart';
import 'tactile_press.dart';

const appCategoryIcons = <({String id, String label, IconData icon})>[
  (id: 'apps', label: 'General', icon: Icons.apps_rounded),
  (
    id: 'messaging',
    label: 'Messaging',
    icon: Icons.chat_bubble_outline_rounded,
  ),
  (id: 'social', label: 'Social', icon: Icons.people_outline_rounded),
  (id: 'productivity', label: 'Work', icon: Icons.work_outline_rounded),
  (id: 'food_shopping', label: 'Shopping', icon: Icons.shopping_bag_outlined),
  (id: 'travel', label: 'Travel', icon: Icons.directions_transit_outlined),
  (
    id: 'finance',
    label: 'Finance',
    icon: Icons.account_balance_wallet_outlined,
  ),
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

/// Shows the Settings bottom sheet to create or edit an app category.
/// Returns the saved [AppCategoryItem] (or updated item on edit), or `null` if cancelled.
Future<AppCategoryItem?> showAppCategoryEditorSheet(
  BuildContext context, {
  required ScheduleRepository repository,
  AppCategoryItem? existing,
}) {
  return showModalBottomSheet<AppCategoryItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    constraints: bottomSheetConstraints(context),
    builder: (ctx) =>
        _AppCategoryEditorSheet(repository: repository, existing: existing),
  );
}

class _AppCategoryEditorSheet extends StatefulWidget {
  const _AppCategoryEditorSheet({required this.repository, this.existing});

  final ScheduleRepository repository;
  final AppCategoryItem? existing;

  @override
  State<_AppCategoryEditorSheet> createState() =>
      _AppCategoryEditorSheetState();
}

class _AppCategoryEditorSheetState extends State<_AppCategoryEditorSheet> {
  late final TextEditingController _nameController;
  late String _selectedIconId;
  String? _errorText;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.label ?? '');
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
    } catch (error, stackTrace) {
      debugPrint('Could not save app category: $error\n$stackTrace');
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
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final border = isDark
        ? AppTheme.darkOutlineVariant
        : AppTheme.lightOutlineVariant;
    final surfaceLow = isDark
        ? AppTheme.darkSurfaceContainer
        : AppTheme.lightSurfaceContainerLow;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        key: const ValueKey('category-editor-bottom-sheet'),
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              sheetResultDragHandle(border),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: sheetHeading(
                  context,
                  _isEditing ? 'Edit category' : 'New category',
                  Icons.category_outlined,
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SheetTextField(
                        fieldKey: const ValueKey('category-editor-name-field'),
                        controller: _nameController,
                        label: 'Category name',
                        hint: 'e.g. Study, Shopping, News',
                        error: _errorText,
                        enabled: !_saving,
                        maxLength: 30,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _submit(),
                        onChanged: (_) {
                          if (_errorText != null) {
                            setState(() => _errorText = null);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      sheetSectionHeading(
                        context,
                        'Icon',
                        Icons.grid_view_rounded,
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
                              child: TactilePress(
                                pressedScale: 0.96,
                                enabled: !_saving,
                                child: InkWell(
                                  key: ValueKey('category-icon-${entry.id}'),
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: _saving
                                      ? null
                                      : () => setState(
                                          () => _selectedIconId = entry.id,
                                        ),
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
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      TactilePress(
                        pressedScale: 0.96,
                        enabled: !_saving,
                        child: OutlinedButton(
                          onPressed: _saving
                              ? null
                              : () => Navigator.of(context).pop(),
                          child: const Text('Cancel'),
                        ),
                      ),
                      TactilePress(
                        pressedScale: 0.96,
                        enabled: !_saving,
                        child: OutlinedButton(
                          key: const ValueKey('category-editor-save-btn'),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: AppTheme.lightPrimary,
                            foregroundColor: Colors.white,
                            side: const BorderSide(
                              color: AppTheme.lightPrimary,
                            ),
                          ),
                          onPressed: _saving ? null : _submit,
                          child: _saving
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(_isEditing ? 'Save' : 'Create'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
