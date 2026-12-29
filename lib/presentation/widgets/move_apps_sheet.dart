import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../data/services/installed_apps_cache.dart';
import '../../domain/models/import_report.dart';
import '../../platform/notification_platform_interface.dart';
import '../theme/app_theme.dart';
import 'app_category_editor_sheet.dart';
import 'bottom_sheet_constraints.dart';
import 'frosted_search_bar.dart';
import 'import_app_row.dart';
import 'sheet_elements.dart';
import 'tactile_press.dart';

Future<bool?> showMoveAppsSheet(
  BuildContext context, {
  required ScheduleRepository repository,
  required String category,
  required List<DiscoveredAppInfo> apps,
}) {
  // Manual assignments are shared between the primary and Dual copies.
  final uniqueApps = <String, DiscoveredAppInfo>{};
  for (final app in apps) {
    uniqueApps.putIfAbsent(app.packageName, () => app);
  }
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).brightness == Brightness.dark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow,
    constraints: bottomSheetConstraints(context, maxWidth: 640),
    builder: (_) => _MoveAppsSheet(
      repository: repository,
      category: category,
      apps: uniqueApps.values.toList(),
    ),
  );
}

class _MoveAppsSheet extends StatefulWidget {
  const _MoveAppsSheet({
    required this.repository,
    required this.category,
    required this.apps,
  });

  final ScheduleRepository repository;
  final String category;
  final List<DiscoveredAppInfo> apps;

  @override
  State<_MoveAppsSheet> createState() => _MoveAppsSheetState();
}

class _MoveAppsSheetState extends State<_MoveAppsSheet> {
  final _selected = <String>{};
  final _search = TextEditingController();
  final _cache = InstalledAppsCache.instance;
  final _pendingIcons = <String>{};
  bool _iconRequestScheduled = false;
  bool _saving = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(_searchChanged);
  }

  @override
  void dispose() {
    _search.removeListener(_searchChanged);
    _search.dispose();
    super.dispose();
  }

  void _searchChanged() => setState(() {});

  void _requestIcon(DiscoveredAppInfo app) {
    if (app.iconBytes != null || _cache.iconFor(app.packageName) != null) {
      return;
    }
    _pendingIcons.add(app.packageName);
    if (_iconRequestScheduled) return;
    _iconRequestScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _iconRequestScheduled = false;
      if (!mounted) return;
      final packages = _pendingIcons.toList();
      _pendingIcons.clear();
      _cache.loadIcons(packages);
    });
  }

  void _handleSaveFailure(Object error) {
    debugPrint('Could not move apps: $error');
    if (mounted) {
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final query = _search.text.trim().toLowerCase();
    final available =
        widget.apps
            .where(
              (app) => widget.repository.categoryForApp(app) != widget.category,
            )
            .where((app) => app.displayName.toLowerCase().contains(query))
            .toList()
          ..sort(
            (a, b) => a.displayName.toLowerCase().compareTo(
              b.displayName.toLowerCase(),
            ),
          );

    return PopScope(
      canPop: !_saving,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.76,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            8,
            24,
            MediaQuery.viewInsetsOf(context).bottom + 24,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        sheetHeading(
                          context,
                          'Move apps to ${widget.repository.appCategoryName(widget.category)}',
                          appCategoryIconForId(
                            widget.repository.appCategoryIconId(widget.category),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          "Choose apps to move. They'll still appear in All apps.",
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                    SizedBox(
                      height: math.max(160, constraints.maxHeight - 230),
                      child: Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: sheetPanelDecoration(
                          context,
                          backgroundColor: colors.surfaceContainer,
                          borderColor: colors.outlineVariant,
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: available.isEmpty
                              ? Center(
                                  child: Text(
                                    query.isEmpty
                                        ? 'No apps available to move.'
                                        : 'No matching apps.',
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                )
                              : ListView.builder(
                                  key: const ValueKey('move-apps-list'),
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    4,
                                    14,
                                    4,
                                  ),
                                  itemCount: available.length,
                                  itemBuilder: (context, index) {
                                    final app = available[index];
                                    _requestIcon(app);
                                    final display = app.displayName.trim();
                                    final name =
                                        display.isEmpty ||
                                            display == app.packageName
                                        ? 'App name unavailable'
                                        : display;
                                    return CheckboxListTile(
                                      key: ValueKey(
                                        'move-app-${app.packageName}',
                                      ),
                                      contentPadding: EdgeInsets.zero,
                                      dense: true,
                                      secondary: ImportAppIcon(
                                        app: ImportAppInfo(
                                          packageName: app.packageName,
                                          displayName: name,
                                        ),
                                        iconBytes: app.iconBytes,
                                      ),
                                      title: Text(
                                        name,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: importAppNameFontSize,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      subtitle: Text(
                                        widget.repository.appCategoryName(
                                          widget.repository.categoryForApp(app),
                                        ),
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11.5,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                      value: _selected.contains(
                                        app.packageName,
                                      ),
                                      onChanged: _saving
                                          ? null
                                          : (checked) => setState(() {
                                              if (checked == true) {
                                                _selected.add(app.packageName);
                                              } else {
                                                _selected.remove(
                                                  app.packageName,
                                                );
                                              }
                                            }),
                                    );
                                  },
                                ),
                        ),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 12),
                        FrostedSearchBar(
                          fieldKey: const ValueKey('move-apps-search'),
                          controller: _search,
                          enabled: !_saving,
                          hint: 'Search apps',
                          textColor: colors.onSurface,
                          hintColor: colors.onSurfaceVariant,
                          backgroundColor: colors.surfaceContainer,
                          borderColor: colors.outlineVariant,
                        ),
                        if (_failed) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Could not move apps. Please try again.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        _buildActions(context, constraints.maxWidth),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActions(BuildContext context, double availableWidth) {
    final theme = Theme.of(context);
    final moveLabel = _selected.isEmpty
        ? 'Move In'
        : 'Move In (${_selected.length})';
    final textStyle = theme.textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w700,
    );
    final cancel = TactilePress(
      pressedScale: 0.96,
      enabled: !_saving,
      child: OutlinedButton(
        key: const ValueKey('move-apps-cancel'),
        onPressed: _saving ? null : () => Navigator.pop(context),
        style: sheetSecondaryStyle(context, minimumSize: const Size(0, 48)),
        child: const Text('Cancel'),
      ),
    );
    final confirm = TactilePress(
      pressedScale: 0.96,
      enabled: !_saving && _selected.isNotEmpty,
      child: FilledButton(
        key: const ValueKey('move-apps-confirm'),
        onPressed: _saving || _selected.isEmpty
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _failed = false;
                });
                try {
                  await widget.repository.moveAppsToCategory(
                    _selected,
                    widget.category,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } on StateError catch (error) {
                  _handleSaveFailure(error);
                } on Exception catch (error) {
                  _handleSaveFailure(error);
                }
              },
        style: sheetPrimaryStyle(context, minimumSize: const Size(0, 48)),
        child: Text(_saving ? 'Moving...' : moveLabel),
      ),
    );
    final painter = TextPainter(
      text: TextSpan(text: '$moveLabel\nMoving...', style: textStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final minButtonWidth = painter.width + 40;
    painter.dispose();
    if (availableWidth < minButtonWidth * 2 + 8) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [cancel, const SizedBox(height: 8), confirm],
      );
    }
    return Row(
      children: [
        Expanded(child: cancel),
        const SizedBox(width: 8),
        Expanded(child: confirm),
      ],
    );
  }
}
