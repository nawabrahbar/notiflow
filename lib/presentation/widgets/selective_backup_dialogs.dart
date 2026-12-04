import 'package:flutter/material.dart';

import '../../data/services/backup_inspection.dart';
import '../../data/services/installed_apps_cache.dart';
import '../../domain/models/import_report.dart';
import '../theme/app_theme.dart';
import 'bottom_sheet_constraints.dart';
import 'import_app_row.dart';

const _categoryLabels = {
  'history': 'History',
  'digest': 'Digest',
  'silenced': 'Silenced',
  'allowed': 'Allowed',
};

Widget _backupHeading(BuildContext context, String title, IconData icon) {
  final colors = Theme.of(context).colorScheme;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, size: 22, color: colors.onSecondaryContainer),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
      ),
    ],
  );
}

Widget _backupSectionHeading(
  BuildContext context,
  String title,
  IconData icon,
) => Row(
  children: [
    Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
    const SizedBox(width: 8),
    Expanded(
      child: Text(
        title,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.4),
      ),
    ),
  ],
);

Widget _backupPanel(BuildContext context, List<Widget> children) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final border = isDark
      ? AppTheme.darkOutlineVariant
      : AppTheme.lightOutlineVariant;
  return Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: isDark
          ? AppTheme.darkSurfaceContainer
          : AppTheme.lightSurfaceContainer,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: border.withValues(alpha: isDark ? 0.3 : 0.35)),
    ),
    child: Material(
      color: Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );
}

ButtonStyle _backupPrimaryStyle(BuildContext context) => FilledButton.styleFrom(
  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  textStyle: Theme.of(context).textTheme.labelLarge
      ?.copyWith(fontWeight: FontWeight.w700),
);

Widget _backupCancelButton(
  BuildContext context,
  VoidCallback onPressed, {
  String label = 'Cancel',
}) {
  final colors = Theme.of(context).colorScheme;
  return OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      foregroundColor: colors.onSurface,
      side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.4)),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
    child: Text(label),
  );
}

Future<T?> _showBackupSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: bottomSheetConstraints(context),
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? AppTheme.darkSurfaceContainerLow
          : AppTheme.lightSurfaceContainerLow,
      builder: (context) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        return Theme(
          data: theme.copyWith(
            checkboxTheme: CheckboxThemeData(
              fillColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? colors.primary
                    : null,
              ),
              checkColor: WidgetStatePropertyAll(colors.onPrimary),
            ),
            radioTheme: RadioThemeData(
              fillColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? colors.primary
                    : colors.onSurfaceVariant,
              ),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(foregroundColor: colors.primary),
            ),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
              ),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 640,
                  maxHeight: MediaQuery.sizeOf(context).height * 0.85,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: SizedBox(
                    width: double.infinity,
                    child: Builder(builder: builder),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

class BackupReviewSection {
  const BackupReviewSection({
    required this.title,
    required this.content,
    required this.icon,
    this.apps = const [],
    this.items = const [],
    this.mode,
  });

  final String title;
  final String content;
  final IconData icon;
  final List<ImportAppInfo> apps;
  final List<({String label, IconData icon})> items;
  final String? mode;
}

class BackupReviewRange {
  const BackupReviewRange({required this.app, required this.description});

  final ImportAppInfo app;
  final String description;
}

Future<bool?> showBackupConfirmationSheet(
  BuildContext context, {
  required String title,
  required InlineSpan content,
  required String confirmLabel,
  bool isImportReview = false,
  bool isExportPrivacy = false,
  List<BackupReviewSection>? reviewSections,
  List<BackupReviewRange> activityRanges = const [],
}) => _showBackupSheet<bool>(
  context,
  (context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (isImportReview || isExportPrivacy)
        _backupHeading(
          context,
          title,
          isImportReview
              ? Icons.fact_check_outlined
              : Icons.privacy_tip_outlined,
        )
      else
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 16),
      if (reviewSections != null) ...[
        for (final section in reviewSections) ...[
          _backupPanel(context, [
            ExpansionTile(
              key: ValueKey('import-review-${section.title}'),
              initiallyExpanded: true,
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              leading: Icon(
                section.icon,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(
                section.title,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.4),
              ),
              children: [
                for (final app in section.apps) ImportAppNameRow(app: app),
                for (final item in section.items)
                  ImportDetailRow(
                    icon: item.icon,
                    label: item.label,
                    wrap: true,
                  ),
                if (section.mode != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Mode: ${section.mode}.',
                      style: const TextStyle(fontSize: importAppNameFontSize),
                    ),
                  ),
                if (section.content.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(section.content),
                  ),
              ],
            ),
          ]),
          const SizedBox(height: 10),
        ],
        if (activityRanges.isNotEmpty) ...[
          const Text('Activity replacement covers:'),
          for (final range in activityRanges)
            ImportAppNameRow(app: range.app, subtitle: range.description),
          const SizedBox(height: 12),
        ],
        Text.rich(
          content,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
        ),
      ] else if (isImportReview)
        _backupPanel(context, [Text.rich(content)])
      else if (isExportPrivacy)
        _backupPanel(context, [
          _backupSectionHeading(
            context,
            'Privacy warning',
            Icons.warning_amber_rounded,
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text.rich(
                  content,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ])
      else
        Text.rich(content),
      const SizedBox(height: 24),
      Align(
        alignment: Alignment.centerRight,
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (isImportReview || isExportPrivacy)
              _backupCancelButton(
                context,
                () => Navigator.pop(context, false),
                label: isImportReview ? 'Back' : 'Cancel',
              )
            else
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
            FilledButton(
              style: isImportReview || isExportPrivacy
                  ? _backupPrimaryStyle(context)
                  : null,
              onPressed: () => Navigator.pop(context, true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      ),
    ],
  ),
);

Future<BackupExportSelection?> showBackupExportDialog(
  BuildContext context,
) async {
  final selection = await _showBackupSheet<BackupExportSelection>(
    context,
    (_) => const _ExportSelectionSheet(),
  );
  if (selection == null) return null;
  if (!context.mounted) return null;
  final confirmed = await showBackupConfirmationSheet(
    context,
    title: 'Keep this backup private',
    content: TextSpan(
      text: selection.activityCategories.isNotEmpty
          ? 'Activity logs may contain notification text and sender information. '
                'The backup is compressed and encoded, not securely encrypted. '
                'Anyone with the file can decode it. Save and share it carefully.'
          : 'This backup can reveal app names, schedules and preferences. '
                'It is compressed and encoded, not securely encrypted. '
                'Anyone with the file can decode it. Save and share it carefully.',
    ),
    confirmLabel: 'Continue',
    isExportPrivacy: true,
  );
  if (confirmed != true) return null;
  return selection;
}

class _ExportSelectionSheet extends StatefulWidget {
  const _ExportSelectionSheet();

  @override
  State<_ExportSelectionSheet> createState() => _ExportSelectionSheetState();
}

class _ExportSelectionSheetState extends State<_ExportSelectionSheet> {
  bool _settings = false;
  bool _insights = false;
  final Set<String> _selectedCategories = {};

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _backupHeading(context, 'Choose backup contents', Icons.backup_outlined),
      const SizedBox(height: 16),
      _backupPanel(context, [
        _backupSectionHeading(context, 'Always included', Icons.lock_outline),
        const SizedBox(height: 8),
        Text(
          'Rules, apps and saved rules',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ]),
      const SizedBox(height: 12),
      _backupPanel(context, [
        _backupSectionHeading(context, 'Optional contents', Icons.tune_rounded),
        const SizedBox(height: 4),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _settings,
          title: Text(
            'Settings',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          subtitle: Text(
            'Four backup preferences',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          onChanged: (value) => setState(() => _settings = value ?? false),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _insights,
          title: Text(
            'Weekly Insights',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          subtitle: Text(
            'App totals and collection coverage',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          onChanged: (value) => setState(() => _insights = value ?? false),
        ),
      ]),
      const SizedBox(height: 12),
      _backupPanel(context, [
        _backupSectionHeading(context, 'Activity log', Icons.history_rounded),
        const SizedBox(height: 4),
        Text(
          'Categories overlap. A notification selected in more than one '
          'category is included only once.',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        for (final entry in _categoryLabels.entries)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _selectedCategories.contains(entry.key),
            title: Text(
              entry.value,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            onChanged: (value) => setState(() {
              if (value == true) {
                _selectedCategories.add(entry.key);
              } else {
                _selectedCategories.remove(entry.key);
              }
            }),
          ),
      ]),
      const SizedBox(height: 20),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: [
          _backupCancelButton(context, () => Navigator.pop(context)),
          FilledButton(
            style: _backupPrimaryStyle(context),
            onPressed: () => Navigator.pop(
              context,
              BackupExportSelection(
                includeSettings: _settings,
                includeInsights: _insights,
                activityCategories: Set.unmodifiable(_selectedCategories),
              ),
            ),
            child: const Text('Choose file'),
          ),
        ],
      ),
    ],
  );
}

class BackupImportDraft {
  Set<String>? rulePackages;
  Set<String>? activityPackages;
  Set<String>? insightPackages;
  Set<String> selectedCategories = {};
  bool settings = false;
  bool includeInsights = false;
  bool vaultUninstalled = true;
  BackupDataMode rulesMode = BackupDataMode.merge;
  BackupDataMode activityMode = BackupDataMode.merge;
  BackupDataMode insightsMode = BackupDataMode.merge;
}

Future<BackupImportSelection?> showBackupImportDialog(
  BuildContext context,
  InspectedBackup backup, {
  BackupImportDraft? draft,
}) => _showBackupSheet<BackupImportSelection>(
  context,
  (_) => _ImportSelectionSheet(backup: backup, draft: draft),
);

class _ImportSelectionSheet extends StatefulWidget {
  const _ImportSelectionSheet({required this.backup, this.draft});

  final InspectedBackup backup;
  final BackupImportDraft? draft;

  @override
  State<_ImportSelectionSheet> createState() => _ImportSelectionSheetState();
}

class _ImportSelectionSheetState extends State<_ImportSelectionSheet> {
  late final Set<String> _rulePackages;
  late final Set<String> _activityPackages;
  late final Set<String> _insightPackages;
  final Set<String> _selectedCategories = {};
  bool _settings = false;
  bool _includeInsights = false;
  bool _vaultUninstalled = true;
  BackupDataMode _rulesMode = BackupDataMode.merge;
  BackupDataMode _activityMode = BackupDataMode.merge;
  BackupDataMode _insightsMode = BackupDataMode.merge;

  TextStyle get _sectionStyle =>
      Theme.of(context).textTheme.bodyMedium!
          .copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.4);

  TextStyle get _itemStyle => Theme.of(context).textTheme.bodyMedium!;

  Map<String, String> get _activityApps {
    final activity = widget.backup.payload['activity'] as Map?;
    final events = activity?['events'];
    if (events is! List) return {};
    return {
      for (final event in events.whereType<Map>())
        if (event['packageName'] is String)
          event['packageName'] as String:
              (event['appName'] as String?)?.trim().isNotEmpty == true
              ? (event['appName'] as String).trim()
              : 'App name unavailable',
    };
  }

  Map<String, String> get _insightApps {
    final insights = widget.backup.payload['insights'] as Map?;
    final buckets = insights?['buckets'];
    if (buckets is! List) return {};
    return {
      for (final bucket in buckets.whereType<Map>())
        if (bucket['packageName'] is String)
          bucket['packageName'] as String:
              (bucket['appName'] as String?)?.trim().isNotEmpty == true
              ? (bucket['appName'] as String).trim()
              : 'App name unavailable',
    };
  }

  @override
  void initState() {
    super.initState();
    InstalledAppsCache.instance.loadIcons({
      ...widget.backup.apps.map((app) => app.packageName),
      ..._activityApps.keys,
      ..._insightApps.keys,
    });
    final draft = widget.draft;
    _rulePackages = {
      ...(draft?.rulePackages ??
          widget.backup.apps.map((app) => app.packageName)),
    };
    _activityPackages = {...(draft?.activityPackages ?? _activityApps.keys)};
    _insightPackages = {...(draft?.insightPackages ?? _insightApps.keys)};
    if (draft != null) {
      _selectedCategories.addAll(draft.selectedCategories);
      _settings = draft.settings;
      _includeInsights = draft.includeInsights;
      _vaultUninstalled = draft.vaultUninstalled;
      _rulesMode = draft.rulesMode;
      _activityMode = draft.activityMode;
      _insightsMode = draft.insightsMode;
    }
  }

  void _review() {
    final draft = widget.draft;
    if (draft != null) {
      draft.rulePackages = {..._rulePackages};
      draft.activityPackages = {..._activityPackages};
      draft.insightPackages = {..._insightPackages};
      draft.selectedCategories = {..._selectedCategories};
      draft.settings = _settings;
      draft.includeInsights = _includeInsights;
      draft.vaultUninstalled = _vaultUninstalled;
      draft.rulesMode = _rulesMode;
      draft.activityMode = _activityMode;
      draft.insightsMode = _insightsMode;
    }
    Navigator.pop(
      context,
      BackupImportSelection(
        rulePackages: Set.unmodifiable(_rulePackages),
        ruleMode: _rulesMode,
        importSettings: _settings,
        activityPackages: Set.unmodifiable(_activityPackages),
        activityCategories: Set.unmodifiable(_selectedCategories),
        activityMode: _activityMode,
        insightsPackages: Set.unmodifiable(
          _includeInsights ? _insightPackages : <String>{},
        ),
        insightsMode: _insightsMode,
        vaultUninstalled: _vaultUninstalled,
      ),
    );
  }

  Widget _appPicker(
    String title,
    Map<String, String> apps,
    Set<String> selected,
    IconData icon,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: _backupSectionHeading(context, title.toUpperCase(), icon),
          ),
          TextButton(
            onPressed: () => setState(() {
              if (selected.length == apps.length) {
                selected.clear();
              } else {
                selected
                  ..clear()
                  ..addAll(apps.keys);
              }
            }),
            child: Text(
              selected.length == apps.length ? 'Clear all' : 'Select all',
            ),
          ),
        ],
      ),
      for (final entry in apps.entries)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: selected.contains(entry.key),
          secondary: ImportAppIcon(
            app: ImportAppInfo(
              packageName: entry.key,
              displayName: entry.value,
            ),
          ),
          title: Text(
            entry.value.trim().isEmpty
                ? 'App name unavailable'
                : entry.value.trim(),
            style: _itemStyle,
          ),
          onChanged: (value) => setState(() {
            if (value == true) {
              selected.add(entry.key);
            } else {
              selected.remove(entry.key);
            }
          }),
        ),
    ],
  );

  Widget _modePicker(
    String label,
    BackupDataMode value,
    ValueChanged<BackupDataMode> onChanged,
    IconData icon,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      _backupSectionHeading(context, '${label.toUpperCase()} BEHAVIOR', icon),
      const SizedBox(height: 4),
      RadioGroup<BackupDataMode>(
        groupValue: value,
        onChanged: (mode) {
          if (mode != null) onChanged(mode);
        },
        child: Column(
          children: [
            RadioListTile<BackupDataMode>(
              value: BackupDataMode.merge,
              title: Text('Merge', style: _itemStyle),
              subtitle: const Text('Keep existing data, skip conflicts'),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
            RadioListTile<BackupDataMode>(
              value: BackupDataMode.replace,
              title: Text('Replace', style: _itemStyle),
              subtitle: const Text('Replace only the selected scope'),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final data = widget.backup.payload;
    final hasSettings =
        data['settings'] is Map ||
        data.containsKey('unmanagedAppsUntouched') ||
        data.containsKey('vipEmergencyBypass') ||
        data.containsKey('defaultScheduleMode') ||
        data.containsKey('use24HourFormat');
    final activity = data['activity'] as Map?;
    final availableCategories = {
      if (activity?['categories'] is List)
        ...(activity!['categories'] as List).whereType<String>(),
    }.intersection(_categoryLabels.keys.toSet());
    final hasInsights = data['insights'] is Map;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _backupHeading(
          context,
          'Choose what to restore',
          Icons.restore_rounded,
        ),
        const SizedBox(height: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              data.containsKey('ruleTemplates')
                  ? 'Rules and saved rules are available. Choose which apps to '
                        'include. Saved rules are added only when they do not conflict.'
                  : 'Choose which apps to include. This backup does not include saved rules.',
            ),
            const SizedBox(height: 12),
            _backupPanel(context, [
              _backupSectionHeading(
                context,
                'SAVED RULES',
                Icons.bookmark_outline_rounded,
              ),
              const SizedBox(height: 4),
              if (!data.containsKey('ruleTemplates'))
                Text('Not included in this backup.', style: _itemStyle)
              else if (widget.backup.templates.isEmpty)
                Text('No saved rules in this backup.', style: _itemStyle)
              else ...[
                Text(
                  'Included automatically. Existing saved rules are kept, and conflicts are skipped.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                for (final template in widget.backup.templates)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(template.name, style: _itemStyle),
                    trailing: const SizedBox(
                      width: 40,
                      child: Center(child: Icon(Icons.lock_outline, size: 18)),
                    ),
                  ),
              ],
            ]),
            const SizedBox(height: 12),
            _backupPanel(context, [
              _appPicker(
                'Rules apps',
                {
                  for (final app in widget.backup.apps)
                    app.packageName: app.displayName.trim().isEmpty
                        ? 'App name unavailable'
                        : app.displayName.trim(),
                },
                _rulePackages,
                Icons.tune_rounded,
              ),
              _modePicker('Rules', _rulesMode, (value) {
                setState(() => _rulesMode = value);
              }, Icons.tune_rounded),
            ]),
            if (hasSettings || _rulePackages.isNotEmpty) ...[
              const SizedBox(height: 12),
              _backupPanel(context, [
                if (hasSettings)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _settings,
                    title: Row(
                      children: [
                        Icon(
                          Icons.tune_rounded,
                          size: 20,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('RESTORE SETTINGS', style: _sectionStyle),
                        ),
                      ],
                    ),
                    subtitle: const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'Updates only preferences present in the file',
                      ),
                    ),
                    onChanged: (value) =>
                        setState(() => _settings = value ?? false),
                  ),
                if (_rulePackages.isNotEmpty)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _vaultUninstalled,
                    title: Text(
                      'Keep rules for uninstalled apps in the vault',
                      style: _itemStyle,
                    ),
                    onChanged: (value) =>
                        setState(() => _vaultUninstalled = value ?? false),
                  ),
              ]),
            ],
            const SizedBox(height: 12),
            _backupPanel(context, [
              _backupSectionHeading(
                context,
                'ACTIVITY LOG',
                Icons.history_rounded,
              ),
              if (activity == null) ...[
                const SizedBox(height: 4),
                Text(
                  'Not included in this backup. Select Activity categories when exporting to include them.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ] else if (availableCategories.isEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'No Activity categories are available in this backup.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ] else ...[
                for (final category in _categoryLabels.entries)
                  if (availableCategories.contains(category.key))
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _selectedCategories.contains(category.key),
                      title: Text(category.value, style: _itemStyle),
                      onChanged: (value) => setState(() {
                        if (value == true) {
                          _selectedCategories.add(category.key);
                        } else {
                          _selectedCategories.remove(category.key);
                        }
                      }),
                    ),
                if (_selectedCategories.isNotEmpty) ...[
                  _appPicker(
                    'Activity apps',
                    _activityApps,
                    _activityPackages,
                    Icons.apps_rounded,
                  ),
                  _modePicker('Activity', _activityMode, (value) {
                    setState(() => _activityMode = value);
                  }, Icons.history_rounded),
                ],
                if (_selectedCategories.isNotEmpty &&
                    _activityMode == BackupDataMode.replace)
                  const Text(
                    'Activity replacement applies only to represented app/category '
                    'time ranges and preserves records that belong to unselected categories.',
                    style: TextStyle(fontSize: 12),
                  ),
              ],
            ]),
            const SizedBox(height: 12),
            _backupPanel(context, [
              _backupSectionHeading(
                context,
                'INSIGHTS APPS',
                Icons.insights_rounded,
              ),
              if (!hasInsights) ...[
                const SizedBox(height: 4),
                Text(
                  'Not included in this backup. Select Weekly Insights when exporting to include it.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ] else ...[
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _includeInsights,
                  title: Text('Restore Insights', style: _itemStyle),
                  subtitle: const Text('App totals and collection coverage'),
                  onChanged: (value) =>
                      setState(() => _includeInsights = value ?? false),
                ),
                if (_includeInsights) ...[
                  if (_insightApps.isEmpty)
                    Text(
                      'No app totals in this backup.',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else
                    _appPicker(
                      'Select apps',
                      _insightApps,
                      _insightPackages,
                      Icons.insights_rounded,
                    ),
                  _modePicker('Insights', _insightsMode, (value) {
                    setState(() => _insightsMode = value);
                  }, Icons.insights_rounded),
                ],
              ],
            ]),
          ],
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: _review,
                child: const Text('Review import'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
