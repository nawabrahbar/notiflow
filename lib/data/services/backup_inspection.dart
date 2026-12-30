import '../../domain/models/managed_app.dart';
import '../../domain/models/rule_template.dart';
import '../../domain/models/schedule_rule.dart';
import '../../domain/models/global_vip.dart';
import 'backup_codec.dart';
import '../../domain/engine/backup_rule_planner.dart';
import '../../domain/engine/app_category.dart';

enum BackupDataMode { merge, replace }

String activityProfileKey(String packageName, [int userId = 0]) => userId == 0
    ? packageName.trim().toLowerCase()
    : '${packageName.trim().toLowerCase()}#$userId';

bool backupActivitySupportsReplace(Map<String, dynamic> payload) {
  final activity = payload['activity'];
  if (activity is! Map) return false;
  final ranges = activity['ranges'];
  if (ranges is! List) return false;
  for (final raw in ranges.whereType<Map>()) {
    final userId = raw['userId'];
    if (userId is! int || userId < 0) return false;
  }
  return true;
}

String backupSectionLabel(String key) => switch (key) {
  'managedApps' => 'Rules apps',
  'schedules' => 'Rules',
  'ruleTemplates' => 'Saved rules',
  'globalVips' => 'Global VIPs',
  'settings' => 'Settings',
  'activity' => 'Activity',
  'insights' => 'Weekly Insights',
  'appCategories' => 'App categories',
  _ => key.startsWith('Dual app:') ? key : 'Unsupported backup section',
};

class BackupExportSelection {
  const BackupExportSelection({
    this.includeSettings = false,
    this.includeInsights = false,
    this.includeAppCategories = false,
    this.activityCategories = const {},
  });

  final bool includeSettings;
  final bool includeInsights;
  final bool includeAppCategories;
  final Set<String> activityCategories;
}

class BackupImportSelection {
  const BackupImportSelection({
    this.rulePackages = const {},
    this.ruleMode = BackupDataMode.merge,
    this.importSettings = false,
    this.importGlobalVips = false,
    this.importAppCategories = false,
    this.activityPackages = const {},
    this.activityCategories = const {},
    this.activityMode = BackupDataMode.merge,
    this.insightsPackages = const {},
    this.insightsMode = BackupDataMode.merge,
    this.vaultUninstalled = true,
  });

  final Set<String> rulePackages;
  final BackupDataMode ruleMode;
  final bool importSettings;
  final bool importGlobalVips;
  final bool importAppCategories;
  final Set<String> activityPackages;
  final Set<String> activityCategories;
  final BackupDataMode activityMode;
  final Set<String> insightsPackages;
  final BackupDataMode insightsMode;
  final bool vaultUninstalled;
}

class SelectiveBackupResult {
  const SelectiveBackupResult({
    required this.rulePlan,
    required this.optionalResult,
    required this.skippedUninstalledPackages,
    required this.restoredRuleIds,
    required this.restoredTemplateNames,
  });

  final BackupRulePlan rulePlan;
  final Map<String, dynamic> optionalResult;
  final List<String> skippedUninstalledPackages;
  final List<String> restoredRuleIds;
  final List<String> restoredTemplateNames;
}

/// Validated rule data from a backup. Inspection never changes local state.
class InspectedBackup {
  const InspectedBackup({
    required this.payload,
    required this.apps,
    required this.rules,
    required this.templates,
    this.unavailableSections = const {},
  });

  final Map<String, dynamic> payload;
  final List<ManagedApp> apps;
  final List<ScheduleRule> rules;
  final List<RuleTemplate> templates;
  final Map<String, String> unavailableSections;
}

/// Decodes and validates the rule sections before a backup can be restored.
///
/// Model deserializers deliberately accept some invalid modes as defaults for
/// persisted local data; backup inspection must instead reject them.
Future<InspectedBackup> inspectBackup(String content) async {
  final payload = await BackupCodec.decode(content);
  final unavailable = <String, String>{};
  final clean = <String, dynamic>{
    'app': payload['app'],
    'format': payload['format'],
  };
  // Validate the envelope even when every optional section is unavailable.
  _inspectPayload({...clean, 'managedApps': [], 'schedules': []});
  const sections = {
    'managedApps',
    'schedules',
    'ruleTemplates',
    'globalVips',
    'settings',
    'activity',
    'insights',
    'appCategories',
  };
  const metadata = {
    'app',
    'format',
    'version',
    'exportedAt',
    'sectionVersions',
    'unmanagedAppsUntouched',
    'vipEmergencyBypass',
    'defaultScheduleMode',
    'use24HourFormat',
    'overnightStartMinutes',
    'overnightEndMinutes',
  };
  for (final key in payload.keys) {
    if (!sections.contains(key) && !metadata.contains(key)) {
      unavailable[key] = 'This app version does not support this section.';
    }
  }
  final versions = payload['sectionVersions'];
  bool supported(String key) {
    if (versions != null && versions is! Map) {
      unavailable[key] = 'Invalid section version information.';
      return false;
    }
    if (versions is Map && versions.containsKey(key) && versions[key] != 1) {
      unavailable[key] =
          'This app version does not support this section version.';
      return false;
    }
    return true;
  }

  void validate(String key, Map<String, dynamic> candidate) {
    if (!payload.containsKey(key) || !supported(key)) return;
    try {
      _inspectPayload(candidate);
      clean[key] = payload[key];
    } on FormatException catch (error) {
      unavailable[key] = error.message;
    }
  }

  validate('managedApps', {...clean, 'managedApps': payload['managedApps']});
  validate('schedules', {
    ...clean,
    'managedApps': clean['managedApps'] ?? [],
    'schedules': payload['schedules'],
  });
  for (final key in [
    'ruleTemplates',
    'globalVips',
    'settings',
    'activity',
    'insights',
    'appCategories',
  ]) {
    validate(key, {
      ...clean,
      'managedApps': clean['managedApps'] ?? [],
      key: payload[key],
    });
  }
  // Older encoded backups stored settings at the top level.
  final legacySettings = {
    for (final key in metadata.difference({
      'app',
      'format',
      'version',
      'exportedAt',
      'sectionVersions',
    }))
      if (payload.containsKey(key)) key: payload[key],
  };
  if (!payload.containsKey('settings') && legacySettings.isNotEmpty) {
    try {
      _inspectPayload({
        ...clean,
        'managedApps': clean['managedApps'] ?? [],
        'settings': legacySettings,
      });
      clean['settings'] = legacySettings;
    } on FormatException catch (error) {
      unavailable['settings'] = error.message;
    }
  }
  final result = _inspectPayload({
    ...clean,
    'managedApps': clean['managedApps'] ?? [],
  });
  return InspectedBackup(
    payload: Map.unmodifiable(clean),
    apps: result.apps,
    rules: result.rules,
    templates: result.templates,
    unavailableSections: Map.unmodifiable(unavailable),
  );
}

InspectedBackup _inspectPayload(Map<String, dynamic> payload) {
  final format = payload['format'];
  if (format != 'notiflow-backup-v1' && format != 'notiflow-backup-v2') {
    throw const FormatException('Unsupported backup format.');
  }
  if (payload['app'] != 'Notiflow') {
    throw const FormatException('This file is not a Notiflow backup.');
  }

  List<Map<String, dynamic>> objects(String key) {
    final value = payload[key];
    if (value == null && !payload.containsKey(key)) return [];
    if (value is! List) throw FormatException('Invalid $key section.');
    return value.map((item) {
      if (item is! Map) throw FormatException('Invalid entry in $key.');
      return Map<String, dynamic>.from(item);
    }).toList();
  }

  if (!payload.containsKey('managedApps') &&
      !payload.containsKey('schedules') &&
      !payload.containsKey('ruleTemplates')) {
    throw const FormatException('Backup contains no rule sections.');
  }

  try {
    if (payload.containsKey('globalVips')) {
      final ids = <String>{};
      for (final item in objects('globalVips')) {
        final vip = GlobalVip.fromJson(item);
        if (vip.id.trim().isEmpty ||
            vip.name.trim().isEmpty ||
            !ids.add(vip.id)) {
          throw const FormatException(
            'Backup contains invalid or duplicate global VIPs.',
          );
        }
      }
    }
    final appObjects = objects('managedApps');
    for (final item in appObjects) {
      if (item.containsKey('userId') &&
          (item['userId'] is! int || (item['userId'] as int) < 0)) {
        throw const FormatException('Backup contains an invalid app profile.');
      }
    }
    final ruleObjects = objects('schedules');
    final templateObjects = objects('ruleTemplates');
    final knownModes = ScheduleMode.values.map((mode) => mode.name).toSet();
    for (final item in [...ruleObjects, ...templateObjects]) {
      if (!knownModes.contains(item['mode'])) {
        throw const FormatException(
          'Backup contains an invalid schedule mode.',
        );
      }
    }

    final apps = appObjects.map(ManagedApp.fromJson).toList();
    final rules = ruleObjects.map(ScheduleRule.fromJson).toList();
    final templates = templateObjects.map(RuleTemplate.fromJson).toList();
    final appIds = <String>{};
    final packages = <String>{};
    for (final app in apps) {
      final package = app.packageName.trim().toLowerCase();
      if (app.id.trim().isEmpty ||
          package.isEmpty ||
          !appIds.add(app.id) ||
          !packages.add(backupAppKey(app))) {
        throw const FormatException(
          'Backup contains invalid or duplicate apps.',
        );
      }
    }
    final ruleIds = <String>{};
    for (final rule in rules) {
      if (rule.id.trim().isEmpty ||
          !ruleIds.add(rule.id) ||
          !appIds.contains(rule.appId)) {
        throw const FormatException(
          'Backup contains invalid or orphaned rules.',
        );
      }
    }
    final templateIds = <String>{};
    for (final template in templates) {
      if (template.id.trim().isEmpty ||
          template.name.trim().isEmpty ||
          !templateIds.add(template.id)) {
        throw const FormatException('Backup contains invalid saved rules.');
      }
    }
    if (payload.containsKey('settings')) {
      final settings = payload['settings'];
      if (settings is! Map ||
          (settings.containsKey('unmanagedAppsUntouched') &&
              settings['unmanagedAppsUntouched'] is! bool) ||
          (settings.containsKey('vipEmergencyBypass') &&
              settings['vipEmergencyBypass'] is! bool) ||
          (settings.containsKey('defaultScheduleMode') &&
              !const {
                'allow',
                'block',
              }.contains(settings['defaultScheduleMode'])) ||
          (settings.containsKey('use24HourFormat') &&
              settings['use24HourFormat'] is! bool)) {
        throw const FormatException('Backup contains invalid settings.');
      }
    }
    if (payload.containsKey('appCategories')) {
      final section = payload['appCategories'];
      if (section is! Map ||
          section['items'] is! List ||
          section['assignments'] is! Map) {
        throw const FormatException('Invalid App categories section.');
      }
      final ids = <String>{};
      final names = <String>{'all apps'};
      for (final raw in section['items'] as List) {
        if (raw is! Map) {
          throw const FormatException('Invalid app category.');
        }
        final category = AppCategoryItem.fromJson(
          Map<String, dynamic>.from(raw),
        );
        if (category.id == 'all' ||
            category.label.length > 30 ||
            !ids.add(category.id) ||
            !names.add(category.label.toLowerCase())) {
          throw const FormatException('Invalid or duplicate app category.');
        }
      }
      for (final entry in (section['assignments'] as Map).entries) {
        if (entry.key is! String ||
            (entry.key as String).trim().isEmpty ||
            entry.value is! String ||
            !ids.contains(entry.value)) {
          throw const FormatException('Invalid app category assignment.');
        }
      }
    }
    if (payload.containsKey('activity')) {
      final activity = payload['activity'];
      if (activity is! Map ||
          activity['events'] is! List ||
          activity['windows'] is! List ||
          activity['ranges'] is! List) {
        throw const FormatException('Backup contains invalid Activity data.');
      }
      final validCategories = {'history', 'digest', 'silenced', 'allowed'};
      final windowApps = <String, (String, int)>{};
      for (final raw in activity['windows'] as List) {
        if (raw is! Map ||
            raw['id'] is! String ||
            (raw['id'] as String).isEmpty ||
            raw['packageName'] is! String ||
            (raw['packageName'] as String).isEmpty ||
            raw['startMs'] is! int ||
            raw['endMs'] is! int ||
            (raw['startMs'] as int) > (raw['endMs'] as int) ||
            (raw.containsKey('userId') && raw['userId'] is! int) ||
            windowApps.containsKey(raw['id'])) {
          throw const FormatException(
            'Backup contains an invalid Digest window.',
          );
        }
        windowApps[raw['id'] as String] = (
          raw['packageName'] as String,
          raw['userId'] as int? ?? 0,
        );
      }
      for (final raw in activity['events'] as List) {
        if (raw is! Map ||
            raw['id'] is! String ||
            (raw['id'] as String).isEmpty ||
            raw['packageName'] is! String ||
            (raw['packageName'] as String).isEmpty ||
            raw['timestampMs'] is! int ||
            !const {'allowed', 'silenced'}.contains(raw['action']) ||
            raw['historyOnly'] is! bool ||
            (raw.containsKey('userId') && raw['userId'] is! int)) {
          throw const FormatException(
            'Backup contains an invalid Activity event.',
          );
        }
        final windowId = raw['windowId'];
        if (raw.containsKey('digestRead') && raw['digestRead'] is! bool) {
          throw const FormatException(
            'Backup contains an invalid Digest read state.',
          );
        }
        if (windowId != null &&
            (windowId is! String ||
                windowApps[windowId] !=
                    (raw['packageName'], raw['userId'] as int? ?? 0))) {
          throw const FormatException(
            'Backup event references an invalid Digest window.',
          );
        }
      }
      for (final raw in activity['ranges'] as List) {
        if (raw is! Map ||
            raw['packageName'] is! String ||
            !validCategories.contains(raw['category']) ||
            raw['startMs'] is! int ||
            raw['endMs'] is! int ||
            raw['startMs'] > raw['endMs'] ||
            (raw.containsKey('userId') &&
                (raw['userId'] is! int || (raw['userId'] as int) < 0))) {
          throw const FormatException(
            'Backup contains invalid Activity coverage.',
          );
        }
      }
    }
    if (payload.containsKey('insights')) {
      final insights = payload['insights'];
      if (insights is! Map ||
          insights['buckets'] is! List ||
          insights['coverage'] is! List) {
        throw const FormatException('Backup contains invalid Insights data.');
      }
      for (final raw in insights['buckets'] as List) {
        if (raw is! Map ||
            raw['packageName'] is! String ||
            raw['hourMs'] is! int ||
            raw['allowed'] is! int ||
            raw['silenced'] is! int ||
            (raw['allowed'] as int) < 0 ||
            (raw['silenced'] as int) < 0) {
          throw const FormatException(
            'Backup contains an invalid Insights bucket.',
          );
        }
      }
      for (final raw in insights['coverage'] as List) {
        if (raw is! Map ||
            raw['startMs'] is! int ||
            (raw['endMs'] != null && raw['endMs'] is! int)) {
          throw const FormatException(
            'Backup contains invalid Insights coverage.',
          );
        }
      }
    }
    return InspectedBackup(
      payload: payload,
      apps: List.unmodifiable(apps),
      rules: List.unmodifiable(rules),
      templates: List.unmodifiable(templates),
    );
  } on FormatException {
    rethrow;
  } on TypeError {
    throw const FormatException('Backup contains malformed rule data.');
  } on ArgumentError {
    throw const FormatException('Backup contains malformed rule data.');
  }
}
