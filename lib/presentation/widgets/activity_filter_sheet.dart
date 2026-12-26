// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../domain/models/activity_filters.dart';
import '../theme/app_theme.dart';
import 'app_icon_fallback.dart';
import 'bottom_sheet_constraints.dart';
import 'frosted_search_bar.dart';
import 'sheet_elements.dart';
import 'tactile_press.dart';

Future<ActivityFilters?> showActivityFilterSheet(
  BuildContext context, {
  required ActivityFilters initial,
  required List<ActivityFilterApp> apps,
  required bool isDigest,
  ValueChanged<ActivityFilters>? onApplied,
}) async {
  ModalRoute<ActivityFilters>? route;
  final result = await showModalBottomSheet<ActivityFilters>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: bottomSheetConstraints(context),
    backgroundColor: Theme.of(context).brightness == Brightness.dark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow,
    builder: (context) {
      route = ModalRoute.of<ActivityFilters>(context);
      return _ActivityFilterSheet(
        initial: initial,
        apps: apps,
        isDigest: isDigest,
      );
    },
  );
  if (result != null) onApplied?.call(result);
  await route?.completed;
  return result;
}

class _ActivityFilterSheet extends StatefulWidget {
  const _ActivityFilterSheet({
    required this.initial,
    required this.apps,
    required this.isDigest,
  });

  final ActivityFilters initial;
  final List<ActivityFilterApp> apps;
  final bool isDigest;

  @override
  State<_ActivityFilterSheet> createState() => _ActivityFilterSheetState();
}

class _ActivityFilterSheetState extends State<_ActivityFilterSheet> {
  late ActivityFilters _draft;
  final _applyKey = GlobalKey();
  final _clearKey = GlobalKey();
  final _appSearch = TextEditingController();
  Size _applySize = Size.zero;
  double? _actionHeight;
  bool _appsExpanded = true;
  int _visibleAppCount = 10;
  String _lastAppQuery = '';

  @override
  void initState() {
    super.initState();
    _draft = widget.initial.copyWith();
    _appSearch.addListener(_onAppSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateActionSizes());
  }

  @override
  void dispose() {
    _appSearch.removeListener(_onAppSearchChanged);
    _appSearch.dispose();
    super.dispose();
  }

  void _onAppSearchChanged() {
    final query = _appSearch.text.trim().toLowerCase();
    if (query == _lastAppQuery) return;
    _lastAppQuery = query;
    setState(() => _visibleAppCount = 10);
  }

  Widget _appTile(BuildContext context, ActivityFilterApp app) {
    final textTheme = Theme.of(context).textTheme;
    return sheetAppSelectionTile(
      context,
      icon: sheetAppIcon(
        context,
        key: ValueKey(
          'filter-app-icon-${app.key.packageName}-${app.key.userId}',
        ),
        image: app.icon,
        fallbackIcon: appIconFallback(
          app.displayName,
          context: AppIconContext.activity,
        ),
      ),
      name: app.displayName.trim().isEmpty
          ? 'App name unavailable'
          : app.displayName,
      subtitle: app.key.userId == 0
          ? null
          : Text(
              app.profileName?.trim().isNotEmpty == true
                  ? app.profileName!
                  : 'Profile ${app.key.userId}',
              style: textTheme.bodySmall,
            ),
      selected: _draft.apps.contains(app.key),
      onChanged: (selected) => setState(() {
        final updated = {..._draft.apps};
        if (selected == true) {
          updated.add(app.key);
        } else {
          updated.remove(app.key);
        }
        _draft = _draft.copyWith(apps: updated);
      }),
    );
  }

  void _updateActionSizes() {
    if (!mounted) return;
    final size = _applyKey.currentContext?.size;
    final height = _clearKey.currentContext?.size?.height;
    if ((size != null && size != _applySize) ||
        (height != null && height != _actionHeight)) {
      setState(() {
        if (size != null) _applySize = size;
        if (height != null) _actionHeight = height;
      });
    }
  }

  Future<void> _selectCustomRange() async {
    final now = DateTime.now();
    final previous = _draft.customRange;
    final firstYear = previous != null && previous.start.year < 1900
        ? previous.start.year
        : 1900;
    final lastYear = previous != null && previous.end.year > now.year + 100
        ? previous.end.year
        : now.year + 100;
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(firstYear),
      lastDate: DateTime(lastYear, 12, 31),
      initialDateRange: previous,
    );
    if (!mounted || selected == null) return;
    setState(() {
      _draft = _draft.copyWith(
        datePreset: ActivityDatePreset.custom,
        customRange: selected,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final available = <ActivityAppKey, ActivityFilterApp>{
      for (final app in widget.apps) app.key: app,
    };
    for (final key in widget.initial.apps) {
      available.putIfAbsent(
        key,
        () => ActivityFilterApp(key: key, displayName: 'App name unavailable'),
      );
    }
    final apps = available.values.toList()
      ..sort((a, b) {
        final byName = a.displayName.toLowerCase().compareTo(
          b.displayName.toLowerCase(),
        );
        return byName != 0 ? byName : a.key.userId.compareTo(b.key.userId);
      });
    final query = _appSearch.text.trim().toLowerCase();
    final matchingApps = apps.where((app) {
      final name = app.displayName.trim().isEmpty
          ? 'App name unavailable'
          : app.displayName;
      return name.toLowerCase().contains(query);
    }).toList();
    final showAppSearch = apps.length > 15;
    final range = _draft.customRange;
    final rangeLabel = range == null
        ? 'Choose dates'
        : '${localizations.formatMediumDate(range.start)} – '
              '${localizations.formatMediumDate(range.end)}';

    return SafeArea(
      top: false,
      minimum: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _updateActionSizes(),
          );
          return false;
        },
        child: Stack(
          children: [
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    sheetHeading(context, 'Filter activity', Icons.filter_list),
                    const SizedBox(height: 16),
                    if (widget.isDigest) ...[
                      sheetSectionHeading(
                        context,
                        'DIGEST',
                        Icons.mark_email_unread,
                        compact: true,
                      ),
                      const SizedBox(height: 8),
                      activitySheetPanel(context, [
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Unread only',
                            style: textTheme.bodyMedium,
                          ),
                          value: _draft.unreadOnly,
                          onChanged: (value) => setState(() {
                            _draft = _draft.copyWith(
                              unreadOnly: value ?? false,
                            );
                          }),
                        ),
                      ]),
                      const SizedBox(height: 16),
                    ],
                    Semantics(
                      button: true,
                      expanded: _appsExpanded,
                      value: apps.isEmpty
                          ? 'No apps available'
                          : _draft.apps.isEmpty
                          ? 'All apps'
                          : '${_draft.apps.length} selected',
                      child: TactilePress(
                        pressedScale: 0.96,
                        child: InkWell(
                          key: const ValueKey('activity-filter-apps-toggle'),
                          onTap: () => setState(() {
                            _appsExpanded = !_appsExpanded;
                          }),
                          borderRadius: BorderRadius.circular(14),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Row(
                              children: [
                                Expanded(
                                  child: sheetSectionHeading(
                                    context,
                                    'APPS',
                                    Icons.apps,
                                    compact: true,
                                  ),
                                ),
                                Icon(
                                  _appsExpanded
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_appsExpanded)
                      KeyedSubtree(
                        key: const ValueKey('activity-filter-apps-panel'),
                        child: activitySheetPanel(context, [
                          if (showAppSearch) ...[
                            FrostedSearchBar(
                              fieldKey: const ValueKey(
                                'activity-filter-app-search',
                              ),
                              controller: _appSearch,
                              hint: 'Search apps',
                              textColor: colors.onSurface,
                              hintColor: colors.onSurfaceVariant,
                              backgroundColor: colors.surfaceContainer,
                              borderColor: colors.outlineVariant,
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (apps.isEmpty)
                            const Text('No apps available.')
                          else if (matchingApps.isEmpty)
                            const Text('No matching apps.')
                          else ...[
                            for (final app in matchingApps.take(
                              _visibleAppCount,
                            ))
                              _appTile(context, app),
                            if (matchingApps.length > _visibleAppCount)
                              TactilePress(
                                pressedScale: 0.96,
                                child: TextButton(
                                  key: const ValueKey(
                                    'activity-filter-apps-more',
                                  ),
                                  onPressed: () => setState(() {
                                    _visibleAppCount += 10;
                                  }),
                                  child: const Text('+ more'),
                                ),
                              ),
                          ],
                        ]),
                      ),
                    const SizedBox(height: 16),
                    sheetSectionHeading(
                      context,
                      'DATE',
                      Icons.date_range,
                      compact: true,
                    ),
                    const SizedBox(height: 8),
                    RadioGroup<ActivityDatePreset>(
                      groupValue: _draft.datePreset,
                      onChanged: (value) {
                        if (value == ActivityDatePreset.custom) {
                          _selectCustomRange();
                        } else if (value != null) {
                          setState(() {
                            _draft = _draft.copyWith(datePreset: value);
                          });
                        }
                      },
                      child: activitySheetPanel(context, [
                        for (final entry in const [
                          (ActivityDatePreset.all, 'All'),
                          (ActivityDatePreset.today, 'Today'),
                          (ActivityDatePreset.last7Days, 'Last 7 days'),
                          (ActivityDatePreset.last30Days, 'Last 30 days'),
                          (ActivityDatePreset.custom, 'Custom range'),
                        ])
                          RadioListTile<ActivityDatePreset>(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(entry.$2, style: textTheme.bodyMedium),
                            subtitle: entry.$1 == ActivityDatePreset.custom
                                ? Text(rangeLabel, style: textTheme.bodySmall)
                                : null,
                            value: entry.$1,
                          ),
                      ]),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      children: [
                        SizeChangedLayoutNotifier(
                          key: _clearKey,
                          child: TactilePress(
                            pressedScale: 0.96,
                            child: OutlinedButton(
                              style: activitySheetSecondaryStyle(),
                              onPressed: () =>
                                  setState(() => _draft = _draft.reset()),
                              child: const Text('Clear'),
                            ),
                          ),
                        ),
                        TactilePress(
                          pressedScale: 0.96,
                          child: OutlinedButton(
                            style: activitySheetSecondaryStyle(),
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Cancel'),
                          ),
                        ),
                        SizedBox(
                          key: const ValueKey('activity-filter-apply-space'),
                          width: _applySize.width,
                          height: _applySize.height,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 24,
              bottom: 16,
              child: SizeChangedLayoutNotifier(
                key: _applyKey,
                child: SizedBox(
                  height: _actionHeight,
                  child: TactilePress(
                    pressedScale: 0.96,
                    child: FloatingActionButton.extended(
                      key: const ValueKey('activity-filter-apply-fab'),
                      heroTag: 'activity-filter-apply-fab',
                      onPressed: () => Navigator.pop(context, _draft),
                      tooltip: 'Apply filters',
                      backgroundColor:
                          Theme.of(context).brightness == Brightness.dark
                          ? AppTheme.darkPrimary
                          : AppTheme.lightPrimary,
                      foregroundColor:
                          Theme.of(context).brightness == Brightness.dark
                          ? AppTheme.darkOnPrimary
                          : AppTheme.lightOnPrimary,
                      extendedPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      extendedTextStyle: textTheme.labelLarge,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      label: const Text('Apply'),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
