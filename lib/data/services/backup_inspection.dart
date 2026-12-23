import '../../domain/models/managed_app.dart';
import '../../domain/models/rule_template.dart';
import '../../domain/models/schedule_rule.dart';
import 'backup_codec.dart';
import '../../domain/engine/backup_rule_planner.dart';

enum BackupDataMode { merge, replace }

class BackupExportSelection {
  const BackupExportSelection({
    this.includeSettings = false,
    this.includeInsights = false,
    this.activityCategories = const {},
  });

  final bool includeSettings;
  final bool includeInsights;
  final Set<String> activityCategories;
}

class BackupImportSelection {
  const BackupImportSelection({
    this.rulePackages = const {},
    this.ruleMode = BackupDataMode.merge,
    this.importSettings = false,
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
  });

  final Map<String, dynamic> payload;
  final List<ManagedApp> apps;
  final List<ScheduleRule> rules;
  final List<RuleTemplate> templates;
}

/// Decodes and validates the rule sections before a backup can be restored.
///
/// Model deserializers deliberately accept some invalid modes as defaults for
/// persisted local data; backup inspection must instead reject them.
Future<InspectedBackup> inspectBackup(String content) async {
  final payload = await BackupCodec.decode(content);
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
    final appObjects = objects('managedApps');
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
          !packages.add(package)) {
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
            raw['startMs'] > raw['endMs']) {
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
